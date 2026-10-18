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

import 'package:scribe/src/capabilities/messages/sms/message/sms_message.dart';
import 'package:scribe/src/clients/cloud/http/cloud_exception.dart';

/// A provider that takes an SMS and delivers it: Twilio, Amazon SNS,
/// Vonage, Brevo or OVHcloud, chosen by the scheme of `SMS_URL`.
///
/// Each driver turns a message into the one call its provider documents,
/// and reports how it ended in the two ways the queue understands: a
/// [CloudUnavailable] when the provider is down or overloaded, which the
/// queue tries again, and a [CloudRefusal] when it refused this message for
/// good, a number it cannot reach or credentials it does not accept, which
/// trying again would not change. Some providers answer 200 to a refusal,
/// with the refusal in the body; their driver reads it and throws.
///
/// ```dart
/// final sender = SmsUrl.sender(environment.get<String>('SMS_URL'));
/// await sender.send(SmsMessage(to: '+33612345678', text: 'Your code is 123456'));
/// ```
abstract interface class SmsSender {
  /// Hands [message] to the provider.
  ///
  /// Throws a [CloudUnavailable] to be tried again, or a [CloudRefusal]
  /// for good.
  Future<void> send(SmsMessage message);

  /// Releases the connections to the provider.
  void close();
}

/// The longest a driver waits for one answer of its provider, ten seconds.
///
/// A call first waits for its connection, five seconds at most, then for
/// the answer within this, so one call ends within fifteen seconds, and a
/// message, the read of the clock of OVHcloud before its first one
/// included, within the twenty-five seconds of `SmsCapability.limit`, under
/// the thirty the queue gives it. A provider answers a message in well
/// under a second when it is up.
///
/// ```dart
/// CloudClient(timeout: providerTimeout);
/// ```
const Duration providerTimeout = Duration(seconds: 10);
