require "digest"
require "fileutils"
require "json"
require "open3"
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

  def ruby_files(project)
    Dir.glob("**/*.rb", base: project).reject { it.start_with?("addons/") }.sort
  end

  class ScriptGenerator
    def initialize(project, bindings, support)
      @project, @bindings, @support = project, bindings, support
      @reserved = JSON.load_file("#{bindings}/binding-names.json").fetch("reserved")
      @scripts = []
    end

    def main
      files = Spinel.ruby_files(@project).to_h { [it, File.read("#{@project}/#{it}")] }
      sources = Digest::SHA256.new
      files.each { |file, source| sources << file << "\0" << source << "\0" }
      digest = sources.hexdigest + "\n"
      stamp = "scripts.sha256"
      inputs = ["#{@bindings}/binding-names.json", "#{@support}/game.rb", "#{@support}/exports.rb", __FILE__]
      outputs = %w[ruby-sources.sha256 entry.rb scripts.inc compiled.rb]
      return if File.exist?(stamp) && File.read(stamp) == digest &&
                outputs.all? { File.exist?(it) } && inputs.all? { File.mtime(it) < File.mtime(stamp) }
      FileUtils.rm_f(stamp)
      @scripts.clear
      files.each do |file, source|
        script = parse_script(file, source)
        @scripts << script if script
      end
      write_entry
      table = ["static const ScriptInfo scripts[] = {", *@scripts.map(&:metadata), "};", "const unsigned script_count = #{@scripts.size};", ""]
      Spinel.update("scripts.inc", table.join("\n"))
      support = File.read("#{@support}/game.rb") + "\n" + File.read("entry.rb")
      index = JSON.load_file("#{@bindings}/wrappers.json")
      Spinel.update("compiled.rb", Spinel.compiler_bindings(index, files.values.join("\n"), support))
      Spinel.update("ruby-sources.sha256", digest)
      File.write(stamp, digest)
    end

    def parse_script(file, source)
      path = file
      file = "#{@project}/#{path}"
      classes = source.scan(/^[ \t]*class[ \t]+([A-Z]\w*)[ \t]*<[ \t]*Godot::(\w+)\b/)
      return if classes.empty?
      abort "#{file}: unsupported script path" unless path.match?(%r{\A[\p{L}\p{M}0-9_ /-]+\.rb\z})
      name, base = classes.first
      abort "#{file}: expected one Godot subclass from #{@reserved.keys}" unless classes.size == 1 && @reserved.key?(base)
      abort "#{file}: duplicate class #{name}" if @scripts.any? { it.name == name }
      methods = source.scan(/^\s*def\s+(_\w+)\b/).flatten.to_set
      exports = Spinel.parse_exports(source, file, @reserved.fetch(base))
      abort "#{file}: exports require an attached node" if exports.any? && base == "SceneTree"
      Script.new(path, name, base, methods, exports)
    end

    def write_entry
      lines = ['require_relative "./compiled"', %Q[require_relative "#{@support}/game"]]
      @scripts.each { lines << %Q[require_relative "#{@project}/#{it.path.delete_suffix(".rb")}"] }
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
      Spinel.update("entry.rb", lines.join("\n") + "\n")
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
