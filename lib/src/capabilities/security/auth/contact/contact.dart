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

import 'package:engine/kit.dart' as kit;
import 'package:scribe/src/capabilities/messages/sms/address/phone_number.dart';
import 'package:scribe/src/capabilities/security/auth/auth_client.dart';
import 'package:scribe/src/capabilities/security/auth/limits/auth_limits.dart';
import 'package:scribe/src/capabilities/security/auth/message/auth_messages.dart';
import 'package:scribe/src/capabilities/security/auth/message/mail/auth_notice.dart';
import 'package:scribe/src/capabilities/security/auth/tables/gen/database.dart';
import 'package:scribe/src/capabilities/security/auth/token/token_purpose.dart';
import 'package:scribe/src/clients/postgres/table/write/write_result.dart';
import 'package:scribe/src/http/rate_limit/rate_limit.dart';

part 'email_contact.dart';
part 'phone_contact.dart';

/// An address an account is reached at, which a code sent to it proves:
/// its email, or its phone by SMS.
///
/// The flows that send a code, a sign-in or a sign-up without password, a
/// change of address and a new proof of the owner of a session, do the
/// same steps whichever address they use, and differ only in what an
/// address looks like, which limits count, which column holds it and what
/// carries the code. Each step asks the contact, so a flow is written
/// once and a third contact would be one more case here, which the
/// compiler makes every flow handle.
///
/// [email] and [phone] are the two contacts; a flow picks one from what
/// the caller sent, from the purpose of a token, or with [reaching] from
/// what an account holds.
///
/// ```dart
/// final address = Contact.phone.normalize(role, '+33 6 12 34 56 78');
/// final holder = await Contact.phone.holder('user', address!);
/// ```
sealed class Contact {
  /// A contact, one of [email] and [phone].
  const Contact();

  /// The email of an account, proven by a code sent by email.
  static const Contact email = EmailContact._();

  /// The phone of an account, proven by a code sent by SMS.
  static const Contact phone = PhoneContact._();

  /// The contacts, in the order an account is reached through them.
  static const List<Contact> all = [email, phone];

  /// The contact a code of [purpose] was sent to: the phone for the codes
  /// of a sign-in, a sign-up or a change by SMS, the email otherwise.
  static Contact provedBy(TokenPurpose purpose) => all.firstWhere(
    (contact) => contact.purposes.contains(purpose),
    orElse: () => email,
  );

  /// The first contact of [account] a code can reach, with its address:
  /// the email, or the phone of an account without one, or null for an
  /// account with neither.
  static (Contact, String)? reaching(Account account) {
    for (final contact in all) {
      if (contact.addressOf(account) case final address?) {
        return (contact, address);
      }
    }
    return null;
  }

  /// The name of this contact, `email` or `phone`: the method of the
  /// account event of a session it opens, and the contact that
  /// `AuthCapability.onContactChanged` is told changed.
  String get name;

  /// The purpose of a code that signs in the account holding the address.
  TokenPurpose get signInPurpose;

  /// The purpose of a code that proves the address of a sign-up.
  TokenPurpose get signUpPurpose;

  /// The purpose of a code that proves a new address for an account.
  TokenPurpose get changePurpose;

  /// The purposes of the codes this contact proves an address with.
  Set<TokenPurpose> get purposes => {
    signInPurpose,
    signUpPurpose,
    changePurpose,
  };

  /// The notice the account hears once its address on this contact
  /// changed.
  AuthNoticeKind get changeNotice;

  /// The tokens sent to the old address, which a change of address makes
  /// pointless since they prove an address the account no longer holds.
  Set<TokenPurpose> get outdatedByChange;

  /// [raw] as this contact stores it, or null when it is not an address
  /// of this contact that [role] accepts.
  String? normalize(AuthClient role, String raw);

  /// The account of the role [role] that holds [address], or null.
  Future<Account?> holder(String role, String address);

  /// The address [account] holds on this contact, or null.
  String? addressOf(Account account);

  /// When the address of [account] on this contact was proven, or null.
  DateTime? provenAt(Account account);

  /// A new account of [role] whose only address is [address] on this
  /// contact, proven at [now], as a code sent to it just did.
  Account newAccount(AccountId id, String role, String address, DateTime now);

  /// Counts [account] as holding a proven address on this contact as of
  /// [now], unless it changed its address meanwhile, and answers the
  /// account as written.
  Future<WriteResult<List<Account>>> markProven(Account account, DateTime now);

  /// Gives the account [id] the address [address] on this contact, proven
  /// at [now].
  Future<WriteResult<int>> replace(AccountId id, String address, DateTime now);

  /// The limit of the codes one caller asks for [role] on this contact,
  /// counted apart from the codes of the other contact.
  RateLimit callerLimit(AuthClient role);

  /// The limits a code sent to [address] for [role] counts on, beyond the
  /// limits of the flow that sends it.
  List<(RateLimit, String)> limitsOf(AuthClient role, String address);

  /// Sends [address] the code [secret] of [purpose] in [role], about
  /// [accountId] once the account exists, through [messages].
  ///
  /// Throws a [StateError] when nothing can carry it: no mail, or no SMS,
  /// is open, a mistake of the project rather than of the caller.
  Future<void> deliver(
    AuthMessages messages,
    AuthClient role,
    TokenPurpose purpose, {
    required String address,
    required String secret,
    AccountId? accountId,
  });

  @override
  String toString() => name;
}
