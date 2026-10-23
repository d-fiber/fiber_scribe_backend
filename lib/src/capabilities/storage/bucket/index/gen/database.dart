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

/// A row of `__storage_objects__`, declared by `indexedObjects` in `scribe.yaml`.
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

/// The identifier of a row of [PendingUpload].
extension type const PendingUploadId(String value) implements String {}

/// A row of `__storage_uploads__`, declared by `pendingUploads` in `scribe.yaml`.
final class PendingUpload implements JsonModel {
  /// The row of the given columns.
  const PendingUpload({
    required this.id,
    required this.path,
    required this.handle,
    required this.name,
    required this.byteSize,
    required this.received,
    required this.expiresAt,
    required this.createdAt,
    this.account,
    this.data,
  });

  /// The row [json] holds, as Postgres writes it.
  factory PendingUpload.fromJson(Map<String, Object?> json) =>
      _$PendingUploadFromJson(json);

  /// The column `id` of `__storage_uploads__`.
  final PendingUploadId id;

  /// The column `path` of `__storage_uploads__`.
  final String path;

  /// The column `account` of `__storage_uploads__`.
  final String? account;

  /// The column `handle` of `__storage_uploads__`.
  final String handle;

  /// The column `name` of `__storage_uploads__`.
  final String name;

  /// The column `byte_size` of `__storage_uploads__`.
  final int byteSize;

  /// The column `received` of `__storage_uploads__`.
  final int received;

  /// The column `data` of `__storage_uploads__`.
  final String? data;

  /// The column `expires_at` of `__storage_uploads__`.
  final DateTime expiresAt;

  /// The column `created_at` of `__storage_uploads__`.
  final DateTime createdAt;

  @override
  Map<String, Object?> toJson() => _$PendingUploadToJson(this);
}

PendingUpload _$PendingUploadFromJson(Map<String, Object?> json) =>
    PendingUpload(
      id: json['id']! as PendingUploadId,
      path: json['path']! as String,
      account: json['account'] as String?,
      handle: json['handle']! as String,
      name: json['name']! as String,
      byteSize: (json['byte_size']! as num).toInt(),
      received: (json['received']! as num).toInt(),
      data: json['data'] as String?,
      expiresAt: pgDecodeTimestamptz(json['expires_at']),
      createdAt: pgDecodeTimestamptz(json['created_at']),
    );

Map<String, Object?> _$PendingUploadToJson(PendingUpload value) => {
  'id': value.id,
  'path': value.path,
  'account': value.account,
  'handle': value.handle,
  'name': value.name,
  'byte_size': value.byteSize,
  'received': value.received,
  'data': value.data,
  'expires_at': pgEncodeTimestamptz(value.expiresAt),
  'created_at': pgEncodeTimestamptz(value.createdAt),
};

/// The values an insert or an upsert of [PendingUpload] writes.
///
/// The columns the database fills are not here, and a column with a
/// default or the owner may be left null: the default applies, and the
/// owner is the caller.
final class PendingUploadDraft {
  /// A row of [PendingUpload] to write.
  const PendingUploadDraft({
    required this.id,
    required this.path,
    required this.handle,
    required this.name,
    required this.byteSize,
    required this.expiresAt,
    this.account,
    this.received,
    this.data,
    this.createdAt,
  });

  /// The draft that writes [row] again, every column but those the
  /// database fills.
  factory PendingUploadDraft.of(PendingUpload row) => PendingUploadDraft(
    id: row.id,
    path: row.path,
    account: row.account,
    handle: row.handle,
    name: row.name,
    byteSize: row.byteSize,
    received: row.received,
    data: row.data,
    expiresAt: row.expiresAt,
    createdAt: row.createdAt,
  );

  /// A draft for a test: each value given, and for each other column that
  /// requires one, a sample its type and its rule accept.
  factory PendingUploadDraft.sample({
    required PendingUploadId id,
    String? path,
    String? account,
    String? handle,
    String? name,
    int? byteSize,
    int? received,
    String? data,
    DateTime? expiresAt,
    DateTime? createdAt,
  }) => PendingUploadDraft(
    id: id,
    path: path ?? 'sample',
    account: account,
    handle: handle ?? 'sample',
    name: name ?? 'sample',
    byteSize: byteSize ?? 1,
    received: received,
    data: data,
    expiresAt: expiresAt ?? DateTime.utc(2026),
    createdAt: createdAt,
  );

