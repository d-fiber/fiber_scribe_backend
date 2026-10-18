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

import 'package:scribe/src/capabilities/security/auth/auth_capability.dart';
import 'package:scribe/src/capabilities/security/auth/limits/auth_limits.dart';
import 'package:scribe/src/capabilities/security/auth/tables/gen/database.dart';
import 'package:scribe/src/capabilities/security/auth/token/token_purpose.dart';
import 'package:scribe/src/clients/postgres/table/write/write_result.dart';
import 'package:scribe/src/http/rate_limit/rate_decision.dart';
import 'package:scribe/src/http/rate_limit/rate_limiter.dart';
import 'package:scribe/src/types/values/clock.dart';

/// Sends [accountId] a link that proves its email, and answers whether one
/// was sent; the work of `AuthCapability.requestEmailVerification`.
///
/// Nothing is sent when the mail cannot send a link, the account has no
/// email or has proven it, its role is no longer declared, or three links
/// went to the account in the last quarter of an hour. Only the last link
/// sent works.
///
/// ```dart
/// final sent = await sendEmailProof(AccountId(id));
/// ```
Future<bool> sendEmailProof(AccountId accountId) async {
  final runtime = AuthCapability.runtime;
  final account = await accountTable.find(accountId);
  final email = account?.email;
  if (account == null ||
      email == null ||
      account.emailVerifiedAt != null ||
      !runtime.messages.canSend(TokenPurpose.emailVerification)) {
    return false;
  }
  final role = runtime.roles[account.role];
  if (role == null) return false;
  if (await RateLimiter.port(
        AuthLimits.emailVerification,
        AuthLimits.accountBucket(accountId),
      )
      is Limited) {
    return false;
  }
  final link = await runtime.tokens.link(
    accountId,
    role.name,
    TokenPurpose.emailVerification,
    email,
  );
  return runtime.messages.send(
    role,
    TokenPurpose.emailVerification,
    email: email,
    secret: link,
    accountId: accountId,
  );
}

/// Spends the email link [link], and answers whether it proved the email
/// of its account; the work of `AuthCapability.verifyEmail`.
///
/// A link proves the address it was sent to: once the account holds
/// another one, the link is spent and proves nothing.
Future<bool> spendEmailProof(String link) async {
  final token = await AuthCapability.runtime.tokens.spendLink(
    link,
    TokenPurpose.emailVerification,
  );
  final accountId = token?.accountId;
  if (token == null || accountId == null) return false;
  final proved = await accountTable
      .where((o) => o.id.eq(accountId)..email.eq(token.target))
      .update((o) => o.emailVerifiedAt(Clock.now()));
  return switch (proved) {
    Written(value: 1) => true,
    _ => false,
  };
}
