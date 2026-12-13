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

import 'package:engine/engine.dart' show trustedOrigin;
import 'package:scribe/src/process/config/environment.dart';
import 'package:scribe/src/types/errors/programming_error.dart';

/// The origins of the browser pages a project trusts to call it with the
/// credentials of their user, read from `CORS_ORIGINS`.
///
/// A page served from another origin than the server, the front of a
/// project at `https://app.example.com` calling `https://api.example.com`
/// say, reads an answer only when the server allows it, and sends a cookie
/// that proves its user to a route. The list of the origins allowed to do
/// both is an address of the deployment, like the address of the
/// database: it changes with the host and never with the code, so it is
/// read from the environment rather than written in a route. `cors`
/// answers the pages of these origins, and `cookieAuthentication` lets
/// them, and no other cross-site page, change something with a cookie.
///
/// `CORS_ORIGINS` lists origins separated by commas, each a scheme, a
/// host, and a port when it is not the default one. An origin is matched
/// exactly, never as a pattern: `*`, the origin `null` that sandboxed
/// pages and local files send, a path, or a scheme other than `http` and
/// `https` stop the server at start-up, since a wildcard would hand the
/// credentials of every user to any site. Each entry is read by the
/// engine's own rules ([trustedOrigin]), the ones it answers CORS with, so
/// the pages a cookie is trusted from are the pages the engine lets read.
///
/// ```dart
/// // CORS_ORIGINS=https://app.example.com, http://localhost:3000
/// final origins = TrustedOrigins.fromEnvironment();
/// origins.contains('https://app.example.com'); // true
/// origins.contains('https://app.example.com.evil.test'); // false
/// ```
final class TrustedOrigins {
  /// The trusted [origins], each written as `CORS_ORIGINS` would list it.
  ///
  /// Throws a [ConfigurationError] naming `CORS_ORIGINS` for an entry that
  /// is not the origin of a page.
  TrustedOrigins(Iterable<String> origins)
    : origins = List.unmodifiable({
        for (final origin in origins) _originOf(origin),
      });

  /// The origins `CORS_ORIGINS` lists in the open [Environment], none when
  /// the variable is unset or no environment is open.
  ///
  /// Throws a [ConfigurationError] naming `CORS_ORIGINS` for an entry that
  /// is not the origin of a page.
  factory TrustedOrigins.fromEnvironment() => TrustedOrigins(
    Environment.lookup<List<String>>(variable) ?? const [],
  );

  /// The name of the variable that lists the origins, `CORS_ORIGINS`.
  static const variable = 'CORS_ORIGINS';

  /// The origins, as a browser writes them in its `Origin` header: the
  /// scheme and the host in lower case, the port only when it is not the
  /// default one of the scheme, each once, in the order listed.
  final List<String> origins;

  /// Whether no origin is trusted, so only the pages of the server's own
  /// origin call it from a browser.
  bool get isEmpty => origins.isEmpty;

  /// Whether [origin], the value of an `Origin` header as the browser sent
  /// it, is one of these origins, compared exactly.
  bool contains(String origin) => origins.contains(origin);
}

/// [entry] of `CORS_ORIGINS` written as a browser writes an origin, such
/// as `https://app.example.com` for `HTTPS://App.Example.com:443`.
///
/// Throws a [ConfigurationError] for `*`, `null`, an address with a path,
/// a query, a fragment or a user, and a scheme other than `http` and
/// `https`.
String _originOf(String entry) =>
    trustedOrigin(entry) ??
    (throw ConfigurationError.invalid(
      TrustedOrigins.variable,
      'a list of origins such as https://app.example.com, without a '
      'wildcard',
    ));
