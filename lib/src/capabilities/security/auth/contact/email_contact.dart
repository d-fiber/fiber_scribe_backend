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

part of 'contact.dart';

/// The email of an account: trimmed and in lower case, and proven by a
/// code sent by email.
final class EmailContact extends Contact {
  /// The email contact, [Contact.email].
  const EmailContact._();

  @override
  String get name => 'email';

  @override
  TokenPurpose get signInPurpose => TokenPurpose.emailSignIn;

  @override
  TokenPurpose get signUpPurpose => TokenPurpose.signUp;

  @override
  TokenPurpose get changePurpose => TokenPurpose.emailChange;

  @override
  AuthNoticeKind get changeNotice => AuthNoticeKind.emailChanged;

  @override
  Set<TokenPurpose> get outdatedByChange => const {
    TokenPurpose.signIn,
    TokenPurpose.passwordReset,
    TokenPurpose.emailVerification,
    TokenPurpose.emailSignIn,
    TokenPurpose.reauthentication,
  };

  @override
  String? normalize(AuthClient role, String raw) => normalizeEmail(raw);

  @override
  Future<Account?> holder(String role, String address) =>
      accountTable.where((o) => o.role.eq(role)..email.eq(address)).one();

  @override
  String? addressOf(Account account) => account.email;

  @override
  DateTime? provenAt(Account account) => account.emailVerifiedAt;

  @override
  Account newAccount(
    AccountId id,
    String role,
    String address,
    DateTime now,
  ) => Account(
    id: id,
    role: role,
    email: address,
    emailVerifiedAt: now,
    createdAt: now,
  );

  @override
  Future<WriteResult<List<Account>>> markProven(
    Account account,
    DateTime now,
  ) => accountTable
      .where((o) => o.id.eq(account.id)..email.eq(account.email))
      .updateReturning((o) => o.emailVerifiedAt(now));

  @override
  Future<WriteResult<int>> replace(
    AccountId id,
    String address,
    DateTime now,
  ) => accountTable
      .where((o) => o.id.eq(id))
      .update((o) => o.email(address)..emailVerifiedAt(now));

  @override
  RateLimit callerLimit(AuthClient role) =>
      AuthLimits.emailCodeCaller(role.name);

  @override
  List<(RateLimit, String)> limitsOf(AuthClient role, String address) => [
    (AuthLimits.emailCodeTarget(role.name), AuthLimits.targetBucket(address)),
  ];

  @override
  Future<void> deliver(
    AuthMessages messages,
    AuthClient role,
    TokenPurpose purpose, {
    required String address,
    required String secret,
    AccountId? accountId,
  }) async {
    if (!messages.canSend(purpose)) {
      throw StateError(
        'The code of ${purpose.name} of the role ${role.name} cannot be '
        'sent: open the mail first.',
      );
    }
    await messages.send(
      role,
      purpose,
      email: address,
      secret: secret,
      accountId: accountId,
    );
  }
}

/// [raw] trimmed and in lower case, or null when it is not an email.
///
/// The check is the shape every address has, a local part, an `@` and a
/// domain with a dot, within the 254 characters SMTP allows; deciding
/// whether the address receives mail is the job of the verification link.
///
/// ```dart
/// normalizeEmail(' Ada@Example.com '); // ada@example.com
/// ```
String? normalizeEmail(String raw) {
  final email = raw.trim().toLowerCase();
  if (email.length > 254) return null;
  return RegExp(r'^[^@\s]{1,64}@[^@\s]+\.[^@\s]+$').hasMatch(email)
      ? email
      : null;
}
