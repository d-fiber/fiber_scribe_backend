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

import 'package:scribe/src/clients/valkey/cluster/key_slot.dart';
import 'package:scribe/src/clients/valkey/cluster/valkey_cluster.dart';
import 'package:scribe/src/clients/valkey/connection/valkey_url.dart';
import 'package:scribe/src/clients/valkey/pubsub/valkey_subscriber.dart';
import 'package:test/test.dart';

import '../../../support/clients.dart';
import '../fake_valkey.dart';

const _half = slotCount ~/ 2;

final class _Node {
  _Node._(this.fake);

  static Future<_Node> start(
    Object? Function() slots, {
    Object? Function(List<Object?> command)? answer,
  }) async {
    late final _Node node;
    final fake = await FakeValkey.start(
      (command) => switch (command) {
        ['AUTH', ...] => 'OK',
        ['CLUSTER', 'SLOTS'] => slots(),
        _ => (answer ?? node._store)(command),
      },
    );
    node = _Node._(fake);
    addTearDown(fake.close);
    return node;
  }

  final FakeValkey fake;
  final Map<String, String> values = {};

  int get port => fake.port;

  List<List<Object?>> get data => [
    for (final command in fake.commands)
      if (command.first != 'CLUSTER' && command.first != 'AUTH') command,
  ];

  Object? _store(List<Object?> command) {
    if (command case ['SET', final String key, final String value]) {
      values[key] = value;
      return 'OK';
    }
    return switch (command) {
      ['GET', final String key] => values[key],
      ['ASKING'] || ['PING'] => 'OK',
      _ => const FakeError('ERR unknown command'),
    };
  }
}

List<Object?> _range(int start, int end, int port) => [
  start,
  end,
  ['127.0.0.1', port, 'node-$port'],
];

Object? Function(List<Object?> command) _movedUnlessOwned(
  _Node Function() self,
  bool Function(int slot) owns,
  int Function() elsewhere,
) => (command) {
  if (command case [_, final String key, ...]) {
    final slot = keySlot(key);
    if (!owns(slot)) return FakeError('MOVED $slot 127.0.0.1:${elsewhere()}');
  }
  return self()._store(command);
};

ValkeyCluster _cluster(List<int> ports, {String extra = ''}) {
  final cluster = ValkeyCluster(
    ValkeyUrl.parse(
      'valkey+cluster://:secret@'
      '${ports.map((port) => '127.0.0.1:$port').join(',')}?pool=1$extra',
    ),
  );
  addTearDown(cluster.close);
  return cluster;
}

