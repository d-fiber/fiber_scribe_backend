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

/// A call to a cloud provider that did not succeed.
sealed class CloudException implements Exception {
  /// An exception explained by [message].
  const CloudException(this.message);

  /// What happened, without the request body or any credential.
  final String message;

  @override
  String toString() => 'CloudException: $message';
}

/// A provider that did not answer, or answered that it cannot serve now.
///
/// The same call may succeed later.
base class CloudUnavailable extends CloudException {
  /// The failure explained by [message].
  const CloudUnavailable(super.message);
}

/// A provider that did not answer within the time given to the call.
///
/// A call that waits on purpose, such as a pull that holds until a message
/// arrives, reads it as an empty answer rather than as an outage.
final class CloudTimeout extends CloudUnavailable {
  /// The timeout explained by [message].
  const CloudTimeout(super.message);
}

/// A provider that refused the call itself.
///
/// The same call will be refused again: a missing permission, a resource
/// that does not exist, a malformed request.
final class CloudRefusal extends CloudException {
  /// A refusal with the HTTP [status], explained by [message].
  const CloudRefusal(this.status, String message) : super(message);

  /// The HTTP status of the refusal.
  final int status;
}
