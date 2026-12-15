# fiber_scribe_backend

The server runtime of a scribe project: the routes of `routes/`, one class per method, the
middlewares that wrap a folder, the requests and the responses, the authentication, the
WebSockets and the capabilities a route reaches, all served by the compiled engine of scribe.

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
      ref: v1.0.0
```

| Import | What it brings |
| --- | --- |
| `package:fiber_scribe_backend/fiber_scribe_backend.dart` | the whole runtime, in one import |
| `package:fiber_scribe_backend/http.dart` | routes, requests, responses, middlewares, `serve` |
| `package:fiber_scribe_backend/process.dart` | the environment, the journal, the trace, the metrics |
| `package:fiber_scribe_backend/capabilities.dart` | the tables, the mail, the queues, the files, the accounts |
| `package:fiber_scribe_backend/types.dart` | the refusals, the values, the pagination, the models |
| `package:fiber_scribe_backend/testing.dart` | the request context and the matchers of the tests |
| `package:fiber_scribe_backend/lints.yaml` | the rules of analysis of a scribe project |

The guide is on the documentation site of scribe: [scribe](https://docs.page/d-fiber/backend).

## Contributing

[CONTRIBUTING.md](CONTRIBUTING.md) gives the rules for a change and the checks to run, [SECURITY.md](SECURITY.md) says how to report a vulnerability privately, and [CHANGELOG.md](CHANGELOG.md) lists what each release brings.

Copyright (C) 2026 Fiber. All rights reserved. fiber_scribe_backend is proprietary: using, copying or redistributing it needs the written permission of Fiber. The terms are in [LICENSE](LICENSE).
