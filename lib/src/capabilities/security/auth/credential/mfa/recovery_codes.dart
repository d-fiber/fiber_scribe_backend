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

import 'dart:math';

/// The codes of a second factor that work once each, for the day the
/// authenticator app is lost.
///
/// Without them, a lost phone locks its owner out of an account that asks
/// for a second factor, and the only way back is a support desk, which an
/// attacker can talk to as well. Ten codes are given when the factor is
/// confirmed, shown once; each has ten characters of base32 (50 bits),
/// written `ABCDE-FGHIJ`, and is stored as an HMAC under the token secret.
///
/// ```dart
/// final codes = RecoveryCodes.draw(); // ['K7QXM-2PZRA', ...]
/// RecoveryCodes.normalize(' k7qxm 2pzra '); // K7QXM2PZRA
/// ```
abstract final class RecoveryCodes {
  /// How many codes are given at once.
  static const int count = 10;

  /// The source of the codes.
  static final Random _random = Random.secure();

  /// A new set of [count] codes, as their owner reads them.
  static List<String> draw() => [
    for (var index = 0; index < count; index++) _code(),
  ];

  /// [raw] in upper case, without spaces nor dashes, as it is hashed; null
  /// when it is not ten characters of base32.
  static String? normalize(String raw) {
    final compact = raw.toUpperCase().replaceAll(RegExp(r'[\s-]'), '');
    return RegExp(r'^[A-Z2-7]{10}$').hasMatch(compact) ? compact : null;
  }

  /// One code of ten characters of base32, split in two by a dash.
  static String _code() {
    const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
    final characters = List.generate(10, (_) => alphabet[_random.nextInt(32)]);
    return '${characters.take(5).join()}-${characters.skip(5).join()}';
  }
}
