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

import 'package:meta/meta.dart';
import 'package:scribe/src/capabilities/messages/smtp/message/email.dart';
import 'package:scribe/src/capabilities/messages/smtp/transport/mailer.dart';

/// How one try to hand an email to the service ended.
///
/// The observers of a delivery act on different outcomes: the marker on a
/// success, the suppression list on a refusal, the log on a refusal, the callbacks
/// on all three. A sealed type names the three and makes each observer that
/// switches on them complete, by the compiler.
///
/// The three cases are [DeliverySent], [DeliveryRefused] with the refusal,
/// and [DeliveryFailed] with the failure, each with the email as it was sent
/// and, for the last two, the answer of the service with every address
/// masked. Each name starts with `Delivery`, so that none collides with the
/// `Failed` of a cron run in a file that imports both.
///
/// ```dart
/// switch (outcome) {
///   case DeliverySent(:final email): mark(email);
///   case DeliveryRefused(:final refusal): suppress(refusal.recipients);
///   case DeliveryFailed(): break;
/// }
/// ```
@immutable
sealed class DeliveryOutcome {
  /// An outcome of a try of [email], for the constructors of the cases.
  const DeliveryOutcome(this.email);

  /// The email tried, as the service was given it.
  final Email email;

  /// What the service answered, every address masked, or null for a
  /// success.
  String? get reason => null;
}

/// The service took the email.
final class DeliverySent extends DeliveryOutcome {
  /// The [email] the service took.
  const DeliverySent(super.email);
}

/// The service refused the email for good; it is not tried again.
final class DeliveryRefused extends DeliveryOutcome {
  /// The [email] the service refused with [refusal].
  const DeliveryRefused(super.email, this.refusal);

  /// The refusal, with the recipients it names.
  final MailRefused refusal;

  @override
  String get reason => refusal.message;
}

/// The service could not take the email now; the queue tries again.
final class DeliveryFailed extends DeliveryOutcome {
  /// The [email] the service could not take, with [failure].
  const DeliveryFailed(super.email, this.failure);

  /// The failure the mailer threw, which the queue sees again.
  final MailUnavailable failure;

  @override
  String get reason => failure.message;
}
