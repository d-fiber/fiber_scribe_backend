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

import 'package:scribe/src/types/errors/programming_error.dart';

/// Tables whose model and database disagree.
///
/// The message lists each difference with the SQL that would close it, to
/// write into a new migration after reading it: a statement suggested here
/// is never run on its own.
///
/// A model the database cannot hold fails at its first query, in the
/// middle of a request, and an owned table that lost its row-level security
/// keeps one barrier instead of two without any error. Comparing at start-up
/// turns both into a server that does not start, with the fix written out.
///
/// It is a [ProgrammingError] thrown by `Postgres.verify` and so by
/// `Postgres.migrate`. Each difference is `- what:` followed by its SQL when
/// one closes it, and `tool/draft_migration.dart` turns the same list into
/// the next migration.
///
/// Nothing catches it: a migration fixes the difference, and until then the
/// start-up throws:
///
/// ```dart
/// await Postgres.migrate(); // throws when orders lacks the column note
/// ```
final class SchemaMismatchError extends ProgrammingError {
  /// An error for [differences], one line each.
  SchemaMismatchError(List<String> differences)
    : super(
        'The database does not match the models.\n'
        '${differences.join('\n')}\n'
        'Write a migration that closes each difference, then start again.',
      );
}
