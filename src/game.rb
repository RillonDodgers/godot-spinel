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
