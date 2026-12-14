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

import 'package:fiber_scribe_services/fiber_scribe_services.dart';
import 'package:fiber_scribe_services/registry.dart';
import 'package:fiber_scribe_services/src/service/scope/release_all.dart';
import 'package:test/test.dart';

void main() {
  group('ServiceSlot', () {
    test('refuses a lazy service that reads itself while it is created', () {
      final scope = ServiceScope();
      final slot = scope.slot<Object>();
      slot.setLazy(() => CreatedService(service: slot.service));

      Object read() => slot.service;

      expect(read, throwsA(isA<ServiceCycleError>()));
    });

    test('reads empty before it is filled, naming the type in its message', () {
      final slot = ServiceScope().slot<String>();

      String read() => slot.service;

      expect(
        read,
        throwsA(isA<ServicesNotInitializedError>().having((error) => error.message, 'message', contains('No String'))),
      );
    });
  });

  group('ServiceScope', () {
    test('releases the services the last created first, even when one throws, then throws the first error', () async {
      final scope = ServiceScope();
      final released = <String>[];
      final first = scope.slot<String>();
      final second = scope.slot<int>();
      first.set(service: 'first', dispose: () => released.add('first'));
      second.set(
        service: 2,
        dispose: () {
          released.add('second');
          throw StateError('second failed to release');
        },
      );

      final dispose = scope.dispose();

      await expectLater(dispose, throwsA(isA<StateError>()));
      expect(released, ['second', 'first']);
      expect(first.isFilled, isFalse);
    });

    test('completes a second initialize() running with the first one', () async {
      final scope = ServiceScope();
      var runs = 0;
      Future<void> create() async => runs++;

      await Future.wait([scope.initialize(create), scope.initialize(create)]);

      expect(runs, 1);
      expect(scope.isInitialized.value, isTrue);
    });
  });

  group('releaseAll', () {
    test('runs every release in order and throws the first error once they all ran', () async {
      final ran = <int>[];

      final release = releaseAll([
        () => ran.add(1),
        () => throw StateError('first'),
        () => throw ArgumentError('second'),
        () => ran.add(4),
      ]);

      await expectLater(release, throwsA(isA<StateError>()));
      expect(ran, [1, 4]);
    });
  });
}
