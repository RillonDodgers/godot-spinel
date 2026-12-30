require "digest"
require "fileutils"
require_relative "bindings"
require_relative "exports"

module Spinel
  def compiler_bindings(index, source, support)
    # Include all matching receivers. False positives only cost compilation time.
    names = source.scan(/[a-zA-Z_][a-zA-Z_0-9]*/).to_set
    dynamic = %w[send __send__ public_send method methods respond_to eval require].any? { names.include?(it) }
    names.merge(support.scan(/\w+/))
    dependencies = Hash.new { |hash, key| hash[key] = Set.new }
    index.fetch("properties").each { |key, getter, setter| dependencies[key].merge([getter, setter].compact) }
    pending = names.to_a
    until pending.empty?
      dependencies.fetch(pending.pop, []).each { |name| pending << name if names.add?(name) }
    end
    ffi = index.fetch("ffi").dup
    ruby = []
    index.fetch("chunks").each do |name, symbol, declaration, body|
      next unless dynamic || name.empty? || names.include?(name) || names.include?(symbol)
      ruby << body
      ffi << declaration unless declaration.empty?
    end
    (ffi + ruby).join("\n") + "\n"
  end

  def update(path, text)
    File.write(path, text) unless File.exist?(path) && File.read(path) == text
  end

  BINDING_OUTPUTS = %w[binding-names.json profile.json bindings.rbs spinel.rbs bindings.inc bindings.rb wrappers.json bindings-skipped.txt].map { "build/#{it}" }

  def binding_metadata
    cache = BINDING_OUTPUTS.first
    inputs = %w[src/selection.rb src/candidates.rb build/extension_api.json src/bindings.rb src/binding_rbs.rb .rufo .clang-format mise.toml] + [__FILE__]
    if BINDING_OUTPUTS.all? { File.exist?(it) } && inputs.all? { File.mtime(it) < File.mtime(cache) }
      data = JSON.load_file(cache)
      return data.fetch("reserved") if data["profile"] == profile
    end
    # Invalidate before switching profiles so failed builds cannot reuse mixed outputs.
    FileUtils.rm_f(cache)
    reserved = generate_bindings(&method(:update)).transform_values(&:sort)
    File.write(cache, JSON.generate(profile: profile, reserved: reserved))
    reserved
  end

  def ruby_files
    Dir.glob("demo/**/*.rb").reject { it.start_with?("demo/addons/") }.sort
  end

  class ScriptGenerator
    def initialize(reserved)
      @reserved = reserved
      @scripts = []
    end

    def main
      files = Spinel.ruby_files.to_h { [it, File.read(it)] }
      sources = Digest::SHA256.new
      files.each { |file, source| sources << file << "\0" << source << "\0" }
      digest = sources.hexdigest + "\n"
      stamp = "build/scripts.sha256"
      inputs = %w[build/binding-names.json src/game.rb src/exports.rb] + [__FILE__]
      outputs = %w[ruby-sources.sha256 entry.rb scripts.inc export_rules.inc compiled.rb]
      return if File.exist?(stamp) && File.read(stamp) == digest &&
                outputs.all? { File.exist?("build/#{it}") } && inputs.all? { File.mtime(it) < File.mtime(stamp) }
      FileUtils.rm_f(stamp)
      @scripts.clear
      files.each do |file, source|
        script = parse_script(file, source)
        @scripts << script if script
      end
      write_entry
      table = ["static const ScriptInfo scripts[] = {", *@scripts.map(&:metadata), "};", "const unsigned script_count = #{@scripts.size};", ""]
      Spinel.update("build/scripts.inc", table.join("\n"))
      write_export_rules
      support = File.read("src/game.rb") + "\n" + File.read("build/entry.rb")
      index = JSON.load_file("build/wrappers.json")
      Spinel.update("build/compiled.rb", Spinel.compiler_bindings(index, files.values.join("\n"), support))
      Spinel.update("build/ruby-sources.sha256", digest)
      File.write(stamp, digest)
    end

    def parse_script(file, source)
      path = file.delete_prefix("demo/")
      classes = source.scan(/^[ \t]*class[ \t]+([A-Z]\w*)[ \t]*<[ \t]*Godot::(\w+)\b/)
      return if classes.empty?
      abort "#{file}: unsupported script path" unless path.match?(%r{\A[a-zA-Z0-9_ /-]+\.rb\z})
      name, base = classes.first
      abort "#{file}: expected one Godot subclass from #{BASES}" unless classes.size == 1 && BASES.include?(base)
      abort "#{file}: duplicate class #{name}" if @scripts.any? { it.name == name }
      methods = source.scan(/^\s*def\s+(_\w+)\b/).flatten.to_set
      exports = Spinel.parse_exports(source, file, RESERVED | @reserved.fetch(base))
      abort "#{file}: exports require an attached node" if exports.any? && base == "SceneTree"
      Script.new(path, name, base, methods, exports)
    end

    def write_entry
      lines = ['require_relative "./compiled"', 'require_relative "../src/game"']
      @scripts.each { lines << %Q[require_relative "../demo/#{it.path.delete_suffix(".rb")}"] }
      @scripts.each_with_index do |script, index|
        next if script.exports.empty?
        lines << "class #{script.name}"
        script.exports.each_with_index { |prop, slot| lines.concat(prop.accessors(index, slot)) }
        lines << "end"
      end
      # Each attachment owns one entry in a GC-rooted global hash.
      @scripts.each_index { lines << "$instances_#{it} = {}" }
      lines.concat([
        "$node_scripts = {}",
        "module Game",
        "  #: (Integer, Integer, Integer, Float, Integer, Integer) -> Integer",
        "  def self.dispatch(index, id, event, delta, token, argument)",
        "    case index",
      ])
      lines << "    when -1 then nil" if @scripts.empty?
      @scripts.each_with_index { |script, index| lines.concat(script.dispatch(index)) }
      counts = @scripts.each_index.map { "$instances_#{it}.length" }
      lines.push("    end", "    0", "  end", "  def self.instance_count", "    " + (counts.empty? ? "0" : counts.join(" + ")), "  end", "end")
      Spinel.update("build/entry.rb", lines.join("\n") + "\n")
    end

    def write_export_rules
      rules = ["static const char *export_pattern = #{DECLARATION.to_json};",
               "static const struct { const char *base, *names; } export_reserved[] = {"]
      BASES.each do |base|
        names = (RESERVED | @reserved.fetch(base)).sort.join(" ")
        rules << %Q[    {"#{base}", #{" #{names} ".to_json} },]
      end
      Spinel.update("build/export_rules.inc", rules.push("};", "").join("\n"))
    end
  end

  Script = Data.define(:path, :name, :base, :methods, :exports) do
    def start
      base == "SceneTree" ? "_initialize" : "_ready"
    end

    def dispatch(index)
      slot = "$instances_#{index}[id]"
      bind = ".__bind(Godot.gs_current_id)" unless base == "SceneTree"
      lines = ["    when #{index}", "      case event", "      when 0 then #{slot} = #{name}.new#{bind}"]
      lines << "        $node_scripts[Godot.gs_current_id] = #{slot}" if bind
      lines << "      when 1 then $instances_#{index}.delete(id)"
      if bind
        lines.push("        $node_scripts.delete(Godot.gs_current_id)", "      when 5 then #{slot}.__emit(token, argument)", "      when 6 then #{slot}.__disconnect(token)")
      end
      lines << "      when 2 then #{slot}.#{start}" if methods.include?(start)
      lines << "      when 3 then #{slot}._process(delta)" if methods.include?("_process")
      lines << "      when 4 then #{slot}._physics_process(delta)" if methods.include?("_physics_process")
      lines << "      end"
    end

    def metadata
      declarations = exports.map(&:declaration).join("\n").to_json
      flags = [start, "_process", "_physics_process"].map { methods.include?(it) ? 1 : 0 }.join(", ")
      %Q[    {"res://#{path}", "#{base}", "#{start}", #{flags}, #{declarations}},]
    end
  end
end
