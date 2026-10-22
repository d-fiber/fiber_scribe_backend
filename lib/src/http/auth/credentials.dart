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

import 'package:engine/kit.dart'
    show readBasicCredentials, readBearerToken, readCookies;
import 'package:scribe/src/http/runtime.dart';

/// What a request sends to say who it comes from.
///
/// Each kind reads itself from the headers of a request and gives back
/// null when the request does not carry it, or carries it in a form that
/// cannot be read: a request that cannot prove who it is gets a 401, never
/// a 500. `engine-kit` reads these headers, the same for every language. The authentication middlewares read the kind they expect and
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
  /// The value is standard base64 with its padding, decoded as UTF-8 as RFC
  /// 7617 recommends, and only the first colon separates the username, so
  /// a password may hold colons.
  ///
  /// ```dart
  /// // Authorization: Basic YWRhOnA6dw==  (ada:p:w)
  /// BasicCredentials.of(request)?.password; // p:w
  /// ```
  static BasicCredentials? of(Request request) {
    final read = readBasicCredentials(request.headers['Authorization']);
    if (read == null) return null;
    return BasicCredentials(read.username, read.password);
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
    final headers = request.headers;
    final token = readBearerToken(
      authorization: headers['Authorization'],
      upgrade: headers['upgrade'],
      protocols: headers['sec-websocket-protocol'],
    );
    return token == null ? null : BearerToken(token);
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
    final cookies = readCookies(header);
    return cookies.isEmpty ? null : RequestCookies(cookies);
  }

  /// The cookies, by name.
  final Map<String, String> cookies;
}
