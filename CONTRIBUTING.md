# Contributing

This file says how a change reaches `main`: its branch, its commits, its license header,
the checks it passes and the comments it carries.

A vulnerability is not reported here: `SECURITY.md` says how to report it privately.

## Branches

Work lands on `main` through a pull request of one commit, merged by squash. A release is a
tag `v<version>` on `main`, which a scribe project names in its `pubspec.yaml`.

## Commits

One commit holds one subject, and compiles and passes its tests on its own. The subject
is

```
[TAG]: message
```

in English, in the imperative, without a final period, under 72 characters with the
tag. The tags are `DEV`, `BUGFIX`, `REFACTO`, `DOC`, `TEST`, `CI`, `PERF`, `SECURITY`,
`BREAKING`, `RELEASE`, `REVERT` and `CHORE`. A message names a tool or an assistant nowhere, and carries no `Co-Authored-By`.

The `gen/` folders under `lib/src/` and `test/src/` are written by `scribe generate` and
committed; they are never edited by hand.

## The license header

Every Dart file starts with the license header of Fiber, copied verbatim from
`.github/headers/header.txt` or from any neighbouring file, followed by an empty line.
YAML and JSON files carry no comment.

## Checks to run before pushing

At the root of the repository:

```sh
dart pub get
dart format --output=none --set-exit-if-changed .
dart analyze --fatal-infos
dart test
bash .github/headers/check.sh
bash .github/commits/check.sh origin/main..HEAD
```

Part of the tests reach Postgres, Valkey, an SMTP server, S3, Cloud Storage, SQS and
Pub/Sub. They read their addresses from `DATABASE_TEST_URL`, `VALKEY_TEST_URL`,
`SMTP_TEST_URL`, `MAILPIT_TEST_URL`, `S3_TEST_URL`, `GCS_TEST_URL`, `SQS_TEST_URL` and
`PUBSUB_TEST_URL`; the workflow `ci.yml` starts each service and sets them. The
`CONTRIBUTING.md` of `fiber_scribe_services` gives the `dev/compose.yaml` that starts them
on a machine, and the variables that point at it.

## Working on the services at the same time

The package takes `fiber_scribe_services` by git, at a tag `v<version>`. A change of a
capability is made there; to try it here before it is released, point the package at a
local clone with a `pubspec_overrides.yaml`, which git ignores:

```yaml
dependency_overrides:
  fiber_scribe_services:
    path: /path/to/fiber_scribe_services
```

The server reads what it needs of the capabilities through
`package:fiber_scribe_services/backend.dart`, never through `src/`.

## Working on the engine at the same time

The package takes `engine` by git, at a tag `engine-v<version>` of `d-fiber/fiber_scribe`,
which carries its compiled libraries; the workflow reads it with a deploy key, from the
secret `FIBER_SCRIBE_SSH_KEY`. To try a change of the engine before it is delivered,
point it at a local checkout with a `pubspec_overrides.yaml`, which git ignores:

```yaml
dependency_overrides:
  engine:
    path: /path/to/fiber_scribe/engine
```

## Comments and documentation

Every declaration carries a `///` comment that says why to use it, what it does and how
to call it, in prose; a test file carries none. The public
guide is the [documentation site of scribe](https://docs.page/d-fiber/backend), in `docs/`
of `d-fiber/backend`; a change that alters what a project sees updates it there.
