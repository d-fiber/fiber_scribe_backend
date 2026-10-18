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

import 'package:scribe/src/capabilities/messages/smtp/delivery/delivery_outcome.dart';
import 'package:scribe/src/process/logging/logger.dart';

/// The logger of mail, whose lines carry the scope `mail`.
const Logger _log = Logger('mail');

/// What the log says of a try: a refusal for good, as an error.
///
/// A refusal is the only outcome a person must look at, since nothing will
/// try the email again; a success is counted by the callbacks, and a failure the
/// queue retries is logged by the queue.
///
/// It writes one `ERROR` line per refusal, with the number of recipients and
/// the answer of the service, every address masked.
///
/// `SmtpCapability.open` gives [heard] to the delivery as an observer.
///
/// ```dart
/// await const DeliveryLog().heard(DeliveryRefused(email, refusal));
/// // ERROR email refused for good, not tried again {recipients: 1, reason: 550 [redacted] unknown}
/// ```
final class DeliveryLog {
  /// The log of the deliveries.
  const DeliveryLog();

  /// Logs [outcome] when it is a refusal, by its number of recipients and
  /// the answer of the service, never an address.
  Future<void> heard(DeliveryOutcome outcome) async {
    switch (outcome) {
      case DeliveryRefused(:final email, :final reason):
        _log.error(
          'email refused for good, not tried again',
          fields: {'recipients': email.recipients.length, 'reason': reason},
        );
      case DeliverySent() || DeliveryFailed():
        break;
    }
  }
}
