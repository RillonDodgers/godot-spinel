require_relative "bindings"

module Spinel
  def coverage(api)
    RuntimeBindings.new(api).coverage
  end
end
