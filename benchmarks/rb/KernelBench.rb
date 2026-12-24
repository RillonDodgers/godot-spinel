class Particle
  attr_reader :x
  def initialize(x)
    @x = x
  end
end

class KernelBench < Godot::Node2D
  def _ready
    mode = position.x.to_i
    x = 1.0
    y = 2.0
    v = Godot::Vector2.new(x, y)
    case mode
    when 0
      500000.times do
        y = y - x * 0.001
        x = x + y * 0.001
      end
    when 1
      200000.times do
        v = Godot::Vector2.new(v.x + v.y, -v.x)
      end
      x = v.x
      y = v.y
    when 2
      200000.times do
        old = v.x
        v.x = v.x + v.y
        v.y = -old
      end
      x = v.x
      y = v.y
    when 3
      self.position = v
      50000.times do
        p = position
        p.x += p.y
        self.position = p
      end
      x = position.x
    when 4
      pool = []
      256.times { |i| pool << Particle.new(i) }
      100000.times do |i|
        slot = i % 256
        pool[slot] = Particle.new(pool[slot].x + 1)
      end
      x = 0.0
      pool.each { |item| x += item.x }
    end
    self.position = Godot::Vector2.new(x, y)
  end
end
