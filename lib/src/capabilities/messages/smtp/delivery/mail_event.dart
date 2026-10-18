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
import 'package:scribe/src/types/models/json_model.dart';

/// How a try to deliver an email ended, as its callbacks hear it: which
/// email, which template and tag, how many recipients, and never an
/// address.
///
/// A project counts its emails, alerts on refusals or audits what left
/// the server without touching mail, and without addresses entering
/// its logs or metrics.
///
/// It carries the identifier of the email, its template and tag, the number of
/// recipients, and for a refusal or a failure the answer of the service with
/// every address masked. It is what the callbacks of `SmtpCapability.onSent`,
/// `onRefused` and `onFailed` receive. It is a `JsonModel`, registered with
/// `Models` by `SmtpCapability.open`, so a callback whose work must survive a
/// restart or be retried pushes it as is to a queue of the project.
///
/// ```dart
/// SmtpCapability.onRefused((event) async => Queue.mailAlerts.push(event));
/// SmtpCapability.onSent((event) async => metrics.count('mail.${event.tag}'));
/// ```
@immutable
final class MailEvent extends JsonModel {
  /// An event about the email [id] of [template], to [recipients]
  /// addresses.
  const MailEvent({
    required this.id,
    required this.recipients,
    this.template,
    this.tag,
    this.reason,
  });

  /// The event written in [json], as [toJson] writes it.
  factory MailEvent.fromJson(Map<String, Object?> json) => MailEvent(
    id: json['id']! as String,
    recipients: json['recipients']! as int,
    template: json['template'] as String?,
    tag: json['tag'] as String?,
    reason: json['reason'] as String?,
  );

  /// The identifier of the email, the same through every try.
  final String id;

  /// How many recipients the email went to, or was meant for.
  final int recipients;

  /// The name of the template that sent it, or null for an email built
  /// directly.
  final String? template;

  /// The name of its tag, or null.
  final String? tag;

  /// For a refusal or a failure, what the service answered, every address
  /// masked; null for a success.
  final String? reason;

  /// This event as JSON, which [MailEvent.fromJson] reads back.
  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'recipients': recipients,
    'template': template,
    'tag': tag,
    'reason': reason,
  };
}
