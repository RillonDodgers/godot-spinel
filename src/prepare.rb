require_relative "bindings"
require_relative "exports"

module Spinel
  BINDING_OUTPUTS = %w[binding-names.json profile.json bindings.rbs spinel.rbs bindings.inc bindings.rb
                       wrappers.json bindings-skipped.txt export_rules.inc fingerprint.h].map { "build/#{it}" }

  def binding_metadata
    cache = BINDING_OUTPUTS.first
    inputs = %w[src/selection.rb src/candidates.rb build/extension_api.json src/bindings.rb src/binding_rbs.rb
                src/exports.rb .rufo .clang-format mise.toml] + [__FILE__]
    if BINDING_OUTPUTS.all? { File.exist?(it) } && inputs.all? { File.mtime(it) < File.mtime(cache) }
      data = JSON.load_file(cache)
      return data.fetch("reserved") if data["profile"] == profile
    end
    # Publish the index last so interrupted profile switches cannot reuse mixed files.
    FileUtils.rm_f(cache)
    reserved = generate_bindings(&method(:update)).transform_values { (RESERVED | it).sort }
    rules = ["static const char *export_pattern = #{DECLARATION.to_json};",
             "static const struct { const char *base, *names; } export_reserved[] = {"]
    reserved.each do |base, names|
      rules << %Q[    {"#{base}", #{" #{names.join(" ")} ".to_json} },]
    end
    update("build/export_rules.inc", rules.push("};", "").join("\n"))
    index = JSON.generate(profile: profile, reserved: reserved)
    digest = Digest::SHA256.new << index
    %w[bindings.inc export_rules.inc wrappers.json spinel.rbs].each { digest << File.read("build/#{it}") }
    update("build/fingerprint.h", %Q[#define SPINEL_BINDINGS "#{digest.hexdigest}"\n])
    File.write(cache, index)
    reserved
  end
end
