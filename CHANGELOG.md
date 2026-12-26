# Changelog

## 9.0.0

- **Breaking**: takes `engine` 5.0.0 and `fiber_scribe_services` 9.0.0 (core 1.40.0, contract
  4.0.0). The values of a Postgres row read what they refused until now: a year before the era as its
  proleptic year (1 BC is the year 0), an offset with seconds (the local mean time of an old instant,
  a `timetz` such as `12:00:00+05:30:15`) to the second, and an interval under every `IntervalStyle`
  (`postgres`, `sql_standard`, `postgres_verbose`, `iso_8601`). `infinity` throws
  `infinity is not a DateTime` or `infinity is not a Duration`, and an interval in years
  `An interval in years has no fixed length`, rather than the message of a text that does not read.
- The time zones are those of IANA 2026f.
- See the changelog of `fiber_scribe_services` 9.0.0 for the changes made there. A sign-in by a code
  while the mail or the SMS is closed now answers `SignInRefusal.mailUnavailable` or
  `smsUnavailable`, and some signatures of `StateStore` change.
- A `304` sends no `Content-Type`. It has no content, so no type (RFC 9110, section 15.4.5), but the
  server gave it the `text/plain; charset=utf-8` of a response that names no type. A `304` a route
  answers itself is sent without one too.

## 8.2.0

- Takes `engine` 4.2.0 and `fiber_scribe_services` 8.2.0. The engine reads the sealed file
  `environment.sealed.json` (the environment, its key and the opening of each value) with the same
  values and errors as before. Nothing changes for a project.

## 8.1.0

- Takes `engine` 4.1.0 and `fiber_scribe_services` 8.1.0. The engine reads the values of a Postgres
  row (times, dates, intervals, `bytea`, date and time ranges, network card addresses) and writes the
  SQL of upkeep (purges, history, row estimate, refresh) and the encryption of a database address.
  Reading a row of these types is about 44% faster. Nothing changes for a project.

## 8.0.0

Takes `engine` 4.0.0 and `fiber_scribe_services` 8.0.0, which fix old rules the move to Rust kept;
see the changelog of `fiber_scribe_services` 8.0.0 for the sign-in, sign-up, queue and SMS answers
that change. In this package:

- `Request.defaultMaxBodyBytes` and `Request.defaultBodyTimeout`, raised before the server starts,
  now reach a request no engine route matches: the server hands them to the engine as the bounds of
  its fallback, where the engine kept 16 MiB and 30 seconds of its own.
- A `304` keeps the `Cache-Control`, `Content-Location`, `Date`, `Expires` and `Vary` of the `200` it
  replaces (RFC 9110, section 15.4.5), each with all its values, rather than the `ETag` alone.
- An `ETag` an endpoint sets on a JSON read is kept and matched against `If-None-Match`, weak or not,
  and the body is no longer hashed; it used to be replaced by the SHA-256 of the body. A content type
  that starts with `application/json`, `application/jsonx` included, is still tagged, as documented.

## 7.1.2

- Takes `engine` 3.2.0 and `fiber_scribe_services` 7.1.3: the `ETag` of the JSON answer of a `GET`
  and whether its `If-None-Match` holds it come from one call of the kit (`conditionalRead`),
  where the backend hashed through the kit and matched the header itself. Answers are unchanged.
