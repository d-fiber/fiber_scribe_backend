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

/// A local HTTP server answering every request with a given function, and
/// keeping the requests it received.
final class FakeEndpoint {
  /// The endpoint of [_server], which records into [requests]; [start]
  /// builds one.
  FakeEndpoint._(this._server, this.requests);

  /// Starts a server on a free port of the loopback interface, which
  /// answers each request with the status and body [respond] gives.
  ///
  /// A body of null sends nothing, a string is sent as is, and any other
  /// value as JSON.
  static Future<FakeEndpoint> start(
    Future<(int, Object?)> Function(HttpRequest request) respond,
  ) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final requests = <HttpRequest>[];
    server.listen((request) async {
      requests.add(request);
      final (status, body) = await respond(request);
      request.response.statusCode = status;
      switch (body) {
        case null:
          break;
        case final String text:
          request.response.write(text);
        default:
          request.response.write(jsonEncode(body));
      }
      await request.response.close();
    });
    return FakeEndpoint._(server, requests);
  }

  /// The server bound to the loopback interface.
  final HttpServer _server;

  /// The requests received so far, in order.
  final List<HttpRequest> requests;

  /// The address of this server, followed by [path].
  Uri uri(String path) => Uri.parse('http://127.0.0.1:${_server.port}$path');

  /// The host and port of this server.
  String get authority => '127.0.0.1:${_server.port}';

  /// Stops the server.
  Future<void> close() => _server.close(force: true);
}
