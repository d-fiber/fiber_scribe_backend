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

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:meta/meta.dart';

/// One change to the schema, never edited once applied, numbered by its
/// place in the list of its owner.
///
/// A database that several instances and several targets share must
/// reach the same schema everywhere, in the same steps, and a step already
/// run must not silently become another. A migration is that step, and its
/// checksum lets the start-up refuse a step edited after it ran.
///
/// A migration holds a name, the SQL, and whether it runs in a transaction.
/// A project writes its own as `.sql` files in `migrations/v1/`,
/// `migrations/v2/` and so on, which `Migrations.read` turns into one
/// migration per folder; scribe writes those of its capabilities in Dart, so
/// they travel inside the binary. A migration only uses SQL that Postgres
/// accepts on every target, the same on a VPS, Cloud SQL and RDS.
///
/// A list of migrations, in order, goes to `Migrations.register`:
///
/// ```dart
/// const orderMigrations = [
///   Migration('create_orders', '''
///     CREATE TABLE orders (
///       id uuid PRIMARY KEY,
///       owner_id uuid NOT NULL,
///       status text NOT NULL,
///       created_at timestamptz NOT NULL DEFAULT now()
///     );
///     CREATE INDEX orders_owner_id ON orders (owner_id);
///   '''),
/// ];
/// ```
@immutable
final class Migration {
  /// The migration named [name] that runs [sql].
  ///
  /// Its number is its place in the list, from 1: a migration is added at
  /// the end, never inserted, removed or moved, and the checksum recorded
  /// for each number stops the start-up when one is.
  const Migration(this.name, this.sql) : transactional = true;

  /// The migration named [name] that runs [sql], one statement, outside a
  /// transaction: `CREATE INDEX CONCURRENTLY IF NOT EXISTS ...`, which
  /// builds an index without locking the writes of its table.
  ///
  /// It is recorded once its statement succeeds, so a start-up that stops
  /// in between runs it again: the statement says `IF NOT EXISTS`. An index
  /// whose concurrent build failed stays in the database marked invalid;
  /// before such a migration, the invalid indexes of the schema are
  /// dropped, so that `IF NOT EXISTS` never takes one for a built index.
  const Migration.concurrently(this.name, this.sql) : transactional = false;

  /// Whether [sql] runs in a transaction with the row that records it.
  final bool transactional;

  /// What it does, in a few words, for the `name` column of `__migrations__`
  /// and the log.
  final String name;

  /// The statements it runs, in one transaction unless [transactional] is
  /// false, sent in the simple query protocol so that several may follow
  /// each other.
  final String sql;

  /// The SHA-256 of [sql], recorded when applied and compared afterwards.
  String get checksum => sha256.convert(utf8.encode(sql)).toString();
}
