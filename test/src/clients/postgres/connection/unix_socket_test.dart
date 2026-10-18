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

import 'dart:io';

import 'package:scribe/src/clients/postgres/connection/database_url.dart';
import 'package:scribe/src/clients/postgres/connection/failover_pool.dart';
import 'package:test/test.dart';

import '../support/postgres_relay.dart';

Uri _testUrl() {
  final raw = Platform.environment['DATABASE_TEST_URL'];
  if (raw == null || raw.isEmpty) fail('DATABASE_TEST_URL is not set');
  return Uri.parse(raw);
}

void main() {
  late Directory directory;
  late PostgresRelay relay;

  setUp(() async {
    final url = _testUrl();
    directory = await Directory.systemTemp.createTemp('scribe_socket_');
    relay = await PostgresRelay.onSocket(directory.path, url.host, url.port);
  });

  tearDown(() async {
    await relay.close();
    await directory.delete(recursive: true);
  });

  test('connects through the Unix socket in the host directory', () async {
    final url = _testUrl();
    final address = DatabaseUrl.parse(
      '${url.scheme}://${url.userInfo}@${url.path}'
      '?host=${Uri.encodeQueryComponent(directory.path)}',
    );
    final pool = FailoverPool(
      address.endpoints,
      address.target,
      address.settings,
    );
    try {
      final rows = await pool.execute('SELECT current_database()');
      expect(rows.single[0], url.pathSegments.first);
    } finally {
      await pool.close(force: true);
    }
    expect(relay.accepted, 1, reason: 'the connection went through the socket');
  });
}
