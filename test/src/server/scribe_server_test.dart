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

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:meta/meta.dart';
import 'package:test/test.dart';

import '../support/bucket_environment.dart' show createS3Buckets, s3TestUrl;
import '../support/clients.dart';
import '../support/mail_environment.dart' show smtpTestUrl;

String _required(String name) => Platform.environment[name] ?? (throw StateError('$name is not set'));

Future<int> _freePort() async {
  final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = socket.port;
  await socket.close();
  return port;
}

final class _Started {
  _Started(this.process, this.port, this.output);

  final Process process;
  final int port;
  final StringBuffer output;

  Future<Map<String, Object?>> state() => read('/state');

  Future<Map<String, Object?>> database() => read('/database');

  Future<Map<String, Object?>> read(String path) async {
    final client = HttpClient();
    try {
      final request = await client.get('127.0.0.1', port, path);
      final response = await request.close();
      return jsonDecode(await utf8.decodeStream(response)) as Map<String, Object?>;
    } finally {
      client.close(force: true);
    }
  }

  Future<int> isolateOf(String path) async {
    final client = HttpClient();
    try {
      final request = await client.get('127.0.0.1', port, path);
      request.persistentConnection = false;
      final response = await request.close();
      expect(response.statusCode, 200, reason: path);
      return jsonDecode(await utf8.decodeStream(response)) as int;
    } finally {
      client.close(force: true);
    }
  }

  Future<int> statusOf(String path) async {
    final client = HttpClient();
    try {
      final request = await client.get('127.0.0.1', port, path);
      request.headers.host = 'localhost';
      final response = await request.close();
      await response.drain<void>();
      return response.statusCode;
    } finally {
      client.close(force: true);
    }
  }

  Future<_Fetched> fetch(
    String path, {
    Map<String, String> headers = const {},
  }) async {
    final client = HttpClient();
    try {
      final request = await client.get('127.0.0.1', port, path);
      headers.forEach(request.headers.set);
      final response = await request.close();
      return _Fetched(response.statusCode, await utf8.decodeStream(response));
    } finally {
      client.close(force: true);
    }
  }

  Future<int> stop() {
    process.kill();
    return process.exitCode;
  }
}

Future<Process> _launch(
  Map<String, String> variables, {
  required int port,
  bool declaresQueue = false,
  bool declaresRole = false,
  String? migrationOwner,
}) {
  return Process.start(
    Platform.resolvedExecutable,
    [
      'run',
      'test/src/support/project_server.dart',
      if (declaresQueue) '--queue',
      if (declaresRole) '--role',
      if (migrationOwner != null) ...['--migrate', migrationOwner],
    ],
    includeParentEnvironment: false,
    environment: {
      'HOME': ?Platform.environment['HOME'],
      'PUB_CACHE': ?Platform.environment['PUB_CACHE'],
      'PATH': ?Platform.environment['PATH'],
      'PORT': '$port',
      'VALKEY_URL': _required('VALKEY_TEST_URL'),
      'DATABASE_URL': _required('DATABASE_TEST_URL'),
      ...variables,
    },
  );
}

Future<_Started> _start(
  Map<String, String> variables, {
  bool declaresQueue = false,
  bool declaresRole = false,
  String? migrationOwner,
}) async {
  final port = await _freePort();
  final process = await _launch(
    variables,
    declaresQueue: declaresQueue,
    declaresRole: declaresRole,
    migrationOwner: migrationOwner,
    port: port,
  );
  addTearDown(process.kill);
  final output = StringBuffer();
  final listening = Completer<void>();
  process.stdout.transform(utf8.decoder).listen((chunk) {
    output.write(chunk);
    if (!listening.isCompleted && output.toString().contains('Running on')) {
      listening.complete();
    }
  });
  process.stderr.transform(utf8.decoder).listen(output.write);
  unawaited(
    process.exitCode.then((code) {
      if (!listening.isCompleted) {
        listening.completeError(
          StateError('the server exited with $code:\n$output'),
        );
      }
    }),
  );
  await listening.future;
  return _Started(process, port, output);
}

