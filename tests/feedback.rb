# Time the same end-to-end commands before and after changing the generator.
require "json"
require "fileutils"

samples = Integer(ARGV.fetch(0, "3"))
abort "Use an odd, positive sample count" unless samples.positive? && samples.odd?
FileUtils.mkdir_p("build")
results = {}
{ "unit" => [5, "--unit"], "bindings" => [15, "--scene", "bindings"] }.each do |name, (budget, *args)|
  times = (0..samples).map do |n|
    start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    env = name == "bindings" ? { "SPINEL_TEST_EDIT" => n.to_s } : {}
    system(env, RbConfig.ruby, "tests/run.rb", *args, exception: true)
    (Process.clock_gettime(Process::CLOCK_MONOTONIC) - start).round(3)
  end
  first = times.shift
  median = times.sort[samples / 2]
  results[name] = { first:, samples: times, median:, budget: }
  warn "#{name} exceeded #{budget}s" if median > budget
end
report = JSON.pretty_generate(platform: RUBY_PLATFORM, ruby: RUBY_VERSION, results:)
File.write("build/test-times.json", report + "\n")
puts report
