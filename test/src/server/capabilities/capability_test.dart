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

import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:fiber_scribe_backend/src/server/capabilities/auth_opening.dart';
import 'package:fiber_scribe_backend/src/server/capabilities/bucket_opening.dart';
import 'package:fiber_scribe_backend/src/server/capabilities/capability.dart';
import 'package:fiber_scribe_backend/src/server/capabilities/cron_opening.dart';
import 'package:fiber_scribe_backend/src/server/capabilities/mail_opening.dart';
import 'package:fiber_scribe_backend/src/server/capabilities/queue_opening.dart';
import 'package:fiber_scribe_backend/src/server/capabilities/server_capabilities.dart';
import 'package:fiber_scribe_backend/src/server/capabilities/sms_opening.dart';
import 'package:test/test.dart';

void main() {
  group('CapabilityOpening', () {
    test('puts the queues of the capabilities before those of the project', () {
      // Arrange
      final project = QueueClientBuilder<Never>('opening-project')..handle((message) async {});
      final opening = CapabilityOpening(
        Environment(const {}),
        isolates: 1,
        queues: [project],
      );

      // Act
      final queues = (opening..addQueue(SmtpCapability.queue)).queues;

      // Assert
      expect(queues, [SmtpCapability.queue, project]);
    });

    test('puts the crons of the capabilities after those of the project', () {
      // Arrange
      final project = CronClientBuilder('opening-project')
        ..schedule(Schedule.every(const Duration(minutes: 1)))
        ..run((_) async {});
      final opening = CapabilityOpening(
        Environment(const {}),
        isolates: 1,
        crons: [project],
      );

      // Act
      final crons = (opening..addCron(AuthCapability.sweep)).crons;

      // Assert
      expect(crons, [project, AuthCapability.sweep]);
    });
  });

  group('serverCapabilities', () {
    test('opens Valkey and the database first and the workers last', () {
      // Arrange
      final names = <String>[];

      // Act
      for (final capability in serverCapabilities()) {
        names.add(capability.name);
      }

      // Assert
      expect(names, [
        'valkey',
        'database',
        'mail',
        'sms',
        'bucket',
        'auth',
        'queue',
        'cron',
      ]);
    });
  });

  group('a capability the project does not use', () {
    final unused = <Capability>[
      const MailOpening(),
      const SmsOpening(),
      const BucketOpening(),
      const AuthOpening(),
      const QueueOpening(),
      const CronOpening(),
    ];

    for (final capability in unused) {
      test('${capability.name} does not open and brings nothing', () async {
        // Arrange
        final opening = CapabilityOpening(Environment(const {}), isolates: 1);

        // Act
        final isOpened = await capability.open(opening);

        // Assert
        expect(isOpened, isFalse);
        expect(opening.queues, isEmpty);
        expect(opening.crons, isEmpty);
      });
    }

    test('closes without having opened', () async {
      // Arrange
      final capabilities = serverCapabilities().reversed.toList();

      // Act
      final closing = Future.wait([
        for (final capability in capabilities) capability.close(),
      ]);

      // Assert
      await expectLater(closing, completes);
    });
  });
}
