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
import 'package:scribe/src/capabilities/storage/database/database_capability.dart';
import 'package:scribe/src/server/capabilities/capability.dart';

/// The database, which every server opens, and whose reactions start once
/// it has migrated.
///
/// It opens Postgres with `DATABASE_URL` and the variables that go with
/// it, each optional: `DATABASE_CA_CERT`, `DATABASE_ENCRYPTION_KEYS`,
/// `DATABASE_SEARCH_KEY`, `DATABASE_READ_URL` and `DATABASE_DIRECT_URL`,
/// its pool divided among the isolates.
///
/// ```dart
/// await const DatabaseOpening().open(opening); // always true
/// ```
@internal
final class DatabaseOpening implements Capability {
  /// The opening of the database, which holds nothing.
  const DatabaseOpening();

  @override
  String get name => 'database';

  @override
  Future<bool> open(CapabilityOpening opening) async {
    final environment = opening.environment;
    await DatabaseCapability.open(
      environment.get<String>('DATABASE_URL'),
      certificateAuthority: environment.get<String?>('DATABASE_CA_CERT'),
      encryptionKeys: environment.get<String?>('DATABASE_ENCRYPTION_KEYS'),
      searchKey: environment.get<String?>('DATABASE_SEARCH_KEY'),
      readUrl: environment.get<String?>('DATABASE_READ_URL'),
      directUrl: environment.get<String?>('DATABASE_DIRECT_URL'),
      sharedBy: opening.isolates,
    );
    return true;
  }

  @override
  void start() => DatabaseCapability.start();

  @override
  Future<void> close() => DatabaseCapability.close();
}
