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

// GENERATED CODE - DO NOT MODIFY BY HAND

import 'package:scribe/scribe.dart';

/// A row of `__storage_objects__`, declared by `indexedObjects` in `lib/src/capabilities/storage/bucket/index/indexed_objects.dart`.
final class IndexedObject implements JsonModel {
  /// The row of the given columns.
  const IndexedObject({
    required this.key,
    required this.visibility,
    required this.contentType,
    required this.byteSize,
    required this.checksum,
    required this.updatedAt,
    this.blurHash,
  });

  /// The row [json] holds, as Postgres writes it.
  factory IndexedObject.fromJson(Map<String, Object?> json) =>
      _$IndexedObjectFromJson(json);

  /// The column `key` of `__storage_objects__`.
  final ObjectKey key;

  /// The column `visibility` of `__storage_objects__`.
  final Visibility visibility;

  /// The column `content_type` of `__storage_objects__`.
  final String contentType;

  /// The column `byte_size` of `__storage_objects__`.
  final int byteSize;

  /// The column `checksum` of `__storage_objects__`.
  final String checksum;

  /// The column `blur_hash` of `__storage_objects__`.
  final String? blurHash;

  /// The column `updated_at` of `__storage_objects__`.
  final DateTime updatedAt;

  @override
  Map<String, Object?> toJson() => _$IndexedObjectToJson(this);
}

IndexedObject _$IndexedObjectFromJson(Map<String, Object?> json) =>
    IndexedObject(
      key: json['key']! as ObjectKey,
      visibility: Visibility.values.byName(json['visibility']! as String),
      contentType: json['content_type']! as String,
      byteSize: (json['byte_size']! as num).toInt(),
      checksum: json['checksum']! as String,
      blurHash: json['blur_hash'] as String?,
      updatedAt: pgDecodeTimestamptz(json['updated_at']),
    );

Map<String, Object?> _$IndexedObjectToJson(IndexedObject value) => {
  'key': value.key,
  'visibility': value.visibility.name,
  'content_type': value.contentType,
  'byte_size': value.byteSize,
  'checksum': value.checksum,
  'blur_hash': value.blurHash,
  'updated_at': pgEncodeTimestamptz(value.updatedAt),
};

/// The values an insert or an upsert of [IndexedObject] writes.
///
/// The columns the database fills are not here, and a column with a
/// default or the owner may be left null: the default applies, and the
/// owner is the caller.
final class IndexedObjectDraft {
  /// A row of [IndexedObject] to write.
  const IndexedObjectDraft({
    required this.key,
    required this.visibility,
    required this.contentType,
    required this.byteSize,
    required this.checksum,
    this.blurHash,
    this.updatedAt,
  });

  /// The draft that writes [row] again, every column but those the
  /// database fills.
  factory IndexedObjectDraft.of(IndexedObject row) => IndexedObjectDraft(
    key: row.key,
    visibility: row.visibility,
    contentType: row.contentType,
    byteSize: row.byteSize,
    checksum: row.checksum,
    blurHash: row.blurHash,
    updatedAt: row.updatedAt,
  );

  /// A draft for a test: each value given, and for each other column that
  /// requires one, a sample its type and its rule accept.
  factory IndexedObjectDraft.sample({
    required ObjectKey key,
    Visibility? visibility,
    String? contentType,
    int? byteSize,
    String? checksum,
    String? blurHash,
    DateTime? updatedAt,
  }) => IndexedObjectDraft(
    key: key,
    visibility: visibility ?? Visibility.values.first,
    contentType: contentType ?? 'sample',
    byteSize: byteSize ?? 0,
    checksum: checksum ?? 'sample',
    blurHash: blurHash,
    updatedAt: updatedAt,
  );

  /// The column `key`.
  final ObjectKey key;

  /// The column `visibility`.
  final Visibility visibility;

  /// The column `content_type`.
  final String contentType;

  /// The column `byte_size`.
  final int byteSize;

  /// The column `checksum`.
  final String checksum;

  /// The column `blur_hash`.
  final String? blurHash;

  /// The column `updated_at`.
  final DateTime? updatedAt;
}

Map<String, Object?> _$IndexedObjectDraftToRow(IndexedObjectDraft value) => {
  'key': value.key,
  'visibility': value.visibility.name,
  'content_type': value.contentType,
  'byte_size': pgCheckRange(value.byteSize, 0, null, 'byteSize'),
  'checksum': value.checksum,
  'blur_hash': value.blurHash,
  if (value.updatedAt != null)
    'updated_at': pgEncodeTimestamptz(value.updatedAt!),
};

