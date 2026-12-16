<h1 align="center">fiber_scribe_backend</h1>

<p align="center">
  <strong>The server of a scribe project: one file per path, one class per HTTP method.</strong>
</p>

<p align="center">
  <a href="https://github.com/d-fiber/fiber_scribe_backend/actions/workflows/ci.yml"><img src="https://github.com/d-fiber/fiber_scribe_backend/actions/workflows/ci.yml/badge.svg?branch=main" alt="CI"></a>
  <a href="https://github.com/d-fiber/fiber_scribe_backend/blob/main/LICENSE"><img src="https://img.shields.io/badge/license-proprietary-lightgrey.svg" alt="License"></a>
</p>

<p align="center">
  <a href="https://github.com/d-fiber/fiber_scribe_services">fiber_scribe_services</a> |
  <a href="https://github.com/d-fiber/fiber_scribe_backend/blob/main/CHANGELOG.md">Changelog</a> |
  <a href="https://github.com/d-fiber/fiber_scribe_backend/blob/main/CONTRIBUTING.md">Contributing</a>
</p>

The routes of `backend/lib/`, the middlewares that wrap a folder, the requests and the responses, the authentication and the WebSockets, all served by the compiled engine of scribe. The services and the capabilities a route reaches, the tables, the queues, the files, the mail, the accounts, live in [`fiber_scribe_services`](https://github.com/d-fiber/fiber_scribe_services), which this package re-exports.

## Features

- **Routes as files.** Each file of `backend/lib/` answers one path, and each HTTP method is a class: `Get`, `Post` and their siblings, up to `Subscription`.
- **Typed results.** A route returns a `Result`, such as `Ok`, and the server writes the response.
- **Middlewares per folder.** A middleware wraps every route of its folder.
- **Authentication and realtime.** The authentication of a request, the WebSockets and the subscriptions sit next to the HTTP routes.
- **Tests without a server.** `package:fiber_scribe_backend/testing.dart` calls a route with a `TestRequestContext` and matches its result.

## Installation

The package is not on pub.dev: a project takes it by git, at a tag. It depends on `engine`, the binding of the compiled engine, from the private repository `d-fiber/fiber_scribe`, so resolving it needs access to that repository.

```yaml
dependencies:
  fiber_scribe_backend:
    git:
      url: https://github.com/d-fiber/fiber_scribe_backend.git
      ref: fiber_scribe_backend-v3.2.0
```

## Quick start

```dart
import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';

class Welcome extends Get<void> {
  @override
  Future<Result> call(RequestContext<void> context) async => const Ok('Welcome!');
}
```

| Import | What it brings |
| --- | --- |
| `package:fiber_scribe_backend/fiber_scribe_backend.dart` | the server and `fiber_scribe_services.dart`, in one import |
| `package:fiber_scribe_backend/http.dart` | routes, requests, responses, middlewares, `serve` |
| `package:fiber_scribe_backend/testing.dart` | the request context, the matchers, and the `testing.dart` of the services |
| `package:fiber_scribe_backend/lints.yaml` | the rules of analysis of a scribe project |

## Documentation

The guide is the documentation of scribe. [CHANGELOG.md](https://github.com/d-fiber/fiber_scribe_backend/blob/main/CHANGELOG.md) lists what each release brings.

## Contributing

[CONTRIBUTING.md](https://github.com/d-fiber/fiber_scribe_backend/blob/main/CONTRIBUTING.md) gives the rules for a change and the checks to run, and [SECURITY.md](https://github.com/d-fiber/fiber_scribe_backend/blob/main/SECURITY.md) says how to report a vulnerability privately.

## License

Copyright (C) 2026 Fiber. All rights reserved. fiber_scribe_backend is proprietary: using, copying or redistributing it needs the written permission of Fiber. The terms are in [LICENSE](https://github.com/d-fiber/fiber_scribe_backend/blob/main/LICENSE).
