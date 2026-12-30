require_relative "../../src/generate"
require_relative "../../src/bindings"

module Build
  class Bindings
    INDEX = "build/binding-names.json"
    INPUTS = %w[src/catalog.rb src/runtime_bindings.rb src/runtime_source.rb src/variants.rb src/selection.rb build/extension_api.json src/bindings.rb
                src/exports.rb .rufo .clang-format mise.toml] + [__FILE__]
    OUTPUTS = %w[binding-names.json profile.json bindings.rbs spinel.rbs bindings.inc bindings.rb
                 wrappers.json bindings-skipped.txt export_rules.inc fingerprint.h].map { "build/#{it}" }

    class << self
      def generate
        profile = Spinel.profile
        cached = cached_names(profile)
        return cached if cached

        # An interrupted profile switch must never leave a usable index.
        FileUtils.rm_f(INDEX)
        reserved = generate_sources
        write_export_rules(reserved)
        publish_index(profile, reserved)
        reserved
      end

      private

      def cached_names(profile)
        return unless OUTPUTS.all? { File.exist?(it) }
        stamp = File.mtime(INDEX)
        return unless INPUTS.all? { File.mtime(it) < stamp }

        index = JSON.load_file(INDEX)
        index.fetch("reserved") if index["profile"] == profile
      end

      def generate_sources
        names = Spinel.generate_bindings(&Spinel.method(:update))
        names.transform_values { (Spinel::RESERVED | it).sort }
      end

      def write_export_rules(reserved)
        rules = ["static const char *export_pattern = #{Spinel::DECLARATION.to_json};",
                 "static const struct { const char *base, *names; } export_reserved[] = {"]
        reserved.each do |base, names|
          list = " #{names.join(" ")} ".to_json
          rules << %Q[    {"#{base}", #{list} },]
        end
        Spinel.update("build/export_rules.inc", rules.push("};", "").join("\n"))
      end

      def publish_index(profile, reserved)
        index = JSON.generate(profile:, reserved:)
        digest = Digest::SHA256.new << index
        %w[bindings.inc export_rules.inc wrappers.json spinel.rbs].each { digest << File.read("build/#{it}") }
        Spinel.update("build/fingerprint.h", %Q[#define SPINEL_BINDINGS "#{digest.hexdigest}"\n])
        File.write(INDEX, index)
      end
    end
  end
end
