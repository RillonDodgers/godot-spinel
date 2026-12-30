module Godot
  native_func :binding_register, [:int, :any, :int], :void, "sp_binding_register"
  native_func :lookup_binding, [:int], :any, "sp_binding_get"
  native_func :binding_detach, [:int], :void, "sp_binding_detach"
  native_func :binding_count, [:int], :int, "sp_binding_count"

  ffi_func :gs_current_id, [], :int64
  ffi_func :gs_child_id, [:int64, :str, :str, :str], :int64
  ffi_func :gs_type, [:int64], :int
  ffi_func :gs_construct, [:int], :int64
  ffi_func :gs_begin, [], :void
  ffi_func :gs_finish, [], :void
  ffi_func :gs_nil, [], :void
  ffi_func :gs_bool, [:int], :void
  ffi_func :gs_i64, [:int64], :void
  ffi_func :gs_float, [:double], :void
  ffi_func :gs_string, [:str], :void
  ffi_func :gs_object, [:int64], :int
  ffi_func :gs_compose, [:int, :int], :int
  ffi_func :gs_invoke, [:int64, :int, :int], :int
  ffi_func :gs_call_error, [], :str
  ffi_func :gs_result_type, [], :int
  ffi_func :gs_read_int, [], :int64
  ffi_func :gs_read_float, [], :double
  ffi_func :gs_read_string, [], :str
  ffi_func :gs_read_object, [], :int64
  ffi_func :gs_pop, [], :void
  ffi_func :gs_element, [:int], :void
  ffi_func :gs_dict_element, [:int, :int], :void
  ffi_func :gs_length, [], :int
  ffi_func :gs_components, [], :void
  ffi_func :gs_save_value, [], :int64
  ffi_func :gs_restore_value, [:int64], :void

  # Spinel infers the possible script classes from the registration path.
  # Keeping both paths together includes those classes in compiled calls.
  def self.binding_get(id, attached = nil)
    attached || Godot.lookup_binding(id)
  end

  class Registry
    def [](id)
      Godot.binding_get(id)
    end

    def length
      Godot.binding_count(1)
    end
  end

  class Object
    def __bind(id)
      @native_id = id
      @connections = []
      self
    end

    def __native_id
      @native_id || Godot.gs_current_id
    end
  end

  class NativeValue
    def initialize(token)
      @token = token
      Godot.binding_register(token, self, 0)
    end

    def __push
      Godot.gs_restore_value(@token)
    end
  end

  class RID < NativeValue
  end

  class Callable < NativeValue
  end

  class Signal < NativeValue
  end

  def self.construct(type)
    id = Godot.gs_construct(type)
    raise TypeError, "Godot class cannot be instantiated" if id == 0
    id
  end

  def self.invoke(id, slot, type, args)
    Godot.gs_begin
    begin
      args.each { |arg| Godot.push_variant(arg, 0) }
      code = Godot.gs_invoke(id, slot, type)
      raise TypeError, Godot.gs_call_error if code < 0
      if code > 0
        Godot.binding_get(Godot.gs_current_id).__signal(id, Godot.gs_read_string, code - 1)
      else
        Godot.read_variant(0)
      end
    ensure
      Godot.gs_finish
    end
  end

  def self.push_variant(value, depth)
    raise ArgumentError, "Cyclic or deeply nested Godot value" if depth > 64
    if value.nil?
      Godot.gs_nil
    elsif value.is_a?(Integer)
      Godot.gs_i64(value)
    elsif value.is_a?(Float)
      Godot.gs_float(value)
    elsif value.is_a?(String)
      Godot.gs_string(value)
    elsif value.is_a?(TrueClass) || value.is_a?(FalseClass)
      Godot.gs_bool(value ? 1 : 0)
    elsif value.is_a?(Godot::Object)
      raise TypeError, "Freed Godot object" if Godot.gs_object(value.__native_id) == 0
    elsif value.is_a?(Godot::NativeValue)
      value.__push
    elsif value.is_a?(Array)
      value.each { |item| Godot.push_variant(item, depth + 1) }
      Godot.gs_compose(28, value.length)
    elsif value.is_a?(Hash)
      value.each do |key, item|
        Godot.push_variant(key, depth + 1)
        Godot.push_variant(item, depth + 1)
      end
      Godot.gs_compose(27, value.length * 2)
    else
      Godot.push_math(value)
    end
    nil
  end

  def self.part(i, depth)
    Godot.gs_element(i)
    result = Godot.read_variant(depth + 1)
    Godot.gs_pop
    result
  end

  def self.read_variant(depth)
    raise ArgumentError, "Cyclic or deeply nested Godot value" if depth > 64
    type = Godot.gs_result_type
    case type
    when 0 then nil
    when 1 then Godot.gs_read_int != 0
    when 2 then Godot.gs_read_int
    when 3 then Godot.gs_read_float
    when 4, 21, 22 then Godot.gs_read_string
    when 23 then Godot::RID.new(Godot.gs_save_value)
    when 24 then Godot.resolve(Godot.gs_read_object)
    when 25 then Godot::Callable.new(Godot.gs_save_value)
    when 26 then Godot::Signal.new(Godot.gs_save_value)
    when 27
      hash = {}
      Godot.gs_length.times do |i|
        Godot.gs_dict_element(i, 1)
        key = Godot.read_variant(depth + 1)
        Godot.gs_pop
        Godot.gs_dict_element(i, 0)
        hash[key] = Godot.read_variant(depth + 1)
        Godot.gs_pop
      end
      hash
    else
      if type >= 28
        list = []
        Godot.gs_length.times { |i| list << Godot.part(i, depth) }
        list
      else
        Godot.gs_components
        Godot.read_math(type, depth)
      end
    end
  end
end
