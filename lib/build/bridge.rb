# frozen_string_literal: true

require_relative "../command"
require_relative "addon"

module Build
  class Bridge
    FLAGS = %w[-std=c++17 -O2 -fPIC -fvisibility=hidden
               -Ibuild/cpp/gen/include -Ibuild/cpp/include -Ibuild/cpp/gdextension -Ibuild].freeze
    HEADERS = %w[src/scripts.h src/lifetime.h src/variant_bridge.h build/fingerprint.h build/bindings.inc build/export_rules.inc].freeze
    IMPORT_LIBRARY = "build/libspinel.dll.a"

    # CompileUnit tracks input timestamps, so incompatible builds need distinct objects.
    Variant = Data.define(:object_file, :defines)
    DEBUG_DEFINES = %w[-DDEBUG_ENABLED -DDEBUG_METHODS_ENABLED].freeze
    DEVELOPMENT = Variant.new("build/ruby.o", DEBUG_DEFINES)
    WINDOWS = Variant.new("build/ruby.o", [*DEBUG_DEFINES, "-DSPINEL_STANDALONE"].freeze)
    MAC_PACKAGE = Variant.new("build/ruby-package.o", [*DEBUG_DEFINES, "-DSPINEL_PACKAGED"].freeze)
    RELEASE = Variant.new("build/ruby-release.o", %w[-DSPINEL_STANDALONE].freeze)
    private_constant :Variant, :DEBUG_DEFINES, :DEVELOPMENT, :WINDOWS, :MAC_PACKAGE, :RELEASE

    def self.build(platform, mode, archive:)
      new(platform, mode, archive:).build
    end

    # The iOS exporter uses this step without linking a desktop library.
    def self.compile(archive, host:, mode:, compiler:)
      variant = variant_for(host, mode)
      flags = compiler + FLAGS + variant.defines
      Spinel::CompileUnit.new(variant.object_file, "src/ruby.cpp", flags, *HEADERS, archive, __FILE__).compile
      variant.object_file
    end

    def self.variant_for(host, mode)
      return RELEASE if mode == "release"
      return WINDOWS if host == "windows"
      return MAC_PACKAGE if host == "macos" && mode == "package"
      DEVELOPMENT
    end
    private_class_method :variant_for

    def initialize(platform, mode, archive:)
      @platform = platform
      @mode = mode
      @archive = archive
      @compiler = platform.host == "macos" ? "c++" : "g++"
    end

    def build
      FileUtils.mkdir_p(File.dirname(target))
      object = self.class.compile(@archive, host: @platform.host, mode: @mode, compiler: [@compiler])
      return unless Spinel.stale?(target, object, @archive) || missing_import_library?
      abort "Spinel bridge changed. Rebuild and restart Godot." if @mode == "watch"

      link(object)
    end

    private

    def packaged_mac?
      @platform.host == "macos" && @mode == "package"
    end

    def missing_import_library?
      @platform.host == "windows" && !File.exist?(IMPORT_LIBRARY)
    end

    def target
      if @platform.host == "macos" && !packaged_mac?
        "#{Addon.apple_directory(@mode)}/libspinel.dylib"
      else
        "#{Addon::ROOT}/#{@platform.bridge}"
      end
    end

    def link(object)
      name = File.basename(target)
      Command.run(@compiler, object, @archive, *link_flags(name), "-o", "build/#{name}")
      File.rename("build/#{name}", target)
      File.rename("#{IMPORT_LIBRARY}.tmp", IMPORT_LIBRARY) if @platform.host == "windows"
    end

    def link_flags(name)
      case @platform.host
      when "windows" then %W[-shared -static -Wl,--out-implib,#{IMPORT_LIBRARY}.tmp]
      when "linux" then %W[-shared -Wl,-z,defs -Wl,-soname,#{name} -ldl]
      when "macos"
        # Packaged gameplay loads the bridge from the add-on, relative to its cache.
        path = packaged_mac? ? "../../addons/godot_spinel/#{@platform.bridge}" : name
        ["-dynamiclib", "-install_name", "@loader_path/#{path}"]
      end
    end
  end
end
