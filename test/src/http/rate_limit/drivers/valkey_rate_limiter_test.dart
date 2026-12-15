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
import 'package:fiber_scribe_backend/src/clients/valkey/connection/valkey_url.dart';
import 'package:fiber_scribe_backend/src/http/rate_limit/drivers/valkey_rate_limiter.dart';
import 'package:test/test.dart';
import '../../../support/clients.dart';

String _url() {
  final url = Platform.environment['VALKEY_TEST_URL'];
  if (url == null || url.isEmpty) {
    throw StateError(
      'VALKEY_TEST_URL is not set. Start the dev stack with\n'
      'docker compose -f dev/compose.yaml up -d --wait\n'
      'and set VALKEY_TEST_URL to valkey://:backend@127.0.0.1:56379',
    );
  }
  return url;
}

RateLimit _limit({
  int limit = 3,
  Duration window = const Duration(seconds: 10),
  Duration penalty = const Duration(milliseconds: 300),
  Duration maxPenalty = const Duration(seconds: 10),
  bool failOpen = true,
}) => RateLimit(
  key: 'test:${Identifier.next()}',
  limit: limit,
  window: window,
  penalty: penalty,
  maxPenalty: maxPenalty,
  failOpen: failOpen,
);

Future<void> _exhaust(ValkeyRateLimiter limiter, RateLimit limit) async {
  for (var call = 0; call < limit.limit; call++) {
    await limiter.hit(limit, 'bucket');
  }
}

Duration _retryAfter(RateDecision decision) => switch (decision) {
  Limited(:final retryAfter) => retryAfter,
  Allowed() => fail('expected a refusal, got an allowance'),
};

final class _ScriptedValkey {
  _ScriptedValkey._(this._socket, this._replies);

  static Future<_ScriptedValkey> start(List<String> replies) async {
    final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final server = _ScriptedValkey._(socket, [...replies]);
    socket.listen((connection) {
      server._connections.add(connection);
      connection.listen((_) {
        server.commands++;
        if (server._replies.isNotEmpty) {
          connection.write(server._replies.removeAt(0));
        }
      });
    });
    return server;
  }

  final ServerSocket _socket;
  final List<String> _replies;
  final List<Socket> _connections = [];
  int commands = 0;

  ValkeyClient client() => ValkeyClient(
    ValkeyUrl.parse('valkey://127.0.0.1:${_socket.port}?timeout_ms=500'),
  );

  Future<void> close() async {
    for (final connection in _connections) {
      connection.destroy();
    }
    await _socket.close();
  }
}

Future<void> _waitOutOfPause() => Future<void>.delayed(
  ValkeyRateLimiter.outagePause + const Duration(milliseconds: 50),
);

