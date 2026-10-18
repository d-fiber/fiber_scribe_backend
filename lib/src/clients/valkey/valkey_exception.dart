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

/// A failure talking to Valkey.
///
/// Neither case quotes the command that failed: its arguments may be keys
/// and values that belong to users.
sealed class ValkeyException implements Exception {
  /// A failure said by [message]; [ValkeyUnavailable] and
  /// [ValkeyCommandFailure] are the two.
  const ValkeyException(this.message);

  /// What went wrong.
  final String message;

  @override
  String toString() => 'ValkeyException: $message';
}

/// Valkey could not be reached, or stopped answering.
final class ValkeyUnavailable extends ValkeyException {
  /// A failure to reach Valkey, said by [message].
  const ValkeyUnavailable(super.message);
}

/// Valkey answered a command with an error, such as a wrong type.
///
/// The cluster client also throws one, before sending anything, for a
/// command Valkey would refuse there: keys in several slots, with the
/// `CROSSSLOT` code Valkey itself answers, or a command that acts on one
/// node. A caller handles both the same way.
final class ValkeyCommandFailure extends ValkeyException {
  /// The error Valkey answered, [message].
  const ValkeyCommandFailure(super.message);
}
