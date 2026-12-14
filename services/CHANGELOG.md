# Changelog

## 1.0.0

- `@Service({name, isLazy, order, isInternal})` and `ServiceImpl`, with `init()` and
  `dispose()`.
- The registry `lib/gen/services.dart`, written by `scribe generate`: `Services`, one
  typed getter per service grouped by folder, and `ScribeServices.initialize()`,
  `isInitialized` and `close()`.
- `Services.register<T>()` and `startServicesForTest`, in `testing.dart`, for the tests.
- `ServiceSetupError` and its four errors, each saying what to write.
- `lints.yaml`, the rules of analysis of a services package.
