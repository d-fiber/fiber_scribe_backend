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

/// The phone numbers an SMS goes to, in the international form E.164.
///
/// A number is written in many ways, with spaces, dots, dashes or a
/// country code in parentheses; providers want one form, `+` then the
/// country code and the number, fifteen digits at most. Normalising at the
/// entry gives one spelling per number, so a limiter keyed on it counts
/// one person, and a table that stores it finds it again.
library;

/// The digits [raw] spells, in the form E.164, or null when it is not a
/// number in international form.
///
/// Spaces, dots, dashes and parentheses are dropped; what is left must be
/// `+` then 7 to 15 digits, the first not a zero. A national number
/// without its country code is refused rather than guessed.
///
/// ```dart
/// normalizePhone('+33 6 12 34 56 78'); // +33612345678
/// normalizePhone('06 12 34 56 78'); // null
/// ```
String? normalizePhone(String raw) {
  if (raw.length > 32) return null;
  final compact = raw.replaceAll(RegExp(r'[\s.()\-]'), '');
  return _e164.hasMatch(compact) ? compact : null;
}

/// [phone], a number in the form E.164, with all but its first three and
/// last two digits hidden, for a log line that must say which number
/// without giving it.
///
/// ```dart
/// maskPhone('+33612345678'); // +33*******78
/// ```
String maskPhone(String phone) => phone.length <= 6
    ? '*' * phone.length
    : '${phone.substring(0, 3)}${'*' * (phone.length - 5)}'
          '${phone.substring(phone.length - 2)}';

/// A number in the form E.164: `+`, a first digit that is not zero, and 6
/// to 14 more.
final RegExp _e164 = RegExp(r'^\+[1-9]\d{6,14}$');