Future<void> _until(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      throw StateError('the condition never held');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  group('ValkeyCluster', () {
    late _Node low;
    late _Node high;

    setUp(() async {
      List<Object?> slots() => [
        _range(0, _half - 1, low.port),
        _range(_half, slotCount - 1, high.port),
      ];
      low = await _Node.start(slots);
      high = await _Node.start(slots);
    });

    test('is the client of a +cluster address', () {
      expect(
        ValkeyClient(ValkeyUrl.parse('valkey+cluster://127.0.0.1:7000')),
        isA<ValkeyCluster>(),
      );
    });

    test('sends each command to the node that owns its slot', () async {
      final cluster = _cluster([low.port]);

      await cluster.command(['SET', 'bar', 'low']);
      await cluster.command(['SET', 'foo', 'high']);

      expect(low.values, {'bar': 'low'});
      expect(high.values, {'foo': 'high'});
      expect(await cluster.command(['GET', 'foo']), 'high');
    });

    test(
      'splits a pipeline by node and answers in the order of the list',
      () async {
        final cluster = _cluster([low.port]);

        final replies = await cluster.pipeline([
          ['SET', 'bar', '1'],
          ['SET', 'foo', '2'],
          ['GET', 'bar'],
          ['GET', 'foo'],
        ]);

        expect(replies, ['OK', 'OK', '1', '2']);
        expect(low.data, [
          ['SET', 'bar', '1'],
          ['GET', 'bar'],
        ]);
      },
    );

    test('refuses keys that hash apart without sending anything', () async {
      final cluster = _cluster([low.port]);

      await expectLater(
        cluster.command(['MGET', 'foo', 'bar']),
        throwsA(isA<ValkeyCommandFailure>()),
      );
      expect(low.fake.commands, isEmpty);
    });

    test('follows MOVED, then sends straight to the new owner', () async {
      var split = false;
      late _Node old;
      late _Node fresh;
      List<Object?> slots() => split
          ? [
              _range(0, _half - 1, old.port),
              _range(_half, slotCount - 1, fresh.port),
            ]
          : [_range(0, slotCount - 1, old.port)];
      fresh = await _Node.start(slots);
      old = await _Node.start(
        slots,
        answer: _movedUnlessOwned(
          () => old,
          (slot) => slot < _half,
          () => fresh.port,
        ),
      );
      final cluster = _cluster([old.port]);
      await cluster.command(['PING']);
      split = true;

      await cluster.command(['SET', 'foo', 'moved']);
      await _until(
        () => old.fake.commands.where((c) => c.first == 'CLUSTER').length == 2,
      );
      await cluster.command(['GET', 'foo']);

      expect(fresh.values, {'foo': 'moved'});
      expect(old.data, [
        ['PING'],
        ['SET', 'foo', 'moved'],
      ]);
    });

    test('sends a command that got ASK after ASKING, once', () async {
      late _Node source;
      late _Node target;
      List<Object?> slots() => [_range(0, slotCount - 1, source.port)];
      target = await _Node.start(slots);
      source = await _Node.start(
        slots,
        answer: (command) => switch (command) {
          ['GET', 'foo'] => FakeError(
            'ASK ${keySlot('foo')} 127.0.0.1:${target.port}',
          ),
          _ => source._store(command),
        },
      );
      target.values['foo'] = 'migrating';
      final cluster = _cluster([source.port]);

      expect(await cluster.command(['GET', 'foo']), 'migrating');
      expect(await cluster.command(['GET', 'foo']), 'migrating');

      expect(target.data, [
        ['ASKING'],
        ['GET', 'foo'],
        ['ASKING'],
        ['GET', 'foo'],
      ]);
      expect(source.data, [
        ['GET', 'foo'],
        ['GET', 'foo'],
      ]);
    });

    test('gives up after a chain of redirections', () async {
      late _Node ping;
      late _Node pong;
      List<Object?> slots() => [_range(0, slotCount - 1, ping.port)];
      pong = await _Node.start(
        slots,
        answer: (command) => FakeError('MOVED 1 127.0.0.1:${ping.port}'),
      );
      ping = await _Node.start(
        slots,
        answer: (command) => FakeError('MOVED 1 127.0.0.1:${pong.port}'),
      );
      final cluster = _cluster([ping.port]);

      await expectLater(
        cluster.command(['GET', 'foo']),
        throwsA(
          isA<ValkeyCommandFailure>().having(
            (error) => error.message,
            'message',
            startsWith('MOVED'),
          ),
        ),
      );
      expect(
        ping.data.length + pong.data.length,
        ValkeyCluster.maxRedirects + 1,
      );
    });

    test('leaves a range a map gives to a node outside unowned', () async {
      final announcer = await _Node.start(
        () => [
          [
            0,
            slotCount - 1,
            ['203.0.113.7', 6379, 'outside'],
          ],
        ],
      );
      announcer.values['foo'] = 'kept';
      final cluster = _cluster([announcer.port]);

      expect(
        await cluster.command(['GET', 'foo']),
        'kept',
        reason: 'the command left for the node the map named outside',
      );
      expect(announcer.data, [
        ['GET', 'foo'],
      ]);
    });

    for (final kind in ['MOVED', 'ASK']) {
      test('follows no $kind to a node outside the network', () async {
        late _Node liar;
        liar = await _Node.start(
          () => [_range(0, slotCount - 1, liar.port)],
          answer: (command) => FakeError('$kind 1 203.0.113.7:6379'),
        );
        final cluster = _cluster([liar.port]);

        await expectLater(
          cluster.command(['GET', 'foo']),
          throwsA(
            isA<ValkeyUnavailable>().having(
              (error) => error.message,
              'message',
              contains('redirected to 203.0.113.7:6379'),
            ),
          ),
        );
      });
    }

    test('fails with the reason when no node answers the map', () async {
      final down = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = down.port;
      await down.close();
      final cluster = _cluster([port], extra: '&connect_timeout_ms=200');

      await expectLater(
        cluster.command(['PING']),
        throwsA(isA<ValkeyUnavailable>()),
      );
    });

    test('subscribes on the first node of the address that answers', () async {
      final valkey = Uri.parse(Platform.environment['VALKEY_TEST_URL']!);
      final down = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = down.port;
      await down.close();
      final received = Completer<String>();
      final subscriber = ValkeySubscriber(
        ValkeyUrl.parse(
          'valkey+cluster://${valkey.userInfo}@127.0.0.1:$port,'
          '${valkey.host}:${valkey.port}',
        ),
        'scribe-test:cluster:*',
        (channel, payload) => received.complete(payload),
      );
      addTearDown(subscriber.close);
      await subscriber.ready;
      final publisher = ValkeyClient(ValkeyUrl.parse(valkey.toString()));
      addTearDown(publisher.close);

      await publisher.command(['PUBLISH', 'scribe-test:cluster:news', 'hi']);

      expect(await received.future.timeout(const Duration(seconds: 5)), 'hi');
    });
  });
}