/// The typed columns of [IndexedObject], on which a `where` writes its conditions.
final class IndexedObjectWhere extends Where<IndexedObjectWhere> {
  @override
  IndexedObjectWhere fresh() => IndexedObjectWhere();

  /// The column `key`.
  TextField<IndexedObjectWhere, ObjectKey> get key =>
      text<ObjectKey>('key', (json) => json! as ObjectKey);

  /// The column `visibility`.
  Field<IndexedObjectWhere, Visibility> get visibility => equality<Visibility>(
    'visibility',
    (json) => Visibility.values.byName(json! as String),
    (value) => value.name,
  );

  /// The column `content_type`.
  TextField<IndexedObjectWhere, String> get contentType =>
      text<String>('content_type', (json) => json! as String);

  /// The column `byte_size`.
  OrderedField<IndexedObjectWhere, int> get byteSize =>
      ordered<int>('byte_size', (json) => (json! as num).toInt());

  /// The column `checksum`.
  TextField<IndexedObjectWhere, String> get checksum =>
      text<String>('checksum', (json) => json! as String);

  /// The column `blur_hash`.
  NullableTextField<IndexedObjectWhere, String> get blurHash =>
      nullableText<String>('blur_hash', (json) => json as String?);

  /// The column `updated_at`.
  OrderedField<IndexedObjectWhere, DateTime> get updatedAt =>
      ordered<DateTime>('updated_at', pgDecodeTimestamptz, pgEncodeTimestamptz);
}

/// The values an update of [IndexedObject] sets, one setter per column that may
/// be written: the key, the owner and the columns the database fills have
/// none.
final class IndexedObjectUpdate extends Updates<IndexedObjectUpdate> {
  /// Sets the column `visibility`.
  IndexedObjectUpdate visibility(Visibility value) =>
      assign('visibility', value.name);

  /// Sets the column `content_type`.
  IndexedObjectUpdate contentType(String value) =>
      assign('content_type', value);

  /// Sets the column `byte_size`.
  IndexedObjectUpdate byteSize(int value) =>
      assign('byte_size', pgCheckRange(value, 0, null, 'byteSize'));

  /// Adds [by] to the column `byte_size` in the database, `byte_size + by`, which
  /// reads no value first and so loses no change made meanwhile.
  IndexedObjectUpdate incrementByteSize(int by) => increase('byte_size', by);

  /// Sets the column `checksum`.
  IndexedObjectUpdate checksum(String value) => assign('checksum', value);

  /// Sets the column `blur_hash`.
  IndexedObjectUpdate blurHash(String? value) => assign('blur_hash', value);

  /// Sets the column `updated_at`.
  IndexedObjectUpdate updatedAt(DateTime value) =>
      assign('updated_at', pgEncodeTimestamptz(value));
}

/// The table `__storage_objects__`, whose rows are [IndexedObject], keyed by [ObjectKey]
/// and written from [IndexedObjectDraft].
final indexedObjectTable =
    TableClient<
      IndexedObject,
      ObjectKey,
      IndexedObjectWhere,
      IndexedObjectUpdate,
      IndexedObjectDraft
    >(
      const TableSchema('__storage_objects__', [
        ColumnSchema(
          name: 'key',
          sqlType: 'text',
          catalogType: 'text',
          notNull: true,
          primary: true,
          collation: 'C',
        ),
        ColumnSchema(
          name: 'visibility',
          sqlType: 'text',
          catalogType: 'text',
          notNull: true,
          check: "visibility IN ('public', 'private')",
        ),
        ColumnSchema(
          name: 'content_type',
          sqlType: 'text',
          catalogType: 'text',
          notNull: true,
        ),
        ColumnSchema(
          name: 'byte_size',
          sqlType: 'bigint',
          catalogType: 'bigint',
          notNull: true,
          check: 'byte_size >= 0',
        ),
        ColumnSchema(
          name: 'checksum',
          sqlType: 'text',
          catalogType: 'text',
          notNull: true,
        ),
        ColumnSchema(
          name: 'blur_hash',
          sqlType: 'text',
          catalogType: 'text',
          notNull: false,
        ),
        ColumnSchema(
          name: 'updated_at',
          sqlType: 'timestamptz',
          catalogType: 'timestamp with time zone',
          notNull: true,
          defaultSql: 'now()',
        ),
      ]),
      read: _$IndexedObjectFromJson,
      write: _$IndexedObjectDraftToRow,
      columns: IndexedObjectWhere.new,
      updates: IndexedObjectUpdate.new,
      key: 'key',
    );

