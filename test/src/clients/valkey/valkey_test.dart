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

import 'package:scribe/src/clients/valkey/connection/valkey_url.dart';
import 'package:scribe/src/clients/valkey/pubsub/valkey_subscriber.dart';
import 'package:test/test.dart';
import '../../support/clients.dart';

String get _valkeyUrl =>
    Platform.environment['VALKEY_TEST_URL'] ??
    (throw StateError('VALKEY_TEST_URL is not set'));

ValkeyUrl _onePool() => ValkeyUrl.parse(
  _valkeyUrl.contains('?') ? '$_valkeyUrl&pool=1' : '$_valkeyUrl?pool=1',
);

final class _Gate {
  _Gate(this._server, this._target);

  static Future<_Gate> open() async {
    final target = Uri.parse(_valkeyUrl);
    final gate = _Gate(
      await ServerSocket.bind(InternetAddress.loopbackIPv4, 0),
      target,
    );
    gate._server.listen(gate._accept);
    return gate;
  }

  final ServerSocket _server;
  final Uri _target;
  bool passing = false;

  String get url => _valkeyUrl.replaceFirst(
    '${_target.host}:${_target.port}',
    '127.0.0.1:${_server.port}',
  );

  Future<void> _accept(Socket client) async {
    if (!passing) {
      client.destroy();
      return;
    }
    final upstream = await Socket.connect(_target.host, _target.port);
    unawaited(client.cast<List<int>>().pipe(upstream).catchError((_) {}));
    unawaited(upstream.cast<List<int>>().pipe(client).catchError((_) {}));
  }

  Future<void> close() => _server.close();
}

Future<ServerSocket> _fakeValkey(void Function(Socket client) onConnect) async {
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  server.listen(onConnect);
  addTearDown(server.close);
  return server;
}

void main() {
  group('ValkeyClient', () {
    test('survives Valkey killing its connection mid-write', () async {
      final app = ValkeyClient(_onePool());
      final admin = ValkeyClient(_onePool());
      addTearDown(() async {
        await app.command(['DEL', 'scribe-test:killed']);
        await app.close();
        await admin.close();
      });
      final failures = <Object>[];
      Future<Object?> recording(List<Object> command) => app
          .command(command)
          .then<Object?>((value) => value, onError: failures.add);
      Future<Object?> answered(List<Object> command) async =>
          await recording(command) ?? await app.command(command);
      await admin.command(['PING']);

      for (var round = 0; round < 30; round++) {
        final id = await answered(['CLIENT', 'ID']);
        final kill = admin.command(['CLIENT', 'KILL', 'ID', '$id']);
        final writes = [
          for (var i = 0; i < 50; i++)
            recording(['SET', 'scribe-test:killed', 'x' * 20000]),
        ];
        await kill;
        await Future.wait(writes);
      }

      expect(failures, everyElement(isA<ValkeyUnavailable>()));
      expect(await answered(['PING']), 'PONG');
    });

    test(
      'fails, and never sends again, a command whose connection Valkey '
      'closes before answering',
      () async {
        var received = 0;
        final server = await _fakeValkey((client) {
          var answered = false;
          client
            ..done.ignore()
            ..listen((_) {
              received++;
              if (answered) {
                client.destroy();
                return;
              }
              answered = true;
              client.add(utf8.encode('+PONG\r\n'));
            });
        });
        final client = ValkeyClient(
          ValkeyUrl.parse('valkey://127.0.0.1:${server.port}?pool=1'),
        );
        addTearDown(client.close);

        expect(await client.command(['PING']), 'PONG');
        await expectLater(
          client.command(['INCR', 'counter']),
          throwsA(isA<ValkeyUnavailable>()),
        );
        expect(await client.command(['PING']), 'PONG');
        expect(received, 3, reason: 'the INCR was sent again');
      },
    );
  });

  group('ValkeyClient on one connection', () {
    test(
      'answers each of many commands sent in one turn with its reply',
      () async {
        final client = ValkeyClient(_onePool());
        addTearDown(client.close);

        final replies = await Future.wait([
          for (var index = 0; index < 2000; index++)
            client.command(['ECHO', 'reply-$index']),
        ]);

        expect(replies, [
          for (var index = 0; index < 2000; index++) 'reply-$index',
        ]);
      },
    );
  });

  group('ValkeyClient facing a hostile server', () {
    test(
      'fails the command, not the process, on a length that overflows, and '
      'drops the connection',
      () async {
        var accepted = 0;
        final server = await _fakeValkey((client) {
          accepted++;
          client
            ..done.ignore()
            ..listen(
              (_) => client.add(utf8.encode('\$9223372036854775807\r\nab\r\n')),
            );
        });
        final client = ValkeyClient(
          ValkeyUrl.parse('valkey://127.0.0.1:${server.port}?pool=1'),
        );
        addTearDown(client.close);

        await expectLater(
          client.command(['GET', 'key']),
          throwsA(isA<ValkeyUnavailable>()),
        );
        await expectLater(
          client.command(['GET', 'key']),
          throwsA(isA<ValkeyUnavailable>()),
        );
        expect(accepted, 2, reason: 'the first connection was kept');
      },
    );

    test(
      'drops a connection Valkey writes to while no command waits',
      () async {
        var accepted = 0;
        final server = await _fakeValkey((client) {
          accepted++;
          client
            ..done.ignore()
            ..add(utf8.encode(':1\r\n' * 1000))
            ..listen((_) {});
        });
        final client = ValkeyClient(
          ValkeyUrl.parse('valkey://127.0.0.1:${server.port}?pool=1'),
        );
        addTearDown(client.close);

        await client.command(['PING']).then<void>((_) {}, onError: (_) {});
        await Future<void>.delayed(const Duration(milliseconds: 200));
        await client.command(['PING']).then<void>((_) {}, onError: (_) {});

        expect(
          accepted,
          greaterThanOrEqualTo(2),
          reason: 'the connection that got unasked bytes was kept',
        );
      },
    );
  });

  group('ValkeySubscriber', () {
    test(
      'is ready again once Valkey comes back after a failed start',
      () async {
        final gate = await _Gate.open();
        addTearDown(gate.close);
        final subscriber = ValkeySubscriber(
          ValkeyUrl.parse(gate.url),
          'scribe-test:*',
          (channel, payload) {},
        );
        addTearDown(subscriber.close);

        await expectLater(subscriber.ready, throwsA(isA<ValkeyException>()));
        gate.passing = true;
        final deadline = DateTime.now().add(const Duration(seconds: 5));
        var ready = false;
        while (!ready && DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
          ready = await subscriber.ready.then(
            (_) => true,
            onError: (_) => false,
          );
        }

        expect(ready, isTrue);
      },
    );

    test('is not ready once closed', () async {
      final subscriber = ValkeySubscriber(
        _onePool(),
        'scribe-test:*',
        (channel, payload) {},
      );
      await subscriber.ready;

      await subscriber.close();

      await expectLater(subscriber.ready, throwsA(isA<ValkeyException>()));
    });
  });
}
