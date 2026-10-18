// Copyright (C) 2026 Fiber
//
// All rights reserved. This script, including its code and logic, is the
// exclusive property of Fiber. Redistribution, reproduction,
// or modification of any part of this script is strictly prohibited
// without prior written permission from Fiber.
//
// Conditions of use:
// - The code may not be copied, duplicated, or used, in whole or in part,
//   for any purpose without explicit authorization.
// - Redistribution of this code, with or without modification, is not
//   permitted unless expressly agreed upon by Fiber.
// - The name "Fiber" and any associated branding, logos, or
//   trademarks may not be used to endorse or promote derived products
//   or services without prior written approval.
//
// Disclaimer:
// THIS SCRIPT AND ITS CODE ARE PROVIDED "AS IS" WITHOUT WARRANTY OF ANY KIND,
// EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE, OR NON-INFRINGEMENT. IN NO EVENT SHALL
// Fiber BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL,
// EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING BUT NOT LIMITED TO LOSS OF USE,
// DATA, PROFITS, OR BUSINESS INTERRUPTION) ARISING OUT OF OR RELATED TO THE USE
// OR INABILITY TO USE THIS SCRIPT, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
//
// Unauthorized copying or reproduction of this script, in whole or in part,
// is a violation of applicable intellectual property laws and will result
// in legal action.

import 'package:scribe/src/http/routing/pipeline.dart';
import 'package:scribe/src/http/runtime.dart';

/// A middleware that adds to every answer of the routes below it the
/// headers that keep a browser from misusing it, unless the answer sets
/// them itself.
///
/// A route of an API answers JSON, yet a browser that is led to it, by a
/// link, a frame or a script tag of another site, may guess the answer is
/// a page and run what it holds, show it inside a frame that tricks the
/// user into clicking, or tell the next site the address it came from.
/// The headers below close each of those doors for an answer that is
/// never meant to be a page, so a project gets them without writing them:
///
/// | Header | Value |
/// | --- | --- |
/// | `X-Content-Type-Options` | `nosniff`: the type is the one declared |
/// | `Referrer-Policy` | `no-referrer`: no address leaves with a link |
/// | `X-Frame-Options` | `DENY`: no frame, for browsers that ignore the policy |
/// | `Content-Security-Policy` | [defaultContentSecurityPolicy] |
/// | `Strict-Transport-Security` | `max-age=31536000`, only over HTTPS |
///
/// `Strict-Transport-Security` makes a browser use HTTPS alone for a year
/// once it has seen it, and is only sent when the request came over
/// HTTPS, on the connection itself or, behind a proxy, as the
/// `X-Forwarded-Proto` it wrote. A browser ignores the header on plain
/// HTTP, so a client that forges `X-Forwarded-Proto` gains nothing. It
/// leaves out `includeSubDomains`, which would force HTTPS on every other
/// site of the domain, served by whoever serves them.
///
/// An answer that sets one of these headers keeps its own value: a route
/// that serves a page sets its own `Content-Security-Policy`, and one
/// that may be framed sets `frame-ancestors` in it, which browsers follow
/// over `X-Frame-Options`. A WebSocket upgrade, which takes over its
/// connection, gets none of them.
///
/// ```dart
/// final pipeline = const Pipeline()
///     .addMiddleware(requestScope())
///     .addMiddleware(securityHeaders());
/// ```
Middleware securityHeaders() {
  return (handler) => (context) async {
    final response = await handler(context);
    final existing = response.headers;
    final missing = <String, String>{
      for (final MapEntry(:key, :value) in _always.entries)
        if (!existing.containsKey(key)) key: value,
      if (!existing.containsKey(_transportSecurity) &&
          _cameOverHttps(context.request))
        _transportSecurity: _oneYear,
    };
    return missing.isEmpty ? response : response.copyWith(headers: missing);
  };
}

/// The `Content-Security-Policy` of an answer that sets none: it allows
/// no resource, no frame around it, no `<base>` and no form, so an answer
/// a browser takes for a page runs nothing.
///
/// A route that serves a page sets a policy of its own, which this one
/// never replaces.
const defaultContentSecurityPolicy =
    "default-src 'none'; frame-ancestors 'none'; base-uri 'none'; "
    "form-action 'none'";

/// The headers every answer gets unless it sets them, by lower-case name.
const _always = {
  'x-content-type-options': 'nosniff',
  'referrer-policy': 'no-referrer',
  'x-frame-options': 'DENY',
  'content-security-policy': defaultContentSecurityPolicy,
};

/// The name of the header that keeps a browser on HTTPS.
const _transportSecurity = 'strict-transport-security';

/// The value of [_transportSecurity]: a year, in seconds, without
/// `includeSubDomains`.
const _oneYear = 'max-age=31536000';

/// Whether [request] came over HTTPS, as the scheme dart:io gives it.
///
/// dart:io takes that scheme from TLS, or from the `X-Forwarded-Proto` a
/// proxy wrote; a request whose header holds more than one value fails
/// in shelf_io before any handler runs. A client may write the header
/// itself, but what this decides is only whether to send a header that a
/// browser ignores on plain HTTP, so a forged value gains nothing.
bool _cameOverHttps(Request request) => request.uri.isScheme('https');
