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

/// The declaration of the index of the stored files, from which the
/// generator of `scribe_cli` writes `gen/database.dart` beside it.
///
/// scribe cannot run `scribe_cli`, which depends on it, so the generated file
/// is committed, and the test `model_golden_test.dart` of `scribe_cli`
/// generates it again from this declaration and compares the two, byte for
/// byte. A change here is followed by that test, which names the file to
/// copy back.
library;

import 'package:scribe/src/capabilities/capability.dart';
import 'package:scribe/src/capabilities/storage/bucket/index/stored_object.dart';
import 'package:scribe/src/capabilities/storage/bucket/visibility.dart';
import 'package:scribe/src/capabilities/storage/database/database_client.dart';
import 'package:scribe/src/capabilities/storage/database/declaration/check.dart';
import 'package:scribe/src/capabilities/storage/database/declaration/default.dart';

/// The table `__storage_objects__`, one row per stored object, which the
/// storage writes on each upload and reads on each lookup and listing.
///
/// The bytes live in the bucket of their visibility; the row says where,
/// what they are and when they were written, so that a listing reads one
/// table rather than a bucket. Its key keeps the collation `C`, so that
/// `startsWith` and the order of a listing compare bytes, whatever the
/// collation of the database.
///
/// ```dart
/// await indexedObjectTable.find(ObjectKey('avatars/42'));
/// ```
@database
DatabaseClient indexedObjects(DatabaseClientBuilder t) => t
  ..tableName('__storage_objects__')
  ..columns(
    (c) => c
      ..text<ObjectKey>('key', primary: true, collation: 'C')
      ..text<Visibility>('visibility')
      ..text('contentType')
      ..bigint('byteSize', check: const Check.atLeast(0))
      ..text('checksum')
      ..text('blurHash', nullable: true)
      ..timestamptz('updatedAt', defaultsTo: Default.now),
  );
