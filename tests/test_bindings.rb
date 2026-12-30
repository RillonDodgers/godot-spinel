require "minitest/autorun"
require_relative "../src/api_coverage"

class BindingsTest < Minitest::Test
  include Spinel

  def sample_coverage(classes)
    api = { "classes" => classes }
    names = classes.map { it["name"] } & %w[Node2D Area2D]
    Spinel.coverage(api, Selection.new(api, [], names))
  end

  def api_method(name, args = [], result = "void", **flags)
    { "name" => name, "arguments" => args.map.with_index { |type, i| { "name" => "a#{i}", "type" => type } }, "return_value" => { "type" => result } }.merge(flags)
  end

  def generate(methods, properties, singletons = [])
    fields = %w[x y].map { { "name" => it, "type" => "float" } }
    vector = { "name" => "Vector2", "members" => fields, "constructors" => [{ "arguments" => fields }] }
    classes = [{ "name" => "Node" }, { "name" => "Control", "inherits" => "Node" }, { "name" => "SceneTree" },
               { "name" => "Node2D", "inherits" => "Node", "methods" => methods, "properties" => properties }]
    api = { "classes" => classes, "builtin_classes" => [vector], "singletons" => singletons }
    files = {}
    types, bases = TYPES.dup, BASES.dup
    TYPES.keep_if { |key, conv| conv.fields.empty? || key == "Vector2" }
    BASES.replace(["Control"])
    BindingGenerator.new(api, Selection.new(api, [], ["Node2D"])).main { |path, text| files[path] = text }
    files.values_at("build/bindings.rb", "build/bindings.inc", "build/bindings-skipped.txt")
  ensure
    TYPES.replace(types)
    BASES.replace(bases)
  end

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
    props = [{ "name" => "offset", "type" => "Vector2", "getter" => "offset" },
             { "name" => "other", "type" => "Vector2", "getter" => "offset", "setter" => "change" }]
    ruby, cpp, report = generate(methods, props)
    assert_equal(ruby.scan("def offset(").size, 1)
    refute_includes ruby, "def offset="
    assert_includes ruby, "def other=(value)"
    assert_includes ruby, "change(value)"
    assert_equal(ruby.scan("ffi_func :gs_node2d_offset,").size, 1)
    assert_equal(cpp.scan("gs_node2d_offset(").size, 1)
    assert_includes cpp, "self->blend(Vector2(arg0_x, arg0_y), arg1)"
    assert_includes ruby, "class Node2D < Node"
    assert_includes report, "duplicate method"
  end

  def test_typed_child_lookups
    classes = [{ "name" => "SceneTree" }, { "name" => "Node" }, { "name" => "CanvasItem", "inherits" => "Node" },
               { "name" => "Control", "inherits" => "CanvasItem" }, { "name" => "Label", "inherits" => "Control" },
               { "name" => "Node2D", "inherits" => "CanvasItem" }, { "name" => "Camera2D", "inherits" => "Node2D" },
               { "name" => "Sprite2D", "inherits" => "Node2D" }, { "name" => "AnimatedSprite2D", "inherits" => "Node2D" },
               { "name" => "BaseButton", "inherits" => "Control" }, { "name" => "Button", "inherits" => "BaseButton" },
               { "name" => "Timer", "inherits" => "Node" }]
    api = { "classes" => classes, "builtin_classes" => [] }
    generator = BindingGenerator.new(api, Selection.new(api, [], CHILD_LOOKUPS.keys))
    types = TYPES.dup
    begin
      TYPES.clear
      generator.load_api
      ["SceneTree", *CHILD_LOOKUPS.keys].each { generator.discover_class(it) }
      generator.generate_ruby
    ensure
      TYPES.replace(types)
    end
    ruby = generator.ruby.join("\n")
    CHILD_LOOKUPS.each do |target, name|
      assert_equal(ruby.scan(%Q[def #{name}(path)]).size, 2)
      assert_includes ruby, %Q[Godot.gs_child_id(Godot.gs_current_id, ".", path, "#{target}")]
      assert_includes ruby, %Q[@path || ".", path, "#{target}")]
      assert_includes ruby, %Q[Godot::#{target}.new.__bind(id)]
      refute_nil(name_error(name))
    end
    assert_includes ruby, "return nil if id == 0"
    refute_includes ruby, "script.__bind"
  end

  def test_named_types_preserve_identity_and_width
    mode = "enum::Body.Mode"
    flags = "bitfield::Mask"
    enums = named_types({
      "classes" => [{ "name" => "Body", "enums" => [{ "name" => "Mode", "values" => [] }] }],
      "global_enums" => [{ "name" => "Mask", "is_bitfield" => true, "values" => [{ "name" => "HIGH", "value" => 1 << 42 }] }],
    })
    methods = [api_method("get_mode", [], mode), api_method("set_mode", [mode]),
               api_method("other", [flags]), api_method("bad", ["enum::Absent"])]
    props = [{ "name" => "mode", "type" => "int", "getter" => "get_mode", "setter" => "set_mode" },
             { "name" => "mismatch", "type" => "int", "getter" => "get_mode", "setter" => "other" }]
    found, properties, skipped = discover({ "name" => "Body", "methods" => methods, "properties" => props }, enums)
    assert_equal(properties, { "mode" => ["get_mode", "set_mode"] })
    assert_equal(skipped.size, 2)
    assert_equal(found["set_mode"].arguments, [mode])
    [["set_mode", "Body::Mode"], ["other", "BitField<Mask>"]].each do |name, native|
      lines = []
      MethodBinding.new("Body", name, found[name], false).emit_cpp(lines)
      assert_includes lines.join("\n"), %Q[static_cast<#{native}>(arg0)]
    end
    assert(literal_default(mode, "-1"))
    assert(literal_default(flags, (1 << 42).to_s))
    refute(literal_default(flags, (1 << 63).to_s))
    assert_raises(ArgumentError) {
      named_types({ "classes" => [], "global_enums" => [
        { "name" => "Mask", "is_bitfield" => true, "values" => [{ "value" => 1 << 63 }] },
      ] })
    }
  end

  def test_empty_string_name_and_signals
    play = api_method("play", ["StringName"])
    play["arguments"][0]["default_value"] = '&""'
    ruby, _, skipped = generate([play], [])
    assert_includes ruby, 'def play(arg0 = "")'
    assert_empty skipped
    play["arguments"][0]["default_value"] = '&"idle"'
    assert_includes generate([play], [])[2], "default argument"
    generator = BindingGenerator.new({})
    generator.ruby = []
    generator.emit_class("Timer", ClassBinding.new("Node", false, [], {}, { "timeout" => 0 }))
    assert_includes generator.ruby, '$node_scripts[Godot.gs_current_id].__signal(@native_id, "timeout", 0)'
  end

  def test_inherited_transform_requires_compatible_visible_getter
    parent = { "name" => "CanvasItem", "methods" => [api_method("get_transform", [], "Transform2D")] }
    child = { "name" => "Node2D", "inherits" => "CanvasItem", "methods" => [api_method("set_transform", ["Transform2D"])],
             "properties" => [{ "name" => "transform", "type" => "Transform2D", "getter" => "get_transform",
                                "setter" => "set_transform" }] }
    classes = { "CanvasItem" => parent }
    assert_includes discover(child, classes: classes)[1], "transform"
    assert_empty(discover(child, classes: classes, enabled: [])[1])
    child["methods"].push(api_method("get_transform", [], "Variant"))
    assert_empty(discover(child, classes: classes)[1])
    assert_raises(ArgumentError) { emit_value_type(TYPES["Rect2"], { "members" => [], "constructors" => [] }, [], []) }
  end

  def test_object_results_and_null_defaults
    assign = api_method("assign", ["Texture2D"])
    assign["arguments"][0]["default_value"] = "null"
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
    props = [{ "name" => "wrong_get", "type" => "Vector2", "getter" => "read_value" }]
    [["bad_result", { "setter" => "wrong" }], ["bad_arg", { "setter" => "other" }],
     ["missing", { "setter" => "absent" }], ["indexed", { "index" => 0 }],
     ["occupied", {}], ["text", {}]].each do |name, extra|
      props.push({ "name" => name, "type" => "float", "getter" => "read_value", **extra })
    end
    ruby, _, report = generate(methods, props)
    props.each do |prop|
      assert_includes report, %Q[.#{prop["name"]} (property)]
    end
    refute_includes ruby, "def bad_result"
    assert_equal(ruby.scan("def occupied").size, 1)
  end

  def test_skips_and_stable_order
    methods = [api_method("move", ["float"]), api_method("unsupported", ["Transform2D"]),
               api_method("answer", [], "Variant"), api_method("_hidden"), api_method("class"),
               api_method("get_node"), api_method("valid")]
    methods[0]["arguments"][0]["default_value"] = "INF"
    %w[static virtual vararg].each do |flag|
      methods.push(api_method("skip_" + flag, **{ "is_" + flag => true }))
    end
    ruby, cpp, report = generate(methods, [])
    assert_equal([ruby, cpp, report], generate(methods.reverse, []))
    assert_includes ruby, "def valid("
    assert_equal(cpp.scan('extern "C"').size, 1)
    ["default argument", "Transform2D", "unsupported return Variant", "non-public",
     "static", "virtual", "vararg", "get_node", "class"].each { assert_includes report, it }
  end

  def test_new_type_unlocks_property_and_method
    methods = [api_method("read_angle", [], "Angle"), api_method("turn", ["Angle"])]
    props = [{ "name" => "angle", "type" => "Angle", "getter" => "read_angle", "setter" => "turn" }]
    TYPES["Angle"] = TYPES["float"]
    begin
      ruby, cpp, report = generate(methods, props)
    ensure
      TYPES.delete("Angle")
    end
    assert_empty report
    assert_includes ruby, "def angle=(value)"
    assert_includes cpp, "double gs_node2d_read_angle"
  end

  def test_malformed_schema_fails
    assert_raises(KeyError) { generate([{ "name" => "broken", "arguments" => [{}] }], []) }
  end

  def test_singleton_defaults_and_conversions
    query = api_method("pressed", ["StringName", "bool"], "bool")
    query["arguments"][1]["default_value"] = "false"
    ruby, cpp, report = generate([query, api_method("name_for", ["int"], "String")],
                                 [], [{ "type" => "Node2D" }])
    assert_equal(report, "")
    assert_includes ruby, "def self.pressed(arg0, arg1 = false)"
    assert_includes ruby, "[:str, :int], :int"
    assert_includes ruby, "[:int64], :str"
    refute_includes ruby, "def get_node_2d"
    assert_includes cpp, "Node2D::get_singleton()"
    assert_includes cpp, "StringName(String::utf8(arg0))"
    refute_includes cpp, "ObjectDB"
  end

  def test_coverage_separates_eligible_and_enabled
    classes = [{ "name" => "Node2D", "methods" => [api_method("rotate", ["float"])] },
               { "name" => "Other", "methods" => [api_method("run"), api_method("bad", [], "Variant")] }]
    summary, report = sample_coverage(classes)
    assert_equal([summary, report], sample_coverage(classes.reverse))
    assert_match(/methods\s+2\s+3\s+1/, summary)
    assert_includes report, "Other.bad (method): unsupported return Variant"
    assert_includes report, "- Variant"
  end

  def test_signal_discovery_and_exclusions
    cls = { "name" => "Area2D", "signals" => [
      { "name" => "hidden" }, { "name" => "body_entered", "arguments" => [{ "type" => "Node2D" }] },
      { "name" => "area_entered", "arguments" => [{ "type" => "Area2D" }] },
      { "name" => "shape", "arguments" => [{ "type" => "Node2D" }, { "type" => "int" }] },
      { "name" => "event", "arguments" => [{ "type" => "InputEvent" }] },
      { "name" => "queue_free" }, { "name" => "position" }, { "name" => "move" },
    ] }
    signals, skipped = discover_signals(cls, { "move" => true }, { "position" => true })
    assert_equal(signals, { "hidden" => 0, "body_entered" => 1, "area_entered" => 1 })
    assert_equal(skipped.size, 5)
    summary, report = sample_coverage([cls])
    assert_match(/signals\s+5\s+8\s+5/, summary)
    assert_includes report, "Area2D.event (signal): unsupported signal arguments InputEvent"
  end
end
