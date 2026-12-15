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

@TestOn('linux')
library;

import 'dart:io';

import 'package:engine/services.dart';
import 'package:fiber_scribe_backend/src/clients/postgres/connection/database_session.dart';
import 'package:fiber_scribe_backend/src/clients/postgres/connection/database_url.dart';
import 'package:test/test.dart';

import '../support/postgres_relay.dart';

Uri _testUrl() {
  final raw = Platform.environment['DATABASE_TEST_URL'];
  if (raw == null || raw.isEmpty) fail('DATABASE_TEST_URL is not set');
  return Uri.parse(raw);
}

Future<void> _openssl(Directory directory, List<String> arguments) async {
  final result = await Process.run(
    'openssl',
    arguments,
    workingDirectory: directory.path,
  );
  if (result.exitCode != 0) {
    fail('openssl ${arguments.first}: ${result.stderr}');
  }
}

Future<void> _authority(Directory directory, String name) => _openssl(
  directory,
  [
    'req',
    '-x509',
    '-newkey',
    'rsa:2048',
    '-nodes',
    '-days',
    '1',
    '-keyout',
    '$name.key',
    '-out',
    '$name.pem',
    '-subj',
    '/CN=$name',
  ],
);

Future<void> _localhostCertificate(Directory directory) async {
  File(
    '${directory.path}/server.ext',
  ).writeAsStringSync('subjectAltName=DNS:localhost\n');
  await _openssl(directory, [
    'req',
    '-newkey',
    'rsa:2048',
    '-nodes',
    '-keyout',
    'server.key',
    '-out',
    'server.csr',
    '-subj',
    '/CN=localhost',
  ]);
  await _openssl(directory, [
    'x509',
    '-req',
    '-in',
    'server.csr',
    '-days',
    '1',
    '-CA',
    'authority.pem',
    '-CAkey',
    'authority.key',
    '-CAcreateserial',
    '-extfile',
    'server.ext',
    '-out',
    'server.pem',
  ]);
}

void main() {
  late Directory directory;
  late PostgresRelay relay;
  late SecurityContext certificate;

  String pem(String name) => File('${directory.path}/$name.pem').readAsStringSync();

  Future<String> databaseThrough(
    String host, {
    String? authority,
    String sslmode = 'verify-full',
  }) async {
    final url = _testUrl();
    final address = DatabaseUrl.parse(
      '${url.scheme}://${url.userInfo}@$host:${relay.port}${url.path}'
      '?sslmode=$sslmode&connect_timeout_ms=3000',
      certificateAuthority: authority,
    );
    final pool = DatabasePool(address.openPool());
    try {
      final rows = await pool.execute('SELECT current_database()');
      return rows.single[0]! as String;
    } finally {
      pool.close();
    }
  }

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('scribe_tls_');
    await _authority(directory, 'authority');
    await _authority(directory, 'stranger');
    await _localhostCertificate(directory);
    certificate = SecurityContext()
      ..useCertificateChain('${directory.path}/server.pem')
      ..usePrivateKey('${directory.path}/server.key');
  });

  tearDownAll(() => directory.delete(recursive: true));

  setUp(() async {
    final url = _testUrl();
    relay = await PostgresRelay.withTls(url.host, url.port, certificate);
  });

  tearDown(() => relay.close());

  test(
    'verifies the certificate against the authority given, and reads',
    () async {
      expect(
        await databaseThrough('localhost', authority: pem('authority')),
        _testUrl().pathSegments.first,
      );
      expect(relay.secured, 1, reason: 'the session ran over TLS');
    },
  );

  test('refuses a certificate whose name is not the host', () async {
    await expectLater(
      databaseThrough('127.0.0.1', authority: pem('authority')),
      throwsA(
        isA<PostgresUnavailable>().having(
          (failure) => failure.message,
          'message',
          contains('certificate'),
        ),
      ),
    );
    expect(relay.secured, 0);
  });

  test('refuses a certificate the authority given did not sign', () async {
    await expectLater(
      databaseThrough('localhost', authority: pem('stranger')),
      throwsA(
        isA<PostgresUnavailable>().having(
          (failure) => failure.message,
          'message',
          contains('certificate'),
        ),
      ),
    );
    await expectLater(
      databaseThrough('localhost'),
      throwsA(
        isA<PostgresUnavailable>().having(
          (failure) => failure.message,
          'message',
          contains('certificate'),
        ),
      ),
      reason: 'the authorities of the system did not sign it either',
    );
    expect(relay.secured, 0);
  });

  test('encrypts without checking the certificate under require', () async {
    expect(
      await databaseThrough('127.0.0.1', sslmode: 'require'),
      _testUrl().pathSegments.first,
    );
    expect(relay.secured, 1);
  });
}
