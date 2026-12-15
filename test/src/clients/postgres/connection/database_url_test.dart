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

import 'package:engine/services.dart';
import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:fiber_scribe_backend/src/clients/postgres/connection/target_session.dart';
import 'package:test/test.dart';

import '../../../support/clients.dart';

const String _testAuthority = '''
-----BEGIN CERTIFICATE-----
MIIDHzCCAgegAwIBAgIUHMSssBaQbln/nnowawBfcnDR6mMwDQYJKoZIhvcNAQEL
BQAwHzEdMBsGA1UEAwwURmliZXIgdGVzdCBhdXRob3JpdHkwHhcNMjYxMDAxMDg1
MTAxWhcNMzYwOTI4MDg1MTAxWjAfMR0wGwYDVQQDDBRGaWJlciB0ZXN0IGF1dGhv
cml0eTCCASIwDQYJKoZIhvcNAQEBBQADggEPADCCAQoCggEBALJJl0t6xVlNd0Ti
/wZZ7civN0zoYd4lVU7FmzW4jnQFyh9kLFDsvhoMS7g9bAAgajr4Lm1FMbjDURqG
tDSkt3D6WVySudmHfYLzG2M87TVP7B0Cjt2rguOyKbVUUCks7sU6bWPS36Z4v3fG
SkKGh+NhN+TB6at3nP3ai55yBohPL8xfjlHx/U8EaqV0W6uDFnMlU6zMbhv0M2aJ
mVOazzu2ECTH652cIVn6YsW9JXJy9f/52OemxX3lyDR7su+9quxe/lI2SZM11Qce
lpnsqdOS9n1D0WeIbJYdr8USwxU1bFknRdtkTUYxVpe+Vby0BHffWETAtzIiXxro
VVjGme0CAwEAAaNTMFEwHQYDVR0OBBYEFPQNz2rkDqdJU3CousRtk5yA0dUaMB8G
A1UdIwQYMBaAFPQNz2rkDqdJU3CousRtk5yA0dUaMA8GA1UdEwEB/wQFMAMBAf8w
DQYJKoZIhvcNAQELBQADggEBAKgVazSrXsJLo+Fa9LsYNwEn0+tMRfsCPN+JPDKt
mp+bIZ5S66qllPEe/FAOnR0HFACWZodFgCVB9k3Lb2EJQL3IDeJ3f0LYkMr+Ic3v
OJR9qVzRf0lAPqSO+xM8KLbnJN2LUtLu3PEmJPYS2basX21NKUJs4czkk75DbEPU
facu9u9IN41IZXo5/QCyUDMFDsSZNdPj8AO5YxA6LVFKEK0KjtS3+q2Cz0gEOdOC
NWRbX6xZzUUb1rPiPHe+NlyTAa6XmGDUPNcC+6PPx5y/0ZMFmNho6IfACrMmd4x2
egEjq7FexrRbEenWGd/6X5RiQ0CKcNF14ea4N0o3DQ5l0rE=
-----END CERTIFICATE-----
''';

