module Registry
  private

  # Preserve the identity of constants shared by the generator and selection code.
  def with_registry(registry, entries)
    original = registry.dup
    registry.replace(entries)
    yield
  ensure
    registry.replace(original)
  end
end