void main() {
  late ValkeyClient client;
  late ValkeyRateLimiter limiter;

  setUp(() {
    client = ValkeyClient(ValkeyUrl.parse(_url()));
    limiter = ValkeyRateLimiter(client);
  });
  tearDown(() => client.close());

  test('keeps the buckets of two prefixes on one database apart', () async {
    ValkeyClient prefixed(String prefix) {
      final url = Uri.parse(_url());
      final client = ValkeyClient(
        ValkeyUrl.parse(
          '${url.replace(queryParameters: {...url.queryParameters, 'prefix': prefix})}',
        ),
      );
      addTearDown(client.close);
      return client;
    }

    final staging = ValkeyRateLimiter(prefixed('staging-'));
    final production = ValkeyRateLimiter(prefixed('production-'));
    final limit = _limit(limit: 1);

    expect(await staging.hit(limit, 'bucket'), isA<Allowed>());
    expect(await staging.hit(limit, 'bucket'), isA<Limited>());
    expect(
      await production.hit(limit, 'bucket'),
      isA<Allowed>(),
      reason: 'production counted the calls of staging',
    );
    expect(
      await client.command(['EXISTS', 'staging-rl:${limit.key}:bucket']),
      1,
      reason: 'the bucket of staging is not under its prefix',
    );
  });

  test('allows a burst up to the limit, counting the calls left', () async {
    final limit = _limit();
    final remaining = [
      for (var call = 0; call < 3; call++)
        switch (await limiter.hit(limit, 'bucket')) {
          Allowed(:final remaining) => remaining,
          Limited() => -1,
        },
    ];
    expect(remaining, [2, 1, 0]);
    expect(await limiter.hit(limit, 'bucket'), isA<Limited>());
  });

  test('refuses the call over the limit for the penalty', () async {
    final limit = _limit();
    await _exhaust(limiter, limit);
    final retryAfter = _retryAfter(await limiter.hit(limit, 'bucket'));
    expect(retryAfter, greaterThan(const Duration(milliseconds: 250)));
    expect(retryAfter, lessThanOrEqualTo(limit.penalty));
  });

  test('does not count calls made while blocked', () async {
    final limit = _limit(penalty: const Duration(seconds: 2));
    await _exhaust(limiter, limit);
    final first = _retryAfter(await limiter.hit(limit, 'bucket'));
    for (var call = 0; call < 5; call++) {
      await limiter.hit(limit, 'bucket');
    }
    final later = _retryAfter(await limiter.hit(limit, 'bucket'));
    expect(
      later,
      lessThanOrEqualTo(first),
      reason: 'insisting must not extend the block',
    );
  });

  test('doubles the penalty at each repeat offence', () async {
    final limit = _limit(limit: 1, penalty: const Duration(milliseconds: 200));
    await limiter.hit(limit, 'bucket');
    expect(
      _retryAfter(await limiter.hit(limit, 'bucket')),
      lessThanOrEqualTo(limit.penalty),
    );
    await Future<void>.delayed(const Duration(milliseconds: 250));
    await limiter.hit(limit, 'bucket');
    final second = _retryAfter(await limiter.hit(limit, 'bucket'));
    expect(second, greaterThan(const Duration(milliseconds: 300)));
    expect(second, lessThanOrEqualTo(const Duration(milliseconds: 400)));
  });

  test('never blocks longer than the maximum penalty', () async {
    final limit = _limit(
      limit: 1,
      penalty: const Duration(milliseconds: 100),
      maxPenalty: const Duration(milliseconds: 150),
    );
    for (var offence = 0; offence < 3; offence++) {
      await limiter.hit(limit, 'bucket');
      final retryAfter = _retryAfter(await limiter.hit(limit, 'bucket'));
      expect(retryAfter, lessThanOrEqualTo(limit.maxPenalty));
      await Future<void>.delayed(retryAfter + const Duration(milliseconds: 20));
    }
  });

  test('gives the allowance back over the window', () async {
    final limit = _limit(limit: 2, window: const Duration(milliseconds: 400));
    await _exhaust(limiter, limit);
    await Future<void>.delayed(const Duration(milliseconds: 230));
    expect(await limiter.hit(limit, 'bucket'), isA<Allowed>());
  });

  test('counts each bucket on its own', () async {
    final limit = _limit(limit: 1);
    await limiter.hit(limit, 'first');
    expect(await limiter.hit(limit, 'first'), isA<Limited>());
    expect(await limiter.hit(limit, 'second'), isA<Allowed>());
  });

  test('keeps a bucket in one key that expires with its window', () async {
    final limit = _limit(window: const Duration(seconds: 2));
    await limiter.hit(limit, 'bucket');
    final keys = await client.command(['KEYS', 'rl:${limit.key}:*']);
    expect(keys, ['rl:${limit.key}:bucket']);
    final ttl = await client.command(['PTTL', 'rl:${limit.key}:bucket']);
    expect(ttl, inInclusiveRange(1, 2000));
  });

  test('stores the arrival time to the microsecond', () async {
    final limit = _limit(limit: 9, window: const Duration(seconds: 30));
    await limiter.hit(limit, 'bucket');
    final stored = await client.command(['HGET', 'rl:${limit.key}:bucket', 't']) as String?;
    expect(
      double.parse(stored!) % 1,
      isNot(0),
      reason: 'an arrival a ninth of the window after now keeps its fraction of a ms',
    );
  });

  test('sends the script whole when Valkey has forgotten it', () async {
    await client.command(['SCRIPT', 'FLUSH']);
    expect(await limiter.hit(_limit(), 'bucket'), isA<Allowed>());
  });

  test('refuses a blocked bucket without asking Valkey again', () async {
    final limit = _limit(limit: 1, penalty: const Duration(seconds: 5));
    await limiter.hit(limit, 'bucket');
    await limiter.hit(limit, 'bucket');
    await client.command(['DEL', 'rl:${limit.key}:bucket']);
    expect(await limiter.hit(limit, 'bucket'), isA<Limited>());
    expect(await limiter.peek(limit, 'bucket'), isA<Limited>());
    expect(
      await ValkeyRateLimiter(client).hit(limit, 'bucket'),
      isA<Allowed>(),
      reason: 'Valkey itself no longer holds the block',
    );
  });

  test('refuses a limit whose durations cannot be counted', () {
    for (final limit in [
      _limit(window: Duration.zero),
      _limit(penalty: Duration.zero),
      _limit(maxPenalty: const Duration(milliseconds: 100)),
    ]) {
      expect(() => limiter.hit(limit, 'bucket'), throwsArgumentError);
    }
  });

  test('refuses a bucket longer than the maximum', () {
    expect(
      () => limiter.hit(_limit(), 'x' * (ValkeyRateLimiter.maxBucketLength + 1)),
      throwsArgumentError,
    );
  });

  group('peek', () {
    test('refuses once the allowance is spent, before any block', () async {
      final limit = _limit(limit: 2);
      await _exhaust(limiter, limit);
      expect(await limiter.peek(limit, 'bucket'), isA<Limited>());
      expect(await limiter.peek(limit, 'other'), isA<Allowed>());
    });

    test('counts nothing, however often it is asked', () async {
      final limit = _limit(limit: 2);
      for (var call = 0; call < 5; call++) {
        await limiter.peek(limit, 'bucket');
      }
      expect(await limiter.hit(limit, 'bucket'), isA<Allowed>());
    });

    test('reports a block without counting a call', () async {
      final limit = _limit(limit: 1);
      expect(await limiter.peek(limit, 'bucket'), isA<Allowed>());
      expect(await limiter.peek(limit, 'bucket'), isA<Allowed>());
      expect(await limiter.hit(limit, 'bucket'), isA<Allowed>());
      await limiter.hit(limit, 'bucket');
      expect(await limiter.peek(limit, 'bucket'), isA<Limited>());
    });
  });

  group('refund', () {
    test('gives back one call let through', () async {
      final limit = _limit(limit: 2);
      await _exhaust(limiter, limit);
      await limiter.refund(limit, 'bucket');
      expect(await limiter.hit(limit, 'bucket'), isA<Allowed>());
      expect(await limiter.hit(limit, 'bucket'), isA<Limited>());
    });

    test('leaves a fresh bucket as full as it was', () async {
      final limit = _limit(limit: 2);
      await limiter.hit(limit, 'bucket');
      await limiter.refund(limit, 'bucket');
      await limiter.refund(limit, 'bucket');
      expect(
        await limiter.peek(limit, 'bucket'),
        isA<Allowed>().having((d) => d.remaining, 'remaining', 2),
      );
      await _exhaust(limiter, limit);
      expect(await limiter.hit(limit, 'bucket'), isA<Limited>());
    });

    test('gives back on the bucket under the prefix of its client', () async {
      final url = Uri.parse(_url());
      final prefixed = ValkeyClient(
        ValkeyUrl.parse(
          '${url.replace(queryParameters: {...url.queryParameters, 'prefix': 'refund-'})}',
        ),
      );
      addTearDown(prefixed.close);
      final scoped = ValkeyRateLimiter(prefixed);
      final limit = _limit(limit: 1);
      await scoped.hit(limit, 'bucket');
      await scoped.refund(limit, 'bucket');
      expect(await scoped.hit(limit, 'bucket'), isA<Allowed>());
      expect(
        await client.command(['EXISTS', 'refund-rl:${limit.key}:bucket']),
        1,
      );
    });

    test('never lifts a block', () async {
      final limit = _limit(limit: 1, penalty: const Duration(seconds: 5));
      await limiter.hit(limit, 'bucket');
      await limiter.hit(limit, 'bucket');
      await limiter.refund(limit, 'bucket');
      expect(
        await ValkeyRateLimiter(client).hit(limit, 'bucket'),
        isA<Limited>(),
        reason: 'another instance still finds the bucket blocked',
      );
    });
  });

  group('when Valkey cannot be reached', () {
    late ValkeyClient unreachable;
    late ValkeyRateLimiter blind;

    setUp(() {
      unreachable = ValkeyClient(
        ValkeyUrl.parse('valkey://127.0.0.1:1?connect_timeout_ms=200'),
      );
      blind = ValkeyRateLimiter(unreachable);
    });
    tearDown(() => unreachable.close());

    test('counts on this instance when the limit fails open', () async {
      final limit = _limit(limit: 2);
      expect(await blind.peek(limit, 'bucket'), isA<Allowed>());
      expect(await blind.hit(limit, 'bucket'), isA<Allowed>());
      expect(await blind.hit(limit, 'bucket'), isA<Allowed>());
      expect(await blind.hit(limit, 'bucket'), isA<Limited>());
      expect(await blind.peek(limit, 'bucket'), isA<Limited>());
    });

    test('gives back on this instance when the limit fails open', () async {
      final limit = _limit(limit: 1);
      await blind.hit(limit, 'bucket');
      await blind.refund(limit, 'bucket');
      expect(await blind.hit(limit, 'bucket'), isA<Allowed>());
    });

    test(
      'refuses the call for the penalty when the limit fails closed',
      () async {
        final limit = _limit(failOpen: false);
        final hit = await blind.hit(limit, 'bucket');
        final peek = await blind.peek(limit, 'bucket');

        expect(_retryAfter(hit), limit.penalty);
        expect(_retryAfter(peek), limit.penalty);
        expect(
          [hit, peek],
          everyElement(
            isA<Limited>().having((d) => d.unavailable, 'unavailable', true),
          ),
          reason: 'a refusal for an outage is not the caller over its limit',
        );
      },
    );
  });

  group('when Valkey stops answering', () {
    late ServerSocket silent;
    late List<Socket> connections;
    late ValkeyClient stalled;
    late ValkeyRateLimiter paused;

    setUp(() async {
      connections = [];
      silent = (await ServerSocket.bind(InternetAddress.loopbackIPv4, 0))..listen(connections.add);
      stalled = ValkeyClient(
        ValkeyUrl.parse(
          'valkey://127.0.0.1:${silent.port}?pool=16&timeout_ms=100',
        ),
      );
      paused = ValkeyRateLimiter(stalled);
    });
    tearDown(() async {
      await stalled.close();
      for (final connection in connections) {
        connection.destroy();
      }
      await silent.close();
    });

    test('leaves Valkey alone for the pause after a failure', () async {
      final limit = _limit(limit: 100);
      await paused.hit(limit, 'bucket');
      final watch = Stopwatch()..start();
      for (var call = 0; call < 20; call++) {
        await paused.hit(limit, 'bucket');
      }
      expect(watch.elapsed, lessThan(const Duration(milliseconds: 50)));
      expect(connections, hasLength(1));
    });

    test(
      'tries Valkey again with a single call once the pause is over',
      () async {
        final limit = _limit(limit: 100);
        await paused.hit(limit, 'bucket');
        await Future<void>.delayed(
          ValkeyRateLimiter.outagePause + const Duration(milliseconds: 50),
        );
        await Future.wait([
          for (var call = 0; call < 10; call++) paused.hit(limit, 'bucket'),
        ]);
        expect(connections, hasLength(2));
      },
    );
  });

  group('when Valkey answers something unexpected', () {
    const allowedSeven = '*3\r\n:1\r\n:7\r\n:0\r\n';

    test('probes Valkey again after a probe that failed oddly', () async {
      final valkey = await _ScriptedValkey.start([
        '-ERR boom\r\n',
        '+OK\r\n',
        allowedSeven,
      ]);
      final client = valkey.client();
      addTearDown(() async {
        await client.close();
        await valkey.close();
      });
      final limiter = ValkeyRateLimiter(client);
      final limit = _limit(limit: 100);
      expect(await limiter.hit(limit, 'bucket'), isA<Allowed>());
      await _waitOutOfPause();
      expect(
        await limiter.hit(limit, 'bucket'),
        isA<Allowed>(),
        reason: 'a reply of the wrong shape is an outage, counted here',
      );
      await _waitOutOfPause();
      final decision = await limiter.hit(limit, 'bucket');
      expect(valkey.commands, 3, reason: 'the third call must ask Valkey');
      expect(decision, isA<Allowed>().having((d) => d.remaining, 'left', 7));
    });

    for (final (name, reply) in [
      ('a null reply', '\$-1\r\n'),
      ('an empty list', '*0\r\n'),
      ('a list of the wrong types', '*3\r\n:1\r\n\$1\r\nx\r\n:0\r\n'),
    ]) {
      test('treats $name as an outage', () async {
        final valkey = await _ScriptedValkey.start([reply, reply]);
        final client = valkey.client();
        addTearDown(() async {
          await client.close();
          await valkey.close();
        });
        final closed = _limit(failOpen: false);
        final limiter = ValkeyRateLimiter(client);
        expect(
          _retryAfter(await limiter.hit(closed, 'bucket')),
          closed.penalty,
        );
        final open = _limit(limit: 5);
        final other = ValkeyRateLimiter(client);
        expect(
          await other.peek(open, 'bucket'),
          isA<Allowed>().having((d) => d.remaining, 'left', 5),
        );
      });
    }
  });

  test(
    'keeps a single probe while a call sent before the outage ends',
    () async {
      final received = <String>[];
      final connections = <Socket>[];
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((connection) {
        connections.add(connection);
        connection.listen((bytes) {
          final text = latin1.decode(bytes);
          final bucket = [
            'slow',
            'fails',
            'probe',
            'late',
          ].firstWhere(text.contains, orElse: () => 'other');
          received.add(bucket);
          if (bucket == 'slow') {
            Timer(
              const Duration(milliseconds: 1600),
              () => connection.write('-ERR slow\r\n'),
            );
          } else if (bucket == 'fails') {
            connection.write('-ERR fails\r\n');
          }
        });
      });
      final client = ValkeyClient(
        ValkeyUrl.parse(
          'valkey://127.0.0.1:${server.port}?pool=16&timeout_ms=5000',
        ),
      );
      addTearDown(() async {
        for (final connection in connections) {
          connection.destroy();
        }
        await server.close();
      });
      final limiter = ValkeyRateLimiter(client);
      final limit = _limit(limit: 100);

      final slow = limiter.hit(limit, 'slow');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await limiter.hit(limit, 'fails');
      await _waitOutOfPause();
      final probe = limiter.hit(limit, 'probe');
      await slow;
      await _waitOutOfPause();
      final late = [
        for (var call = 0; call < 5; call++) limiter.hit(limit, 'late'),
      ];
      await Future<void>.delayed(const Duration(milliseconds: 200));
      final sent = [...received];
      await client.close();
      await Future.wait([probe, ...late]);

      expect(
        sent,
        ['slow', 'fails', 'probe'],
        reason: 'a call that is not the probe ended it, and another probe left',
      );
    },
  );
}
