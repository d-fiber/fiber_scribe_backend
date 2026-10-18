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

import 'package:scribe/src/http/messages/method.dart';
import 'package:scribe/src/http/middleware/trusted_origins.dart';
import 'package:scribe/src/http/routing/pipeline.dart';
import 'package:scribe/src/http/runtime.dart';
import 'package:scribe/src/types/errors/refusal.dart';

/// A middleware that lets the browser pages of the origins `CORS_ORIGINS`
/// lists call the routes below it, with the credentials of their user,
/// and no other page.
///
/// A browser keeps a page from reading what another origin answers unless
/// that origin allows it, and asks first, with an `OPTIONS` preflight,
/// before it sends a request a form could not have sent. A front served
/// from `https://app.example.com` that calls `https://api.example.com`
/// needs both answers; a wildcard would give them to every site, together
/// with the cookies of the user, so the origins are listed one by one in
/// `CORS_ORIGINS` and compared exactly ([TrustedOrigins]). The list is
/// read once, when the middleware is built, and an entry that is not an
/// origin, `*` included, stops the server at start-up. Without the
/// variable the middleware adds nothing, and only pages of the server's
/// own origin read its answers.
///
/// A preflight from a listed origin is answered here, 204, without
/// reaching the routes: the origin, `Access-Control-Allow-Credentials`,
/// the methods a route can serve, the headers the page asked for, and a
/// `Access-Control-Max-Age` of two hours, the most Chromium keeps. A
/// preflight from another origin, or for another method, is answered 403
/// without any of these headers. Any other request reaches the routes,
/// and the answer to a listed origin carries the origin, the credentials
/// and the headers a page may read besides the safe ones (`ETag`,
/// `Location`, `Retry-After`, `x-request-id`); the answer to any other
/// origin carries none. Every answer says `Vary: Origin`, so a cache
/// never hands the answer meant for one origin to another.
///
/// This decides what a page reads, not what the server does: a form of
/// any site still sends a `POST` the server handles. A route that a
/// cookie proves the user of is kept from such a request by
/// `cookieAuthentication`, which reads the same list.
///
/// ```dart
/// // CORS_ORIGINS=https://app.example.com
/// final pipeline = const Pipeline().addMiddleware(cors());
/// ```
Middleware cors() {
  final origins = TrustedOrigins.fromEnvironment();
  if (origins.isEmpty) return (handler) => handler;
  return (handler) => (context) async {
    final request = context.request;
    final origin = request.headers['origin'];
    final trusted = origin != null && origins.contains(origin) ? origin : null;
    if (_isPreflight(request)) {
      return trusted == null
          ? _refusedPreflight()
          : _preflight(request, trusted);
    }
    final response = await handler(context);
    return response.copyWith(
      headers: {
        if (trusted != null) ...{
          'access-control-allow-origin': trusted,
          'access-control-allow-credentials': 'true',
          'access-control-expose-headers': _exposedHeaders,
        },
        'vary': _varying(response.headers['vary'], 'Origin'),
      },
    );
  };
}

/// The methods a preflight may ask for, those a route can serve besides
/// `OPTIONS`, which a page never asks for.
final _allowedMethods = {
  for (final method in HttpMethod.values)
    if (method != HttpMethod.options) method.value,
};

/// The value of `Access-Control-Allow-Methods`, [_allowedMethods] joined.
final _allowedMethodsHeader = _allowedMethods.join(', ');

/// The headers of an answer a page of a listed origin may read besides
/// those every page reads, such as `Content-Type`: the version of a
/// resource, the address of the one a route created, how long to wait
/// after a 429 or a 503, and the identifier to quote when reporting a
/// failure.
const _exposedHeaders = 'etag, location, retry-after, x-request-id';

/// The most headers a preflight may ask for; a page that asks for more is
/// refused rather than echoed.
const _maxRequestedHeaders = 32;

/// How long a browser keeps the answer to a preflight, two hours, the
/// most Chromium keeps; Firefox keeps it a day at most.
const _maxAgeSeconds = '7200';

/// The characters of a header name, the token of RFC 9110.
final _token = RegExp(r"^[!#$%&'*+\-.^_`|~0-9A-Za-z]+$");

/// Whether [request] is a preflight: an `OPTIONS` that names the method
/// the page means to send.
///
/// A request sent with a method outside [HttpMethod] is not one, and
/// reaches the router, which answers it 405.
bool _isPreflight(Request request) {
  if (request.headers['access-control-request-method'] == null) return false;
  try {
    return request.method == HttpMethod.options;
  } on Exception {
    return false;
  }
}

/// The answer to the preflight [request] of the listed [origin]: 204 with
/// what it may send, or 403 when it asks for a method no route serves, or
/// for headers that are not header names or more than
/// [_maxRequestedHeaders] of them.
///
/// The headers a page asks for are echoed: the origin is trusted with the
/// credentials of its user already, so a list of allowed headers would
/// add nothing but a second place to keep in step with the routes.
Response _preflight(Request request, String origin) {
  final method = request.headers['access-control-request-method']!;
  if (!_allowedMethods.contains(method)) return _refusedPreflight();
  final asked = request.headers['access-control-request-headers'];
  final headers = asked == null
      ? const <String>[]
      : [
          for (final name in asked.split(','))
            if (name.trim() case final trimmed when trimmed.isNotEmpty)
              trimmed.toLowerCase(),
        ];
  if (headers.length > _maxRequestedHeaders ||
      !headers.every(_token.hasMatch)) {
    return _refusedPreflight();
  }
  return Ok(
    null,
    status: 204,
    headers: {
      'access-control-allow-origin': origin,
      'access-control-allow-credentials': 'true',
      'access-control-allow-methods': _allowedMethodsHeader,
      if (headers.isNotEmpty)
        'access-control-allow-headers': headers.join(', '),
      'access-control-max-age': _maxAgeSeconds,
      'vary': _preflightVary,
    },
  ).toResponse();
}

/// The headers a preflight answer depends on.
const _preflightVary =
    'Origin, Access-Control-Request-Method, Access-Control-Request-Headers';

/// The 403 of a preflight this middleware does not allow, without any
/// header that would let the page send its request.
Response _refusedPreflight() => const Failure(
  Refusal.denied('This origin may not call this server.'),
).toResponse().copyWith(headers: {'vary': _preflightVary});

/// The value of a `Vary` header that names what [existing] names and
/// [name], [existing] itself when it already names [name] or every
/// header (`*`).
///
/// ```dart
/// _varying('Accept-Encoding', 'Origin'); // Accept-Encoding, Origin
/// _varying(null, 'Origin'); // Origin
/// ```
String _varying(String? existing, String name) {
  if (existing == null || existing.trim().isEmpty) return name;
  final lower = name.toLowerCase();
  for (final entry in existing.split(',')) {
    final trimmed = entry.trim().toLowerCase();
    if (trimmed == lower || trimmed == '*') return existing;
  }
  return '$existing, $name';
}
