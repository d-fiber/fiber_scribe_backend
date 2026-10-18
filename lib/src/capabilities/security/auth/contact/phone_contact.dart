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

/// The phone of an account: a number in the form E.164 that starts with a
/// prefix its role accepts, proven by a code sent by SMS.
///
/// An SMS costs the project money and can be pointed at premium numbers,
/// so a code by SMS also counts on the hourly budget of the role.
final class PhoneContact extends Contact {
  /// The phone contact, [Contact.phone].
  const PhoneContact._();

  @override
  String get name => 'phone';

  @override
  TokenPurpose get signInPurpose => TokenPurpose.phoneSignIn;

  @override
  TokenPurpose get signUpPurpose => TokenPurpose.phoneSignUp;

  @override
  TokenPurpose get changePurpose => TokenPurpose.phoneChange;

  @override
  AuthNoticeKind get changeNotice => AuthNoticeKind.phoneChanged;

  @override
  Set<TokenPurpose> get outdatedByChange => const {};

  @override
  String? normalize(AuthClient role, String raw) =>
      switch (normalizePhone(raw)) {
        final phone? when role.acceptsPhone(phone) => phone,
        _ => null,
      };

  @override
  Future<Account?> holder(String role, String address) =>
      accountTable.where((o) => o.role.eq(role)..phone.eq(address)).one();

  @override
  String? addressOf(Account account) => account.phone;

  @override
  DateTime? provenAt(Account account) => account.phoneVerifiedAt;

  @override
  Account newAccount(
    AccountId id,
    String role,
    String address,
    DateTime now,
  ) => Account(
    id: id,
    role: role,
    phone: address,
    phoneVerifiedAt: now,
    createdAt: now,
  );

  @override
  Future<WriteResult<List<Account>>> markProven(
    Account account,
    DateTime now,
  ) => accountTable
      .where((o) => o.id.eq(account.id)..phone.eq(account.phone))
      .updateReturning((o) => o.phoneVerifiedAt(now));

  @override
  Future<WriteResult<int>> replace(
    AccountId id,
    String address,
    DateTime now,
  ) => accountTable
      .where((o) => o.id.eq(id))
      .update((o) => o.phone(address)..phoneVerifiedAt(now));

  @override
  RateLimit callerLimit(AuthClient role) =>
      AuthLimits.phoneCodeCaller(role.name);

  @override
  List<(RateLimit, String)> limitsOf(AuthClient role, String address) => [
    (AuthLimits.phoneCodeTarget(role.name), AuthLimits.targetBucket(address)),
    (AuthLimits.smsBudget(role.name, role.smsHourlyLimit), AuthLimits.everyone),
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
    if (!messages.canSendSms) {
      throw StateError(
        'The code of ${purpose.name} of the role ${role.name} cannot be '
        'sent: open the SMS first.',
      );
    }
    await messages.sendSms(
      role,
      purpose,
      phone: address,
      secret: secret,
      accountId: accountId,
    );
  }
}
