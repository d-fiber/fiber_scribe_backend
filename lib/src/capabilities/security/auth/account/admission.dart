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

/// What a role answers when asked whether a session may open for an
/// account that proved who it is.
///
/// A project sometimes keeps people out for reasons of its own, a region it
/// does not serve or an account waiting for review, after the password or
/// the provider has spoken. The role asks its `admits` function before
/// every session it opens, after the ban, and before an account is created,
/// so the answer holds for sign-ups as for sign-ins. Without one, every
/// account is admitted.
///
/// ```dart
/// @auth
/// AuthClient user(AuthClientBuilder a) => a
///   ..admits((account) async => account.email!.endsWith('@example.com')
///       ? const Admitted()
///       : const NotAdmitted('domain_not_served'));
/// ```
sealed class Admission {
  /// An answer, built by one of the two subclasses.
  const Admission();
}

/// The session may open.
final class Admitted extends Admission {
  /// An admission.
  const Admitted();
}

/// The session may not open, for [reason].
final class NotAdmitted extends Admission {
  /// A refusal for [reason], a word the project chose.
  const NotAdmitted(this.reason);

  /// Why, in a word the project can turn into a message, such as
  /// `region_unavailable`.
  final String reason;
}
