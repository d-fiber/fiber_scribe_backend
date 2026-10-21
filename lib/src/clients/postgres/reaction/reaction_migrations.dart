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

import 'package:scribe/src/clients/postgres/evolution/migrations/migration.dart';
import 'package:scribe/src/clients/postgres/evolution/migrations/own_migrations.dart';

/// The outbox of the reactions, applied by `Postgres.migrate` under the
/// owner `trigger`.
///
/// The first three keep the names and the text a database already
/// recorded under the owner `trigger`, so that it goes on without
/// re-running them. Version 1 is a shared capture function; version 2
/// drops it, since each watched table gets a function of its own, and
/// recreates the outbox; version 3 adds the claim of a change. Version 4
/// gives each change its attempts: the reactions run straight from the
/// outbox, and a change waits there between attempts and, once failed, for
/// a fix. Version 5 records which table and operation some release still
/// reacts to, and when an instance last said so, seeded from the Postgres
/// triggers already installed, so that an instance of one release never
/// removes what an instance of another release captures. Version 6 records
/// when a release last reacted to each, rather than only watching it, so
/// that an operation only the realtime of a table watches is captured
/// while the table is followed; the rows already there count as reacted
/// to, and keep their capture whole until no release declares them for a
/// day. Everything is
/// standard PL/pgSQL, without any extension, so that it runs the same on a
/// container, Cloud SQL and RDS, and travels in a dump.
///
/// Their SQL is written by the kit of `scribe/core` (`ownMigrationsOf`), the
/// same to the byte for a project in every language, since each applied
/// migration is recorded with the checksum of its SQL.
final List<Migration> reactionMigrations = kitMigrations('trigger');
