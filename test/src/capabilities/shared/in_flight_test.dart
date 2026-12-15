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

import 'package:fiber_scribe_backend/src/capabilities/shared/in_flight.dart';
import 'package:test/test.dart';

void main() {
  test('counts the work running and forgets it once it completes', () async {
    var done = 0;
    final running = InFlight(onDone: () => done++);
    final first = Completer<void>();
    final second = Completer<void>();

    running
      ..add(first.future)
      ..add(second.future);
    expect(running.length, 2);

    first.complete();
    await Future<void>.delayed(Duration.zero);
    expect(running.length, 1);
    expect(done, 1);

    second.complete();
    await running.settled();
    await Future<void>.delayed(Duration.zero);
    expect(running.length, 0);
    expect(running.futures, isEmpty);
    expect(done, 2);
  });

  test('waits only for the work added before it was asked', () async {
    final running = InFlight();
    final early = Completer<void>();
    final late = Completer<void>();
    running.add(early.future);

    final settled = running.settled();
    running.add(late.future);
    early.complete();

    await expectLater(settled, completes);
    expect(running.length, 1);
    late.complete();
  });
}