void main() {
  group('DatabaseUrl', () {
    test('reads the address and safe defaults', () {
      final url = DatabaseUrl.parse(
        'postgres://app:s3cret@db.example.com/main',
      );
      expect(url.endpoints.single.host, 'db.example.com');
      expect(url.endpoints.single.port, 5432);
      expect(url.database, 'main');
      expect(url.user, 'app');
      expect(url.password, 's3cret');
      expect(url.encryption, PostgresEncryption.verifyFull);
      expect(url.maxConnections, 10);
      expect(url.queryTimeout, const Duration(seconds: 30));
      expect(
        url.onOpen,
        'SET statement_timeout = 30000; SET lock_timeout = 10000; '
        'SET idle_in_transaction_session_timeout = 60000; '
        "SET TIME ZONE 'UTC'",
      );
      expect(url.schema, isNull);
    });

    test('reads every parameter and an encoded password', () {
      final url = DatabaseUrl.parse(
        'postgresql://app:p%40ss%3Aword@127.0.0.1:55432/main'
        '?sslmode=disable&pool=4&query_timeout_ms=500&schema=tenant_a',
      );
      expect(url.password, 'p@ss:word');
      expect(url.endpoints.single.port, 55432);
      expect(url.encryption, PostgresEncryption.disable);
      expect(url.maxConnections, 4);
      expect(url.queryTimeout, const Duration(milliseconds: 500));
      expect(url.onOpen, endsWith('; SET search_path TO "tenant_a"'));
      expect(url.schema, 'tenant_a');
    });

    test('divides the pool among the isolates that share it, two at least '
        'each', () {
      int? poolOf(String pool, int sharedBy) => DatabaseUrl.parse(
        'postgres://app:pw@db/main?pool=$pool',
        sharedBy: sharedBy,
      ).maxConnections;

      expect(poolOf('10', 1), 10);
      expect(poolOf('20', 4), 5);
      expect(poolOf('10', 4), 3);
      expect(poolOf('10', 8), 2);
      expect(poolOf('2', 64), 2);
    });

    test('refuses an unusable address without quoting it', () {
      for (final raw in [
        'mysql://app:pw@db/main',
        'postgres://app:pw@db',
        'postgres://app:pw@db/main?sslmode=prefer',
        'postgres://app:pw@db/main?pool=1',
        'postgres://app:pw@db/main?pool=500',
        'postgres://app:pw@db/main?schema=Bad-Name',
      ]) {
        expect(
          () => DatabaseUrl.parse(raw),
          throwsA(
            isA<ConfigurationError>().having(
              (e) => e.message,
              'message',
              isNot(contains('pw')),
            ),
          ),
          reason: raw,
        );
      }
    });

    test('reads several hosts in their order, with their ports', () {
      final url = DatabaseUrl.parse(
        'postgres://app:p%40ss@db1:5433,10.0.0.2,[2001:db8::1]:6432/main'
        '?sslmode=disable&target_session_attrs=read-write',
      );
      expect(
        [for (final e in url.endpoints) (e.host, e.port)],
        [('db1', 5433), ('10.0.0.2', 5432), ('2001:db8::1', 6432)],
      );
      expect((url.database, url.user, url.password), ('main', 'app', 'p@ss'));
      expect(url.hosts, 'db1:5433, 10.0.0.2:5432, 2001:db8::1:6432');
      expect(url.target, TargetSession.readWrite);
    });

    test('reads each target_session_attrs of libpq, any by default', () {
      TargetSession targetOf(String? value) => DatabaseUrl.parse(
        'postgres://app:pw@db/main'
        '${value == null ? '' : '?target_session_attrs=$value'}',
      ).target;

      expect(targetOf(null), TargetSession.any);
      expect(targetOf('any'), TargetSession.any);
      expect(targetOf('read-write'), TargetSession.readWrite);
      expect(targetOf('read-only'), TargetSession.readOnly);
      expect(targetOf('primary'), TargetSession.primary);
      expect(targetOf('standby'), TargetSession.standby);
      expect(targetOf('prefer-standby'), TargetSession.preferStandby);
    });

    test('accepts a session by the kind of its server', () {
      const primary = (inRecovery: false, readOnly: false);
      const standby = (inRecovery: true, readOnly: true);
      const readOnlyPrimary = (inRecovery: false, readOnly: true);
      final accepted = {
        for (final target in TargetSession.values)
          target: [
            for (final (name, session) in [
              ('primary', primary),
              ('standby', standby),
              ('read-only primary', readOnlyPrimary),
            ])
              if (target.accepts(
                inRecovery: session.inRecovery,
                readOnly: session.readOnly,
              ))
                name,
          ],
      };
      expect(accepted, {
        TargetSession.any: ['primary', 'standby', 'read-only primary'],
        TargetSession.readWrite: ['primary'],
        TargetSession.readOnly: ['standby', 'read-only primary'],
        TargetSession.primary: ['primary', 'read-only primary'],
        TargetSession.standby: ['standby'],
        TargetSession.preferStandby: ['standby'],
      });
    });

    test('refuses an unusable list of hosts without quoting it', () {
      for (final raw in [
        'postgres://app:pw@db1,,db2/main',
        'postgres://app:pw@db1,/main',
        'postgres://app:pw@db1:0/main',
        'postgres://app:pw@db1:70000/main',
        'postgres://app:pw@db1:port/main',
        'postgres://app:pw@db 1/main',
        'postgres://app:pw@[2001:db8::1/main',
        'postgres://app:pw@/main',
        'postgres://app:pw@db/main?target_session_attrs=read-mostly',
      ]) {
        expect(
          () => DatabaseUrl.parse(raw),
          throwsA(
            isA<ConfigurationError>().having(
              (e) => e.message,
              'message',
              allOf(contains('DATABASE_URL'), isNot(contains('pw'))),
            ),
          ),
          reason: raw,
        );
      }
    });

    test('reads the directory of a Unix socket, without TLS', () {
      final url = DatabaseUrl.parse(
        'postgres://app:pw@/main?host=/cloudsql/project:region:db',
      );
      expect(url.endpoints.single.socket, isTrue);
      expect(
        url.endpoints.single.host,
        '/cloudsql/project:region:db/.s.PGSQL.5432',
      );
      expect(url.database, 'main');
      expect(url.encryption, PostgresEncryption.disable);
      expect(url.hosts, '/cloudsql/project:region:db/.s.PGSQL.5432');
      expect(
        DatabaseUrl.parse(
          'postgres://app:pw@%2Fvar%2Frun%2Fpostgresql%2F/main'
          '?port=6432&sslmode=disable',
        ).endpoints.single.host,
        '/var/run/postgresql/.s.PGSQL.6432',
      );
      expect(
        [
          for (final e in DatabaseUrl.parse(
            'postgres://app:pw@/main?host=db1,db2:6000&port=5433',
          ).endpoints)
            (e.host, e.port, e.socket),
        ],
        [('db1', 5433, false), ('db2', 6000, false)],
      );
    });

    test('refuses a socket with TLS or beside a network host', () {
      for (final raw in [
        'postgres://app:pw@/main?host=/cloudsql/x&sslmode=verify-full',
        'postgres://app:pw@/main?host=/cloudsql/x&sslmode=require',
        'postgres://app:pw@/main?host=/cloudsql/x,db2',
        'postgres://app:pw@db1/main?host=/cloudsql/x',
        'postgres://app:pw@/main?host=',
        'postgres://app:pw@%zz/main',
        'postgres://app:pw@/main?host=/cloudsql/x&port=0',
      ]) {
        expect(
          () => DatabaseUrl.parse(raw),
          throwsA(
            isA<ConfigurationError>().having(
              (e) => e.message,
              'message',
              allOf(contains('DATABASE_URL'), isNot(contains('pw'))),
            ),
          ),
          reason: raw,
        );
      }
      expect(
        () => DatabaseUrl.parse(
          'postgres://app:pw@/main?host=/cloudsql/x',
          certificateAuthority: _testAuthority,
        ),
        throwsA(
          isA<ConfigurationError>().having(
            (e) => e.message,
            'message',
            contains('DATABASE_CA_CERT'),
          ),
        ),
      );
    });

    test('names the variable the refused address comes from', () {
      for (final raw in [
        'postgres://app:pw@db/main?sslmode=prefer',
        'postgres://app:pw@db/main?pool=1',
        'postgres://app:pw@db/main?query_timeout_ms=1',
      ]) {
        expect(
          () => DatabaseUrl.parse(raw, variable: 'DATABASE_READ_URL'),
          throwsA(
            isA<ConfigurationError>().having(
              (e) => e.message,
              'message',
              allOf(
                contains('DATABASE_READ_URL'),
                isNot(contains('DATABASE_URL')),
              ),
            ),
          ),
          reason: raw,
        );
      }
    });
  });

  group('certificate authority', () {
    test('trusts only the given authority, with verify-full', () {
      final url = DatabaseUrl.parse(
        'postgres://u:p@db.example.com/app',
        certificateAuthority: _testAuthority,
      );
      expect(url.certificateAuthority, _testAuthority);
      expect(
        DatabaseUrl.parse(
          'postgres://u:p@db.example.com/app',
        ).certificateAuthority,
        isNull,
      );
    });

    test(
      'refuses an authority with another sslmode, or text that is not a certificate',
      () {
        expect(
          () => DatabaseUrl.parse(
            'postgres://u:p@db.example.com/app?sslmode=require',
            certificateAuthority: _testAuthority,
          ),
          throwsA(
            isA<ConfigurationError>().having(
              (e) => e.message,
              'message',
              contains('DATABASE_CA_CERT'),
            ),
          ),
        );
        expect(
          () => DatabaseUrl.parse(
            'postgres://u:p@db.example.com/app',
            certificateAuthority: 'not a certificate',
          ),
          throwsA(
            isA<ConfigurationError>().having(
              (e) => e.message,
              'message',
              contains('DATABASE_CA_CERT'),
            ),
          ),
        );
      },
    );
  });
}
