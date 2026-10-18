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
import 'dart:io';

/// A request a [FakeProvider] received.
final class ReceivedRequest {
  /// The request [method] on [uri], with [headers] in lower case and
  /// [body] as text.
  const ReceivedRequest(this.method, this.uri, this.headers, this.body);

  /// The method of the request.
  final String method;

  /// The path and query of the request.
  final Uri uri;

  /// The headers, by lower-case name.
  final Map<String, String> headers;

  /// The body, decoded as UTF-8.
  final String body;

  /// The body, read as a form.
  Map<String, String> get form => Uri.splitQueryString(body);

  /// The body, read as JSON.
  Object? get json => jsonDecode(body);
}

/// An SMS provider on this machine that records every request and answers
/// each path with what a test chose, 200 and an empty object otherwise.
final class FakeProvider {
  /// A provider answering through [_server].
  FakeProvider._(this._server) {
    _server.listen(_answer);
  }

  /// Starts a provider on a free port of the loopback.
  static Future<FakeProvider> start() async =>
      FakeProvider._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  /// The server that answers.
  final HttpServer _server;

  /// The requests received, oldest first.
  final List<ReceivedRequest> received = [];

  /// The status and body to answer, by path.
  final Map<String, (int, String)> answers = {};

  /// The address of this provider.
  Uri get uri => Uri.parse('http://127.0.0.1:${_server.port}');

  /// Answers [request] with the status and body chosen for its path.
  Future<void> _answer(HttpRequest request) async {
    final headers = <String, String>{};
    request.headers.forEach((name, values) => headers[name] = values.join(','));
    received.add(
      ReceivedRequest(
        request.method,
        request.uri,
        headers,
        await utf8.decodeStream(request),
      ),
    );
    final (status, body) = answers[request.uri.path] ?? (200, '{}');
    request.response.statusCode = status;
    request.response.write(body);
    await request.response.close();
  }

  /// Stops the server.
  Future<void> close() => _server.close(force: true);
}
