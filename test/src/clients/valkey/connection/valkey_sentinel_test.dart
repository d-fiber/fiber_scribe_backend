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
import 'dart:io';

import 'package:scribe/src/clients/valkey/connection/valkey_url.dart';
import 'package:scribe/src/clients/valkey/pubsub/valkey_subscriber.dart';
import 'package:test/test.dart';

import '../../../support/clients.dart';
import '../fake_valkey.dart';

Uri get _valkey => Uri.parse(
  Platform.environment['VALKEY_TEST_URL'] ??
      (throw StateError('VALKEY_TEST_URL is not set')),
);

String get _password => _valkey.userInfo.substring(
  _valkey.userInfo.indexOf(':') + 1,
);

String get _database =>
    _valkey.pathSegments.where((s) => s.isNotEmpty).firstOrNull ?? '0';

List<Object?> _master(String host, int port) => [host, '$port'];

Future<FakeValkey> _sentinel(Object? Function() master) => FakeValkey.start(
  (command) => switch (command) {
    ['AUTH', ...] => 'OK',
    ['SENTINEL', 'get-master-addr-by-name', 'main'] => master(),
    _ => const FakeError('ERR unknown command'),
  },
);

String _sentinelUrl(List<int> ports, {String extra = ''}) =>
    'valkey+sentinel://:$_password@'
    '${ports.map((port) => '127.0.0.1:$port').join(',')}'
    '/$_database?master=main&connect_timeout_ms=500$extra';

ValkeyClient _client(String url) {
  final client = ValkeyClient(ValkeyUrl.parse(url));
  addTearDown(client.close);
  return client;
}

Future<FakeValkey> _fakeMaster({required Object? Function() onSet}) =>
    FakeValkey.start(
      (command) => switch (command) {
        ['AUTH', ...] || ['SELECT', _] => 'OK',
        ['ROLE'] => ['master', 0, <Object?>[]],
        ['SET', ...] => onSet(),
        _ => const FakeError('ERR unknown command'),
      },
    );

final class _Proxy {
  _Proxy._(this._server) {
    _server.listen(_accept);
  }

  static Future<_Proxy> open() async {
    final proxy = _Proxy._(
      await ServerSocket.bind(InternetAddress.loopbackIPv4, 0),
    );
    addTearDown(proxy._close);
    return proxy;
  }

  final ServerSocket _server;
  final Set<Socket> _sockets = {};
  bool demoted = false;
  int accepted = 0;

  int get port => _server.port;

  Future<void> _accept(Socket client) async {
    if (demoted) {
      client.destroy();
      return;
    }
    accepted++;
    final upstream = await Socket.connect(_valkey.host, _valkey.port);
    _sockets
      ..add(client)
      ..add(upstream);
    unawaited(client.cast<List<int>>().pipe(upstream).catchError((_) {}));
    unawaited(upstream.cast<List<int>>().pipe(client).catchError((_) {}));
  }

  void demote() {
    demoted = true;
    for (final socket in _sockets) {
      socket.destroy();
    }
    _sockets.clear();
  }

  Future<void> _close() async {
    demote();
    await _server.close();
  }
}

Future<Object?> _firstAnswer(
  ValkeyClient client,
  List<Object> command,
  List<Object> failures,
) async {
  for (var attempt = 0; attempt < 3; attempt++) {
    try {
      return await client.command(command);
    } on ValkeyUnavailable catch (error) {
      failures.add(error);
    }
  }
  throw StateError('the client did not reach the new master');
}

