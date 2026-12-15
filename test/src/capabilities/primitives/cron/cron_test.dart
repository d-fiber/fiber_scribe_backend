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

import 'package:fiber_scribe_backend/capabilities.dart';
import 'package:fiber_scribe_backend/types.dart';
import 'package:test/test.dart';

import 'support/cron_harness.dart';

void main() {
  test('refuses a setting written twice, or once the loop has read it', () {
    final cron = everyMinute('settled', () async {});
    expect(
      () => cron.timeout(const Duration(minutes: 1)),
      throwsA(isA<DuplicateDeclarationError>()),
    );
    final open = CronClientBuilder('opened')
      ..schedule(Schedule.every(const Duration(minutes: 1)))
      ..run((_) async {});
    Scheduler([open]);
    expect(() => open.timeout(const Duration(minutes: 1)), throwsStateError);
  });

  test('refuses a timeout that is not positive', () {
    expect(
      () => CronClientBuilder('instant')
        ..schedule(Schedule.every(const Duration(minutes: 1)))
        ..run((_) async {})
        ..timeout(Duration.zero),
      throwsArgumentError,
    );
  });

  test('refuses a number of retries outside 1 to 10', () {
    for (final times in [0, 11]) {
      expect(
        () => everyMinute('bounded', () async {})..retry(times),
        throwsArgumentError,
        reason: '$times',
      );
    }
  });

  test('refuses a window that is not positive', () {
    expect(
      () => CronClientBuilder('nightly')
        ..schedule(Schedule.daily(const [TimeOfDay(3)]))
        ..run((_) async {})
        ..catchUp(Duration.zero),
      throwsArgumentError,
    );
  });

  test('refuses a second failure reaction', () {
    expect(
      () => everyMinute('twice', () async {})
        ..onFailure((_) async {})
        ..onFailure((_) async {}),
      throwsA(isA<DuplicateDeclarationError>()),
    );
  });

  test('refuses a name its locks could not carry', () {
    expect(() => everyMinute('Bad Name', () async {}), throwsArgumentError);
  });

  test('refuses at open a cron without a schedule or a work', () {
    final unscheduled = CronClientBuilder('unscheduled')..run((_) async {});
    final idle = CronClientBuilder('idle')..schedule(Schedule.every(const Duration(minutes: 1)));
    expect(
      () => CronCapability.open(crons: [unscheduled]),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('..schedule(...)'),
        ),
      ),
    );
    expect(
      () => CronCapability.open(crons: [idle]),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('..run(...)'),
        ),
      ),
    );
  });

  test('refuses a second schedule or a second work', () {
    expect(
      () => everyMinute('rescheduled', () async {})..schedule(Schedule.hourly()),
      throwsA(isA<DuplicateDeclarationError>()),
    );
    expect(
      () => everyMinute('reworked', () async {})..run((_) async {}),
      throwsA(isA<DuplicateDeclarationError>()),
    );
  });
}
