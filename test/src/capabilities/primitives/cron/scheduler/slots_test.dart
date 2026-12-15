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

import 'package:fiber_scribe_backend/src/capabilities/primitives/cron/scheduler/slots.dart';
import 'package:test/test.dart';

void main() {
  test(
    'lets the first comers in and the others wait their turn, in order',
    () async {
      final slots = Slots(1);
      final order = <String>[];
      await slots.take();
      unawaited(slots.take().then((_) => order.add('second')));
      unawaited(slots.take().then((_) => order.add('third')));
      await pumpEventQueue();
      expect(order, isEmpty);
      slots.give();
      await pumpEventQueue();
      expect(order, ['second']);
      slots.give();
      await pumpEventQueue();
      expect(order, ['second', 'third']);
    },
  );

  test('frees a place once given back with nobody waiting', () async {
    final slots = Slots(1);
    await slots.take();
    slots.give();
    await slots.take().timeout(const Duration(seconds: 1));
  });

  test('refuses fewer than one place, which would never let a try in', () {
    expect(() => Slots(0), throwsArgumentError);
    expect(() => Slots(-1), throwsArgumentError);
  });
}
