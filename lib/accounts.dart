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

/// The table of the accounts of `auth`, for a table of the project that
/// points at an account.
///
/// A row that belongs to an account, a note, an order, a profile, must go
/// with the account when it is deleted. Its table references the accounts
/// by naming `accounts` in a `Ref`, and `scribe generate` gives the column
/// the type `AccountId` and a foreign key to `__accounts__`, generating
/// nothing of the accounts themselves, which `auth` alone reads.
///
/// `accounts` lives in a library of its own rather than in
/// `package:scribe/scribe.dart`, so that a project which declares a table of
/// its own named `accounts` keeps that name unambiguous: only the file
/// that points at scribe's accounts imports this one.
///
/// ```dart
/// import 'package:scribe/accounts.dart';
/// import 'package:scribe/scribe.dart';
///
/// @database
/// DatabaseClient notes(DatabaseClientBuilder t) => t
///   ..columns(
///     (c) => c
///       ..uuid('id', primary: true)
///       ..uuid(
///         'ownerId',
///         owner: true,
///         references: const Ref(accounts, onDelete: OnChange.cascade),
///       ),
///   );
/// ```
library;

export 'src/capabilities/security/auth/tables/auth_tables.dart' show accounts;
