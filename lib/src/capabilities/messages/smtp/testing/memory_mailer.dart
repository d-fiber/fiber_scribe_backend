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

import 'package:scribe/src/capabilities/messages/smtp/message/email.dart';
import 'package:scribe/src/capabilities/messages/smtp/transport/mailer.dart';

/// A [Mailer] that keeps what it is given, for the tests that go through the
/// queue or the delivery.
///
/// A test of the delivery wants to know what reached the service, without
/// a server; `SmtpCapability.fake` catches emails earlier, before the queue, and does not
/// exercise the delivery.
///
/// It keeps every email sent, in order, with its attachments.
/// It never fails; a test that needs a failure gives its own mailer.
///
/// ```dart
/// final mailer = MemoryMailer();
/// SmtpCapability.openWith(mailer, from: MailAddress('no-reply@fiber.dev'));
/// await SmtpCapability.deliver(email);
/// expect(mailer.sent.single.subject, 'Welcome');
/// expect(mailer.sent.single.attachments.single.filename, 'invoice.pdf');
/// ```
final class MemoryMailer implements Mailer {
  /// The emails sent, in order.
  final List<Email> sent = [];

  @override
  Future<void> send(Email email) async => sent.add(email);

  @override
  Future<void> close() async {}
}