/// The queries of [indexedObjectTable] past its owner filter.
extension IndexedObjectUnscoped
    on
        TableClient<
          IndexedObject,
          ObjectKey,
          IndexedObjectWhere,
          IndexedObjectUpdate,
          IndexedObjectDraft
        > {
  /// The queries of this table without the owner filter, for code that
  /// [system] proves serves no account: a cron, a job, a trigger, or a
  /// route after `requireService` or `requireRole`. On a table that keeps
  /// nothing, it is the conditions on its relations that it lifts.
  TableSession<
    IndexedObject,
    ObjectKey,
    IndexedObjectWhere,
    IndexedObjectUpdate,
    IndexedObjectDraft
  >
  unscoped(System system) =>
      // ignore: invalid_use_of_internal_member
      withoutOwnerFilter(system);
}

/// The tables of this project, one static member per table or view it declares,
/// and the members of `DatabaseCapability` the code of the project calls while
/// it serves. `scribe generate` writes this file from the declarations; it is
/// never edited by hand.
abstract final class Database {
  /// The table `__storage_objects__`, declared by `indexedObjects` in
  /// `lib/src/capabilities/storage/bucket/index/indexed_objects.dart`.
  static final indexedObjects = indexedObjectTable;

  /// Runs [body] in a transaction, committed when it completes and rolled back
  /// when it throws; see `DatabaseCapability.transaction`.
  static Future<T> transaction<T>(Future<T> Function() body) =>
      DatabaseCapability.transaction(body);

  /// Runs [body] in a `SERIALIZABLE` transaction, run again on a conflict; see
  /// `DatabaseCapability.serializable`.
  static Future<T> serializable<T>(Future<T> Function() body) =>
      DatabaseCapability.serializable(body);

  /// Whether the current zone runs inside a transaction.
  static bool get inTransaction => DatabaseCapability.inTransaction;

  /// Runs [sql] with [parameters] past the owner filter that [system] proves;
  /// see `DatabaseCapability.unscopedSql`.
  static Future<List<Row>> unscopedSql(
    System system,
    String sql, [
    List<Object?> parameters = const [],
  ]) => DatabaseCapability.unscopedSql(system, sql, parameters);

  /// The last [limit] changes of the row [key] of the audited [table]; see
  /// `DatabaseCapability.history`.
  static Future<List<AuditEntry>> history(
    System system,
    String table,
    Object key, {
    int limit = 1000,
  }) => DatabaseCapability.history(system, table, key, limit: limit);

  /// Removes the rows past their lifetime, and answers how many of each table;
  /// see `DatabaseCapability.purgeExpired`.
  static Future<Map<String, int>> purgeExpired(
    System system, {
    int batchSize = 1000,
  }) => DatabaseCapability.purgeExpired(system, batchSize: batchSize);

  /// The number of rows of the table of [schema] as Postgres last counted them;
  /// see `DatabaseCapability.estimatedRows`.
  static Future<int> estimatedRows(System system, TableSchema schema) =>
      DatabaseCapability.estimatedRows(system, schema);

  /// Refreshes the materialized [view]; see `DatabaseCapability.refresh`.
  static Future<void> refresh(System system, TableSchema view) =>
      DatabaseCapability.refresh(system, view);

  /// How many changes of the tables wait for their reactions; see
  /// `DatabaseCapability.changeBacklog`.
  static Future<ChangeBacklog> changeBacklog() =>
      DatabaseCapability.changeBacklog();

  /// Gives every failed change its attempts again, and answers how many; see
  /// `DatabaseCapability.retryFailedChanges`.
  static Future<int> retryFailedChanges(System system) =>
      DatabaseCapability.retryFailedChanges(system);

  /// Every row the account [ownerId] owns, table by table; see
  /// `DatabaseCapability.exportOwner`.
  static Stream<(String, Map<String, Object?>)> exportOwner(
    System system,
    String ownerId,
  ) => DatabaseCapability.exportOwner(system, ownerId);
}
