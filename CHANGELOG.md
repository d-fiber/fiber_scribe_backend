# Changelog

## 2.0.0

- `Internal` replaces the route `Service`: the `POST` only the services of the project call,
  with the secret of `INTERNAL_SECRET`. `Service` is now only the annotation of
  `fiber_scribe_services`.

## 1.0.0

- The routes of a scribe project: one class per method (`Get`, `Post`, `Put`, `Patch`,
  `Delete`, `Head`, `Options`), typed by the body it receives, returning a `Result`.
- `Subscription`, `Upload` and `Webhook` endpoints, the idempotency of a write, and the
  `Middleware` a `_middleware.dart` file wraps its folder with.
- `ScribeServer` and `serve`, on the compiled engine of scribe: health, metrics, access
  log, rate limits, authentication and WebSockets.
- The capabilities a project declares: the tables of Postgres, the mail, the SMS, the
  queues, the crons, the cache, the stored files, the realtime families and the accounts.
- `Environment`, `Logger`, `TraceContext` and `Metrics`, the process of a server.
- `Refusal`, `Clock`, `Identifier`, `Size`, the pagination and `JsonModel`, the vocabulary
  every family shares.
- `testing.dart`: `TestRequestContext`, the matchers of a `Result` and the doubles of each
  capability.
- `lints.yaml`, the rules of analysis of a scribe project.
