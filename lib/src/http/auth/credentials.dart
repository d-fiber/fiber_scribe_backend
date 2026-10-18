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

import 'dart:convert';

import 'package:scribe/src/http/runtime.dart';

/// What a request sends to say who it comes from.
///
/// Each kind reads itself from the headers of a request and gives back
/// null when the request does not carry it, or carries it in a form that
/// cannot be read: a request that cannot prove who it is gets a 401, never
/// a 500. The authentication middlewares read the kind they expect and
/// hand it to the project, which knows the users.
///
/// ```dart
/// final credentials = BasicCredentials.of(context.request);
/// credentials?.username; // ada
/// ```
sealed class Credentials {
  /// Credentials.
  const Credentials();
}

/// A username and a password, sent as `Authorization: Basic <base64>`.
final class BasicCredentials extends Credentials {
  /// The credentials of [username] with [password].
  const BasicCredentials(this.username, this.password);

  /// The Basic credentials of [request], or null when it sends none or
  /// they do not decode.
  ///
  /// The value is decoded as UTF-8, as RFC 7617 recommends, and only the
  /// first colon separates the username, so a password may hold colons.
  ///
  /// ```dart
  /// // Authorization: Basic YWRhOnA6dw==  (ada:p:w)
  /// BasicCredentials.of(request)?.password; // p:w
  /// ```
  static BasicCredentials? of(Request request) {
    final encoded = _authorization(request, 'Basic');
    if (encoded == null) return null;
    final String decoded;
    try {
      decoded = utf8.decode(base64Decode(encoded));
    } on FormatException {
      return null;
    }
    final colon = decoded.indexOf(':');
    if (colon < 0) return null;
    return BasicCredentials(
      decoded.substring(0, colon),
      decoded.substring(colon + 1),
    );
  }

  /// The username, everything before the first colon.
  final String username;

  /// The password, everything after the first colon.
  final String password;
}

/// A token, sent as `Authorization: Bearer <token>`, or, to open a
/// WebSocket, as the subprotocol `bearer.<token>`.
final class BearerToken extends Credentials {
  /// The bearer [token].
  const BearerToken(this.token);

  /// The start of the subprotocol that carries a token on a WebSocket
  /// upgrade, `bearer.`.
  ///
  /// A browser lets no page set `Authorization` on a WebSocket, but it
  /// sends the subprotocols the page asks for in `Sec-WebSocket-Protocol`,
  /// so a client opens with `['scribe', 'bearer.<token>']`. The token stays
  /// out of the address, and so out of the access logs of the server and
  /// of every proxy; the server answers the subprotocol `scribe` alone, never
  /// the token.
  static const protocolPrefix = 'bearer.';

  /// The bearer token of [request], or null when it sends none.
  ///
  /// The `Authorization` header comes first. A WebSocket upgrade
  /// (`Upgrade: websocket`) without one may carry it as the subprotocol
  /// [protocolPrefix] then the token; any other request is not read there.
  ///
  /// ```dart
  /// // Authorization: Bearer abc
  /// BearerToken.of(request)?.token; // abc
  /// // Upgrade: websocket, Sec-WebSocket-Protocol: scribe, bearer.abc
  /// BearerToken.of(request)?.token; // abc
  /// ```
  static BearerToken? of(Request request) {
    final token = _authorization(request, 'Bearer') ?? _protocolToken(request);
    return token == null || token.isEmpty ? null : BearerToken(token);
  }

  /// The token a WebSocket upgrade [request] carries as a subprotocol, or
  /// null.
  static String? _protocolToken(Request request) {
    if (request.headers['upgrade']?.toLowerCase() != 'websocket') return null;
    final offered = request.headers['sec-websocket-protocol'];
    if (offered == null) return null;
    for (final protocol in offered.split(',')) {
      final trimmed = protocol.trim();
      if (trimmed.startsWith(protocolPrefix)) {
        return trimmed.substring(protocolPrefix.length);
      }
    }
    return null;
  }

  /// The token, as sent.
  final String token;
}

/// The cookies of a request, sent in its `Cookie` header.
final class RequestCookies extends Credentials {
  /// The [cookies], by name.
  const RequestCookies(this.cookies);

  /// The cookies of [request], or null when it sends no `Cookie` header
  /// or none of its cookies reads.
  ///
  /// The header is read as RFC 6265 writes it and as clients send it in
  /// practice: cookies are separated by `;`, with or without the space a
  /// browser writes, and the spaces around each name and value are
  /// dropped. Only the first `=` of a cookie separates its name, so a
  /// value may hold `=` signs, and a value in double quotes loses them. A
  /// piece without a name, whose name is not a token (a space, a comma, a
  /// bracket), or whose value holds a control character is skipped rather
  /// than guessed at, so a forged header cannot smuggle a second cookie
  /// inside a first one.
  ///
  /// When two cookies share a name, the first one is kept. A browser
  /// sends the cookie of the most specific path and the oldest one first,
  /// and a page of a sibling subdomain that sets a cookie of the same name
  /// on the parent domain, to slip its own session in, lands after it.
  ///
  /// ```dart
  /// // Cookie: name=ada;session=a=b; theme="dark"
  /// RequestCookies.of(request)?.cookies;
  /// // {name: ada, session: a=b, theme: dark}
  /// ```
  static RequestCookies? of(Request request) {
    final header = request.headers['Cookie'];
    if (header == null) return null;
    final cookies = <String, String>{};
    for (final piece in header.split(';')) {
      final equals = piece.indexOf('=');
      if (equals < 0) continue;
      final name = piece.substring(0, equals).trim();
      final value = _unquoted(piece.substring(equals + 1).trim());
      if (!_token.hasMatch(name) || _control.hasMatch(value)) continue;
      cookies.putIfAbsent(name, () => value);
    }
    return cookies.isEmpty ? null : RequestCookies(cookies);
  }

  /// The characters of a cookie name, the token of RFC 9110.
  static final _token = RegExp(r"^[!#$%&'*+\-.^_`|~0-9A-Za-z]+$");

  /// A control character, which no cookie value holds.
  static final _control = RegExp(r'[\x00-\x1f\x7f]');

  /// [value] without the double quotes around it, if it has a pair.
  static String _unquoted(String value) {
    return value.length >= 2 && value.startsWith('"') && value.endsWith('"')
        ? value.substring(1, value.length - 1)
        : value;
  }

  /// The cookies, by name.
  final Map<String, String> cookies;
}

/// The credentials of the `Authorization` header of [request] when it uses
/// [scheme], such as `abc` for `Bearer abc`, or null.
String? _authorization(Request request, String scheme) {
  final parts = request.headers['Authorization']?.split(' ');
  if (parts == null || parts.length != 2 || parts.first != scheme) return null;
  return parts.last;
}