- Tests only: the test of a socket older than `maxSocketAge` checks its close, code 4503 and
  reason `reconnect`, and no longer bounds the wall clock to 2 s, which a loaded machine could
  miss (#109).

## 7.1.1

- Takes `engine` 3.1.0 and `fiber_scribe_services` 7.1.1. The engine decides the delivery of an
  SMS (the number held back outside `SMS_ALLOW`, the marker that keeps a retried message from
  reaching its number twice, what each answer of the provider leaves behind, the lines of the log
  with the numbers masked) and the rules of a message and of `SMS_ALLOW`. Nothing changes for a
  project.

## 7.1.0

- Takes `engine` 3.0.0 and `fiber_scribe_services` 7.1.0. The engine bounds the body of a request
  in flight under the bound of an endpoint or of `Request.defaultMaxBodyBytes`, carries the port
  of the peer apart from its address, opens the trace of the request, and refuses a status or a
  header it cannot send with a 500 and the reason in its log; the backend no longer checks them.
  Answers are unchanged. The log of a status outside 200 to 599 now reads `a route answered a
  status it may not send, answered 500`, with a status past 65535 logged as 65535 and one below
  0 as 0, and the log of a value the engine cannot send names the status first when both fail.

## 7.0.2

- Takes `engine` 2.2.0 and `fiber_scribe_services` 7.0.2: the departure of a push outside a
  transaction, the statements of the delayed jobs and of the outbox, the rules of the drain and of
  the dead letters, and the locks of the cache store on Valkey are decided by the engine. Nothing
  changes for a project.

## 7.0.1

- Takes `engine` 2.1.0 and `fiber_scribe_services` 7.0.1: the sign-up by password, how a device
  stands, the token of a new trust and the small rules of `auth` (limiter keys and buckets, links,
  secrets) are decided by the engine. Nothing changes for a project.

## 7.0.0

- Breaking: takes `engine` 2.0.0 and `fiber_scribe_services` 7.0.0, whose record types are now
  named classes. The backend's own code follows: the headers it hands the engine are
  `HeaderField`s, the presence frames `FramedPresence`s, a route match a `RouteMatch`, and a
  replay tells `isComplete`. A project that reads those types through the backend, such as the
  `KeptEvents` of a replay or the rows of `exportOwner`, reads their fields by name.

## 6.0.7

- Takes `fiber_scribe_services` 6.2.2 and `engine-v1.30.0`, where the engine keeps the keys of the
  identity providers (when they are fetched again, how long they hold, the discovery document of an
  OpenID Connect provider), signs the client secret of Apple and holds the rules of the OpenID
  Connect settings. Nothing public changes and every answer stays the same.

## 6.0.6

- The engine table, the start of a server isolate and the identity of an engine request are small
  named classes instead of records, as are the helpers of the tests. Nothing public changes.
- Five tests that failed under load are stable: the clients of `serve_test` and `body_test` stop
  writing once the server cut the connection and expect the reset it may cause, and the request of
  `alchemy_test` from another address tries each address of the machine and waits for one while
  an interface reconnects.

## 6.0.5

- Takes `fiber_scribe_services` 6.2.0 and `engine-v1.29.0`, where the engine orders the changes
  of an email or a phone, the deletion of an account, the proof of an email, the move to another
  role, the bans and the passkeys, and judges whether a ban holds. The answers do not change, but
  one: once an address is replaced or a passkey added or removed, a notice that cannot be sent is
  logged and the change answers its success instead of an error.

## 6.0.4

- Takes `fiber_scribe_services` 6.1.0 and `engine-v1.28.0`, where the engine orders the changes
  of a password, the request of a reset and the reauthentication of a session, judges whether a
  session is recent and draws its first secret. The answers do not change, but one: once a change
  of an account is written, a notice that cannot be sent is logged and the change answers its
  success instead of an error.

## 6.0.3

- Takes `fiber_scribe_services` 6.0.2 and `engine-v1.27.0`, where the engine draws the secrets of
  the authenticator apps and the recovery codes, judges their codes and orders their changes. The
  answers do not change.

## 6.0.2

- Takes `fiber_scribe_services` 6.0.1 and `engine-v1.26.0`, where the engine orders the sign-ins
  by passkey and holds their rules. The answers do not change.

## 6.0.1

- The server no longer redoes in Dart what the engine already does for every request it serves:
  `requestScope` takes the request identifier and the client address from the engine alone, and
  the engine alone sends back `x-request-id`, drops `Content-Length` outside `HEAD`, refuses a
  header name that is not a token or a framing header, and cuts the reason of a refused
  subscription to 123 bytes. The answers do not change; the log of a refused framing header names
  it in lower case. A request built in memory, as in a test, now gets a new identifier and no
  address in `requestScope` instead of failing on its missing connection.

## 6.0.0

- **Breaking:** `basicAuthentication` and `bearerAuthentication` take only `authenticator`, which
  is now required; the deprecated `userFromCredentials` and `userFromToken` are removed.
  Migration: pass `authenticator: (context, username, password) async => ...` or
  `authenticator: (context, token) async => ...`, ignoring the context if it is not needed.
- **Breaking:** `FormData` is no longer a `Map`: its deprecated map members (`[]`, `[]=`, `keys`,
  `values`, `clear`, `remove` and those of `MapMixin`) are removed. Migration: read
  `form.fields['name']` and `form.files['name']`.
- **Breaking:** takes `fiber_scribe_services` 6.0.0, which removes `AwsSigner` from
  `package:fiber_scribe_services/backend.dart`. Migration: sign with `AwsRequestSigner` of
  `package:engine/kit.dart`.

## 5.0.1

- Takes `fiber_scribe_services` 5.0.1, its latest version.

## 5.0.0

- **Breaking:** takes `fiber_scribe_services` 5.0.0, which this package exports with
  `fiber_observable` 3.0.0: `ObservableBoolean` and `ObservableBooleanOrNull` are set with
  `set(bool)` in place of `setTrue()` and `setFalse()`. Migration: run `dart fix --apply`, which
  writes `set(true)` and `set(false)`, or replace the calls by hand.

## 4.1.8

- The checks of `basicAuthentication`, `bearerAuthentication` and `cookieAuthentication` (and so
  of `accountAuthentication`) run in the order the engine at `engine-v1.25.0` decides: whether
  the middleware applies, the screen of cookies from another site, the reading of the
  credentials, the quota of failed proofs of the address, the project's check, then the count
  of a failure or the return of a reserved place. The answers, the counts and the caller
  recorded do not change. `fiber_scribe_services` 4.1.8.

## 4.1.7

- `fiber_scribe_services` 4.1.7 on `engine-v1.24.0`, which keeps the sessions an instance knows
  are alive and the values of the limits of `auth`. The routes, their answers and the rows they
  leave do not change.

## 4.1.6

- `fiber_scribe_services` 4.1.6 on `engine-v1.23.0`, which orders the sign-ins through Google,
  Apple or an OpenID Connect provider step by step. The routes, their answers and the rows they
  leave do not change.

## 4.1.5

- `fiber_scribe_services` 4.1.5 on `engine-v1.22.0`, which orders the checks of a sign-in step
  by step. The routes, their answers and the rows they leave do not change.

## 4.1.4

- The deliveries a `Webhook` takes or handled are kept by the engine at `engine-v1.21.0`
  (`WebhookDeliveries`), with `fiber_scribe_services` 4.1.4. The Valkey key, the marks, their
  durations and the answers of the route do not change, so instances on 4.1.3 and 4.1.4 share
  the same deliveries during a rollout.

## 4.1.3

- `fiber_scribe_services` 4.1.3 on `engine-v1.20.0`, which makes and judges the one-time
  tokens in the engine. Nothing of the backend changes.

## 4.1.2

- `fiber_scribe_services` 4.1.2 on `engine-v1.19.1`, and the latest versions of
  `http_parser` (^4.1.3), `mime` (^2.1.0), `test` (^1.34.0), `vm_service` (^15.4.0) and,
  for the tests, `crypto` (^3.0.8). Nothing else changes.

## 4.1.1

- `fiber_scribe_services` 4.1.1 on `engine-v1.19.0`, whose engine decides the refresh
  of a session step by step. The tokens a refresh issues, the sessions it revokes and
  the lines of the log are as before. Nothing of the backend changes.

## 4.1.0

- `fiber_scribe_services` 4.1.0 on `engine-v1.18.0`, whose engine decides the delivery
  of an email step by step. The calls of the cache, of the suppression list, of the
  buckets and of the `Mailer`, the lines of the log and the callbacks of the mail are as
  before. Nothing of the backend changes.
- `lib/lints.yaml` turns on `avoid_types_on_closure_parameters` as a warning: a closure
  takes the types of its parameters from where it is passed. A project that includes
  the file removes those types, which `dart fix --apply` does.

## 4.0.0

- Breaking: `fiber_scribe_services` 4.0.0, which this package exports with
  `fiber_observable` 2.0.0, where the read-only view of an observable is `observable()`
  instead of `toObservable()`. Code that calls `.toObservable()` on an observable calls
  `.observable()` instead. Nothing else of the backend changes.

## 3.3.12

- `fiber_scribe_services` 3.2.14 on `engine-v1.17.0`, whose engine streams a file to a
  bucket and draws the token of an upload sent in parts. The calls of the store, the
  refusals and the objects of a route `Upload` are as before. Nothing of the backend
  changes.

## 3.3.11

- `fiber_scribe_services` 3.2.13 on `engine-v1.16.0`, whose engine runs the realtime of
  the tables. The events of a change and what each follower sees are as before; each
  publication reaches Valkey a few turns of the event loop later. Nothing of the backend
  changes.

## 3.3.10

- `fiber_scribe_services` 3.2.12 on `engine-v1.15.0`, whose engine runs the presences of
  the sockets and the decisions of the realtime bus. What a presence holds, reads,
  removes and tells is as before; each call of the transport reaches Valkey a few turns
  of the event loop later. Nothing of the backend changes.

## 3.3.9

- `fiber_scribe_services` 3.2.11 on `engine-v1.14.0`, whose engine runs the cache. What a
  cache reads, takes, extends, writes and gives back is as before; an early refresh
  starts once `upsert` answered. Nothing of the backend changes.

## 3.3.8

- `fiber_scribe_services` 3.2.10 on `engine-v1.13.1`, whose engine runs the scheduler of
  the crons. What a cron locks, reads, tells and logs is as before; the first steps of a
  try run once `tick()` returned. Nothing of the backend changes.

## 3.3.7

- `fiber_scribe_services` 3.2.9 on `engine-v1.12.0`, whose engine publishes the delayed
  jobs and relays the outbox of the queues, with the loops behind both. What a queue
  sends, writes and logs is as before; the relay and the promotion run in a transaction
  of their own. Nothing of the backend changes.

## 3.3.6

- `fiber_scribe_services` 3.2.8 on `engine-v1.11.0`, whose engine runs the consumer of
  the queues: the receives, the groups, the leases, the timeouts and the order in which
  each message is settled. What a queue sends to its broker and logs is as before; a
  handler starts a little after the turn that received its message. Nothing of the
  backend changes.

## 3.3.5

- `fiber_scribe_services` 3.2.7 on `engine-v1.10.0`, whose engine runs the reactions to
  the changes of the tables: the installation of the captures, the delivery from the
  outbox, its loop and the follows of the tables. Reactions and realtime behave as before.
  Nothing of the backend changes.

## 3.3.4

- `fiber_scribe_services` 3.2.6 on `engine-v1.9.0`, whose engine compiles the statements
  of the typed queries from their tree, one call per statement, with the owner filter and
  the rows marked deleted. Queries and writes behave as before. Nothing of the backend
  changes.

## 3.3.3

- `fiber_scribe_services` 3.2.5 on `engine-v1.8.0`, whose engine decides the owner filter
  and writes the statements of the writes of a table: the rows a caller reaches, the owner
  a row receives, the settings of the row-level security, the export of an account and the
  bounds of a column. Queries and writes behave as before. Nothing of the backend changes.

## 3.3.2

- `fiber_scribe_services` 3.2.4 on `engine-v1.7.0`, whose engine decides the life cycle of a
  server: which capabilities open, in what order, and how a start and a close that overlap
  are joined or waited for. `ServicesStartup.initialize` and `closeCurrent` behave as before.
  Nothing of the backend changes.

## 3.3.1

- `fiber_scribe_services` 3.2.3 on `engine-v1.6.0`, whose engine runs the transactions of
  Postgres itself: a route that writes in `Postgres.transaction` sends the same statements in
  the same round trips. Nothing of the backend changes.

## 3.3.0

- The engine decides the idempotency of a write (`engine-v1.5.0`, with
  `fiber_scribe_services` 3.2.2): whether a request is kept under its `Idempotency-Key` (the
  method, the bounds of the key, its owner), what a send of the key gets (the route runs, a
  409 with its message, or the answer replayed, a kept answer marked `no-store` forgotten),
  and whether an answer is kept and with which headers. The answers are the same as before,
  byte for byte; the backend reads the body, runs the route and sends what the engine says.

## 3.2.1

- Refers to `fiber_scribe_services` by its tag `fiber_scribe_services-v3.2.1` (the same commit
  as `v3.2.1`): pub tells git refs apart by name, so a project that takes the services by
  the new form of tag now resolves with the backend.

## 3.2.0

- The engine answers `/_health/live`, `/_health/ready`, the other paths below `/_health`
  and `/_metrics` itself, on its own threads, with the same answers as before: the probes
  no longer wait behind the requests of the routes. `METRICS_TOKEN` goes to the engine at
  start, which refuses one under 32 characters without quoting it. `withHealth`,
  `HealthCheck` and `withMetrics`, which were internal, are gone.
- `requestLogger` hands each request to the kit of the engine, which writes its line: the
  masked path, the time taken and the line of text, the same as before.
- `fiber_scribe_services` 3.2.1 and the engine at `engine-v1.4.0`.

## 3.1.0

- `fiber_scribe_services` 3.1.0 and the engine at `engine-v1.3.0`, which admits each call of
  a route whole: the quota of failed proofs of its address, the proof of the caller its
  route allows, the internal secret of a service included, and the rate limit of the route,
  with the message and the wait of each refusal. `Endpoints` hands it what only the request
  knows, and runs `verify` of a webhook when the engine asks for it; the authentication
  middlewares apply the quota through it too.
- A test that counts the admission of a call on a limiter of its own puts it in place with
  `RateLimiter.useMemory` or `RateLimiter.useLimiter`; a port set by hand no longer
  reaches it.

## 3.0.0

- `fiber_scribe_services` 3.0.0 and the engine at `engine-v1.1.0`, which hold the rules of
  policy of scribe in the engine. Breaking through what this package exports from it: the
  waits, tries, leases and batches such as `Reactions.interval` or
  `Sessions.accessLifetime` are no longer `const`, `Postgres.serializableAttempts` is gone,
  and `DeadLetters.take` takes `max` as `int?`.

## 2.0.0

- `Internal` replaces the route `Service`: the `POST` only the services of the project call,
  with the secret of `INTERNAL_SECRET`. `Service` is now only the annotation of
  `fiber_scribe_services`.
- The capabilities, their clients, `process.dart`, `types.dart` and the rate limiter move to
  `fiber_scribe_services`, which this package depends on and re-exports from
  `fiber_scribe_backend.dart`; `capabilities.dart`, `process.dart` and `types.dart` are no
  longer libraries of this package.
- `ScribeServer.initializeServices`, which the generated server overrides with the
  `Services.initialize()` of the project, replaces `queues`, `crons`, `roles` and
  `registerMigrations`: the services open the capabilities. `registerModels` stays, for the
  hot reload. The server releases the services and closes the capabilities once it stopped
  serving.
- The authentication of `auth` around the routes is `accountAuthentication()` of the
  server, put once `AuthCapability.isOpen`.
- A project keeps its routes in `backend/lib/`.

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
