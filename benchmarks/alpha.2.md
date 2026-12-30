# Alpha.2 development feedback

Host measurements use Apple Silicon, arm64-darwin25, Ruby 4.1.0, Spinel 2026.12.22.1 and Godot 4.8 stable. The integration checks use the editor compiler flags. Times include process startup, build, execution and the final test result.

| Command | Before expansion | Alpha.2 median | Target |
| --- | ---: | ---: | ---: |
| `mise run unit` | 2.716 s | 0.758 s | 5 s |
| `mise run focus bindings` with a small edit | 1.333 s | 9.647 s | 15 s |

`mise run feedback` performs an initial run and reports the median of three subsequent runs in `build/test-times.json`. The unit suite now has 61 tests with 219 assertions. The old suite tested profile selection and formatted native wrapper generation, so its inputs differ. The new rules use small API records and leave the complete inventory to integration testing.

The binding scene used a different z-index assignment and expectation on every sample. The three measurements were 9.625, 9.647 and 9.789 seconds. A warm run without changes took 0.561 seconds. A separate run with a fresh fixture project, empty gameplay cache and existing godot-cpp and Spinel dependencies took 13.80 seconds. The generated Camera3D family took 14.21 seconds with a fresh project.

Most of the extra edit time comes from compiling the concrete class factories and the resulting C. The median Spinel phase was 4.69 seconds and the median editor C compilation phase was 4.13 seconds. Sharing the inherited existing-ID initializer for classes never named in the project reduced the Spinel phase from about 6.9 seconds in an earlier build. No runtime type discovery in Ruby is required.

Use `ruby tests/run.rb --node Camera3D` or `ruby tests/run.rb --family Camera3D` for generated checks. Use `mise run focus runtime` for construction, conversions, native overrides and lifetime edge cases. The full regression command includes clean build comparisons, editor saves, module swaps, the generated inventory and standalone export when available. The ZIP tests run independently in temporary projects.

## Release run

`mise run test --display --jobs 4` completed in 255.01 seconds with 95 tests and 90,720 assertions. The generated inventory explicitly reported the XR-only constructor skip. The 20 live saves had a median of 9.146 seconds while other integration projects ran. The separate `mise run test-package` command took 77.97 seconds including build time and waiting for the shared build lock. Its five offline tests took 59.96 seconds.
