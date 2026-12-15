# fiber_scribe_backend

The server of a scribe project: the routes of `backend/lib/`, one class per method, the
middlewares that wrap a folder, the requests and the responses, the authentication and the
WebSockets, all served by the compiled engine of scribe. The services and the capabilities a
route reaches, the tables, the queues, the files, the mail, the accounts, live in
[`fiber_scribe_services`](https://github.com/d-fiber/fiber_scribe_services), which this
package re-exports.

```dart
import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';

class Welcome extends Get<void> {
  @override
  Future<Result> call(RequestContext<void> context) async => const Ok('Welcome!');
}
```

## Install

The package is not on pub.dev: a project takes it by git, at a tag. It depends on `engine`,
the binding of the compiled engine, from the private repository `d-fiber/fiber_scribe`, so
resolving it needs access to that repository.

```yaml
dependencies:
  fiber_scribe_backend:
    git:
      url: https://github.com/d-fiber/fiber_scribe_backend.git
      ref: v2.0.0
```

| Import | What it brings |
| --- | --- |
| `package:fiber_scribe_backend/fiber_scribe_backend.dart` | the server and `fiber_scribe_services.dart`, in one import |
| `package:fiber_scribe_backend/http.dart` | routes, requests, responses, middlewares, `serve` |
| `package:fiber_scribe_backend/testing.dart` | the request context, the matchers, and the `testing.dart` of the services |
| `package:fiber_scribe_backend/lints.yaml` | the rules of analysis of a scribe project |

The guide is on the documentation site of scribe: [scribe](https://docs.page/d-fiber/backend).

## Contributing

[CONTRIBUTING.md](CONTRIBUTING.md) gives the rules for a change and the checks to run, [SECURITY.md](SECURITY.md) says how to report a vulnerability privately, and [CHANGELOG.md](CHANGELOG.md) lists what each release brings.

Copyright (C) 2026 Fiber. All rights reserved. fiber_scribe_backend is proprietary: using, copying or redistributing it needs the written permission of Fiber. The terms are in [LICENSE](LICENSE).