  /// The column `id`.
  final PendingUploadId id;

  /// The column `path`.
  final String path;

  /// The column `account`.
  final String? account;

  /// The column `handle`.
  final String handle;

  /// The column `name`.
  final String name;

  /// The column `byte_size`.
  final int byteSize;

  /// The column `received`.
  final int? received;

  /// The column `data`.
  final String? data;

  /// The column `expires_at`.
  final DateTime expiresAt;

  /// The column `created_at`.
  final DateTime? createdAt;
}

Map<String, Object?> _$PendingUploadDraftToRow(PendingUploadDraft value) => {
  'id': value.id,
  'path': value.path,
  'account': value.account,
  'handle': value.handle,
  'name': value.name,
  'byte_size': pgCheckRange(value.byteSize, 1, null, 'byteSize'),
  if (value.received != null)
    'received': pgCheckRange(value.received!, 0, null, 'received'),
  'data': value.data,
  'expires_at': pgEncodeTimestamptz(value.expiresAt),
  if (value.createdAt != null)
    'created_at': pgEncodeTimestamptz(value.createdAt!),
};

/// The typed columns of [PendingUpload], on which a `where` writes its conditions.
final class PendingUploadWhere extends Where<PendingUploadWhere> {
  @override
  PendingUploadWhere fresh() => PendingUploadWhere();

  /// The column `id`.
  TextField<PendingUploadWhere, PendingUploadId> get id =>
      text<PendingUploadId>('id', (json) => json! as PendingUploadId);

  /// The column `path`.
  TextField<PendingUploadWhere, String> get path =>
      text<String>('path', (json) => json! as String);

  /// The column `account`.
  NullableTextField<PendingUploadWhere, String> get account =>
      nullableText<String>('account', (json) => json as String?);

  /// The column `handle`.
  TextField<PendingUploadWhere, String> get handle =>
      text<String>('handle', (json) => json! as String);

  /// The column `name`.
  TextField<PendingUploadWhere, String> get name =>
      text<String>('name', (json) => json! as String);

  /// The column `byte_size`.
  OrderedField<PendingUploadWhere, int> get byteSize =>
      ordered<int>('byte_size', (json) => (json! as num).toInt());

  /// The column `received`.
  OrderedField<PendingUploadWhere, int> get received =>
      ordered<int>('received', (json) => (json! as num).toInt());

  /// The column `data`.
  NullableTextField<PendingUploadWhere, String> get data =>
      nullableText<String>('data', (json) => json as String?);

  /// The column `expires_at`.
  OrderedField<PendingUploadWhere, DateTime> get expiresAt =>
      ordered<DateTime>('expires_at', pgDecodeTimestamptz, pgEncodeTimestamptz);

  /// The column `created_at`.
  OrderedField<PendingUploadWhere, DateTime> get createdAt =>
      ordered<DateTime>('created_at', pgDecodeTimestamptz, pgEncodeTimestamptz);
}

/// The values an update of [PendingUpload] sets, one setter per column that may
/// be written: the key, the owner and the columns the database fills have
/// none.
final class PendingUploadUpdate extends Updates<PendingUploadUpdate> {
  /// Sets the column `path`.
  PendingUploadUpdate path(String value) => assign('path', value);

  /// Sets the column `account`.
  PendingUploadUpdate account(String? value) => assign('account', value);

  /// Sets the column `handle`.
  PendingUploadUpdate handle(String value) => assign('handle', value);

  /// Sets the column `name`.
  PendingUploadUpdate name(String value) => assign('name', value);

  /// Sets the column `byte_size`.
  PendingUploadUpdate byteSize(int value) =>
      assign('byte_size', pgCheckRange(value, 1, null, 'byteSize'));

