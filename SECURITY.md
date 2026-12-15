# Security policy

## Reporting a vulnerability

Report a vulnerability privately, never in a public issue, a pull request or a
discussion: until a fix ships, every server built on this package
is exposed by what the report says.

Open the **Security** tab of this repository and choose **Report a vulnerability**. The
report reaches the maintainers only, and the conversation, the fix and the advisory stay
private until the advisory is published. If the button is missing, write to the
maintainer who publishes the releases, `daf-ep` on GitHub, and ask for a private channel
before sending any detail.

A useful report says:

- the version or commit, for example `v1.0.0`;
- what an attacker does, and what they obtain;
- the smallest route, middleware or capability that shows it, ideally a failing test;
- whether the flaw needs a setting a project would not normally use.

## What happens next

| Step | Within |
| --- | --- |
| a first answer that the report was read | 3 working days |
| an assessment: accepted or declined, with the reason, and a severity | 10 working days |
| a fix on `main` for a high or critical severity | 30 days |

A fix ships in a release whose notes name the advisory, and the reporter is credited
in it unless they ask not to be.

## Scope

In scope, on the latest release and on `main`: the routing of a request, the middlewares,
the authentication and the sessions, the WebSockets and the subscriptions, the uploads and
the webhooks, the rate limits, the capabilities and the clients behind them, the doubles of
`testing.dart`, and the workflows of `.github/`.

Out of scope: the compiled engine, whose reports go to the maintainers of
`d-fiber/fiber_scribe`; the generator of the code of a project, which `scribe generate`
runs; a flaw of a dependency that this package does not make reachable; a route of a
project that misuses what it is given.

## Supported versions

Only the latest release and `main` receive security fixes.
