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

/// The migrations of the crons, which `CronCapability.open` registers under
/// `cron` when the crons open with a database.
///
/// `__cron_state__` holds one row per cron that ever ran or was paused,
/// written by `PostgresStateStore`: `name` is the name of the cron, its
/// key; `paused` its pause across the fleet; `last_try` the JSON of its last
/// try, with the type of its error and never its message; `last_success`
/// the end of its last success; `updated_at` the last write. The rows of a
/// cron renamed or removed stay, a few bytes each, and say nothing to the
/// crons of the project, which are read by name.
///
/// Their SQL is written by the kit of `scribe/core` (`ownMigrationsOf`), the
/// same to the byte for a project in every language, since each applied
/// migration is recorded with the checksum of its SQL.
final List<Migration> cronMigrations = kitMigrations('cron');
