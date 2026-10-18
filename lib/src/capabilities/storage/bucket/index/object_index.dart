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

import 'package:scribe/src/capabilities/storage/bucket/index/gen/database.dart';
import 'package:scribe/src/capabilities/storage/bucket/index/stored_object.dart';
import 'package:scribe/src/clients/postgres/table/write/write_result.dart';
import 'package:scribe/src/types/pagination/page.dart';
import 'package:scribe/src/types/pagination/page_request.dart';

/// The object indexed at [key], or null.
Future<IndexedObject?> findObject(ObjectKey key) =>
    indexedObjectTable.find(key);

/// Writes [object] into the index, replacing the row of the same key, and
/// answers the row as stored.
Future<WriteResult<IndexedObject>> indexObject(IndexedObjectDraft object) =>
    indexedObjectTable.upsert(object);

/// The objects whose key starts with [prefix], in key order.
///
/// `startsWith` escapes `%`, `_` and `\`, so `user_1/` never lists
/// `userX1/`.
Future<Page<IndexedObject>> objectsUnder(String prefix, PageRequest request) =>
    indexedObjectTable
        .where((o) => o.key.startsWith(prefix))
        .order((o) => o.key)
        .page(request);

/// Up to [count] objects whose key starts with [prefix], for a removal.
Future<List<IndexedObject>> firstObjectsUnder(String prefix, int count) =>
    indexedObjectTable
        .where((o) => o.key.startsWith(prefix))
        .order((o) => o.key)
        .limit(count)
        .get();

/// Removes the rows of [keys] from the index.
Future<WriteResult<int>> forgetObjects(Iterable<ObjectKey> keys) =>
    indexedObjectTable.where((o) => o.key.isIn(keys)).delete();
