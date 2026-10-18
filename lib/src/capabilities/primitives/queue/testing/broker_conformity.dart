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

import 'package:scribe/src/capabilities/primitives/queue/brokers/broker.dart';
import 'package:scribe/src/types/values/identifier.dart';
import 'package:test/test.dart';

/// Registers the tests every [Broker] must pass, against the broker
/// [create] builds.
///
/// The queues decide retries, delays and dead letters above the broker, so
/// they rely on each broker keeping the same promises. A broker that hands
/// out a message twice at once, or forgets to count a redelivery, breaks
/// every queue on its target, and only on that target.
///
/// The suite is a group of tests, one per promise: what is published is handed
/// out, never delivered before; a second declaration is harmless; a read
/// waits, or not, as asked, and hands out no more than asked; a held
/// message is hidden, even for under a second, an acknowledged one never
/// comes back, an unanswered one comes back counted once more; an
/// extension counts from itself and is not a delivery; the count of
/// waiting messages is right when the broker can tell. Each test declares
/// a queue of its own, so the suite runs against a shared server.
/// [visibility] is the shortest hiding the broker honours: SQS and Pub/Sub
/// count in whole seconds.
///
/// The test file of each broker calls it from its `main`.
///
/// ```dart
/// void main() {
///   brokerConformity(
///     'ValkeyBroker',
///     () => ValkeyBroker(ValkeyUrl.parse(valkeyTestUrl())),
///     visibility: const Duration(milliseconds: 300),
///   );
/// }
/// ```
void brokerConformity(
  String description,
  Broker Function() create, {
  Duration visibility = const Duration(seconds: 1),
}) {
  group('$description keeps the promises of Broker:', () {
    late Broker broker;
    late String queue;
    const wait = Duration(seconds: 2);

    setUp(() async {
      broker = create();
      queue = 'conformity-${Identifier.next().substring(24)}';
      await broker.declare(queue);
    });
    tearDown(() => broker.close());

    Future<List<ReceivedMessage>> receive({int max = 10, Duration? hide}) =>
        broker.receive(
          queue,
          max: max,
          visibility: hide ?? visibility,
          wait: wait,
        );

    test('hands out what was published, never delivered before', () async {
      await broker.publish(queue, 'first');
      final messages = await receive();
      expect([for (final d in messages) d.body], ['first']);
      expect(messages.single.redeliveries, 0);
    });

    test('accepts a second declaration of the same queue', () async {
      await broker.declare(queue);
      await broker.publish(queue, 'kept');
      expect([for (final d in await receive()) d.body], ['kept']);
    });

    test('answers an empty list once the wait is over', () async {
      final watch = Stopwatch()..start();
      expect(await receive(), isEmpty);
      expect(watch.elapsed, lessThan(wait + const Duration(seconds: 3)));
    });

    test('answers at once when asked not to wait', () async {
      final watch = Stopwatch()..start();
      final messages = await broker.receive(
        queue,
        max: 10,
        visibility: visibility,
        wait: Duration.zero,
      );
      expect(messages, isEmpty);
      expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
    });

    test('hands out no more than asked', () async {
      for (var index = 0; index < 3; index++) {
        await broker.publish(queue, 'message $index');
      }
      final first = await receive(max: 2, hide: const Duration(seconds: 30));
      expect(first.length, inInclusiveRange(1, 2));
    });

    test('hides a message from other receivers while it is held', () async {
      await broker.publish(queue, 'held');
      expect(await receive(hide: const Duration(seconds: 30)), hasLength(1));
      expect(await receive(), isEmpty);
    });

    test('hides a message held or extended for under a second', () async {
      const short = Duration(milliseconds: 400);
      await broker.publish(queue, 'brief');
      final message = (await receive(hide: short)).single;
      final held = await broker.receive(
        queue,
        max: 10,
        visibility: visibility,
        wait: Duration.zero,
      );
      expect(held, isEmpty, reason: 'a visibility under a second hid nothing');
      await broker.extend(queue, message, short);
      final extended = await broker.receive(
        queue,
        max: 10,
        visibility: visibility,
        wait: Duration.zero,
      );
      expect(
        extended,
        isEmpty,
        reason: 'an extension under a second hid nothing',
      );
    });

    test(
      'counts the visibility of an extended message from the extension',
      () async {
        await broker.publish(queue, 'long');
        final message = (await receive()).single;
        final step = visibility * 0.6;
        await Future<void>.delayed(step);
        await broker.extend(queue, message, visibility);
        await Future<void>.delayed(step);
        final during = await broker.receive(
          queue,
          max: 10,
          visibility: visibility,
          wait: Duration.zero,
        );
        expect(during, isEmpty, reason: 'still hidden by the extension');
        await Future<void>.delayed(visibility);
        final after = await receive();
        expect([for (final d in after) d.body], ['long']);
        expect(
          after.single.redeliveries,
          1,
          reason: 'an extension is not a message',
        );
      },
    );

    test('never hands out an acknowledged message again', () async {
      await broker.publish(queue, 'done');
      final message = (await receive()).single;
      await broker.acknowledge(queue, message);
      await Future<void>.delayed(visibility * 2);
      expect(await receive(), isEmpty);
    });

    test(
      'hands a message out again once its visibility runs out, counting it',
      () async {
        await broker.publish(queue, 'dropped');
        expect((await receive()).single.redeliveries, 0);
        await Future<void>.delayed(
          visibility + const Duration(milliseconds: 500),
        );
        final again = await receive();
        expect([for (final d in again) d.body], ['dropped']);
        expect(again.single.redeliveries, 1);
      },
    );

    test('counts what waits, when it can tell', () async {
      await broker.publish(queue, 'one');
      await broker.publish(queue, 'two');
      final waiting = await broker.waiting(queue);
      if (waiting != null) expect(waiting, 2);
    });
  });
}
