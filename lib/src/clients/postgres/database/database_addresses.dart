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

import 'package:meta/meta.dart';

import '../../../types/errors/programming_error.dart';
import '../connection/database_url.dart';

/// The addresses `Postgres.open` connects to: the database, the direct
/// address behind a pooler in transaction mode, and the read replica.
///
/// A pooler in transaction mode does not keep a session, which the
/// migrations, the jobs that run once and the check of the schema hold:
/// they go through the direct address, which must then be given and must
/// name Postgres itself.
///
/// ```dart
/// final addresses = DatabaseAddresses.parse(
///   'postgres://app:secret@pooler:6432/app?pooler=transaction',
///   directUrl: 'postgres://app:secret@db:5432/app',
/// );
/// addresses.direct?.transactionPooler; // false
/// ```
@internal
final class DatabaseAddresses {
  /// The addresses [url], [readUrl] and [directUrl] name, the variables
  /// `DATABASE_URL`, `DATABASE_READ_URL` and `DATABASE_DIRECT_URL`, each
  /// trusting [certificateAuthority] alone and sharing its pool among
  /// [sharedBy] isolates.
  ///
  /// Throws a [ConfigurationError] when [url] is not usable, or says
  /// `pooler=transaction` while [directUrl] is not given or names a pooler
  /// too.
  factory DatabaseAddresses.parse(
    String url, {
    String? certificateAuthority,
    String? readUrl,
    String? directUrl,
    int sharedBy = 1,
  }) {
    final main = DatabaseUrl.parse(
      url,
      certificateAuthority: certificateAuthority,
      sharedBy: sharedBy,
    );
    DatabaseUrl? direct;
    if (main.transactionPooler) {
      if (directUrl == null || directUrl.isEmpty) {
        throw ConfigurationError.missing('DATABASE_DIRECT_URL');
      }
      direct = DatabaseUrl.parse(
        directUrl,
        certificateAuthority: certificateAuthority,
        variable: 'DATABASE_DIRECT_URL',
        application: 'backend-direct',
        sharedBy: sharedBy,
      );
      if (direct.transactionPooler) {
        throw ConfigurationError.invalid(
          'DATABASE_DIRECT_URL',
          'an address of Postgres itself, not of a pooler',
        );
      }
    }
    final replica = readUrl == null || readUrl.isEmpty
        ? null
        : DatabaseUrl.parse(
            readUrl,
            certificateAuthority: certificateAuthority,
            variable: 'DATABASE_READ_URL',
            application: 'backend-replica',
            sharedBy: sharedBy,
          );
    return DatabaseAddresses._(main, direct: direct, replica: replica);
  }

  /// The addresses [main], [direct] and [replica].
  const DatabaseAddresses._(this.main, {required this.direct, required this.replica});

  /// The address of `DATABASE_URL`.
  final DatabaseUrl main;

  /// The address of `DATABASE_DIRECT_URL`, given only behind a pooler in
  /// transaction mode.
  final DatabaseUrl? direct;

  /// The address of `DATABASE_READ_URL`, or null without a replica.
  final DatabaseUrl? replica;
}
