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
import 'package:meta/meta.dart';
import 'package:scribe/src/capabilities/messages/smtp/address/mail_address.dart';
import 'package:scribe/src/types/errors/programming_error.dart';

/// The domains a staging server may send emails to, every other recipient
/// being held back.
///
/// A staging server often runs on a copy of the production database,
/// with the addresses of real people in it. Without a guard, testing a
/// sign-in there emails a customer. With one, only the team's own domains
/// receive anything, and the rest is held back and logged without its
/// address.
///
/// It holds a set of domains, and an address is allowed when its domain is one
/// of them or a subdomain of one. Production gives none, and every recipient is
/// allowed.
///
/// `init` reads it from `MAIL_ALLOW` and gives it to `SmtpCapability.open`.
///
/// ```dart
/// final allow = environment.optional('MAIL_ALLOW');
/// SmtpCapability.open(url, from: from, allow: allow == null ? null : AllowedDomains.parse(allow));
///
/// // MAIL_ALLOW=example.com,fiber.dev
/// // ada@example.com  is sent
/// // ada@gmail.com    is held back, logged as one recipient held
/// ```
@immutable
final class AllowedDomains {
  /// The domains [domains], such as `example.com`, in any case.
  ///
  /// Throws an [ArgumentError] for an empty list or a value that is not a
  /// domain name.
  factory AllowedDomains(Iterable<String> domains) {
    final normalized = kit.readMailDomains(domains.toList());
    if (normalized == null) {
      throw ArgumentError.value(
        domains,
        'domains',
        'must be one or more domain names',
      );
    }
    return AllowedDomains._(Set.unmodifiable(normalized));
  }

  /// The domains written in [text], separated by commas, as `MAIL_ALLOW`
  /// holds them.
  ///
  /// ```dart
  /// AllowedDomains.parse('example.com, fiber.dev');
  /// ```
  ///
  /// Throws a [ConfigurationError] naming `MAIL_ALLOW` when [text] is not
  /// such a list.
  factory AllowedDomains.parse(String text) {
    final normalized = kit.readMailDomains(text.split(','));
    if (normalized == null) {
      throw ConfigurationError.invalid(
        'MAIL_ALLOW',
        'domains separated by commas, such as example.com,fiber.dev',
      );
    }
    return AllowedDomains._(Set.unmodifiable(normalized));
  }

  /// The domains [domains], already checked.
  const AllowedDomains._(this.domains);

  /// The domains allowed, in lowercase.
  final Set<String> domains;

  /// Whether [address] may receive an email: its domain is one of [domains]
  /// or a subdomain of one.
  ///
  /// ```dart
  /// AllowedDomains(const ['fiber.dev']).allows(MailAddress('ada@team.fiber.dev')); // true
  /// AllowedDomains(const ['fiber.dev']).allows(MailAddress('ada@notfiber.dev'));   // false
  /// ```
  bool allows(MailAddress address) =>
      kit.isAllowedMailDomain(address.domain, domains.toList());
}
