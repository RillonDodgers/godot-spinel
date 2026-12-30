require "minitest/autorun"
require_relative "../../src/api_coverage"
require_relative "../support/api_fixtures"
require_relative "../support/registry"

class BindingsTest < Minitest::Test
  include Spinel
  include ApiFixtures
  include Registry

  def test_formatting_keeps_spinel_annotation_on_method
    generator = BindingGenerator.new({})
    generator.ffi = ["module Godot"]
    generator.ruby = ["#: (Integer) -> Integer", "def self.identity(id)", "id", "end", "end"]
    generator.cpp = ["int next_id(int id) {", "++id;", "return id;", "}"]
    generator.format_sources()
    assert_includes generator.ruby_source, "  #: (Integer) -> Integer\n  def self.identity(id)"
    assert_includes generator.cpp_source, "\n    return id;\n"
  end

  def test_shared_accessors_and_read_only
    getter = api_method("offset", [], "Vector2")
    methods = [getter, getter, api_method("change", ["Vector2"]), api_method("blend", ["Vector2", "float"], "Vector2")]
    props = [
      property("offset", "Vector2", getter: "offset"),
      property("other", "Vector2", getter: "offset", setter: "change"),
    ]
    ruby, cpp, report = generate(methods, props)
    assert_equal 1, ruby.scan("def offset(").size
    refute_includes ruby, "def offset="
    assert_includes ruby, "def other=(value)"
    assert_includes ruby, "change(value)"
    assert_equal 1, ruby.scan("ffi_func :gs_node2d_offset,").size
    assert_equal 1, cpp.scan("gs_node2d_offset(").size
    assert_includes cpp, "self->blend(Vector2(arg0_x, arg0_y), arg1)"
    assert_includes ruby, "class Node2D < Node"
    assert_includes report, "duplicate method"
  end

  def test_typed_child_lookups
    api = child_lookup_api
    generator = BindingGenerator.new(api, Selection.new(api, [], CHILD_LOOKUPS.keys))
    with_registry(TYPES, {}) do
      generator.load_api
      ["SceneTree", *CHILD_LOOKUPS.keys].each { generator.discover_class(it) }
      generator.generate_ruby
    end
    ruby = generator.ruby.join("\n")
    CHILD_LOOKUPS.each do |target, name|
      assert_equal 2, ruby.scan(%Q[def #{name}(path)]).size
      assert_includes ruby, %Q[Godot.gs_child_id(Godot.gs_current_id, ".", path, "#{target}")]
      assert_includes ruby, %Q[@path || ".", path, "#{target}")]
      assert_includes ruby, %Q[Godot::#{target}.new.__bind(id)]
      refute_nil(name_error(name))
    end
    assert_includes ruby, "return nil if id == 0"
    refute_includes ruby, "script.__bind"
  end

  def test_named_types_preserve_identity
    mode = "enum::Body.Mode"
    flags = "bitfield::Mask"
    body = api_class("Body", enums: [{ "name" => "Mode", "values" => [] }])
    enums = named_types("classes" => [body], "global_enums" => [bitfield(1 << 42)])
    methods = [api_method("get_mode", [], mode), api_method("set_mode", [mode]),
               api_method("other", [flags]), api_method("bad", ["enum::Absent"])]
    props = [
      property("mode", "int", getter: "get_mode", setter: "set_mode"),
      property("mismatch", "int", getter: "get_mode", setter: "other"),
    ]
    found, properties, skipped = discover(api_class("Body", methods:, properties: props), enums)
    assert_equal({ "mode" => ["get_mode", "set_mode"] }, properties)
    assert_equal 2, skipped.size
    assert_equal [mode], found["set_mode"].arguments
    [["set_mode", "Body::Mode"], ["other", "BitField<Mask>"]].each do |name, native|
      lines = []
      MethodBinding.new("Body", name, found[name], false).emit_cpp(lines)
      assert_includes lines.join("\n"), %Q[static_cast<#{native}>(arg0)]
    end
  end

  def test_named_default_width
    mode = "enum::Body.Mode"
    flags = "bitfield::Mask"
    assert literal_default(mode, "-1")
    assert(literal_default(flags, (1 << 42).to_s))
    refute(literal_default(flags, (1 << 63).to_s))
  end

  def test_bitfield_overflow
    assert_raises(ArgumentError) do
      named_types("classes" => [], "global_enums" => [bitfield(1 << 63)])
    end
  end

  def test_empty_string_name_default
    play = api_method("play", ["StringName"], default: '&""')
    ruby, _, skipped = generate([play])
    assert_includes ruby, 'def play(arg0 = "")'
    assert_empty skipped
  end

  def test_nonempty_string_name_default_is_skipped
    play = api_method("play", ["StringName"], default: '&"idle"')
    _, _, skipped = generate([play])
    assert_includes skipped, "default argument"
  end

  def test_signal_emits_native_connection
    generator = BindingGenerator.new({})
    generator.ruby = []
    generator.emit_class("Timer", ClassBinding.new("Node", false, [], {}, { "timeout" => 0 }))
    assert_includes generator.ruby, '$node_scripts[Godot.gs_current_id].__signal(@native_id, "timeout", 0)'
  end

  def test_inherited_transform_requires_compatible_visible_getter
    parent = api_class("CanvasItem", methods: [api_method("get_transform", [], "Transform2D")])
    transform = property("transform", "Transform2D", getter: "get_transform", setter: "set_transform")
    child = api_class("Node2D", inherits: "CanvasItem", properties: [transform],
                       methods: [api_method("set_transform", ["Transform2D"])])
    classes = { "CanvasItem" => parent }
    assert_includes discover(child, classes: classes)[1], "transform"
    assert_empty(discover(child, classes: classes, enabled: [])[1])
    child["methods"].push(api_method("get_transform", [], "Variant"))
    assert_empty(discover(child, classes: classes)[1])
  end

  def test_incomplete_value_type
    assert_raises(ArgumentError) { emit_value_type(TYPES["Rect2"], { "members" => [], "constructors" => [] }, [], []) }
  end

  def test_object_results_and_null_defaults
    assign = api_method("assign", ["Texture2D"], default: "null")
    ruby, cpp, skipped = generate([assign, api_method("hit", [], "KinematicCollision2D"),
                                   api_method("child", [], "Control"), api_method("unknown", [], "Resource")], [])
    assert_includes ruby, "def assign(arg0 = nil)"
    assert_includes ruby, 'Godot.object_id_for(arg0, "Texture2D")'
    assert_includes cpp, "Ref<Texture2D>(arg0_ptr)"
    assert_includes cpp, "retain_resource(self->hit())"
    assert_includes cpp, "borrow_node(self->child())"
    assert_includes skipped, "unsupported return Resource"
    refute(literal_default("Texture2D", "0"))
  end

  def test_invalid_properties
    methods = [api_method("read_value", [], "float"), api_method("wrong", ["float"], "float"),
               api_method("other", ["Vector2"]), api_method("occupied")]
    props = [
      property("wrong_get", "Vector2", getter: "read_value"),
      property("bad_result", "float", getter: "read_value", setter: "wrong"),
      property("bad_arg", "float", getter: "read_value", setter: "other"),
      property("missing", "float", getter: "read_value", setter: "absent"),
      property("indexed", "float", getter: "read_value", index: 0),
      property("occupied", "float", getter: "read_value"),
      property("text", "float", getter: "read_value"),
    ]
    ruby, _, report = generate(methods, props)
    props.each do |prop|
      assert_includes report, %Q[.#{prop["name"]} (property)]
    end
    refute_includes ruby, "def bad_result"
    assert_equal 1, ruby.scan("def occupied").size
  end

  def test_skips_and_stable_order
    methods = [api_method("move", ["float"], default: "INF"), api_method("unsupported", ["Transform2D"]),
               api_method("answer", [], "Variant"), api_method("_hidden"), api_method("class"),
               api_method("get_node"), api_method("valid")]
    methods << api_method("skip_static", is_static: true)
    methods << api_method("skip_virtual", is_virtual: true)
    methods << api_method("skip_vararg", is_vararg: true)
    ruby, cpp, report = generate(methods)
    assert_equal [ruby, cpp, report], generate(methods.reverse)
    assert_includes ruby, "def valid("
    assert_equal 1, cpp.scan('extern "C"').size
    ["default argument", "Transform2D", "unsupported return Variant", "non-public",
     "static", "virtual", "vararg", "get_node", "class"].each { assert_includes report, it }
  end

  def test_new_type_unlocks_property_and_method
    methods = [api_method("read_angle", [], "Angle"), api_method("turn", ["Angle"])]
    angle = property("angle", "Angle", getter: "read_angle", setter: "turn")
    ruby, cpp, report = with_registry(TYPES, TYPES.merge("Angle" => TYPES.fetch("float"))) do
      generate(methods, [angle])
    end
    assert_empty report
    assert_includes ruby, "def angle=(value)"
    assert_includes cpp, "double gs_node2d_read_angle"
  end

  def test_malformed_schema_fails
    assert_raises(KeyError) { generate([{ "name" => "broken", "arguments" => [{}] }]) }
  end

  def test_singleton_defaults_and_conversions
    query = api_method("pressed", ["StringName", "bool"], "bool", default: "false")
    ruby, cpp, report = generate([query, api_method("name_for", ["int"], "String")],
                                 [], [{ "type" => "Node2D" }])
    assert_empty report
    assert_includes ruby, "def self.pressed(arg0, arg1 = false)"
    assert_includes ruby, "[:str, :int], :int"
    assert_includes ruby, "[:int64], :str"
    refute_includes ruby, "def get_node_2d"
    assert_includes cpp, "Node2D::get_singleton()"
    assert_includes cpp, "StringName(String::utf8(arg0))"
    refute_includes cpp, "ObjectDB"
  end

  def test_coverage_separates_eligible_and_enabled
    classes = [
      api_class("Node2D", methods: [api_method("rotate", ["float"])]),
      api_class("Other", methods: [api_method("run"), api_method("bad", [], "Variant")]),
    ]
    summary, report = sample_coverage(classes)
    assert_equal [summary, report], sample_coverage(classes.reverse)
    assert_match(/methods\s+2\s+3\s+1/, summary)
    assert_includes report, "Other.bad (method): unsupported return Variant"
    assert_includes report, "- Variant"
  end

  def test_signal_discovery_and_exclusions
    cls = api_class("Area2D", signals: [
      signal("hidden"),
      signal("body_entered", "Node2D"),
      signal("area_entered", "Area2D"),
      signal("shape", "Node2D", "int"),
      signal("event", "InputEvent"),
      signal("queue_free"),
      signal("position"),
      signal("move"),
    ])
    signals, skipped = discover_signals(cls, { "move" => true }, { "position" => true })
    assert_equal({ "hidden" => 0, "body_entered" => 1, "area_entered" => 1 }, signals)
    assert_equal 5, skipped.size
    summary, report = sample_coverage([cls])
    assert_match(/signals\s+5\s+8\s+5/, summary)
    assert_includes report, "Area2D.event (signal): unsupported signal arguments InputEvent"
  end

  private

  def sample_coverage(classes)
    api = { "classes" => classes }
    names = classes.map { it["name"] } & %w[Node2D Area2D]
    Spinel.coverage(api, Selection.new(api, [], names))
  end

  def generate(methods, properties = [], singletons = [])
    api = node_api(methods, properties, singletons)
    files = {}
    types = TYPES.select { |key, conversion| conversion.fields.empty? || key == "Vector2" }
    with_registry(TYPES, types) do
      with_registry(BASES, ["Control"]) do
        selection = Selection.new(api, [], ["Node2D"])
        BindingGenerator.new(api, selection).main { |path, text| files[path] = text }
      end
    end
    files.values_at("build/bindings.rb", "build/bindings.inc", "build/bindings-skipped.txt")
  end

  def node_api(methods, properties, singletons)
    fields = %w[x y].map { { "name" => it, "type" => "float" } }
    vector = api_class("Vector2", members: fields, constructors: [{ "arguments" => fields }])
    classes = [
      api_class("Node"),
      api_class("Control", inherits: "Node"),
      api_class("SceneTree"),
      api_class("Node2D", inherits: "Node", methods:, properties:),
    ]
    { "classes" => classes, "builtin_classes" => [vector], "singletons" => singletons }
  end

  def child_lookup_api
    classes = [
      api_class("SceneTree"),
      api_class("Node"),
      api_class("CanvasItem", inherits: "Node"),
      api_class("Control", inherits: "CanvasItem"),
      api_class("Label", inherits: "Control"),
      api_class("Node2D", inherits: "CanvasItem"),
      api_class("Camera2D", inherits: "Node2D"),
      api_class("Sprite2D", inherits: "Node2D"),
      api_class("AnimatedSprite2D", inherits: "Node2D"),
      api_class("BaseButton", inherits: "Control"),
      api_class("Button", inherits: "BaseButton"),
      api_class("Timer", inherits: "Node"),
    ]
    { "classes" => classes, "builtin_classes" => [] }
  end

  def property(name, type, getter:, setter: nil, index: nil)
    { "name" => name, "type" => type, "getter" => getter, "setter" => setter, "index" => index }.compact
  end

  def bitfield(high)
    { "name" => "Mask", "is_bitfield" => true, "values" => [{ "name" => "HIGH", "value" => high }] }
  end

  def signal(name, *types)
    { "name" => name, "arguments" => types.map { { "type" => it } } }
  end
end
