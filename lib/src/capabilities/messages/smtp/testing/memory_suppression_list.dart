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

import 'package:scribe/src/capabilities/messages/smtp/address/mail_address.dart';
import 'package:scribe/src/capabilities/messages/smtp/suppression/suppression_list.dart';

/// A [SuppressionList] in memory, for the tests that deliver emails without
/// a database.
///
/// ```dart
/// final suppressions = MemorySuppressionList();
/// SmtpCapability.openWith(MemoryMailer(), from: sender, suppressions: suppressions);
/// ```
final class MemorySuppressionList implements SuppressionList {
  /// The reasons of the addresses held back, by fingerprint.
  final Map<String, String> reasons = {};

  @override
  Future<Set<MailAddress>> suppressedAmong(List<MailAddress> addresses) async =>
      {
        for (final address in addresses)
          if (reasons.containsKey(fingerprint(address))) address,
      };

  @override
  Future<void> suppress(MailAddress address, String reason) async =>
      reasons.putIfAbsent(fingerprint(address), () => reason);

  @override
  Future<void> lift(MailAddress address) async =>
      reasons.remove(fingerprint(address));
}
