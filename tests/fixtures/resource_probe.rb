class ResourceProbe < Godot::CharacterBody2D
  def _ready
    @sprite = get_sprite_2d("Sprite")
    @texture = @sprite.texture
    @sprite.texture = nil
    @status = get_label("Status")
    @status.set_shortcut_context(self)
    return unless @status.get_shortcut_context.equal?(self)
    @status.set_shortcut_context(nil)
    return if @status.get_shortcut_context || @sprite.texture
    begin
      @sprite.texture = @status
      return
    rescue TypeError
      @status.set_text("Ready")
    end
  end

  def _physics_process(delta)
    if @status.text == "Ready"
      @hit = move_and_collide(Godot::Vector2.new(0, 100), true)
      return unless @hit
      @status.set_text("Hit")
    elsif @status.text == "Hit"
      return if move_and_collide(Godot::Vector2.new(0, -100), true)
      GC.start
      return unless @hit.get_normal.y < -0.99 && @texture.get_width == 64
      return unless @hit.release && !@hit.release
      @sprite.texture = @texture
      @status.set_text("Passed")
    end
  end
end
