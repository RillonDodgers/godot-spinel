require "json"
require_relative "selection"
require_relative "runtime_bindings"
require_relative "runtime_source"

module Spinel
  RESERVED = %w[
    alias and begin break case class def defined do else elsif end ensure false for if
    in module next nil not or redo rescue retry return self super then true undef
    unless until when while yield initialize clone dup inspect send method methods
    object_id hash freeze display extend public_send raise puts print require to_s
    text script_path class_name set_process set_script get_node add_scene quit queue_free spawn_scene
  ].to_set

  def generate_bindings(&update)
    RuntimeBindings.new(JSON.load_file("build/extension_api.json")).generate(&update)
  end
end
