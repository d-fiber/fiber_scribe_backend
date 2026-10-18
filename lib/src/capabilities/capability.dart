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

/// The annotation by which scribe declares its own tables.
library;

/// The mark of a top-level function of scribe that declares one of its
/// own tables, such as `accounts` or the index of the stored files.
///
/// A project declares its tables, like everything else it uses, in
/// `scribe.yaml`, and the generator of `scribe_cli` refuses a function of
/// its `lib/` annotated as a declaration. scribe keeps its tables as
/// functions beside the code that reads them: the generator reads them by
/// the type of this annotation and its [name] when a project references
/// one, and writes their code, with its option for the tables of scribe,
/// in the `gen/` folder beside them. The constructor is private, and
/// [database] is its only value; this library is not exported.
///
/// ```dart
/// @database
/// DatabaseClient accounts(DatabaseClientBuilder t) => t
///   ..columns((c) => c..uuid('id', primary: true, defaultsTo: Default.uuid));
/// ```
final class Capability {
  /// The annotation of the capability [name].
  const Capability._(this.name);

  /// The name of the capability, `database`.
  final String name;
}

/// Marks a function of scribe that declares a table, a view or a
/// composite type with a `DatabaseClientBuilder`.
const Capability database = Capability._('database');
