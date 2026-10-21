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

/// The migrations of the tables of `auth`, which `AuthCapability.open`
/// registers under the owner `auth` and the server applies at start-up.
///
/// They create what the `scribe.yaml` beside them declares, which the
/// server compares with the database once they ran. Their owner, their
/// names and their SQL never change once published, since a database traces them in
/// `__migrations__`: a database already migrated under the owner `auth` is
/// up to date and keeps its accounts. A change of a table is a migration
/// added at the end, never an edit of one already applied.
///
/// Every table hangs on `__accounts__` with `ON DELETE CASCADE`, so
/// deleting an account removes its credentials, devices, sessions, bans and
/// pending tokens.
///
/// Their SQL is written by the kit of `scribe/core` (`ownMigrationsOf`), the
/// same to the byte for a project in every language, since each applied
/// migration is recorded with the checksum of its SQL.
final List<Migration> authMigrations = kitMigrations('auth');
