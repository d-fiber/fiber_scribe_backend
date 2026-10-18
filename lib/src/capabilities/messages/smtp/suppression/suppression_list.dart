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

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:scribe/src/capabilities/messages/smtp/address/mail_address.dart';

/// The addresses the mail no longer sends to, because a service refused
/// them for good.
///
/// An address a server refused as unknown stays unknown. Sending to it
/// again spends the quota of the service and hurts the reputation of the
/// sender, which providers measure by how often it mails dead addresses.
/// The list remembers the refusal, and every later email to that address is
/// held back before it reaches the service.
///
/// It is a set of addresses, each kept by its [fingerprint] rather than in
/// clear, with the reason of its refusal. In production it lives in
/// Postgres, so it moves with the data when the server changes target.
///
/// The delivery asks it before each send and fills it on a refusal that
/// names its recipient; a project lifts an address that works again
/// through `SmtpCapability.unsuppress`.
///
/// ```dart
/// await SmtpCapability.unsuppress(MailAddress('ada@example.com')); // the mailbox exists again
/// ```
abstract interface class SuppressionList {
  /// The addresses of [addresses] this list holds back.
  Future<Set<MailAddress>> suppressedAmong(List<MailAddress> addresses);

  /// Holds back [address] from now on, refused for [reason], a reply of the
  /// service with every address masked.
  Future<void> suppress(MailAddress address, String reason);

  /// Lets [address] receive emails again.
  Future<void> lift(MailAddress address);
}

/// The fingerprint [address] is kept by: the SHA-256 of its address in
/// lowercase, in hex.
///
/// The address itself is not kept, so a dump of the list does not hand out
/// a list of addresses; anyone who knows an address can still tell whether
/// it is held back, which is all the list is for.
String fingerprint(MailAddress address) =>
    sha256.convert(utf8.encode(address.email.toLowerCase())).toString();