void main() {
  group('a valkey+sentinel:// client', () {
    test('reaches the master a Sentinel names, with each credential', () async {
      final sentinel = await _sentinel(
        () => _master(_valkey.host, _valkey.port),
      );
      addTearDown(sentinel.close);
      final client = _client(
        _sentinelUrl([sentinel.port], extra: '&sentinel_password=watch&pool=1'),
      );

      await client.command(['SET', 'scribe-test:sentinel', 'reached']);

      expect(await client.command(['GET', 'scribe-test:sentinel']), 'reached');
      expect(sentinel.commands, [
        ['AUTH', 'watch'],
        ['SENTINEL', 'get-master-addr-by-name', 'main'],
      ]);
      await client.command(['DEL', 'scribe-test:sentinel']);
    });

    test(
      'passes over a Sentinel that is down or does not know the master',
      () async {
        final down = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        final downPort = down.port;
        await down.close();
        final unaware = await _sentinel(() => null);
        addTearDown(unaware.close);
        final aware = await _sentinel(
          () => _master(_valkey.host, _valkey.port),
        );
        addTearDown(aware.close);
        final client = _client(
          _sentinelUrl([downPort, unaware.port, aware.port]),
        );

        expect(await client.command(['PING']), 'PONG');
        expect(unaware.commands, isNotEmpty);
      },
    );

    test('fails with the reason when no Sentinel names the master', () async {
      final unaware = await FakeValkey.start((command) => null);
      addTearDown(unaware.close);
      final client = _client(_sentinelUrl([unaware.port]));

      await expectLater(
        client.command(['PING']),
        throwsA(
          isA<ValkeyUnavailable>().having(
            (error) => error.message,
            'message',
            contains('does not know the master'),
          ),
        ),
      );
    });

    test('follows a failover to the master the Sentinels name next', () async {
      final first = await _Proxy.open();
      final second = await _Proxy.open();
      var promoted = first;
      final sentinel = await _sentinel(
        () => _master('127.0.0.1', promoted.port),
      );
      addTearDown(sentinel.close);
      final client = _client('${_sentinelUrl([sentinel.port])}&pool=1');
      expect(await client.command(['PING']), 'PONG');

      promoted = second;
      first.demote();
      final failures = <Object>[];

      expect(await _firstAnswer(client, ['PING'], failures), 'PONG');
      expect(failures, hasLength(lessThanOrEqualTo(1)));
      expect(second.accepted, 1);
    });

    test('leaves a master that answers READONLY', () async {
      final replica = await _fakeMaster(
        onSet: () => const FakeError(
          "READONLY You can't write against a read only replica.",
        ),
      );
      addTearDown(replica.close);
      var named = _master('127.0.0.1', replica.port);
      final sentinel = await _sentinel(() => named);
      addTearDown(sentinel.close);
      final client = _client('${_sentinelUrl([sentinel.port])}&pool=1');

      await expectLater(
        client.command(['SET', 'scribe-test:sentinel', 'x']),
        throwsA(isA<ValkeyCommandFailure>()),
      );
      named = _master(_valkey.host, _valkey.port);

      expect(await client.command(['SET', 'scribe-test:sentinel', 'y']), 'OK');
      expect(replica.accepted, 1);
      await client.command(['DEL', 'scribe-test:sentinel']);
    });

    test('refuses a server the Sentinels name that is not a master', () async {
      final replica = await FakeValkey.start(
        (command) => switch (command) {
          ['ROLE'] => ['slave', '127.0.0.1', 6379, 'connected', 0],
          _ => 'OK',
        },
      );
      addTearDown(replica.close);
      final sentinel = await _sentinel(
        () => _master('127.0.0.1', replica.port),
      );
      addTearDown(sentinel.close);
      final client = _client(_sentinelUrl([sentinel.port]));

      await expectLater(
        client.command(['PING']),
        throwsA(isA<ValkeyUnavailable>()),
      );
    });

    test('follows no Sentinel to a master outside the network', () async {
      final sentinel = await _sentinel(() => _master('203.0.113.7', 6379));
      addTearDown(sentinel.close);
      final client = _client(_sentinelUrl([sentinel.port]));

      await expectLater(
        client.command(['PING']),
        throwsA(
          isA<ValkeyUnavailable>().having(
            (error) => error.message,
            'message',
            contains('named the master 203.0.113.7:6379, outside the network'),
          ),
        ),
      );
    });

    test('subscribes on the master the Sentinels name', () async {
      final sentinel = await _sentinel(
        () => _master(_valkey.host, _valkey.port),
      );
      addTearDown(sentinel.close);
      final received = Completer<String>();
      final subscriber = ValkeySubscriber(
        ValkeyUrl.parse(_sentinelUrl([sentinel.port])),
        'scribe-test:sentinel:*',
        (channel, payload) => received.complete(payload),
      );
      addTearDown(subscriber.close);
      await subscriber.ready;

      await _client(
        _sentinelUrl([sentinel.port]),
      ).command(['PUBLISH', 'scribe-test:sentinel:news', 'hello']);

      expect(
        await received.future.timeout(const Duration(seconds: 5)),
        'hello',
      );
    });
  });
}
