require_relative "bindings"
require_relative "addon"

module Build
  class Cleaner
    GENERATED = %w[libspinel.dll.a extension_api.json coverage.txt scripts.inc entry.rb compiled.rb
                   scripts.sha256 ruby-sources.sha256 flags cflags game.h game.c game.pch spinel/game.c
                   spinel/game.h ruby.o ruby-release.o ruby-package.o scripts.o runtime.o module_gc.o module_gc.c
                   game-editor.o game-optimized.o linked-mode export-linked-mode].map { "build/#{it}" }

    def self.clean
      # Preserve SDKs, measurements and exported apps.
      FileUtils.rm_rf(["demo/.godot/spinel", Addon::SDK, "#{Addon::ROOT}/bin"])
      FileUtils.rm_f(GENERATED + Bindings::OUTPUTS)
      ["build", Addon::ROOT, "#{Addon::ROOT}/.export"].each do |path|
        FileUtils.rm_f(Dir["#{path}/{libspinel,libgame}.{so,dylib,dll}"])
      end
    end
  end
end
