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

/// The UTC moment [at] in the basic ISO 8601 form both AWS Signature V4
/// and Google V4 signing sign, such as `20261003T142500Z`.
///
/// ```dart
/// basicIsoTimestamp(DateTime.utc(2026, 10, 3, 14, 25)); // 20261003T142500Z
/// ```
String basicIsoTimestamp(DateTime at) {
  final utc = at.toUtc();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${utc.year.toString().padLeft(4, '0')}${two(utc.month)}'
      '${two(utc.day)}T${two(utc.hour)}${two(utc.minute)}${two(utc.second)}Z';
}

/// Checks that [expires], the lifetime of a presigned URL, is from one
/// second to seven days, the bounds both S3 and Cloud Storage accept.
///
/// A URL carries its lifetime in whole seconds, cut down, so a lifetime
/// under one second would be signed as `0`, which both providers refuse
/// when the URL is read. Rounding it up to one second instead would hand
/// out a URL valid longer than asked, so it is refused. A lifetime above
/// one second loses its fraction, which makes the URL expire a little
/// sooner than asked, never later.
///
/// Throws an [ArgumentError] on `expires` otherwise.
///
/// ```dart
/// checkPresignedLifetime(const Duration(minutes: 15)); // passes
/// checkPresignedLifetime(const Duration(milliseconds: 500)); // throws
/// checkPresignedLifetime(const Duration(days: 8)); // throws
/// ```
void checkPresignedLifetime(Duration expires) {
  if (expires < const Duration(seconds: 1) ||
      expires > const Duration(days: 7)) {
    throw ArgumentError.value(expires, 'expires', 'must be from 1 s to 7 days');
  }
}
