module Godot
  ffi_func :gs_set_text, [:uint64, :str, :str], :void
  ffi_func :gs_get_text, [:uint64, :str], :str
  ffi_func :gs_add_scene, [:str, :str], :int
  ffi_func :gs_script_path, [:uint64, :str], :str
  ffi_func :gs_node_class, [:uint64, :str], :str
  ffi_func :gs_set_process, [:uint64, :str, :int], :void
  ffi_func :gs_set_script, [:uint64, :str, :str], :void
  ffi_func :gs_quit, [:int], :void

  ffi_func :gs_node2d_id, [:uint64, :str], :uint64

  ffi_func :gs_connect, [:uint64, :str, :int, :int], :int
  ffi_func :gs_queue_free, [:uint64], :void
  ffi_func :gs_spawn_scene, [:uint64, :str, :str, :double, :double], :uint64

  # Only attachments have identity in the registry. Never rebind an existing
  # script, which would reset its signal connections and other per-node state.
  def self.resolve_node_2d(id)
    $node_scripts[id] || Godot::Node2D.new.__bind(id)
  end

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
        node = Godot.resolve_node_2d(argument)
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

    def queue_free
      Godot.gs_queue_free(@native_id)
    end

    def spawn_scene(path, name, x, y)
      id = Godot.gs_spawn_scene(@native_id, path, name, x, y)
      raise "Could not spawn #{path}" if id == 0
      Godot.resolve_node_2d(id)
    end
  end

  class Node
    def initialize(path = ".", root = nil)
      @native_id = root
      @path = path
    end

    def text=(value)
      Godot.gs_set_text(@native_id || Godot.gs_current_id, @path, value)
    end

    def text
      Godot.gs_get_text(@native_id || Godot.gs_current_id, @path)
    end

    def script_path
      Godot.gs_script_path(@native_id || Godot.gs_current_id, @path)
    end

    def class_name
      Godot.gs_node_class(@native_id || Godot.gs_current_id, @path)
    end

    def set_process(enabled)
      Godot.gs_set_process(@native_id || Godot.gs_current_id, @path, enabled ? 1 : 0)
    end

    def set_script(path)
      Godot.gs_set_script(@native_id || Godot.gs_current_id, @path, path)
    end

    def get_node_2d(path)
      Godot.resolve_node_2d(Godot.gs_node2d_id(@native_id || Godot.gs_current_id, path))
    end

    def get_node(path)
      Node.new(path, @native_id || Godot.gs_current_id)
    end
  end

  class SceneTree
    def get_node_2d(path)
      Godot.resolve_node_2d(Godot.gs_node2d_id(Godot.gs_current_id, path))
    end

    def get_node(path)
      Node.new(path, Godot.gs_current_id)
    end

    def add_scene(path, name)
      Godot.gs_add_scene(path, name) == 1
    end

    def quit(code)
      Godot.gs_quit(code)
    end
  end
end
