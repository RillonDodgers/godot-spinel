class Inventory
  def initialize
    @counts = {}
  end

  def count(item)
    @counts[item] || 0
  end

  def add(item)
    @counts[item] = count(item) + 1
  end

  def remove(item)
    return false if count(item) == 0
    @counts[item] -= 1
    true
  end
end