  /// Adds [by] to the column `byte_size` in the database, `byte_size + by`, which
  /// reads no value first and so loses no change made meanwhile.
  PendingUploadUpdate incrementByteSize(int by) => increase('byte_size', by);

  /// Sets the column `received`.
  PendingUploadUpdate received(int value) =>
      assign('received', pgCheckRange(value, 0, null, 'received'));

  /// Adds [by] to the column `received` in the database, `received + by`, which
  /// reads no value first and so loses no change made meanwhile.
  PendingUploadUpdate incrementReceived(int by) => increase('received', by);

  /// Sets the column `data`.
  PendingUploadUpdate data(String? value) => assign('data', value);

  /// Sets the column `expires_at`.
  PendingUploadUpdate expiresAt(DateTime value) =>
      assign('expires_at', pgEncodeTimestamptz(value));

  /// Sets the column `created_at`.
  PendingUploadUpdate createdAt(DateTime value) =>
      assign('created_at', pgEncodeTimestamptz(value));
}

/// The table `__storage_uploads__`, whose rows are [PendingUpload], keyed by [PendingUploadId]
/// and written from [PendingUploadDraft].
final pendingUploadTable =
    TableClient<
      PendingUpload,
      PendingUploadId,
      PendingUploadWhere,
      PendingUploadUpdate,
      PendingUploadDraft
    >(
      const TableSchema(
        '__storage_uploads__',
        [
          ColumnSchema(
            name: 'id',
            sqlType: 'text',
            catalogType: 'text',
            notNull: true,
            primary: true,
            collation: 'C',
          ),
          ColumnSchema(
            name: 'path',
            sqlType: 'text',
            catalogType: 'text',
            notNull: true,
          ),
          ColumnSchema(
            name: 'account',
            sqlType: 'text',
            catalogType: 'text',
            notNull: false,
          ),
          ColumnSchema(
            name: 'handle',
            sqlType: 'text',
            catalogType: 'text',
            notNull: true,
          ),
          ColumnSchema(
            name: 'name',
            sqlType: 'text',
            catalogType: 'text',
            notNull: true,
          ),
          ColumnSchema(
            name: 'byte_size',
            sqlType: 'bigint',
            catalogType: 'bigint',
            notNull: true,
            check: 'byte_size >= 1',
          ),
          ColumnSchema(
            name: 'received',
            sqlType: 'bigint',
            catalogType: 'bigint',
            notNull: true,
            defaultSql: '0',
            check: 'received >= 0',
          ),
          ColumnSchema(
            name: 'data',
            sqlType: 'text',
            catalogType: 'text',
            notNull: false,
          ),
          ColumnSchema(
            name: 'expires_at',
            sqlType: 'timestamptz',
            catalogType: 'timestamp with time zone',
            notNull: true,
          ),
          ColumnSchema(
            name: 'created_at',
            sqlType: 'timestamptz',
            catalogType: 'timestamp with time zone',
            notNull: true,
            defaultSql: 'now()',
          ),
        ],

        indexes: [
          IndexSchema([('expires_at', false)]),
        ],
      ),
      read: _$PendingUploadFromJson,
      write: _$PendingUploadDraftToRow,
      columns: PendingUploadWhere.new,
      updates: PendingUploadUpdate.new,
    );

/// The queries of [pendingUploadTable] past its owner filter.
extension PendingUploadUnscoped
    on
        TableClient<
          PendingUpload,
          PendingUploadId,
          PendingUploadWhere,
          PendingUploadUpdate,
          PendingUploadDraft
        > {
  /// The queries of this table without the owner filter, for code that
  /// [system] proves serves no account: a cron, a job, a trigger, or a
  /// route after `requireService` or `requireRole`. On a table that keeps
  /// nothing, it is the conditions on its relations that it lifts.
  TableSession<
    PendingUpload,
    PendingUploadId,
    PendingUploadWhere,
    PendingUploadUpdate,
    PendingUploadDraft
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
  /// `scribe.yaml`.
  static final indexedObjects = indexedObjectTable;

  /// The table `__storage_uploads__`, declared by `pendingUploads` in
  /// `scribe.yaml`.
  static final pendingUploads = pendingUploadTable;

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
