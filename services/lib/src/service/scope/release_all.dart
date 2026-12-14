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

import 'dart:async';

/// Releases something, such as a service, and may be asynchronous.
typedef Release = FutureOr<void> Function();

/// Runs every one of [releases], in order, each one awaited, even when one
/// before it throws, then throws the first error once they all ran.
///
/// A release that throws must not keep the ones after it from running: they
/// would hold their timers and connections until the process ends.
Future<void> releaseAll(List<Release> releases) async {
  _ReleaseFailure? firstFailure;
  for (final release in releases) {
    try {
      await release();
    } on Object catch (error, stackTrace) {
      firstFailure ??= _ReleaseFailure(error: error, stackTrace: stackTrace);
    }
  }
  if (firstFailure != null) {
    Error.throwWithStackTrace(firstFailure.error, firstFailure.stackTrace);
  }
}

/// An error a release threw, with where it was thrown.
final class _ReleaseFailure {
  const _ReleaseFailure({required this.error, required this.stackTrace});

  /// What the release threw.
  final Object error;

  /// Where the release threw it.
  final StackTrace stackTrace;
}
