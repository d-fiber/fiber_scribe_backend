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

import 'test_rsa.dart';

/// A local server publishing the test key as a JSON Web Key Set.
final class FakeKeys {
  /// The key page served by [_server].
  FakeKeys._(this._server);

  /// Starts the server on a free port of the loopback interface, serving
  /// the keys with a `max-age` of an hour.
  static Future<FakeKeys> start() async {
    final keys = FakeKeys._(
      await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    );
    keys._server.listen((request) async {
      keys.fetches++;
      request.response
        ..headers.set('cache-control', 'public, max-age=3600')
        ..write(
          jsonEncode({
            'keys': [testJwk('test-key')],
          }),
        );
      await request.response.close();
    });
    return keys;
  }

  /// The server that answers every request with the key set.
  final HttpServer _server;

  /// How many times the keys were fetched.
  int fetches = 0;

  /// The address of the key set.
  Uri get uri => Uri.parse('http://127.0.0.1:${_server.port}/keys');

  /// Stops the server.
  Future<void> close() => _server.close(force: true);
}
