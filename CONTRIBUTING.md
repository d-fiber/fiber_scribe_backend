# Contributing

The rules for writing, testing and committing live in the repository, under `.claude/`:
`.claude/CLAUDE.md` says what this repository declares (its commands, its branches, its
commit tags), and `.claude/rules/global.md` lists the seven steps every change goes
through, from research to push. Read both before a first change. This file is the short
version.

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
`BREAKING`, `RELEASE`, `REVERT` and `CHORE`; `.claude/CLAUDE.md` says what each one is
for. A message names a tool or an assistant nowhere, and carries no `Co-Authored-By`.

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
`PUBSUB_TEST_URL`; the workflow `ci.yml` starts each service and sets them.

## Working on the engine at the same time

The package takes `engine` by git, at a tag `engine-v<version>` of `d-fiber/fiber_scribe`,
which carries its compiled libraries. To try a change of the engine before it is delivered,
point it at a local checkout with a `pubspec_overrides.yaml`, which git ignores:

```yaml
dependency_overrides:
  engine:
    path: /path/to/fiber_scribe/engine
```

## Comments and documentation

Every declaration carries a `///` comment that says why to use it, what it does and how
to call it, in prose; a test file carries none. The rules are in
`.claude/rules/commun/comments.md`, then `.claude/rules/dart/comments.md`. The public
guide is the [documentation site of scribe](https://docs.page/d-fiber/backend), in `docs/`
of `d-fiber/backend`; a change that alters what a project sees updates it there. A
decision goes into the notes of `.claude/backend/`, in the same commit as the code.