/// The exit code of a server that refused to start, and what it wrote.
final class _Refusal {
  const _Refusal(this.code, {required this.output});

  final int code;

  final String output;
}

/// The status and the body of an answer of a started server.
@immutable
final class _Fetched {
  const _Fetched(this.status, this.body);

  final int status;

  final String body;

  @override
  bool operator ==(Object other) => other is _Fetched && other.status == status && other.body == body;

  @override
  int get hashCode => Object.hash(status, body);

  @override
  String toString() => '$status $body';
}

Future<_Refusal> _refusal(
  Map<String, String> variables, {
  bool declaresQueue = false,
  bool declaresRole = false,
}) async {
  final process = await _launch(
    variables,
    declaresQueue: declaresQueue,
    declaresRole: declaresRole,
    port: await _freePort(),
  );
  addTearDown(process.kill);
  final output = StringBuffer();
  final stdoutDone = process.stdout.transform(utf8.decoder).forEach(output.write);
  final stderrDone = process.stderr.transform(utf8.decoder).forEach(output.write);
  final code = await process.exitCode.timeout(const Duration(minutes: 1));
  await Future.wait([stdoutDone, stderrDone]);
  return _Refusal(code, output: output.toString());
}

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

const _encryptionKey = 'k1:B0kv1BmjvnUiE3T0ezpcRuSgJ3mRYzjm0CIpkMh8KDY=';

const _searchKey = 'Ft6NEK5vGqFAAXX1mkrzQdpe1E7SQs6lpLRo9XhvGls=';

String _databaseUrl({String sslMode = 'disable', String extra = ''}) => _required(
  'DATABASE_TEST_URL',
).replaceFirst('sslmode=disable', 'sslmode=$sslMode$extra');

const _slow = Timeout(Duration(minutes: 2));

const _metricsToken = 'a-metrics-token-of-thirty-two-chars';

const _system = System.trusted('tests');

