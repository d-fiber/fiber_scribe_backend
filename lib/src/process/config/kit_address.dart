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

import 'package:engine/kit.dart';
import 'package:scribe/src/types/errors/programming_error.dart';

/// The settings [read] takes from the kit's reading of an address, an
/// [AddressRefusal] turned into the [ConfigurationError] scribe reports.
///
/// The engine reads `DATABASE_URL`, `VALKEY_URL`, `MAIL_URL`, `SMS_URL`,
/// `QUEUE_URL` and `BUCKET_URL` so that every language accepts and refuses
/// the same addresses; every one of them is refused the one way, naming
/// the variable and what it expected, and this gives it the wording of
/// every other refusal of the environment.
///
/// ```dart
/// final address = configuredAddress(() => readMailAddress(raw));
/// ```
T configuredAddress<T>(T Function() read) {
  try {
    return read();
  } on AddressRefusal catch (refusal) {
    throw refusal.unsupportedScheme
        ? ConfigurationError.unsupportedScheme(
            refusal.variable,
            refusal.expected,
          )
        : ConfigurationError.invalid(refusal.variable, refusal.expected);
  }
}
