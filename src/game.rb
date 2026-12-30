module Godot
  ffi_func :gs_add_scene, [:str, :str], :int
  ffi_func :gs_script_path, [:uint64, :str], :str
  ffi_func :gs_node_class, [:uint64, :str], :str
  ffi_func :gs_set_process, [:uint64, :str, :int], :void
  ffi_func :gs_set_script, [:uint64, :str, :str], :void
  ffi_func :gs_quit, [:int], :void

  ffi_func :gs_release_resource, [:uint64], :int
  ffi_func :gs_connect, [:uint64, :str, :int, :int], :int
  ffi_func :gs_queue_free, [:uint64], :void
  ffi_func :gs_spawn_scene, [:uint64, :str, :str, :double, :double], :uint64

  ffi_func :gs_signal_arg, [:int], :void

  class BlockSignal
    def initialize(source, name, arity, connections)
      @owner = Godot.gs_current_id
      @source = source
      @name = name
      @arity = arity
      @connections = connections
      @handlers = []
    end

    def matches(source, name)
      @source == source && @name == name
    end

    def connect(&block)
      raise "Signal requires a block" unless block
      raise "Signal owner changed" unless @owner == Godot.gs_current_id
      # Godot compares bound callables by method. Share one per signal.
      if @handlers.empty?
        token = @connections.index(nil) || @connections.length
        unless Godot.gs_connect(@source, @name, @arity, token) == 1
          raise "Could not connect #{@name}"
        end
        @connections[token] = self
      end
      @handlers << block
      self
    end

    def dispatch(count)
      args = []
      count.times do |i|
        Godot.gs_signal_arg(i)
        args << Godot.read_variant(0)
        Godot.gs_pop
      end
      @handlers.length.times do |i|
        handler = @handlers[i]
        case count
        when 0 then handler.call
        when 1 then handler.call(args[0])
        when 2 then handler.call(args[0], args[1])
        when 3 then handler.call(args[0], args[1], args[2])
        when 4 then handler.call(args[0], args[1], args[2], args[3])
        when 5 then handler.call(args[0], args[1], args[2], args[3], args[4])
        end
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

  class RefCounted
    # Drop the shared native reference before the next collection.
    def release
      Godot.gs_release_resource(@native_id) == 1
    end
  end

  class Object
    def __signal(source, name, arity)
      @connections.each do |signal|
        return signal if signal && signal.matches(source, name)
      end
      BlockSignal.new(source, name, arity, @connections)
    end

    def __disconnect(token)
      @connections[token] = nil
    end

    def __emit(token, argument)
      @connections[token].dispatch(argument)
    end

  end

  class Node
    # Declarations are compiled to accessors and native metadata by generate.rb.
    def self.export(name, default:)
    end

    def queue_free
      Godot.gs_queue_free(@native_id)
    end

    def spawn_scene(path, name, x, y)
      id = Godot.gs_spawn_scene(@native_id, path, name, x, y)
      raise "Could not spawn #{path}" if id == 0
      Godot.resolve(id)
    end

    def __bind(id)
      @native_id = id
      @connections = []
      @path = "."
      self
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

    def get_node(path)
      get_node_or_null(path) || raise("Missing node: #{path}")
    end

    def get_node_or_null(path)
      Godot.resolve(Godot.gs_child_id(__native_id, ".", path, "Node"))
    end
  end

  class SceneTree
    def get_node(path)
      get_node_or_null(path) || raise("Missing node: #{path}")
    end

    def get_node_or_null(path)
      Godot.resolve(Godot.gs_child_id(__native_id, ".", path, "Node"))
    end

    def add_scene(path, name)
      Godot.gs_add_scene(path, name) == 1
    end

    def quit(code = 0)
      Godot.gs_quit(code)
    end
  end
end
