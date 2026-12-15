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

import 'package:fiber_scribe_backend/src/capabilities/storage/cache/stampede/local_flight.dart';
import 'package:fiber_scribe_backend/testing.dart';
import 'package:fiber_scribe_backend/types.dart';
import 'package:test/test.dart';

void main() {
  late FixedClock clock;

  setUp(() {
    clock = FixedClock(DateTime.utc(2026, 10));
    Clock.use(clock.now);
  });

  tearDown(Clock.reset);

  group('LocalFlight', () {
    test('joins a caller to a computation started within the window', () async {
      final flight = LocalFlight();
      var runs = 0;
      final gate = Completer<int>();
      Future<int> compute() {
        runs++;
        return gate.future;
      }

      final first = flight.run('k', compute);
      clock.advance(const Duration(milliseconds: 49));
      final second = flight.run('k', compute);
      gate.complete(7);
      expect(await Future.wait([first, second]), [7, 7]);
      expect(runs, 1);
    });

    test('lets a later caller start its own computation', () async {
      final flight = LocalFlight();
      var runs = 0;
      final gate = Completer<int>();
      Future<int> compute() {
        runs++;
        return gate.future;
      }

      final first = flight.run('k', compute);
      clock.advance(const Duration(milliseconds: 51));
      final second = flight.run('k', compute);
      gate.complete(1);
      await Future.wait([first, second]);
      expect(runs, 2);
    });
  });
}
