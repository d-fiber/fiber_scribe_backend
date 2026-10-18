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

import 'package:scribe/src/capabilities/messages/smtp/address/mail_address.dart';
import 'package:scribe/src/capabilities/messages/smtp/suppression/suppression_list.dart';
import 'package:scribe/src/clients/postgres/database/database.dart';
import 'package:scribe/src/clients/postgres/sql/raw/column.dart';
import 'package:scribe/src/types/scope/system.dart';

/// The [SuppressionList] of the server, in the table `__mail_suppressions__`
/// of Postgres.
///
/// It lives in Postgres rather than Valkey because the list is data the
/// project must keep when it changes target, and Valkey does not move with
/// a dump.
///
/// It keeps one row per address held back, by its fingerprint, with the
/// reason and the instant of the refusal. The table has no owner, and is
/// read and written past the owner filter under the proof `mail`, each
/// statement logging its bypass.
///
/// `SmtpCapability.open` uses it; nothing else needs to build one.
///
/// ```dart
/// SmtpCapability.openWith(mailer, from: sender, suppressions: const PostgresSuppressionList());
/// ```
final class PostgresSuppressionList implements SuppressionList {
  /// The list in `__mail_suppressions__`.
  const PostgresSuppressionList();

  /// The proof the queries run under, named after mail.
  static const System _system = System.trusted('mail');

  /// The fingerprint column, as the queries read it.
  static const Column<String> _addressHash = Column('address_hash');

  @override
  Future<Set<MailAddress>> suppressedAmong(List<MailAddress> addresses) async {
    if (addresses.isEmpty) return const {};
    final byFingerprint = {
      for (final address in addresses) fingerprint(address): address,
    };
    final rows = await Postgres.unscopedSql(
      _system,
      'SELECT address_hash FROM __mail_suppressions__ '
      r'WHERE address_hash = ANY($1::text[])',
      [byFingerprint.keys.toList()],
    );
    return {for (final row in rows) byFingerprint[row.get(_addressHash)]!};
  }

  @override
  Future<void> suppress(MailAddress address, String reason) =>
      Postgres.unscopedSql(
        _system,
        'INSERT INTO __mail_suppressions__ (address_hash, reason) '
        r'VALUES ($1, $2) ON CONFLICT (address_hash) DO NOTHING',
        [fingerprint(address), reason],
      );

  @override
  Future<void> lift(MailAddress address) => Postgres.unscopedSql(
    _system,
    r'DELETE FROM __mail_suppressions__ WHERE address_hash = $1',
    [fingerprint(address)],
  );
}
