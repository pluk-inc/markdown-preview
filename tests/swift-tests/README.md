# Swift and WebKit tests

Run all tests on macOS:

```sh
swift test --package-path tests/swift-tests
```

## Performance regression gate

Release performance comparisons run separately from correctness tests so neither
suite distorts the other's timings. See [performance coverage, thresholds, and
local commands](../performance/README.md).
