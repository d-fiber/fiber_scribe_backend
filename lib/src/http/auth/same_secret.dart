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

/// The comparison that proves a secret: the internal secret of a service,
/// the signature of a webhook.
library;

import 'dart:convert';

/// Whether [presented] is [secret], compared in a time that does not
/// depend on where the two first differ, so the answer time does not
/// reveal the secret character by character.
///
/// An empty [secret] proves nothing, so a variable set to an empty value
/// refuses every request with a 401 instead of failing it with a 500.
///
/// ```dart
/// sameSecret('s3cret', 's3cret'); // true
/// sameSecret('s3cret', 's3cre'); // false
/// sameSecret('', ''); // false
/// ```
bool sameSecret(String secret, String presented) {
  final expected = utf8.encode(secret);
  if (expected.isEmpty) return false;
  final given = utf8.encode(presented);
  var difference = expected.length ^ given.length;
  for (var i = 0; i < given.length; i++) {
    difference |= given[i] ^ expected[i % expected.length];
  }
  return difference == 0;
}
