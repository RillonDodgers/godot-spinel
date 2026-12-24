module Godot
  ffi_func :gs_set_text, [:str, :str], :void
  ffi_func :gs_get_text, [:str], :str
  ffi_func :gs_add_scene, [:str, :str], :int
  ffi_func :gs_script_path, [:str], :str
  ffi_func :gs_node_class, [:str], :str
  ffi_func :gs_set_process, [:str, :int], :void
  ffi_func :gs_set_script, [:str, :str], :void
  ffi_func :gs_quit, [:int], :void

  ffi_func :gs_node2d_id, [:str], :uint64

  ffi_func :gs_connect, [:uint64, :str, :int, :int], :int
  ffi_func :gs_queue_free, [:uint64], :void
  ffi_func :gs_spawn_scene, [:uint64, :str, :str, :double, :double], :uint64

  class BlockSignal
    def initialize(owner, name, arity, connections)
      @owner = owner
      @name = name
      @arity = arity
      @connections = connections
      @handlers = []
    end

    def connect(&block)
      raise "Signal requires a block" unless block
      # Godot compares bound callables by method. Share one per signal.
      if @handlers.empty?
        token = @connections.length
        unless Godot.gs_connect(@owner, @name, @arity, token) == 1
          raise "Could not connect #{@name}"
        end
        @connections << self
      end
      @handlers << block
      self
    end

    def dispatch(argument)
      count = @handlers.length
      if @arity == 0
        count.times { |i| @handlers[i].call }
      else
        node = Godot::Node2D.new.__bind(argument)
        count.times { |i| @handlers[i].call(node) }
      end
    end
  end

  ffi_func :gs_export_float, [:uint64, :int, :int], :double
  ffi_func :gs_export_int, [:uint64, :int, :int], :int64
  ffi_func :gs_export_bool, [:uint64, :int, :int], :int
  ffi_func :gs_export_string, [:uint64, :int, :int], :str
  ffi_func :gs_set_export_float, [:uint64, :int, :int, :double], :void
  ffi_func :gs_set_export_int, [:uint64, :int, :int, :int64], :void
  ffi_func :gs_set_export_bool, [:uint64, :int, :int, :int], :void
  ffi_func :gs_set_export_string, [:uint64, :int, :int, :str], :void

  class CanvasItem
    # Declarations are compiled to accessors and native metadata by generate.py.
    def self.export(name, default:)
    end

    def __emit(token, argument)
      @connections[token].dispatch(argument)
    end

    def ruby_script
      $node_scripts[@native_id]
    end

    def queue_free
      Godot.gs_queue_free(@native_id)
    end

    def spawn_scene(path, name, x, y)
      id = Godot.gs_spawn_scene(@native_id, path, name, x, y)
      raise "Could not spawn #{path}" if id == 0
      Godot::Node2D.new.__bind(id)
    end
  end

  class Node
    def initialize(path = ".")
      @path = path
    end

    def text=(value)
      Godot.gs_set_text(@path, value)
    end

    def text
      Godot.gs_get_text(@path)
    end

    def script_path
      Godot.gs_script_path(@path)
    end

    def class_name
      Godot.gs_node_class(@path)
    end

    def set_process(enabled)
      Godot.gs_set_process(@path, enabled ? 1 : 0)
    end

    def set_script(path)
      Godot.gs_set_script(@path, path)
    end

    def get_node_2d(path)
      Godot::Node2D.new(path).__bind(Godot.gs_node2d_id(path))
    end

    def get_node(path)
      Node.new(path)
    end
  end

  class SceneTree
    def get_node_2d(path)
      Godot::Node2D.new(path).__bind(Godot.gs_node2d_id(path))
    end

    def get_node(path)
      Node.new(path)
    end

    def add_scene(path, name)
      Godot.gs_add_scene(path, name) == 1
    end

    def quit(code)
      Godot.gs_quit(code)
    end
  end
end
