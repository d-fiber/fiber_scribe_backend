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
import 'dart:math';

import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:fiber_scribe_backend/src/capabilities/shared/realtime/realtime_bus.dart';
import 'package:fiber_scribe_backend/src/clients/valkey/connection/valkey_url.dart';
import 'package:fiber_scribe_backend/src/clients/valkey/pubsub/valkey_subscriber.dart';
import 'package:fiber_scribe_backend/src/http/rate_limit/drivers/valkey_rate_limiter.dart';
import 'package:meta/meta.dart';
import 'package:test/test.dart';

import '../../support/clients.dart';

String get _valkeyUrl => Platform.environment['VALKEY_TEST_URL'] ?? (throw StateError('VALKEY_TEST_URL is not set'));

String _withPrefix(String prefix) {
  final url = Uri.parse(_valkeyUrl);
  return '${url.replace(queryParameters: {...url.queryParameters, 'prefix': prefix})}';
}

@immutable
final class _Note extends JsonModel {
  const _Note(this.text);

  factory _Note.fromJson(Map<String, Object?> json) => _Note(json['text']! as String);

  final String text;

  @override
  Map<String, Object?> toJson() => {'text': text};
}

Future<Set<String>> _keys(ValkeyClient client) async {
  final keys = <String>{};
  var cursor = '0';
  do {
    final reply = (await client.command(['SCAN', cursor, 'COUNT', 1000]))! as List<Object?>;
    cursor = reply[0]! as String;
    keys.addAll((reply[1]! as List<Object?>).cast<String>());
  } while (cursor != '0');
  return keys;
}

void main() {
  test(
    'writes every key and channel of the cache, the realtime and the rate '
    'limits under the prefix of VALKEY_URL',
    () async {
      final marker = 'sweep${Random.secure().nextInt(1 << 30)}';
      final prefix = 'p${Random.secure().nextInt(1 << 30)}-';
      final raw = ValkeyClient(ValkeyUrl.parse(_valkeyUrl));
      addTearDown(raw.close);
      final heard = <String>[];
      final listening = ValkeySubscriber(raw.url, '*', (channel, _) {
        if (channel.contains(marker)) heard.add(channel);
      });
      addTearDown(listening.close);
      await Valkey.open(_withPrefix(prefix));
      addTearDown(Valkey.close);
      await listening.ready;
      final before = await _keys(raw);

      Models.register<_Note>(_Note.fromJson);
      CacheCapability.open(prefix: Valkey.client.url.prefix);
      addTearDown(() => CacheStore.use(null));
      final cache = CacheClientBuilder<_Note>(marker)..lifetime(const Duration(minutes: 1));
      await cache.set('a', const _Note('a'));
      await cache.upsert('b', () async => const _Note('b'));
      await cache.getMany(['a', 'b', 'c']);
      await cache.delete('a');
      await cache.clear();
      final lock = DistributedLock(
        'cron:$marker',
        hold: const Duration(minutes: 1),
      );
      await lock.claim();
      await lock.extend();

      final limiter = ValkeyRateLimiter(Valkey.client);
      final limit = RateLimit(
        key: marker,
        limit: 2,
        window: const Duration(minutes: 1),
      );
      await limiter.hit(limit, 'ip:127.0.0.1');
      await limiter.peek(limit, 'ip:127.0.0.1');
      await limiter.refund(limit, 'ip:127.0.0.1');

      final kept = '$marker-kept';
      RealtimeBus.keepFor(kept, const Duration(minutes: 1));
      final bus = RealtimeBus.over(Valkey.client);
      addTearDown(bus.close);
      await bus.ready;
      final received = Completer<RealtimeEvent>();
      bus.listen([Topic(kept, marker)]).listen(received.complete);
      await bus.publish(Topic(marker), {'live': true});
      await bus.publish(Topic(kept, marker), {'kept': true});
      final event = await received.future.timeout(const Duration(seconds: 5));
      await bus.replay(kept, event.id!);
      await bus.markGap(kept);
      final room = Topic('room', marker);
      await bus.presence.join(
        Presence(room, key: 'ana', state: const {'name': 'Ana'}),
        'ref-$marker',
      );
      await bus.presence.leave('ref-$marker');
      await Future<void>.delayed(const Duration(milliseconds: 300));

      final written = (await _keys(raw)).difference(before);
      expect(
        written,
        isNotEmpty,
        reason: 'the sweep found none of the keys it wrote',
      );
      expect(
        [
          for (final key in written)
            if (!key.startsWith(prefix)) key,
        ],
        isEmpty,
        reason: 'keys written outside the prefix $prefix',
      );
      expect(
        heard,
        hasLength(greaterThanOrEqualTo(4)),
        reason: 'the sweep heard none of the channels it published on',
      );
      expect(
        [
          for (final channel in heard)
            if (!channel.startsWith(prefix)) channel,
        ],
        isEmpty,
        reason: 'channels published outside the prefix $prefix',
      );
      await raw.pipeline([
        for (final key in written) ['UNLINK', key],
      ]);
    },
  );
}