void main() {
  setUpAll(createS3Buckets);

  group('ScribeServer.run', () {
    test('opens no queue, no mail and no storage when none is set', () async {
      final server = await _start(const {});

      expect(await server.state(), {'bucket': false, 'queues': <Object?>[]});
      expect(await server.stop(), 0, reason: '${server.output}');
    }, timeout: _slow);

    test('opens no queue on QUEUE_URL alone', () async {
      final server = await _start({'QUEUE_URL': _required('VALKEY_TEST_URL')});

      expect(await server.state(), {'bucket': false, 'queues': <Object?>[]});
      expect(await server.stop(), 0, reason: '${server.output}');
    }, timeout: _slow);

    test('opens the mail on MAIL_URL, with its queue', () async {
      final server = await _start({
        'MAIL_URL': smtpTestUrl(),
        'MAIL_FROM': 'Scribe <no-reply@example.com>',
        'QUEUE_URL': _required('VALKEY_TEST_URL'),
        'DATABASE_ENCRYPTION_KEYS': _encryptionKey,
      });

      expect((await server.state())['queues'], ['mail']);
      expect(await server.stop(), 0, reason: '${server.output}');
    }, timeout: _slow);

    test('opens the SMS on SMS_URL, with its queue', () async {
      final server = await _start({
        'SMS_URL': 'brevo://xkeysib-test@?sender=Scribe',
        'QUEUE_URL': _required('VALKEY_TEST_URL'),
        'DATABASE_ENCRYPTION_KEYS': _encryptionKey,
      });

      expect((await server.state())['queues'], ['sms']);
      expect(await server.stop(), 0, reason: '${server.output}');
    }, timeout: _slow);

    test('refuses to start with an SMS_URL it cannot read', () async {
      final refusal = await _refusal({
        'SMS_URL': 'brevo://xkeysib-test@',
        'QUEUE_URL': _required('VALKEY_TEST_URL'),
        'DATABASE_ENCRYPTION_KEYS': _encryptionKey,
      });
      final code = refusal.code;
      final output = refusal.output;

      expect(code, isNot(0));
      expect(output, contains('SMS_URL'));
      expect(output, isNot(contains('xkeysib-test')));
    }, timeout: _slow);

    test('opens a queue of the project', () async {
      final server = await _start({
        'QUEUE_URL': _required('VALKEY_TEST_URL'),
      }, declaresQueue: true);

      expect((await server.state())['queues'], ['ping']);
      expect(await server.stop(), 0, reason: '${server.output}');
    }, timeout: _slow);

    test('opens the storage on BUCKET_URL', () async {
      final server = await _start({'BUCKET_URL': s3TestUrl()});

      expect(await server.state(), {'bucket': true, 'queues': <Object?>[]});
      expect(await server.stop(), 0, reason: '${server.output}');
    }, timeout: _slow);

    test('reconciles the storage on a cron kept in Postgres, and caches under '
        'the prefix of VALKEY_URL', () async {
      final server = await _start({
        'BUCKET_URL': s3TestUrl(),
        'VALKEY_URL': '${_required('VALKEY_TEST_URL')}?prefix=wired-',
      });

      expect(await server.read('/wiring'), {
        'reconciles': true,
        'durableCrons': true,
        'cachePrefix': 'wired-',
      });
      expect(await server.stop(), 0, reason: '${server.output}');
    }, timeout: _slow);

    test('opens no cron without a storage, a role or a cron of the '
        'project', () async {
      final server = await _start(const {});

      expect((await server.read('/wiring'))['reconciles'], isFalse);
      expect(await server.stop(), 0, reason: '${server.output}');
    }, timeout: _slow);

    test('refuses to start with MAIL_URL and no QUEUE_URL', () async {
      final refusal = await _refusal({
        'MAIL_URL': smtpTestUrl(),
        'MAIL_FROM': 'Scribe <no-reply@example.com>',
        'DATABASE_ENCRYPTION_KEYS': _encryptionKey,
      });
      final code = refusal.code;
      final output = refusal.output;

      expect(code, isNot(0));
      expect(output, contains('QUEUE_URL'));
      expect(output, isNot(contains('Running on')));
    }, timeout: _slow);

    test(
      'refuses to start with MAIL_URL and no DATABASE_ENCRYPTION_KEYS',
      () async {
        final refusal = await _refusal({
          'MAIL_URL': smtpTestUrl(),
          'MAIL_FROM': 'Scribe <no-reply@example.com>',
          'QUEUE_URL': _required('VALKEY_TEST_URL'),
        });
        final code = refusal.code;
        final output = refusal.output;

        expect(code, isNot(0));
        expect(output, contains('DATABASE_ENCRYPTION_KEYS'));
        expect(output, isNot(contains('Running on')));
      },
      timeout: _slow,
    );

    test(
      'refuses to start with a queue of the project and no QUEUE_URL',
      () async {
        final refusal = await _refusal(const {}, declaresQueue: true);
        final code = refusal.code;
        final output = refusal.output;

        expect(code, isNot(0));
        expect(output, contains('QUEUE_URL'));
        expect(output, isNot(contains('Running on')));
      },
      timeout: _slow,
    );

    test('refuses to start with ISOLATES out of 1 to 64', () async {
      final refusal = await _refusal({'ISOLATES': '0'});
      final code = refusal.code;
      final output = refusal.output;

      expect(code, isNot(0));
      expect(output, contains('ISOLATES'));
      expect(output, isNot(contains('Running on')));
    }, timeout: _slow);

    test(
      'opens auth with its sweep and its authentication for a role',
      () async {
        final server = await _start(const {
          'SESSION_SECRET': 'a-session-secret-of-at-least-32-characters',
          'TOKEN_SECRET': 'a-token-secret-of-at-least-32-characters!!',
        }, declaresRole: true);

        final client = HttpClient();
        try {
          final open = await (await client.get(
            '127.0.0.1',
            server.port,
            '/auth',
          )).close();
          expect(jsonDecode(await utf8.decodeStream(open)), {
            'sweep': true,
            'caller': null,
          });
          final forged = await client.get('127.0.0.1', server.port, '/auth');
          forged.headers.set('authorization', 'Bearer forged');
          final refused = await forged.close();
          await refused.drain<void>();
          expect(refused.statusCode, 401);
        } finally {
          client.close(force: true);
        }
        expect(await server.stop(), 0, reason: '${server.output}');
      },
      timeout: _slow,
    );

    test(
      'registers the migrations of the project after the tables of auth',
      () async {
        final owner = 'after_auth_${DateTime.now().microsecondsSinceEpoch}';
        await Postgres.open(_required('DATABASE_TEST_URL'));
        addTearDown(() async {
          await Postgres.unscopedSql(_system, 'DROP TABLE IF EXISTS "$owner"');
          await Postgres.unscopedSql(
            _system,
            r'DELETE FROM __migrations__ WHERE owner = $1',
            [owner],
          );
          await Postgres.close();
        });

        final server = await _start(
          const {
            'SESSION_SECRET': 'a-session-secret-of-at-least-32-characters',
            'TOKEN_SECRET': 'a-token-secret-of-at-least-32-characters!!',
          },
          declaresRole: true,
          migrationOwner: owner,
        );

        expect(
          (await server.read('/migrations'))['ownersBeforeProject'],
          contains('auth'),
          reason: 'a migration of the project may reference __accounts__',
        );
        expect(await server.stop(), 0, reason: '${server.output}');
      },
      timeout: _slow,
    );

    test('reads no variable of auth without a role', () async {
      final server = await _start(const {});

      final client = HttpClient();
      try {
        final request = await client.get('127.0.0.1', server.port, '/auth');
        request.headers.set('authorization', 'Bearer forged');
        final response = await request.close();
        expect(jsonDecode(await utf8.decodeStream(response)), {
          'sweep': false,
          'caller': null,
        });
      } finally {
        client.close(force: true);
      }
      expect(await server.stop(), 0, reason: '${server.output}');
    }, timeout: _slow);

    test('refuses to start with a role and no SESSION_SECRET', () async {
      final refusal = await _refusal(const {}, declaresRole: true);
      final code = refusal.code;
      final output = refusal.output;

      expect(code, isNot(0));
      expect(output, contains('SESSION_SECRET'));
      expect(output, isNot(contains('Running on')));
    }, timeout: _slow);

    test('refuses to start with MAIL_URL and no MAIL_FROM', () async {
      final refusal = await _refusal({
        'MAIL_URL': smtpTestUrl(),
        'QUEUE_URL': _required('VALKEY_TEST_URL'),
      });
      final code = refusal.code;
      final output = refusal.output;

      expect(code, isNot(0));
      expect(output, contains('MAIL_FROM'));
      expect(output, isNot(contains('Running on')));
    }, timeout: _slow);
  });

  group('ScribeServer.run reads the settings of its services', () {
    test(
      'writes JSON lines at info without LOG_LEVEL and LOG_FORMAT',
      () async {
        final server = await _start(const {});

        expect(await server.stop(), 0, reason: '${server.output}');
        expect(server.output.toString(), contains('"scope":"database"'));
      },
      timeout: _slow,
    );

    test('writes its first line in the format of LOG_FORMAT', () async {
      final server = await _start(const {'LOG_FORMAT': 'text'});

      expect(await server.stop(), 0, reason: '${server.output}');
      expect(server.output.toString(), contains('INFO [database] opened'));
      expect(server.output.toString(), isNot(contains('"severity"')));
    }, timeout: _slow);

    test('writes no line under the level of LOG_LEVEL', () async {
      final server = await _start(const {'LOG_LEVEL': 'warning'});

      expect(await server.stop(), 0, reason: '${server.output}');
      expect(server.output.toString(), isNot(contains('"severity":"INFO"')));
    }, timeout: _slow);

    test('refuses to start with a LOG_LEVEL or a LOG_FORMAT it does not '
        'know', () async {
      final level = await _refusal(const {
        'LOG_LEVEL': 'loudest',
      });
      final levelCode = level.code;
      final levelOutput = level.output;
      final format = await _refusal(const {
        'LOG_FORMAT': 'xml',
      });
      final formatCode = format.code;
      final formatOutput = format.output;

      expect(levelCode, isNot(0));
      expect(levelOutput, contains('LOG_LEVEL'));
      expect(levelOutput, isNot(contains('Running on')));
      expect(formatCode, isNot(0));
      expect(formatOutput, contains('LOG_FORMAT'));
      expect(formatOutput, isNot(contains('Running on')));
    }, timeout: _slow);

    test('trusts VALKEY_CA_CERT only on a valkeys:// address', () async {
      final refusal = await _refusal(const {
        'VALKEY_CA_CERT': _testAuthority,
      });
      final code = refusal.code;
      final output = refusal.output;

      expect(code, isNot(0));
      expect(output, contains('VALKEY_CA_CERT'));
      expect(output, isNot(contains('Running on')));
    }, timeout: _slow);

    test('refuses a VALKEY_CA_CERT that is not a PEM certificate', () async {
      final refusal = await _refusal({
        'VALKEY_URL': _required(
          'VALKEY_TEST_URL',
        ).replaceFirst('valkey://', 'valkeys://'),
        'VALKEY_CA_CERT': 'not-a-certificate-7f3a',
      });
      final code = refusal.code;
      final output = refusal.output;

      expect(code, isNot(0));
      expect(output, contains('VALKEY_CA_CERT'));
      expect(output, isNot(contains('not-a-certificate-7f3a')));
      expect(output, isNot(contains('Running on')));
    }, timeout: _slow);

    test('trusts DATABASE_CA_CERT only with sslmode=verify-full', () async {
      final refusal = await _refusal(const {
        'DATABASE_CA_CERT': _testAuthority,
      });
      final code = refusal.code;
      final output = refusal.output;

      expect(code, isNot(0));
      expect(output, contains('DATABASE_CA_CERT'));
      expect(output, isNot(contains('Running on')));
    }, timeout: _slow);

    test('refuses a DATABASE_CA_CERT that is not a PEM certificate', () async {
      final refusal = await _refusal({
        'DATABASE_URL': _databaseUrl(sslMode: 'verify-full'),
        'DATABASE_CA_CERT': 'not-a-certificate-7f3a',
      });
      final code = refusal.code;
      final output = refusal.output;

      expect(code, isNot(0));
      expect(output, contains('DATABASE_CA_CERT'));
      expect(output, isNot(contains('not-a-certificate-7f3a')));
      expect(output, isNot(contains('Running on')));
    }, timeout: _slow);

    test('reads no replica and no key when none is set', () async {
      final server = await _start(const {});

      expect(await server.database(), {
        'replica': 'backend',
        'encryption': false,
        'search': false,
      });
      expect(await server.stop(), 0, reason: '${server.output}');
    }, timeout: _slow);

    test('reads from the replica of DATABASE_READ_URL and with the keys of '
        'DATABASE_ENCRYPTION_KEYS and DATABASE_SEARCH_KEY', () async {
      final server = await _start({
        'DATABASE_READ_URL': _databaseUrl(),
        'DATABASE_ENCRYPTION_KEYS': _encryptionKey,
        'DATABASE_SEARCH_KEY': _searchKey,
      });

      expect(await server.database(), {
        'replica': 'backend-replica',
        'encryption': true,
        'search': true,
      });
      expect(await server.stop(), 0, reason: '${server.output}');
    }, timeout: _slow);

    test(
      'refuses a DATABASE_READ_URL that is not a Postgres address',
      () async {
        final refusal = await _refusal(const {
          'DATABASE_READ_URL': 'mysql://reader:hunter2@127.0.0.1/main',
        });
        final code = refusal.code;
        final output = refusal.output;

        expect(code, isNot(0));
        expect(output, contains('DATABASE_READ_URL'));
        expect(output, isNot(contains('hunter2')));
        expect(output, isNot(contains('Running on')));
      },
      timeout: _slow,
    );

    test('refuses a DATABASE_ENCRYPTION_KEYS whose key is not 32 bytes, '
        'without quoting it', () async {
      final refusal = await _refusal(const {
        'DATABASE_ENCRYPTION_KEYS': 'k1:c2hvcnQta2V5LTlkMmI=',
      });
      final code = refusal.code;
      final output = refusal.output;

      expect(code, isNot(0));
      expect(output, contains('DATABASE_ENCRYPTION_KEYS'));
      expect(output, isNot(contains('c2hvcnQta2V5LTlkMmI')));
      expect(output, isNot(contains('Running on')));
    }, timeout: _slow);

    test('refuses a DATABASE_SEARCH_KEY that is not 32 bytes, without '
        'quoting it', () async {
      final refusal = await _refusal(const {
        'DATABASE_SEARCH_KEY': 'c2hvcnQta2V5LTlkMmI=',
      });
      final code = refusal.code;
      final output = refusal.output;

      expect(code, isNot(0));
      expect(output, contains('DATABASE_SEARCH_KEY'));
      expect(output, isNot(contains('c2hvcnQta2V5LTlkMmI')));
      expect(output, isNot(contains('Running on')));
    }, timeout: _slow);

    test('migrates through DATABASE_DIRECT_URL behind a pooler in '
        'transaction mode', () async {
      final server = await _start({
        'DATABASE_URL': _databaseUrl(extra: '&pooler=transaction'),
        'DATABASE_DIRECT_URL': _databaseUrl(),
      });

      expect((await server.database())['replica'], 'backend');
      expect(await server.stop(), 0, reason: '${server.output}');
    }, timeout: _slow);

    test(
      'refuses a pooler in transaction mode without DATABASE_DIRECT_URL',
      () async {
        final refusal = await _refusal({
          'DATABASE_URL': _databaseUrl(extra: '&pooler=transaction'),
        });
        final code = refusal.code;
        final output = refusal.output;

        expect(code, isNot(0));
        expect(output, contains('DATABASE_DIRECT_URL'));
        expect(output, isNot(contains('Running on')));
      },
      timeout: _slow,
    );

    test('refuses a DATABASE_DIRECT_URL that names a pooler too', () async {
      final refusal = await _refusal({
        'DATABASE_URL': _databaseUrl(extra: '&pooler=transaction'),
        'DATABASE_DIRECT_URL': _databaseUrl(extra: '&pooler=transaction'),
      });
      final code = refusal.code;
      final output = refusal.output;

      expect(code, isNot(0));
      expect(output, contains('DATABASE_DIRECT_URL'));
      expect(output, isNot(contains('Running on')));
    }, timeout: _slow);
  });

  group('ProductionMode on several isolates', () {
    test('answers from every isolate on one port', () async {
      final server = await _start({'ISOLATES': '4'});

      final isolates = {
        ...await Future.wait([
          for (var request = 0; request < 200; request++) server.isolateOf('/isolate'),
        ]),
      };

      expect(isolates, hasLength(4));
      expect(server.output.toString(), contains('"isolates":4'));
      expect(await server.stop(), 0, reason: '${server.output}');
    }, timeout: _slow);

    test('answers the health probes before any route', () async {
      final server = await _start({'ISOLATES': '2'});

      expect(await server.fetch('/_health/live'), const _Fetched(200, '{"status":"live"}'));
      expect(await server.fetch('/_health/ready'), const _Fetched(200, '{"status":"ready"}'));
      expect((await server.fetch('/_health/deep')).status, 404);
      expect(await server.stop(), 0, reason: '${server.output}');
    }, timeout: _slow);

    test('lets go at once of a probe or a scrape that announces a body it '
        'does not send', () async {
      final server = await _start({'ISOLATES': '1'});

      for (final path in ['/_health/live', '/_health/ready', '/_metrics']) {
        final watch = Stopwatch()..start();
        final socket = await Socket.connect('127.0.0.1', server.port);
        socket.write(
          'POST $path HTTP/1.1\r\nHost: localhost\r\n'
          'Content-Length: 100\r\n\r\nx',
        );
        final answer = await utf8.decodeStream(socket).timeout(const Duration(seconds: 20), onTimeout: () => '');
        socket.destroy();

        expect(answer, startsWith('HTTP/1.1 4'), reason: path);
        expect(
          watch.elapsed,
          lessThan(const Duration(seconds: 3)),
          reason: path,
        );
      }
      expect(await server.stop(), 0, reason: '${server.output}');
    }, timeout: _slow);

    test('answers the metrics of every isolate, by route pattern, to the '
        'bearer of METRICS_TOKEN only', () async {
      final server = await _start({
        'ISOLATES': '4',
        'METRICS_TOKEN': _metricsToken,
      });
      final isolates = {
        ...await Future.wait([
          for (var request = 0; request < 40; request++) server.isolateOf('/todos'),
        ]),
      };

      final scrape = await server.fetch(
        '/_metrics',
        headers: {'authorization': 'Bearer $_metricsToken'},
      );

      expect(isolates.length, greaterThan(1));
      expect(scrape.status, 200);
      expect(
        scrape.body,
        contains(
          'scribe_http_requests_total{method="GET",route="/<name>",'
          'status="2xx"} 40',
        ),
      );
      expect(scrape.body, isNot(contains('/_health')));
      expect((await server.fetch('/_metrics')).status, 404);
      expect(await server.stop(), 0, reason: '${server.output}');
    }, timeout: _slow);

    test('serves the routes behind CORS and the security headers, and the '
        'probes without them', () async {
      final server = await _start({
        'ISOLATES': '1',
        'CORS_ORIGINS': 'https://app.example.com',
      });
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      Future<HttpClientResponse> preflight(String origin) async {
        final request = await client.open(
          'OPTIONS',
          '127.0.0.1',
          server.port,
          '/todos',
        );
        request.headers
          ..set('origin', origin)
          ..set('access-control-request-method', 'GET');
        final response = await request.close();
        await response.drain<void>();
        return response;
      }

      final route = await client.get('127.0.0.1', server.port, '/todos');
      route.headers.set('origin', 'https://app.example.com');
      final routed = await route.close();
      await routed.drain<void>();
      final probe = await (await client.get(
        '127.0.0.1',
        server.port,
        '/_health/live',
      )).close();
      await probe.drain<void>();
      final allowed = await preflight('https://app.example.com');
      final foreign = await preflight('https://evil.example.com');

      expect(routed.statusCode, 200);
      expect(
        routed.headers.value('content-security-policy'),
        "default-src 'none'; frame-ancestors 'none'; base-uri 'none'; "
        "form-action 'none'",
      );
      expect(
        routed.headers.value('access-control-allow-origin'),
        'https://app.example.com',
      );
      expect(probe.headers.value('content-security-policy'), isNull);
      expect(allowed.statusCode, 204);
      expect(foreign.statusCode, 403);
      expect(await server.stop(), 0, reason: '${server.output}');
    }, timeout: _slow);

    test('refuses to start with MAX_CONCURRENT_REQUESTS out of 1 to 65536 or '
        'a CORS_ORIGINS that is not an origin', () async {
      final cap = await _refusal(const {
        'MAX_CONCURRENT_REQUESTS': '0',
      });
      final capCode = cap.code;
      final capOutput = cap.output;
      final cors = await _refusal(const {
        'CORS_ORIGINS': '*',
      });
      final corsCode = cors.code;
      final corsOutput = cors.output;

      expect(capCode, isNot(0));
      expect(capOutput, contains('MAX_CONCURRENT_REQUESTS'));
      expect(capOutput, isNot(contains('Running on')));
      expect(corsCode, isNot(0));
      expect(corsOutput, contains('CORS_ORIGINS'));
      expect(corsOutput, isNot(contains('Running on')));
    }, timeout: _slow);

    test('refuses to start with a METRICS_TOKEN under 32 characters, without '
        'quoting it', () async {
      final refusal = await _refusal(const {
        'METRICS_TOKEN': 'short-token-4b1e',
      });
      final code = refusal.code;
      final output = refusal.output;

      expect(code, isNot(0));
      expect(output, contains('METRICS_TOKEN'));
      expect(output, isNot(contains('short-token-4b1e')));
      expect(output, isNot(contains('Running on')));
    }, timeout: _slow);

    test('never lets a route answer the path of alchemy', () async {
      final server = await _start({'ISOLATES': '1'});

      expect(await server.statusOf('/todos'), 200);
      expect(await server.statusOf('/_alchemy'), 404);
      expect(await server.statusOf('/_alchemy/'), 404);
      expect(await server.stop(), 0, reason: '${server.output}');
    }, timeout: _slow);

    test(
      'answers a path no route serves and a method a route does not with the '
      'JSON of the engine',
      () async {
        final server = await _start({'ISOLATES': '1'});
        final client = HttpClient();
        addTearDown(() => client.close(force: true));
        final post = await (await client.post(
          '127.0.0.1',
          server.port,
          '/isolate',
        )).close();

        expect(
          await server.fetch('/a/b'),
          const _Fetched(
            404,
            '{"error":{"kind":"missing","message":"Route not found."}}',
          ),
        );
        expect(post.statusCode, 405);
        expect(post.headers.value('allow'), 'GET, HEAD');
        expect(
          await utf8.decodeStream(post),
          '{"error":{"kind":"methodNotAllowed",'
          '"message":"This route does not answer this method."}}',
        );
        expect(await server.stop(), 0, reason: '${server.output}');
      },
      timeout: _slow,
    );

    test('serves on one isolate with ISOLATES=1', () async {
      final server = await _start({'ISOLATES': '1'});

      final isolates = {
        for (var request = 0; request < 20; request++) await server.isolateOf('/isolate'),
      };

      expect(isolates, hasLength(1));
      expect(await server.stop(), 0, reason: '${server.output}');
    }, timeout: _slow);

    test('finishes the requests in flight on every isolate, then exits 0 on '
        'SIGTERM', () async {
      final server = await _start({'ISOLATES': '3'});
      final requests = [
        for (var request = 0; request < 24; request++) server.isolateOf('/slow'),
      ];
      await Future<void>.delayed(const Duration(milliseconds: 300));

      final exitCode = server.stop();

      expect((await Future.wait(requests)).toSet(), hasLength(greaterThan(1)));
      expect(await exitCode, 0, reason: '${server.output}');
    }, timeout: _slow);

    test('migrates once, from the first isolate', () async {
      final owner = 'isolates_${DateTime.now().microsecondsSinceEpoch}';
      await Postgres.open(_required('DATABASE_TEST_URL'));
      addTearDown(() async {
        await Postgres.unscopedSql(_system, 'DROP TABLE IF EXISTS "$owner"');
        await Postgres.unscopedSql(
          _system,
          r'DELETE FROM __migrations__ WHERE owner = $1',
          [owner],
        );
        await Postgres.close();
      });

      final server = await _start({'ISOLATES': '4'}, migrationOwner: owner);
      expect(await server.stop(), 0, reason: '${server.output}');

      final applied = const LineSplitter()
          .convert(server.output.toString())
          .where(
            (line) => line.contains('applying migration') && line.contains(owner),
          );
      expect(applied, hasLength(1), reason: '${server.output}');
      final runs = await Postgres.unscopedSql(
        _system,
        'SELECT count(*) AS n FROM "$owner"',
      );
      expect(
        runs.single.get(const Column<int>('n')),
        1,
        reason: '${server.output}',
      );
    }, timeout: _slow);
  });
}
