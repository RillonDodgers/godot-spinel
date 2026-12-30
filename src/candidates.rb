module Spinel
  extend self

  # Match godot-cpp's camel_to_snake, including dimensional suffixes.
  def header(name)
    name.gsub(/(.)([A-Z][a-z]+)/, '\1_\2').gsub(/([a-z0-9])([A-Z])/, '\1_\2').gsub(/([23])_D/, '\1D').downcase + ".hpp"
  end

  def lookup(name)
    "get_" + header(name).delete_suffix(".hpp").gsub(/(?<!_)([23]d)/, '_\1')
  end

  def ancestors_of(classes, name)
    chain = []
    while (name = classes.dig(name, "inherits"))
      raise ArgumentError, "cyclic inheritance at #{name}" if chain.include?(name)
      chain << name
    end
    chain
  end

  def enum_owners(methods)
    methods.values.flat_map { |sig| sig.arguments + [sig.result] }.filter_map { |kind| kind[/\A(?:enum|bitfield)::([^.]+)\./, 1] }.to_set
  end

  class Candidate
    attr_reader :parents, :reason, :family, :receiver, :runtime

    def initialize(name, classes, singletons, retained)
      @parents = Spinel.ancestors_of(classes, name)
      chain = [name, *@parents]
      @reason = ""
      if singletons.include?(name)
        @family, @receiver = "singleton", "class methods"
      elsif chain.include?("Node")
        @family = %w[Control Node2D Node3D].find { chain.include?(it) } || "Node"
        @receiver = "scene node"
        @reason = "get_node uses a handwritten path receiver" if name == "Node"
      elsif classes[name]["is_refcounted"] || chain.include?("RefCounted") || retained.include?(name)
        @family, @receiver = "retained resource", "attachment-owned Ref"
        @reason = "no retained conversion" unless retained.include?(name)
      else
        @family, @receiver = "borrowed object", "instance ID"
        @reason = name == "SceneTree" ? "handwritten SceneTree lifecycle" : "no borrowed receiver"
      end
      @runtime = chain.all? { classes.fetch(it, {}).fetch("api_type", "core") == "core" }
      @reason = "editor-only API" unless @runtime
      @reason = "reserved or invalid class name" if !name.match?(/\A[A-Z][A-Za-z0-9_]*\z/) || %w[BlockSignal ClassDB].include?(name)
      @reason = "platform-specific singleton" if %w[JavaClassWrapper JavaScriptBridge].include?(name)
      if @parents.any? && !classes.key?(@parents.last)
        @runtime = false
        @reason = "missing ancestor " + @parents.last
      end
    end
  end
end
