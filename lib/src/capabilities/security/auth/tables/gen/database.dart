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

/// The identifier of a row of [Account].
extension type const AccountId(String value) implements String {}

/// A row of `__accounts__`, declared by `accounts` in `lib/src/capabilities/security/auth/tables/auth_tables.dart`.
final class Account implements JsonModel {
  /// The row of the given columns.
  const Account({
    required this.id,
    required this.role,
    required this.createdAt,
    this.email,
    this.emailVerifiedAt,
    this.phone,
    this.phoneVerifiedAt,
  });

  /// The row [json] holds, as Postgres writes it.
  factory Account.fromJson(Map<String, Object?> json) =>
      _$AccountFromJson(json);

  /// The column `id` of `__accounts__`.
  final AccountId id;

  /// The column `role` of `__accounts__`.
  final String role;

  /// The column `email` of `__accounts__`.
  final String? email;

  /// The column `email_verified_at` of `__accounts__`.
  final DateTime? emailVerifiedAt;

  /// The column `phone` of `__accounts__`.
  final String? phone;

  /// The column `phone_verified_at` of `__accounts__`.
  final DateTime? phoneVerifiedAt;

  /// The column `created_at` of `__accounts__`.
  final DateTime createdAt;

  @override
  Map<String, Object?> toJson() => _$AccountToJson(this);
}

Account _$AccountFromJson(Map<String, Object?> json) => Account(
  id: json['id']! as AccountId,
  role: json['role']! as String,
  email: json['email'] as String?,
  emailVerifiedAt: json['email_verified_at'] == null
      ? null
      : pgDecodeTimestamptz(json['email_verified_at']),
  phone: json['phone'] as String?,
  phoneVerifiedAt: json['phone_verified_at'] == null
      ? null
      : pgDecodeTimestamptz(json['phone_verified_at']),
  createdAt: pgDecodeTimestamptz(json['created_at']),
);

Map<String, Object?> _$AccountToJson(Account value) => {
  'id': value.id,
  'role': value.role,
  'email': value.email,
  'email_verified_at': value.emailVerifiedAt == null
      ? null
      : pgEncodeTimestamptz(value.emailVerifiedAt!),
  'phone': value.phone,
  'phone_verified_at': value.phoneVerifiedAt == null
      ? null
      : pgEncodeTimestamptz(value.phoneVerifiedAt!),
  'created_at': pgEncodeTimestamptz(value.createdAt),
};

/// The values an insert or an upsert of [Account] writes.
///
/// The columns the database fills are not here, and a column with a
/// default or the owner may be left null: the default applies, and the
/// owner is the caller.
final class AccountDraft {
  /// A row of [Account] to write.
  const AccountDraft({
    required this.id,
    required this.role,
    this.email,
    this.emailVerifiedAt,
    this.phone,
    this.phoneVerifiedAt,
    this.createdAt,
  });

  /// The draft that writes [row] again, every column but those the
  /// database fills.
  factory AccountDraft.of(Account row) => AccountDraft(
    id: row.id,
    role: row.role,
    email: row.email,
    emailVerifiedAt: row.emailVerifiedAt,
    phone: row.phone,
    phoneVerifiedAt: row.phoneVerifiedAt,
    createdAt: row.createdAt,
  );

  /// A draft for a test: each value given, and for each other column that
  /// requires one, a sample its type and its rule accept.
  factory AccountDraft.sample({
    AccountId? id,
    String? role,
    String? email,
    DateTime? emailVerifiedAt,
    String? phone,
    DateTime? phoneVerifiedAt,
    DateTime? createdAt,
  }) => AccountDraft(
    id: id ?? AccountId(Identifier.next()),
    role: role ?? 'sample',
    email: email,
    emailVerifiedAt: emailVerifiedAt,
    phone: phone,
    phoneVerifiedAt: phoneVerifiedAt,
    createdAt: createdAt,
  );

  /// The column `id`.
  final AccountId id;

  /// The column `role`.
  final String role;

  /// The column `email`.
  final String? email;

  /// The column `email_verified_at`.
  final DateTime? emailVerifiedAt;

  /// The column `phone`.
  final String? phone;

  /// The column `phone_verified_at`.
  final DateTime? phoneVerifiedAt;

  /// The column `created_at`.
  final DateTime? createdAt;
}

Map<String, Object?> _$AccountDraftToRow(AccountDraft value) => {
  'id': value.id,
  'role': value.role,
  'email': value.email,
  'email_verified_at': value.emailVerifiedAt == null
      ? null
      : pgEncodeTimestamptz(value.emailVerifiedAt!),
  'phone': value.phone,
  'phone_verified_at': value.phoneVerifiedAt == null
      ? null
      : pgEncodeTimestamptz(value.phoneVerifiedAt!),
  if (value.createdAt != null)
    'created_at': pgEncodeTimestamptz(value.createdAt!),
};

/// The typed columns of [Account], on which a `where` writes its conditions.
final class AccountWhere extends Where<AccountWhere> {
  @override
  AccountWhere fresh() => AccountWhere();

  /// The column `id`.
  Field<AccountWhere, AccountId> get id =>
      equality<AccountId>('id', (json) => json! as AccountId);

  /// The column `role`.
  TextField<AccountWhere, String> get role =>
      text<String>('role', (json) => json! as String);

  /// The column `email`.
  NullableTextField<AccountWhere, String> get email =>
      nullableText<String>('email', (json) => json as String?);

  /// The column `email_verified_at`.
  NullableOrderedField<AccountWhere, DateTime> get emailVerifiedAt =>
      nullableOrdered<DateTime>(
        'email_verified_at',
        (json) => json == null ? null : pgDecodeTimestamptz(json),
        pgEncodeTimestamptz,
      );

  /// The column `phone`.
  NullableTextField<AccountWhere, String> get phone =>
      nullableText<String>('phone', (json) => json as String?);

  /// The column `phone_verified_at`.
  NullableOrderedField<AccountWhere, DateTime> get phoneVerifiedAt =>
      nullableOrdered<DateTime>(
        'phone_verified_at',
        (json) => json == null ? null : pgDecodeTimestamptz(json),
        pgEncodeTimestamptz,
      );

  /// The column `created_at`.
  OrderedField<AccountWhere, DateTime> get createdAt =>
      ordered<DateTime>('created_at', pgDecodeTimestamptz, pgEncodeTimestamptz);
}

/// The values an update of [Account] sets, one setter per column that may
/// be written: the key, the owner and the columns the database fills have
/// none.
final class AccountUpdate extends Updates<AccountUpdate> {
  /// Sets the column `role`.
  AccountUpdate role(String value) => assign('role', value);

  /// Sets the column `email`.
  AccountUpdate email(String? value) => assign('email', value);

  /// Sets the column `email_verified_at`.
  AccountUpdate emailVerifiedAt(DateTime? value) => assign(
    'email_verified_at',
    value == null ? null : pgEncodeTimestamptz(value),
  );

  /// Sets the column `phone`.
  AccountUpdate phone(String? value) => assign('phone', value);

  /// Sets the column `phone_verified_at`.
  AccountUpdate phoneVerifiedAt(DateTime? value) => assign(
    'phone_verified_at',
    value == null ? null : pgEncodeTimestamptz(value),
  );

  /// Sets the column `created_at`.
  AccountUpdate createdAt(DateTime value) =>
      assign('created_at', pgEncodeTimestamptz(value));
}

/// The table `__accounts__`, whose rows are [Account], keyed by [AccountId]
/// and written from [AccountDraft].
final accountTable =
    TableClient<Account, AccountId, AccountWhere, AccountUpdate, AccountDraft>(
      const TableSchema(
        '__accounts__',
        [
          ColumnSchema(
            name: 'id',
            sqlType: 'uuid',
            catalogType: 'uuid',
            notNull: true,
            primary: true,
          ),
          ColumnSchema(
            name: 'role',
            sqlType: 'text',
            catalogType: 'text',
            notNull: true,
          ),
          ColumnSchema(
            name: 'email',
            sqlType: 'text',
            catalogType: 'text',
            notNull: false,
            collation: 'C',
          ),
          ColumnSchema(
            name: 'email_verified_at',
            sqlType: 'timestamptz',
            catalogType: 'timestamp with time zone',
            notNull: false,
          ),
          ColumnSchema(
            name: 'phone',
            sqlType: 'text',
            catalogType: 'text',
            notNull: false,
            collation: 'C',
          ),
          ColumnSchema(
            name: 'phone_verified_at',
            sqlType: 'timestamptz',
            catalogType: 'timestamp with time zone',
            notNull: false,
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
          IndexSchema([('role', false), ('email', false)], unique: true),
          IndexSchema([('role', false), ('phone', false)], unique: true),
        ],
      ),
      read: _$AccountFromJson,
      write: _$AccountDraftToRow,
      columns: AccountWhere.new,
      updates: AccountUpdate.new,
    );

/// The queries of [accountTable] past its owner filter.
extension AccountUnscoped
    on
        TableClient<
          Account,
          AccountId,
          AccountWhere,
          AccountUpdate,
          AccountDraft
        > {
  /// The queries of this table without the owner filter, for code that
  /// [system] proves serves no account: a cron, a job, a trigger, or a
  /// route after `requireService` or `requireRole`. On a table that keeps
  /// nothing, it is the conditions on its relations that it lifts.
  TableSession<Account, AccountId, AccountWhere, AccountUpdate, AccountDraft>
  unscoped(System system) =>
      // ignore: invalid_use_of_internal_member
      withoutOwnerFilter(system);
}

/// The identifier of a row of [Credential].
extension type const CredentialId(String value) implements String {}

/// A row of `__credentials__`, declared by `credentials` in `lib/src/capabilities/security/auth/tables/auth_tables.dart`.
final class Credential implements JsonModel {
  /// The row of the given columns.
  const Credential({
    required this.id,
    required this.accountId,
    required this.role,
    required this.provider,
    required this.subject,
    required this.updatedAt,
    this.secret,
  });

  /// The row [json] holds, as Postgres writes it.
  factory Credential.fromJson(Map<String, Object?> json) =>
      _$CredentialFromJson(json);

  /// The column `id` of `__credentials__`.
  final CredentialId id;

  /// The column `account_id` of `__credentials__`.
  final AccountId accountId;

  /// The column `role` of `__credentials__`.
  final String role;

  /// The column `provider` of `__credentials__`.
  final String provider;

  /// The column `subject` of `__credentials__`.
  final String subject;

  /// The column `secret` of `__credentials__`.
  final String? secret;

  /// The column `updated_at` of `__credentials__`.
  final DateTime updatedAt;

  @override
  Map<String, Object?> toJson() => _$CredentialToJson(this);
}

Credential _$CredentialFromJson(Map<String, Object?> json) => Credential(
  id: json['id']! as CredentialId,
  accountId: json['account_id']! as AccountId,
  role: json['role']! as String,
  provider: json['provider']! as String,
  subject: json['subject']! as String,
  secret: json['secret'] as String?,
  updatedAt: pgDecodeTimestamptz(json['updated_at']),
);

Map<String, Object?> _$CredentialToJson(Credential value) => {
  'id': value.id,
  'account_id': value.accountId,
  'role': value.role,
  'provider': value.provider,
  'subject': value.subject,
  'updated_at': pgEncodeTimestamptz(value.updatedAt),
};

/// The values an insert or an upsert of [Credential] writes.
///
/// The columns the database fills are not here, and a column with a
/// default or the owner may be left null: the default applies, and the
/// owner is the caller.
final class CredentialDraft {
  /// A row of [Credential] to write.
  const CredentialDraft({
    required this.id,
    required this.accountId,
    required this.role,
    required this.provider,
    required this.subject,
    this.secret,
    this.updatedAt,
  });

  /// The draft that writes [row] again, every column but those the
  /// database fills.
  factory CredentialDraft.of(Credential row) => CredentialDraft(
    id: row.id,
    accountId: row.accountId,
    role: row.role,
    provider: row.provider,
    subject: row.subject,
    secret: row.secret,
    updatedAt: row.updatedAt,
  );

  /// A draft for a test: each value given, and for each other column that
  /// requires one, a sample its type and its rule accept.
  factory CredentialDraft.sample({
    required AccountId accountId,
    required String provider,
    CredentialId? id,
    String? role,
    String? subject,
    String? secret,
    DateTime? updatedAt,
  }) => CredentialDraft(
    id: id ?? CredentialId(Identifier.next()),
    accountId: accountId,
    role: role ?? 'sample',
    provider: provider,
    subject: subject ?? 'sample',
    secret: secret,
    updatedAt: updatedAt,
  );

  /// The column `id`.
  final CredentialId id;

  /// The column `account_id`.
  final AccountId accountId;

  /// The column `role`.
  final String role;

  /// The column `provider`.
  final String provider;

  /// The column `subject`.
  final String subject;

  /// The column `secret`.
  final String? secret;

  /// The column `updated_at`.
  final DateTime? updatedAt;
}

Map<String, Object?> _$CredentialDraftToRow(CredentialDraft value) => {
  'id': value.id,
  'account_id': value.accountId,
  'role': value.role,
  'provider': pgCheckMatches(
    value.provider,
    r'^(password|google|apple|openid:[a-z][a-z0-9-]{1,31})$',
    'provider',
  ),
  'subject': value.subject,
  'secret': value.secret,
  if (value.updatedAt != null)
    'updated_at': pgEncodeTimestamptz(value.updatedAt!),
};

/// The typed columns of [Credential], on which a `where` writes its conditions.
final class CredentialWhere extends Where<CredentialWhere> {
  @override
  CredentialWhere fresh() => CredentialWhere();

  /// The column `id`.
  Field<CredentialWhere, CredentialId> get id =>
      equality<CredentialId>('id', (json) => json! as CredentialId);

  /// The column `account_id`.
  Field<CredentialWhere, AccountId> get accountId =>
      equality<AccountId>('account_id', (json) => json! as AccountId);

  /// The column `role`.
  TextField<CredentialWhere, String> get role =>
      text<String>('role', (json) => json! as String);

  /// The column `provider`.
  TextField<CredentialWhere, String> get provider =>
      text<String>('provider', (json) => json! as String);

  /// The column `subject`.
  TextField<CredentialWhere, String> get subject =>
      text<String>('subject', (json) => json! as String);

  /// The column `secret`.
  NullableTextField<CredentialWhere, String> get secret =>
      nullableText<String>('secret', (json) => json as String?);

  /// The column `updated_at`.
  OrderedField<CredentialWhere, DateTime> get updatedAt =>
      ordered<DateTime>('updated_at', pgDecodeTimestamptz, pgEncodeTimestamptz);
}

/// The values an update of [Credential] sets, one setter per column that may
/// be written: the key, the owner and the columns the database fills have
/// none.
final class CredentialUpdate extends Updates<CredentialUpdate> {
  /// Sets the column `account_id`.
  CredentialUpdate accountId(AccountId value) => assign('account_id', value);

  /// Sets the column `role`.
  CredentialUpdate role(String value) => assign('role', value);

  /// Sets the column `provider`.
  CredentialUpdate provider(String value) => assign(
    'provider',
    pgCheckMatches(
      value,
      r'^(password|google|apple|openid:[a-z][a-z0-9-]{1,31})$',
      'provider',
    ),
  );

  /// Sets the column `subject`.
  CredentialUpdate subject(String value) => assign('subject', value);

  /// Sets the column `secret`.
  CredentialUpdate secret(String? value) => assign('secret', value);

  /// Sets the column `updated_at`.
  CredentialUpdate updatedAt(DateTime value) =>
      assign('updated_at', pgEncodeTimestamptz(value));
}

/// The table `__credentials__`, whose rows are [Credential], keyed by [CredentialId]
/// and written from [CredentialDraft].
final credentialTable =
    TableClient<
      Credential,
      CredentialId,
      CredentialWhere,
      CredentialUpdate,
      CredentialDraft
    >(
      const TableSchema(
        '__credentials__',
        [
          ColumnSchema(
            name: 'id',
            sqlType: 'uuid',
            catalogType: 'uuid',
            notNull: true,
            primary: true,
          ),
          ColumnSchema(
            name: 'account_id',
            sqlType: 'uuid',
            catalogType: 'uuid',
            notNull: true,
            references: ForeignKey(
              '__accounts__',
              'id',
              onDelete: OnChange.cascade,
            ),
          ),
          ColumnSchema(
            name: 'role',
            sqlType: 'text',
            catalogType: 'text',
            notNull: true,
          ),
          ColumnSchema(
            name: 'provider',
            sqlType: 'text',
            catalogType: 'text',
            notNull: true,
            check:
                r"provider ~ '^(password|google|apple|openid:[a-z][a-z0-9-]{1,31})$'",
          ),
          ColumnSchema(
            name: 'subject',
            sqlType: 'text',
            catalogType: 'text',
            notNull: true,
          ),
          ColumnSchema(
            name: 'secret',
            sqlType: 'text',
            catalogType: 'text',
            notNull: false,
            secret: true,
          ),
          ColumnSchema(
            name: 'updated_at',
            sqlType: 'timestamptz',
            catalogType: 'timestamp with time zone',
            notNull: true,
            defaultSql: 'now()',
          ),
        ],

        indexes: [
          IndexSchema([
            ('role', false),
            ('provider', false),
            ('subject', false),
          ], unique: true),
          IndexSchema([
            ('account_id', false),
            ('provider', false),
          ], unique: true),
        ],
      ),
      read: _$CredentialFromJson,
      write: _$CredentialDraftToRow,
      columns: CredentialWhere.new,
      updates: CredentialUpdate.new,
    );

/// The queries of [credentialTable] past its owner filter.
extension CredentialUnscoped
    on
        TableClient<
          Credential,
          CredentialId,
          CredentialWhere,
          CredentialUpdate,
          CredentialDraft
        > {
  /// The queries of this table without the owner filter, for code that
  /// [system] proves serves no account: a cron, a job, a trigger, or a
  /// route after `requireService` or `requireRole`. On a table that keeps
  /// nothing, it is the conditions on its relations that it lifts.
  TableSession<
    Credential,
    CredentialId,
    CredentialWhere,
    CredentialUpdate,
    CredentialDraft
  >
  unscoped(System system) =>
      // ignore: invalid_use_of_internal_member
      withoutOwnerFilter(system);
}

/// The rows of [credentialTable] that reference a row of [accountTable]
/// through `account_id`, read with it by `include`.
extension CredentialOfAccount on AccountWhere {
  /// The rows of [credentialTable] whose `account_id` names this row.
  HasMany<AccountWhere, Account, Credential, CredentialWhere, Credential>
  get credentials => HasMany.of(credentialTable, 'account_id', 'id', this);
}

/// The row of [accountTable] that a row of [credentialTable] names in
/// `account_id`, read with it by `include`.
extension CredentialAccountIdRow on CredentialWhere {
  /// The row of [accountTable] this row names, or null when none can be
  /// read: no key, a row of another owner, a row marked deleted.
  BelongsTo<CredentialWhere, Credential, Account, AccountWhere, Account>
  get account => BelongsTo.of(accountTable, 'account_id', 'id', this);
}

/// The identifier of a row of [Device].
extension type const DeviceId(String value) implements String {}

/// A row of `__account_devices__`, declared by `devices` in `lib/src/capabilities/security/auth/tables/auth_tables.dart`.
final class Device implements JsonModel {
  /// The row of the given columns.
  const Device({
    required this.id,
    required this.accountId,
    required this.key,
    required this.trustedUntil,
    required this.lastSeenAt,
    this.tokenHash,
  });

  /// The row [json] holds, as Postgres writes it.
  factory Device.fromJson(Map<String, Object?> json) => _$DeviceFromJson(json);

  /// The column `id` of `__account_devices__`.
  final DeviceId id;

  /// The column `account_id` of `__account_devices__`.
  final AccountId accountId;

  /// The column `device_key` of `__account_devices__`.
  final String key;

  /// The column `token_hash` of `__account_devices__`.
  final String? tokenHash;

  /// The column `trusted_until` of `__account_devices__`.
  final DateTime trustedUntil;

  /// The column `last_seen_at` of `__account_devices__`.
  final DateTime lastSeenAt;

  @override
  Map<String, Object?> toJson() => _$DeviceToJson(this);
}

Device _$DeviceFromJson(Map<String, Object?> json) => Device(
  id: json['id']! as DeviceId,
  accountId: json['account_id']! as AccountId,
  key: json['device_key']! as String,
  tokenHash: json['token_hash'] as String?,
  trustedUntil: pgDecodeTimestamptz(json['trusted_until']),
  lastSeenAt: pgDecodeTimestamptz(json['last_seen_at']),
);

Map<String, Object?> _$DeviceToJson(Device value) => {
  'id': value.id,
  'account_id': value.accountId,
  'device_key': value.key,
  'trusted_until': pgEncodeTimestamptz(value.trustedUntil),
  'last_seen_at': pgEncodeTimestamptz(value.lastSeenAt),
};

/// The values an insert or an upsert of [Device] writes.
///
/// The columns the database fills are not here, and a column with a
/// default or the owner may be left null: the default applies, and the
/// owner is the caller.
final class DeviceDraft {
  /// A row of [Device] to write.
  const DeviceDraft({
    required this.id,
    required this.accountId,
    required this.key,
    required this.tokenHash,
    required this.trustedUntil,
    required this.lastSeenAt,
  });

  /// The draft that writes [row] again, every column but those the
  /// database fills.
  factory DeviceDraft.of(Device row) => DeviceDraft(
    id: row.id,
    accountId: row.accountId,
    key: row.key,
    tokenHash: row.tokenHash!,
    trustedUntil: row.trustedUntil,
    lastSeenAt: row.lastSeenAt,
  );

  /// A draft for a test: each value given, and for each other column that
  /// requires one, a sample its type and its rule accept.
  factory DeviceDraft.sample({
    required AccountId accountId,
    DeviceId? id,
    String? key,
    String? tokenHash,
    DateTime? trustedUntil,
    DateTime? lastSeenAt,
  }) => DeviceDraft(
    id: id ?? DeviceId(Identifier.next()),
    accountId: accountId,
    key: key ?? 'sample',
    tokenHash: tokenHash ?? 'sample',
    trustedUntil: trustedUntil ?? DateTime.utc(2026),
    lastSeenAt: lastSeenAt ?? DateTime.utc(2026),
  );

  /// The column `id`.
  final DeviceId id;

  /// The column `account_id`.
  final AccountId accountId;

  /// The column `device_key`.
  final String key;

  /// The column `token_hash`.
  final String tokenHash;

  /// The column `trusted_until`.
  final DateTime trustedUntil;

  /// The column `last_seen_at`.
  final DateTime lastSeenAt;
}

Map<String, Object?> _$DeviceDraftToRow(DeviceDraft value) => {
  'id': value.id,
  'account_id': value.accountId,
  'device_key': value.key,
  'token_hash': value.tokenHash,
  'trusted_until': pgEncodeTimestamptz(value.trustedUntil),
  'last_seen_at': pgEncodeTimestamptz(value.lastSeenAt),
};

/// The typed columns of [Device], on which a `where` writes its conditions.
final class DeviceWhere extends Where<DeviceWhere> {
  @override
  DeviceWhere fresh() => DeviceWhere();

  /// The column `id`.
  Field<DeviceWhere, DeviceId> get id =>
      equality<DeviceId>('id', (json) => json! as DeviceId);

  /// The column `account_id`.
  Field<DeviceWhere, AccountId> get accountId =>
      equality<AccountId>('account_id', (json) => json! as AccountId);

  /// The column `device_key`.
  TextField<DeviceWhere, String> get key =>
      text<String>('device_key', (json) => json! as String);

  /// The column `token_hash`.
  NullableTextField<DeviceWhere, String> get tokenHash =>
      nullableText<String>('token_hash', (json) => json as String?);

  /// The column `trusted_until`.
  OrderedField<DeviceWhere, DateTime> get trustedUntil => ordered<DateTime>(
    'trusted_until',
    pgDecodeTimestamptz,
    pgEncodeTimestamptz,
  );

  /// The column `last_seen_at`.
  OrderedField<DeviceWhere, DateTime> get lastSeenAt => ordered<DateTime>(
    'last_seen_at',
    pgDecodeTimestamptz,
    pgEncodeTimestamptz,
  );
}

/// The values an update of [Device] sets, one setter per column that may
/// be written: the key, the owner and the columns the database fills have
/// none.
final class DeviceUpdate extends Updates<DeviceUpdate> {
  /// Sets the column `account_id`.
  DeviceUpdate accountId(AccountId value) => assign('account_id', value);

  /// Sets the column `device_key`.
  DeviceUpdate key(String value) => assign('device_key', value);

  /// Sets the column `token_hash`.
  DeviceUpdate tokenHash(String value) => assign('token_hash', value);

  /// Sets the column `trusted_until`.
  DeviceUpdate trustedUntil(DateTime value) =>
      assign('trusted_until', pgEncodeTimestamptz(value));

  /// Sets the column `last_seen_at`.
  DeviceUpdate lastSeenAt(DateTime value) =>
      assign('last_seen_at', pgEncodeTimestamptz(value));
}

/// The table `__account_devices__`, whose rows are [Device], keyed by [DeviceId]
/// and written from [DeviceDraft].
final deviceTable =
    TableClient<Device, DeviceId, DeviceWhere, DeviceUpdate, DeviceDraft>(
      const TableSchema(
        '__account_devices__',
        [
          ColumnSchema(
            name: 'id',
            sqlType: 'uuid',
            catalogType: 'uuid',
            notNull: true,
            primary: true,
          ),
          ColumnSchema(
            name: 'account_id',
            sqlType: 'uuid',
            catalogType: 'uuid',
            notNull: true,
            references: ForeignKey(
              '__accounts__',
              'id',
              onDelete: OnChange.cascade,
            ),
          ),
          ColumnSchema(
            name: 'device_key',
            sqlType: 'text',
            catalogType: 'text',
            notNull: true,
          ),
          ColumnSchema(
            name: 'token_hash',
            sqlType: 'text',
            catalogType: 'text',
            notNull: true,
            secret: true,
          ),
          ColumnSchema(
            name: 'trusted_until',
            sqlType: 'timestamptz',
            catalogType: 'timestamp with time zone',
            notNull: true,
          ),
          ColumnSchema(
            name: 'last_seen_at',
            sqlType: 'timestamptz',
            catalogType: 'timestamp with time zone',
            notNull: true,
          ),
        ],

        indexes: [
          IndexSchema([
            ('account_id', false),
            ('device_key', false),
          ], unique: true),
        ],
      ),
      read: _$DeviceFromJson,
      write: _$DeviceDraftToRow,
      columns: DeviceWhere.new,
      updates: DeviceUpdate.new,
    );

/// The queries of [deviceTable] past its owner filter.
extension DeviceUnscoped
    on TableClient<Device, DeviceId, DeviceWhere, DeviceUpdate, DeviceDraft> {
  /// The queries of this table without the owner filter, for code that
  /// [system] proves serves no account: a cron, a job, a trigger, or a
  /// route after `requireService` or `requireRole`. On a table that keeps
  /// nothing, it is the conditions on its relations that it lifts.
  TableSession<Device, DeviceId, DeviceWhere, DeviceUpdate, DeviceDraft>
  unscoped(System system) =>
      // ignore: invalid_use_of_internal_member
      withoutOwnerFilter(system);
}

/// The rows of [deviceTable] that reference a row of [accountTable]
/// through `account_id`, read with it by `include`.
extension DeviceOfAccount on AccountWhere {
  /// The rows of [deviceTable] whose `account_id` names this row.
  HasMany<AccountWhere, Account, Device, DeviceWhere, Device> get devices =>
      HasMany.of(deviceTable, 'account_id', 'id', this);
}

/// The row of [accountTable] that a row of [deviceTable] names in
/// `account_id`, read with it by `include`.
extension DeviceAccountIdRow on DeviceWhere {
  /// The row of [accountTable] this row names, or null when none can be
  /// read: no key, a row of another owner, a row marked deleted.
  BelongsTo<DeviceWhere, Device, Account, AccountWhere, Account> get account =>
      BelongsTo.of(accountTable, 'account_id', 'id', this);
}

/// The identifier of a row of [Session].
extension type const SessionId(String value) implements String {}

/// A row of `__sessions__`, declared by `sessions` in `lib/src/capabilities/security/auth/tables/auth_tables.dart`.
final class Session implements JsonModel {
  /// The row of the given columns.
  const Session({
    required this.id,
    required this.accountId,
    required this.createdAt,
    required this.authenticatedAt,
    required this.refreshedAt,
    required this.expiresAt,
    this.deviceId,
    this.refreshHash,
    this.ip,
    this.userAgent,
  });

  /// The row [json] holds, as Postgres writes it.
  factory Session.fromJson(Map<String, Object?> json) =>
      _$SessionFromJson(json);

  /// The column `id` of `__sessions__`.
  final SessionId id;

  /// The column `account_id` of `__sessions__`.
  final AccountId accountId;

  /// The column `device_id` of `__sessions__`.
  final DeviceId? deviceId;

  /// The column `refresh_hash` of `__sessions__`.
  final String? refreshHash;

  /// The column `created_at` of `__sessions__`.
  final DateTime createdAt;

  /// The column `authenticated_at` of `__sessions__`.
  final DateTime authenticatedAt;

  /// The column `refreshed_at` of `__sessions__`.
  final DateTime refreshedAt;

  /// The column `expires_at` of `__sessions__`.
  final DateTime expiresAt;

  /// The column `ip` of `__sessions__`.
  final String? ip;

  /// The column `user_agent` of `__sessions__`.
  final String? userAgent;

  @override
  Map<String, Object?> toJson() => _$SessionToJson(this);
}

Session _$SessionFromJson(Map<String, Object?> json) => Session(
  id: json['id']! as SessionId,
  accountId: json['account_id']! as AccountId,
  deviceId: json['device_id'] as DeviceId?,
  refreshHash: json['refresh_hash'] as String?,
  createdAt: pgDecodeTimestamptz(json['created_at']),
  authenticatedAt: pgDecodeTimestamptz(json['authenticated_at']),
  refreshedAt: pgDecodeTimestamptz(json['refreshed_at']),
  expiresAt: pgDecodeTimestamptz(json['expires_at']),
  ip: json['ip'] as String?,
  userAgent: json['user_agent'] as String?,
);

Map<String, Object?> _$SessionToJson(Session value) => {
  'id': value.id,
  'account_id': value.accountId,
  'device_id': value.deviceId,
  'created_at': pgEncodeTimestamptz(value.createdAt),
  'authenticated_at': pgEncodeTimestamptz(value.authenticatedAt),
  'refreshed_at': pgEncodeTimestamptz(value.refreshedAt),
  'expires_at': pgEncodeTimestamptz(value.expiresAt),
  'ip': value.ip,
  'user_agent': value.userAgent,
};

/// The values an insert or an upsert of [Session] writes.
///
/// The columns the database fills are not here, and a column with a
/// default or the owner may be left null: the default applies, and the
/// owner is the caller.
final class SessionDraft {
  /// A row of [Session] to write.
  const SessionDraft({
    required this.id,
    required this.accountId,
    required this.refreshHash,
    required this.authenticatedAt,
    required this.refreshedAt,
    required this.expiresAt,
    this.deviceId,
    this.createdAt,
    this.ip,
    this.userAgent,
  });

  /// The draft that writes [row] again, every column but those the
  /// database fills.
  factory SessionDraft.of(Session row) => SessionDraft(
    id: row.id,
    accountId: row.accountId,
    deviceId: row.deviceId,
    refreshHash: row.refreshHash!,
    createdAt: row.createdAt,
    authenticatedAt: row.authenticatedAt,
    refreshedAt: row.refreshedAt,
    expiresAt: row.expiresAt,
    ip: row.ip,
    userAgent: row.userAgent,
  );

  /// A draft for a test: each value given, and for each other column that
  /// requires one, a sample its type and its rule accept.
  factory SessionDraft.sample({
    required AccountId accountId,
    SessionId? id,
    DeviceId? deviceId,
    String? refreshHash,
    DateTime? createdAt,
    DateTime? authenticatedAt,
    DateTime? refreshedAt,
    DateTime? expiresAt,
    String? ip,
    String? userAgent,
  }) => SessionDraft(
    id: id ?? SessionId(Identifier.next()),
    accountId: accountId,
    deviceId: deviceId,
    refreshHash: refreshHash ?? 'sample',
    createdAt: createdAt,
    authenticatedAt: authenticatedAt ?? DateTime.utc(2026),
    refreshedAt: refreshedAt ?? DateTime.utc(2026),
    expiresAt: expiresAt ?? DateTime.utc(2026),
    ip: ip,
    userAgent: userAgent,
  );

  /// The column `id`.
  final SessionId id;

  /// The column `account_id`.
  final AccountId accountId;

  /// The column `device_id`.
  final DeviceId? deviceId;

  /// The column `refresh_hash`.
  final String refreshHash;

  /// The column `created_at`.
  final DateTime? createdAt;

  /// The column `authenticated_at`.
  final DateTime authenticatedAt;

  /// The column `refreshed_at`.
  final DateTime refreshedAt;

  /// The column `expires_at`.
  final DateTime expiresAt;

  /// The column `ip`.
  final String? ip;

  /// The column `user_agent`.
  final String? userAgent;
}

Map<String, Object?> _$SessionDraftToRow(SessionDraft value) => {
  'id': value.id,
  'account_id': value.accountId,
  'device_id': value.deviceId,
  'refresh_hash': value.refreshHash,
  if (value.createdAt != null)
    'created_at': pgEncodeTimestamptz(value.createdAt!),
  'authenticated_at': pgEncodeTimestamptz(value.authenticatedAt),
  'refreshed_at': pgEncodeTimestamptz(value.refreshedAt),
  'expires_at': pgEncodeTimestamptz(value.expiresAt),
  'ip': value.ip,
  'user_agent': value.userAgent,
};

/// The typed columns of [Session], on which a `where` writes its conditions.
final class SessionWhere extends Where<SessionWhere> {
  @override
  SessionWhere fresh() => SessionWhere();

  /// The column `id`.
  Field<SessionWhere, SessionId> get id =>
      equality<SessionId>('id', (json) => json! as SessionId);

  /// The column `account_id`.
  Field<SessionWhere, AccountId> get accountId =>
      equality<AccountId>('account_id', (json) => json! as AccountId);

  /// The column `device_id`.
  NullableField<SessionWhere, DeviceId> get deviceId =>
      nullableEquality<DeviceId>('device_id', (json) => json as DeviceId?);

  /// The column `refresh_hash`.
  NullableTextField<SessionWhere, String> get refreshHash =>
      nullableText<String>('refresh_hash', (json) => json as String?);

  /// The column `created_at`.
  OrderedField<SessionWhere, DateTime> get createdAt =>
      ordered<DateTime>('created_at', pgDecodeTimestamptz, pgEncodeTimestamptz);

  /// The column `authenticated_at`.
  OrderedField<SessionWhere, DateTime> get authenticatedAt => ordered<DateTime>(
    'authenticated_at',
    pgDecodeTimestamptz,
    pgEncodeTimestamptz,
  );

  /// The column `refreshed_at`.
  OrderedField<SessionWhere, DateTime> get refreshedAt => ordered<DateTime>(
    'refreshed_at',
    pgDecodeTimestamptz,
    pgEncodeTimestamptz,
  );

  /// The column `expires_at`.
  OrderedField<SessionWhere, DateTime> get expiresAt =>
      ordered<DateTime>('expires_at', pgDecodeTimestamptz, pgEncodeTimestamptz);

  /// The column `ip`.
  NullableTextField<SessionWhere, String> get ip =>
      nullableText<String>('ip', (json) => json as String?);

  /// The column `user_agent`.
  NullableTextField<SessionWhere, String> get userAgent =>
      nullableText<String>('user_agent', (json) => json as String?);
}

/// The values an update of [Session] sets, one setter per column that may
/// be written: the key, the owner and the columns the database fills have
/// none.
final class SessionUpdate extends Updates<SessionUpdate> {
  /// Sets the column `account_id`.
  SessionUpdate accountId(AccountId value) => assign('account_id', value);

  /// Sets the column `device_id`.
  SessionUpdate deviceId(DeviceId? value) => assign('device_id', value);

  /// Sets the column `refresh_hash`.
  SessionUpdate refreshHash(String value) => assign('refresh_hash', value);

  /// Sets the column `created_at`.
  SessionUpdate createdAt(DateTime value) =>
      assign('created_at', pgEncodeTimestamptz(value));

  /// Sets the column `authenticated_at`.
  SessionUpdate authenticatedAt(DateTime value) =>
      assign('authenticated_at', pgEncodeTimestamptz(value));

  /// Sets the column `refreshed_at`.
  SessionUpdate refreshedAt(DateTime value) =>
      assign('refreshed_at', pgEncodeTimestamptz(value));

  /// Sets the column `expires_at`.
  SessionUpdate expiresAt(DateTime value) =>
      assign('expires_at', pgEncodeTimestamptz(value));

  /// Sets the column `ip`.
  SessionUpdate ip(String? value) => assign('ip', value);

  /// Sets the column `user_agent`.
  SessionUpdate userAgent(String? value) => assign('user_agent', value);
}

/// The table `__sessions__`, whose rows are [Session], keyed by [SessionId]
/// and written from [SessionDraft].
final sessionTable =
    TableClient<Session, SessionId, SessionWhere, SessionUpdate, SessionDraft>(
      const TableSchema(
        '__sessions__',
        [
          ColumnSchema(
            name: 'id',
            sqlType: 'uuid',
            catalogType: 'uuid',
            notNull: true,
            primary: true,
          ),
          ColumnSchema(
            name: 'account_id',
            sqlType: 'uuid',
            catalogType: 'uuid',
            notNull: true,
            references: ForeignKey(
              '__accounts__',
              'id',
              onDelete: OnChange.cascade,
            ),
          ),
          ColumnSchema(
            name: 'device_id',
            sqlType: 'uuid',
            catalogType: 'uuid',
            notNull: false,
            references: ForeignKey(
              '__account_devices__',
              'id',
              onDelete: OnChange.cascade,
            ),
          ),
          ColumnSchema(
            name: 'refresh_hash',
            sqlType: 'text',
            catalogType: 'text',
            notNull: true,
            secret: true,
          ),
          ColumnSchema(
            name: 'created_at',
            sqlType: 'timestamptz',
            catalogType: 'timestamp with time zone',
            notNull: true,
            defaultSql: 'now()',
          ),
          ColumnSchema(
            name: 'authenticated_at',
            sqlType: 'timestamptz',
            catalogType: 'timestamp with time zone',
            notNull: true,
          ),
          ColumnSchema(
            name: 'refreshed_at',
            sqlType: 'timestamptz',
            catalogType: 'timestamp with time zone',
            notNull: true,
          ),
          ColumnSchema(
            name: 'expires_at',
            sqlType: 'timestamptz',
            catalogType: 'timestamp with time zone',
            notNull: true,
          ),
          ColumnSchema(
            name: 'ip',
            sqlType: 'text',
            catalogType: 'text',
            notNull: false,
          ),
          ColumnSchema(
            name: 'user_agent',
            sqlType: 'text',
            catalogType: 'text',
            notNull: false,
          ),
        ],

        indexes: [
          IndexSchema([('account_id', false)]),
          IndexSchema([('device_id', false)]),
          IndexSchema([('expires_at', false)]),
        ],
      ),
      read: _$SessionFromJson,
      write: _$SessionDraftToRow,
      columns: SessionWhere.new,
      updates: SessionUpdate.new,
    );

/// The queries of [sessionTable] past its owner filter.
extension SessionUnscoped
    on
        TableClient<
          Session,
          SessionId,
          SessionWhere,
          SessionUpdate,
          SessionDraft
        > {
  /// The queries of this table without the owner filter, for code that
  /// [system] proves serves no account: a cron, a job, a trigger, or a
  /// route after `requireService` or `requireRole`. On a table that keeps
  /// nothing, it is the conditions on its relations that it lifts.
  TableSession<Session, SessionId, SessionWhere, SessionUpdate, SessionDraft>
  unscoped(System system) =>
      // ignore: invalid_use_of_internal_member
      withoutOwnerFilter(system);
}

/// The rows of [sessionTable] that reference a row of [accountTable]
/// through `account_id`, read with it by `include`.
extension SessionOfAccount on AccountWhere {
  /// The rows of [sessionTable] whose `account_id` names this row.
  HasMany<AccountWhere, Account, Session, SessionWhere, Session> get sessions =>
      HasMany.of(sessionTable, 'account_id', 'id', this);
}

/// The row of [accountTable] that a row of [sessionTable] names in
/// `account_id`, read with it by `include`.
extension SessionAccountIdRow on SessionWhere {
  /// The row of [accountTable] this row names, or null when none can be
  /// read: no key, a row of another owner, a row marked deleted.
  BelongsTo<SessionWhere, Session, Account, AccountWhere, Account>
  get account => BelongsTo.of(accountTable, 'account_id', 'id', this);
}

/// The rows of [sessionTable] that reference a row of [deviceTable]
/// through `device_id`, read with it by `include`.
extension SessionOfDevice on DeviceWhere {
  /// The rows of [sessionTable] whose `device_id` names this row.
  HasMany<DeviceWhere, Device, Session, SessionWhere, Session> get sessions =>
      HasMany.of(sessionTable, 'device_id', 'id', this);
}

/// The row of [deviceTable] that a row of [sessionTable] names in
/// `device_id`, read with it by `include`.
extension SessionDeviceIdRow on SessionWhere {
  /// The row of [deviceTable] this row names, or null when none can be
  /// read: no key, a row of another owner, a row marked deleted.
  BelongsTo<SessionWhere, Session, Device, DeviceWhere, Device> get device =>
      BelongsTo.of(deviceTable, 'device_id', 'id', this);
}

/// A row of `__account_bans__`, declared by `bans` in `lib/src/capabilities/security/auth/tables/auth_tables.dart`.
final class Ban implements JsonModel {
  /// The row of the given columns.
  const Ban({
    required this.accountId,
    required this.reason,
    required this.createdAt,
    this.until,
  });

  /// The row [json] holds, as Postgres writes it.
  factory Ban.fromJson(Map<String, Object?> json) => _$BanFromJson(json);

  /// The column `account_id` of `__account_bans__`.
  final AccountId accountId;

  /// The column `reason` of `__account_bans__`.
  final String reason;

  /// The column `until` of `__account_bans__`.
  final DateTime? until;

  /// The column `created_at` of `__account_bans__`.
  final DateTime createdAt;

  @override
  Map<String, Object?> toJson() => _$BanToJson(this);
}

Ban _$BanFromJson(Map<String, Object?> json) => Ban(
  accountId: json['account_id']! as AccountId,
  reason: json['reason']! as String,
  until: json['until'] == null ? null : pgDecodeTimestamptz(json['until']),
  createdAt: pgDecodeTimestamptz(json['created_at']),
);

Map<String, Object?> _$BanToJson(Ban value) => {
  'account_id': value.accountId,
  'reason': value.reason,
  'until': value.until == null ? null : pgEncodeTimestamptz(value.until!),
  'created_at': pgEncodeTimestamptz(value.createdAt),
};

/// The values an insert or an upsert of [Ban] writes.
///
/// The columns the database fills are not here, and a column with a
/// default or the owner may be left null: the default applies, and the
/// owner is the caller.
final class BanDraft {
  /// A row of [Ban] to write.
  const BanDraft({
    required this.accountId,
    required this.reason,
    this.until,
    this.createdAt,
  });

  /// The draft that writes [row] again, every column but those the
  /// database fills.
  factory BanDraft.of(Ban row) => BanDraft(
    accountId: row.accountId,
    reason: row.reason,
    until: row.until,
    createdAt: row.createdAt,
  );

  /// A draft for a test: each value given, and for each other column that
  /// requires one, a sample its type and its rule accept.
  factory BanDraft.sample({
    required AccountId accountId,
    String? reason,
    DateTime? until,
    DateTime? createdAt,
  }) => BanDraft(
    accountId: accountId,
    reason: reason ?? 'sample',
    until: until,
    createdAt: createdAt,
  );

  /// The column `account_id`.
  final AccountId accountId;

  /// The column `reason`.
  final String reason;

  /// The column `until`.
  final DateTime? until;

  /// The column `created_at`.
  final DateTime? createdAt;
}

Map<String, Object?> _$BanDraftToRow(BanDraft value) => {
  'account_id': value.accountId,
  'reason': value.reason,
  'until': value.until == null ? null : pgEncodeTimestamptz(value.until!),
  if (value.createdAt != null)
    'created_at': pgEncodeTimestamptz(value.createdAt!),
};

/// The typed columns of [Ban], on which a `where` writes its conditions.
final class BanWhere extends Where<BanWhere> {
  @override
  BanWhere fresh() => BanWhere();

  /// The column `account_id`.
  Field<BanWhere, AccountId> get accountId =>
      equality<AccountId>('account_id', (json) => json! as AccountId);

  /// The column `reason`.
  TextField<BanWhere, String> get reason =>
      text<String>('reason', (json) => json! as String);

  /// The column `until`.
  NullableOrderedField<BanWhere, DateTime> get until =>
      nullableOrdered<DateTime>(
        'until',
        (json) => json == null ? null : pgDecodeTimestamptz(json),
        pgEncodeTimestamptz,
      );

  /// The column `created_at`.
  OrderedField<BanWhere, DateTime> get createdAt =>
      ordered<DateTime>('created_at', pgDecodeTimestamptz, pgEncodeTimestamptz);
}

/// The values an update of [Ban] sets, one setter per column that may
/// be written: the key, the owner and the columns the database fills have
/// none.
final class BanUpdate extends Updates<BanUpdate> {
  /// Sets the column `reason`.
  BanUpdate reason(String value) => assign('reason', value);

  /// Sets the column `until`.
  BanUpdate until(DateTime? value) =>
      assign('until', value == null ? null : pgEncodeTimestamptz(value));

  /// Sets the column `created_at`.
  BanUpdate createdAt(DateTime value) =>
      assign('created_at', pgEncodeTimestamptz(value));
}

/// The table `__account_bans__`, whose rows are [Ban], keyed by [AccountId]
/// and written from [BanDraft].
final banTable = TableClient<Ban, AccountId, BanWhere, BanUpdate, BanDraft>(
  const TableSchema('__account_bans__', [
    ColumnSchema(
      name: 'account_id',
      sqlType: 'uuid',
      catalogType: 'uuid',
      notNull: true,
      primary: true,
      references: ForeignKey('__accounts__', 'id', onDelete: OnChange.cascade),
    ),
    ColumnSchema(
      name: 'reason',
      sqlType: 'text',
      catalogType: 'text',
      notNull: true,
    ),
    ColumnSchema(
      name: 'until',
      sqlType: 'timestamptz',
      catalogType: 'timestamp with time zone',
      notNull: false,
    ),
    ColumnSchema(
      name: 'created_at',
      sqlType: 'timestamptz',
      catalogType: 'timestamp with time zone',
      notNull: true,
      defaultSql: 'now()',
    ),
  ]),
  read: _$BanFromJson,
  write: _$BanDraftToRow,
  columns: BanWhere.new,
  updates: BanUpdate.new,
  key: 'account_id',
);

/// The queries of [banTable] past its owner filter.
extension BanUnscoped
    on TableClient<Ban, AccountId, BanWhere, BanUpdate, BanDraft> {
  /// The queries of this table without the owner filter, for code that
  /// [system] proves serves no account: a cron, a job, a trigger, or a
  /// route after `requireService` or `requireRole`. On a table that keeps
  /// nothing, it is the conditions on its relations that it lifts.
  TableSession<Ban, AccountId, BanWhere, BanUpdate, BanDraft> unscoped(
    System system,
  ) =>
      // ignore: invalid_use_of_internal_member
      withoutOwnerFilter(system);
}

/// The rows of [banTable] that reference a row of [accountTable]
/// through `account_id`, read with it by `include`.
extension BanOfAccount on AccountWhere {
  /// The rows of [banTable] whose `account_id` names this row.
  HasMany<AccountWhere, Account, Ban, BanWhere, Ban> get bans =>
      HasMany.of(banTable, 'account_id', 'id', this);
}

/// The row of [accountTable] that a row of [banTable] names in
/// `account_id`, read with it by `include`.
extension BanAccountIdRow on BanWhere {
  /// The row of [accountTable] this row names, or null when none can be
  /// read: no key, a row of another owner, a row marked deleted.
  BelongsTo<BanWhere, Ban, Account, AccountWhere, Account> get account =>
      BelongsTo.of(accountTable, 'account_id', 'id', this);
}

/// The identifier of a row of [PendingToken].
extension type const PendingTokenId(String value) implements String {}

/// A row of `__pending_tokens__`, declared by `pendingTokens` in `lib/src/capabilities/security/auth/tables/auth_tables.dart`.
final class PendingToken implements JsonModel {
  /// The row of the given columns.
  const PendingToken({
    required this.id,
    required this.role,
    required this.purpose,
    required this.target,
    required this.attempts,
    required this.expiresAt,
    this.accountId,
    this.secretHash,
    this.deviceKey,
    this.payload,
  });

  /// The row [json] holds, as Postgres writes it.
  factory PendingToken.fromJson(Map<String, Object?> json) =>
      _$PendingTokenFromJson(json);

  /// The column `id` of `__pending_tokens__`.
  final PendingTokenId id;

  /// The column `account_id` of `__pending_tokens__`.
  final AccountId? accountId;

  /// The column `role` of `__pending_tokens__`.
  final String role;

  /// The column `purpose` of `__pending_tokens__`.
  final TokenPurpose purpose;

  /// The column `secret_hash` of `__pending_tokens__`.
  final String? secretHash;

  /// The column `target` of `__pending_tokens__`.
  final String target;

  /// The column `device_key` of `__pending_tokens__`.
  final String? deviceKey;

  /// The column `payload` of `__pending_tokens__`.
  final String? payload;

  /// The column `attempts` of `__pending_tokens__`.
  final int attempts;

  /// The column `expires_at` of `__pending_tokens__`.
  final DateTime expiresAt;

  @override
  Map<String, Object?> toJson() => _$PendingTokenToJson(this);
}

PendingToken _$PendingTokenFromJson(Map<String, Object?> json) => PendingToken(
  id: json['id']! as PendingTokenId,
  accountId: json['account_id'] as AccountId?,
  role: json['role']! as String,
  purpose: TokenPurpose.values.byName(json['purpose']! as String),
  secretHash: json['secret_hash'] as String?,
  target: json['target']! as String,
  deviceKey: json['device_key'] as String?,
  payload: json['payload'] as String?,
  attempts: (json['attempts']! as num).toInt(),
  expiresAt: pgDecodeTimestamptz(json['expires_at']),
);

Map<String, Object?> _$PendingTokenToJson(PendingToken value) => {
  'id': value.id,
  'account_id': value.accountId,
  'role': value.role,
  'purpose': value.purpose.name,
  'target': value.target,
  'device_key': value.deviceKey,
  'attempts': value.attempts,
  'expires_at': pgEncodeTimestamptz(value.expiresAt),
};

/// The values an insert or an upsert of [PendingToken] writes.
///
/// The columns the database fills are not here, and a column with a
/// default or the owner may be left null: the default applies, and the
/// owner is the caller.
final class PendingTokenDraft {
  /// A row of [PendingToken] to write.
  const PendingTokenDraft({
    required this.id,
    required this.role,
    required this.purpose,
    required this.secretHash,
    required this.target,
    required this.expiresAt,
    this.accountId,
    this.deviceKey,
    this.payload,
    this.attempts,
  });

  /// The draft that writes [row] again, every column but those the
  /// database fills.
  factory PendingTokenDraft.of(PendingToken row) => PendingTokenDraft(
    id: row.id,
    accountId: row.accountId,
    role: row.role,
    purpose: row.purpose,
    secretHash: row.secretHash!,
    target: row.target,
    deviceKey: row.deviceKey,
    payload: row.payload,
    attempts: row.attempts,
    expiresAt: row.expiresAt,
  );

  /// A draft for a test: each value given, and for each other column that
  /// requires one, a sample its type and its rule accept.
  factory PendingTokenDraft.sample({
    required PendingTokenId id,
    AccountId? accountId,
    String? role,
    TokenPurpose? purpose,
    String? secretHash,
    String? target,
    String? deviceKey,
    String? payload,
    int? attempts,
    DateTime? expiresAt,
  }) => PendingTokenDraft(
    id: id,
    accountId: accountId,
    role: role ?? 'sample',
    purpose: purpose ?? TokenPurpose.values.first,
    secretHash: secretHash ?? 'sample',
    target: target ?? 'sample',
    deviceKey: deviceKey,
    payload: payload,
    attempts: attempts,
    expiresAt: expiresAt ?? DateTime.utc(2026),
  );

  /// The column `id`.
  final PendingTokenId id;

  /// The column `account_id`.
  final AccountId? accountId;

  /// The column `role`.
  final String role;

  /// The column `purpose`.
  final TokenPurpose purpose;

  /// The column `secret_hash`.
  final String secretHash;

  /// The column `target`.
  final String target;

  /// The column `device_key`.
  final String? deviceKey;

  /// The column `payload`.
  final String? payload;

  /// The column `attempts`.
  final int? attempts;

  /// The column `expires_at`.
  final DateTime expiresAt;
}

Map<String, Object?> _$PendingTokenDraftToRow(PendingTokenDraft value) => {
  'id': value.id,
  'account_id': value.accountId,
  'role': value.role,
  'purpose': value.purpose.name,
  'secret_hash': value.secretHash,
  'target': value.target,
  'device_key': value.deviceKey,
  'payload': value.payload,
  if (value.attempts != null)
    'attempts': pgLimitInt(value.attempts!, 32, 'attempts'),
  'expires_at': pgEncodeTimestamptz(value.expiresAt),
};

/// The typed columns of [PendingToken], on which a `where` writes its conditions.
final class PendingTokenWhere extends Where<PendingTokenWhere> {
  @override
  PendingTokenWhere fresh() => PendingTokenWhere();

  /// The column `id`.
  TextField<PendingTokenWhere, PendingTokenId> get id =>
      text<PendingTokenId>('id', (json) => json! as PendingTokenId);

  /// The column `account_id`.
  NullableField<PendingTokenWhere, AccountId> get accountId =>
      nullableEquality<AccountId>('account_id', (json) => json as AccountId?);

  /// The column `role`.
  TextField<PendingTokenWhere, String> get role =>
      text<String>('role', (json) => json! as String);

  /// The column `purpose`.
  Field<PendingTokenWhere, TokenPurpose> get purpose => equality<TokenPurpose>(
    'purpose',
    (json) => TokenPurpose.values.byName(json! as String),
    (value) => value.name,
  );

  /// The column `secret_hash`.
  NullableTextField<PendingTokenWhere, String> get secretHash =>
      nullableText<String>('secret_hash', (json) => json as String?);

  /// The column `target`.
  TextField<PendingTokenWhere, String> get target =>
      text<String>('target', (json) => json! as String);

  /// The column `device_key`.
  NullableTextField<PendingTokenWhere, String> get deviceKey =>
      nullableText<String>('device_key', (json) => json as String?);

  /// The column `payload`.
  NullableTextField<PendingTokenWhere, String> get payload =>
      nullableText<String>('payload', (json) => json as String?);

  /// The column `attempts`.
  OrderedField<PendingTokenWhere, int> get attempts =>
      ordered<int>('attempts', (json) => (json! as num).toInt());

  /// The column `expires_at`.
  OrderedField<PendingTokenWhere, DateTime> get expiresAt =>
      ordered<DateTime>('expires_at', pgDecodeTimestamptz, pgEncodeTimestamptz);
}

/// The values an update of [PendingToken] sets, one setter per column that may
/// be written: the key, the owner and the columns the database fills have
/// none.
final class PendingTokenUpdate extends Updates<PendingTokenUpdate> {
  /// Sets the column `account_id`.
  PendingTokenUpdate accountId(AccountId? value) => assign('account_id', value);

  /// Sets the column `role`.
  PendingTokenUpdate role(String value) => assign('role', value);

  /// Sets the column `purpose`.
  PendingTokenUpdate purpose(TokenPurpose value) =>
      assign('purpose', value.name);

  /// Sets the column `secret_hash`.
  PendingTokenUpdate secretHash(String value) => assign('secret_hash', value);

  /// Sets the column `target`.
  PendingTokenUpdate target(String value) => assign('target', value);

  /// Sets the column `device_key`.
  PendingTokenUpdate deviceKey(String? value) => assign('device_key', value);

  /// Sets the column `payload`.
  PendingTokenUpdate payload(String? value) => assign('payload', value);

  /// Sets the column `attempts`.
  PendingTokenUpdate attempts(int value) =>
      assign('attempts', pgLimitInt(value, 32, 'attempts'));

  /// Adds [by] to the column `attempts` in the database, `attempts + by`, which
  /// reads no value first and so loses no change made meanwhile.
  PendingTokenUpdate incrementAttempts(int by) => increase('attempts', by);

  /// Sets the column `expires_at`.
  PendingTokenUpdate expiresAt(DateTime value) =>
      assign('expires_at', pgEncodeTimestamptz(value));
}

/// The table `__pending_tokens__`, whose rows are [PendingToken], keyed by [PendingTokenId]
/// and written from [PendingTokenDraft].
final pendingTokenTable =
    TableClient<
      PendingToken,
      PendingTokenId,
      PendingTokenWhere,
      PendingTokenUpdate,
      PendingTokenDraft
    >(
      const TableSchema(
        '__pending_tokens__',
        [
          ColumnSchema(
            name: 'id',
            sqlType: 'text',
            catalogType: 'text',
            notNull: true,
            primary: true,
          ),
          ColumnSchema(
            name: 'account_id',
            sqlType: 'uuid',
            catalogType: 'uuid',
            notNull: false,
            references: ForeignKey(
              '__accounts__',
              'id',
              onDelete: OnChange.cascade,
            ),
          ),
          ColumnSchema(
            name: 'role',
            sqlType: 'text',
            catalogType: 'text',
            notNull: true,
          ),
          ColumnSchema(
            name: 'purpose',
            sqlType: 'text',
            catalogType: 'text',
            notNull: true,
            check:
                "purpose IN ('signIn', 'passwordReset', 'emailVerification', 'signUp', 'emailSignIn', 'phoneSignIn', 'phoneSignUp', 'reauthentication', 'emailChange', 'phoneChange', 'secondFactor', 'mfaEnrollment', 'passkeyRegistration', 'passkeySignIn', 'providerNonce')",
          ),
          ColumnSchema(
            name: 'secret_hash',
            sqlType: 'text',
            catalogType: 'text',
            notNull: true,
            secret: true,
          ),
          ColumnSchema(
            name: 'target',
            sqlType: 'text',
            catalogType: 'text',
            notNull: true,
            collation: 'C',
          ),
          ColumnSchema(
            name: 'device_key',
            sqlType: 'text',
            catalogType: 'text',
            notNull: false,
          ),
          ColumnSchema(
            name: 'payload',
            sqlType: 'text',
            catalogType: 'text',
            notNull: false,
            secret: true,
          ),
          ColumnSchema(
            name: 'attempts',
            sqlType: 'integer',
            catalogType: 'integer',
            notNull: true,
            defaultSql: '0',
          ),
          ColumnSchema(
            name: 'expires_at',
            sqlType: 'timestamptz',
            catalogType: 'timestamp with time zone',
            notNull: true,
          ),
        ],

        indexes: [
          IndexSchema([('account_id', false)]),
          IndexSchema([('target', false)]),
          IndexSchema([('expires_at', false)]),
        ],
      ),
      read: _$PendingTokenFromJson,
      write: _$PendingTokenDraftToRow,
      columns: PendingTokenWhere.new,
      updates: PendingTokenUpdate.new,
    );

/// The queries of [pendingTokenTable] past its owner filter.
extension PendingTokenUnscoped
    on
        TableClient<
          PendingToken,
          PendingTokenId,
          PendingTokenWhere,
          PendingTokenUpdate,
          PendingTokenDraft
        > {
  /// The queries of this table without the owner filter, for code that
  /// [system] proves serves no account: a cron, a job, a trigger, or a
  /// route after `requireService` or `requireRole`. On a table that keeps
  /// nothing, it is the conditions on its relations that it lifts.
  TableSession<
    PendingToken,
    PendingTokenId,
    PendingTokenWhere,
    PendingTokenUpdate,
    PendingTokenDraft
  >
  unscoped(System system) =>
      // ignore: invalid_use_of_internal_member
      withoutOwnerFilter(system);
}

/// The rows of [pendingTokenTable] that reference a row of [accountTable]
/// through `account_id`, read with it by `include`.
extension PendingTokenOfAccount on AccountWhere {
  /// The rows of [pendingTokenTable] whose `account_id` names this row.
  HasMany<AccountWhere, Account, PendingToken, PendingTokenWhere, PendingToken>
  get pendingTokens => HasMany.of(pendingTokenTable, 'account_id', 'id', this);
}

/// The row of [accountTable] that a row of [pendingTokenTable] names in
/// `account_id`, read with it by `include`.
extension PendingTokenAccountIdRow on PendingTokenWhere {
  /// The row of [accountTable] this row names, or null when none can be
  /// read: no key, a row of another owner, a row marked deleted.
  BelongsTo<PendingTokenWhere, PendingToken, Account, AccountWhere, Account>
  get account => BelongsTo.of(accountTable, 'account_id', 'id', this);
}

/// A row of `__account_totp__`, declared by `accountTotp` in `lib/src/capabilities/security/auth/tables/auth_tables.dart`.
final class AccountTotp implements JsonModel {
  /// The row of the given columns.
  const AccountTotp({
    required this.accountId,
    required this.lastStep,
    required this.createdAt,
    this.secret,
    this.confirmedAt,
  });

  /// The row [json] holds, as Postgres writes it.
  factory AccountTotp.fromJson(Map<String, Object?> json) =>
      _$AccountTotpFromJson(json);

  /// The column `account_id` of `__account_totp__`.
  final AccountId accountId;

  /// The column `secret` of `__account_totp__`.
  final String? secret;

  /// The column `confirmed_at` of `__account_totp__`.
  final DateTime? confirmedAt;

  /// The column `last_step` of `__account_totp__`.
  final int lastStep;

  /// The column `created_at` of `__account_totp__`.
  final DateTime createdAt;

  @override
  Map<String, Object?> toJson() => _$AccountTotpToJson(this);
}

AccountTotp _$AccountTotpFromJson(Map<String, Object?> json) => AccountTotp(
  accountId: json['account_id']! as AccountId,
  secret: json['secret'] as String?,
  confirmedAt: json['confirmed_at'] == null
      ? null
      : pgDecodeTimestamptz(json['confirmed_at']),
  lastStep: (json['last_step']! as num).toInt(),
  createdAt: pgDecodeTimestamptz(json['created_at']),
);

Map<String, Object?> _$AccountTotpToJson(AccountTotp value) => {
  'account_id': value.accountId,
  'confirmed_at': value.confirmedAt == null
      ? null
      : pgEncodeTimestamptz(value.confirmedAt!),
  'last_step': value.lastStep,
  'created_at': pgEncodeTimestamptz(value.createdAt),
};

/// The values an insert or an upsert of [AccountTotp] writes.
///
/// The columns the database fills are not here, and a column with a
/// default or the owner may be left null: the default applies, and the
/// owner is the caller.
final class AccountTotpDraft {
  /// A row of [AccountTotp] to write.
  const AccountTotpDraft({
    required this.accountId,
    required this.secret,
    this.confirmedAt,
    this.lastStep,
    this.createdAt,
  });

  /// The draft that writes [row] again, every column but those the
  /// database fills.
  factory AccountTotpDraft.of(AccountTotp row) => AccountTotpDraft(
    accountId: row.accountId,
    secret: row.secret!,
    confirmedAt: row.confirmedAt,
    lastStep: row.lastStep,
    createdAt: row.createdAt,
  );

  /// A draft for a test: each value given, and for each other column that
  /// requires one, a sample its type and its rule accept.
  factory AccountTotpDraft.sample({
    required AccountId accountId,
    String? secret,
    DateTime? confirmedAt,
    int? lastStep,
    DateTime? createdAt,
  }) => AccountTotpDraft(
    accountId: accountId,
    secret: secret ?? 'sample',
    confirmedAt: confirmedAt,
    lastStep: lastStep,
    createdAt: createdAt,
  );

  /// The column `account_id`.
  final AccountId accountId;

  /// The column `secret`.
  final String secret;

  /// The column `confirmed_at`.
  final DateTime? confirmedAt;

  /// The column `last_step`.
  final int? lastStep;

  /// The column `created_at`.
  final DateTime? createdAt;
}

Map<String, Object?> _$AccountTotpDraftToRow(AccountTotpDraft value) => {
  'account_id': value.accountId,
  'secret': value.secret,
  'confirmed_at': value.confirmedAt == null
      ? null
      : pgEncodeTimestamptz(value.confirmedAt!),
  'last_step': ?value.lastStep,
  if (value.createdAt != null)
    'created_at': pgEncodeTimestamptz(value.createdAt!),
};

/// The typed columns of [AccountTotp], on which a `where` writes its conditions.
final class AccountTotpWhere extends Where<AccountTotpWhere> {
  @override
  AccountTotpWhere fresh() => AccountTotpWhere();

  /// The column `account_id`.
  Field<AccountTotpWhere, AccountId> get accountId =>
      equality<AccountId>('account_id', (json) => json! as AccountId);

  /// The column `secret`.
  NullableTextField<AccountTotpWhere, String> get secret =>
      nullableText<String>('secret', (json) => json as String?);

  /// The column `confirmed_at`.
  NullableOrderedField<AccountTotpWhere, DateTime> get confirmedAt =>
      nullableOrdered<DateTime>(
        'confirmed_at',
        (json) => json == null ? null : pgDecodeTimestamptz(json),
        pgEncodeTimestamptz,
      );

  /// The column `last_step`.
  OrderedField<AccountTotpWhere, int> get lastStep =>
      ordered<int>('last_step', (json) => (json! as num).toInt());

  /// The column `created_at`.
  OrderedField<AccountTotpWhere, DateTime> get createdAt =>
      ordered<DateTime>('created_at', pgDecodeTimestamptz, pgEncodeTimestamptz);
}

/// The values an update of [AccountTotp] sets, one setter per column that may
/// be written: the key, the owner and the columns the database fills have
/// none.
final class AccountTotpUpdate extends Updates<AccountTotpUpdate> {
  /// Sets the column `secret`.
  AccountTotpUpdate secret(String value) => assign('secret', value);

  /// Sets the column `confirmed_at`.
  AccountTotpUpdate confirmedAt(DateTime? value) =>
      assign('confirmed_at', value == null ? null : pgEncodeTimestamptz(value));

  /// Sets the column `last_step`.
  AccountTotpUpdate lastStep(int value) => assign('last_step', value);

  /// Adds [by] to the column `last_step` in the database, `last_step + by`, which
  /// reads no value first and so loses no change made meanwhile.
  AccountTotpUpdate incrementLastStep(int by) => increase('last_step', by);

  /// Sets the column `created_at`.
  AccountTotpUpdate createdAt(DateTime value) =>
      assign('created_at', pgEncodeTimestamptz(value));
}

/// The table `__account_totp__`, whose rows are [AccountTotp], keyed by [AccountId]
/// and written from [AccountTotpDraft].
final accountTotpTable =
    TableClient<
      AccountTotp,
      AccountId,
      AccountTotpWhere,
      AccountTotpUpdate,
      AccountTotpDraft
    >(
      const TableSchema('__account_totp__', [
        ColumnSchema(
          name: 'account_id',
          sqlType: 'uuid',
          catalogType: 'uuid',
          notNull: true,
          primary: true,
          references: ForeignKey(
            '__accounts__',
            'id',
            onDelete: OnChange.cascade,
          ),
        ),
        ColumnSchema(
          name: 'secret',
          sqlType: 'text',
          catalogType: 'text',
          notNull: true,
          secret: true,
        ),
        ColumnSchema(
          name: 'confirmed_at',
          sqlType: 'timestamptz',
          catalogType: 'timestamp with time zone',
          notNull: false,
        ),
        ColumnSchema(
          name: 'last_step',
          sqlType: 'bigint',
          catalogType: 'bigint',
          notNull: true,
          defaultSql: '0',
        ),
        ColumnSchema(
          name: 'created_at',
          sqlType: 'timestamptz',
          catalogType: 'timestamp with time zone',
          notNull: true,
          defaultSql: 'now()',
        ),
      ]),
      read: _$AccountTotpFromJson,
      write: _$AccountTotpDraftToRow,
      columns: AccountTotpWhere.new,
      updates: AccountTotpUpdate.new,
      key: 'account_id',
    );

/// The queries of [accountTotpTable] past its owner filter.
extension AccountTotpUnscoped
    on
        TableClient<
          AccountTotp,
          AccountId,
          AccountTotpWhere,
          AccountTotpUpdate,
          AccountTotpDraft
        > {
  /// The queries of this table without the owner filter, for code that
  /// [system] proves serves no account: a cron, a job, a trigger, or a
  /// route after `requireService` or `requireRole`. On a table that keeps
  /// nothing, it is the conditions on its relations that it lifts.
  TableSession<
    AccountTotp,
    AccountId,
    AccountTotpWhere,
    AccountTotpUpdate,
    AccountTotpDraft
  >
  unscoped(System system) =>
      // ignore: invalid_use_of_internal_member
      withoutOwnerFilter(system);
}

/// The rows of [accountTotpTable] that reference a row of [accountTable]
/// through `account_id`, read with it by `include`.
extension AccountTotpOfAccount on AccountWhere {
  /// The rows of [accountTotpTable] whose `account_id` names this row.
  HasMany<AccountWhere, Account, AccountTotp, AccountTotpWhere, AccountTotp>
  get accountTotps => HasMany.of(accountTotpTable, 'account_id', 'id', this);
}

/// The row of [accountTable] that a row of [accountTotpTable] names in
/// `account_id`, read with it by `include`.
extension AccountTotpAccountIdRow on AccountTotpWhere {
  /// The row of [accountTable] this row names, or null when none can be
  /// read: no key, a row of another owner, a row marked deleted.
  BelongsTo<AccountTotpWhere, AccountTotp, Account, AccountWhere, Account>
  get account => BelongsTo.of(accountTable, 'account_id', 'id', this);
}

/// The identifier of a row of [RecoveryCode].
extension type const RecoveryCodeId(String value) implements String {}

/// A row of `__recovery_codes__`, declared by `recoveryCodes` in `lib/src/capabilities/security/auth/tables/auth_tables.dart`.
final class RecoveryCode implements JsonModel {
  /// The row of the given columns.
  const RecoveryCode({
    required this.id,
    required this.accountId,
    required this.createdAt,
    this.codeHash,
  });

  /// The row [json] holds, as Postgres writes it.
  factory RecoveryCode.fromJson(Map<String, Object?> json) =>
      _$RecoveryCodeFromJson(json);

  /// The column `id` of `__recovery_codes__`.
  final RecoveryCodeId id;

  /// The column `account_id` of `__recovery_codes__`.
  final AccountId accountId;

  /// The column `code_hash` of `__recovery_codes__`.
  final String? codeHash;

  /// The column `created_at` of `__recovery_codes__`.
  final DateTime createdAt;

  @override
  Map<String, Object?> toJson() => _$RecoveryCodeToJson(this);
}

RecoveryCode _$RecoveryCodeFromJson(Map<String, Object?> json) => RecoveryCode(
  id: json['id']! as RecoveryCodeId,
  accountId: json['account_id']! as AccountId,
  codeHash: json['code_hash'] as String?,
  createdAt: pgDecodeTimestamptz(json['created_at']),
);

Map<String, Object?> _$RecoveryCodeToJson(RecoveryCode value) => {
  'id': value.id,
  'account_id': value.accountId,
  'created_at': pgEncodeTimestamptz(value.createdAt),
};

/// The values an insert or an upsert of [RecoveryCode] writes.
///
/// The columns the database fills are not here, and a column with a
/// default or the owner may be left null: the default applies, and the
/// owner is the caller.
final class RecoveryCodeDraft {
  /// A row of [RecoveryCode] to write.
  const RecoveryCodeDraft({
    required this.id,
    required this.accountId,
    required this.codeHash,
    this.createdAt,
  });

  /// The draft that writes [row] again, every column but those the
  /// database fills.
  factory RecoveryCodeDraft.of(RecoveryCode row) => RecoveryCodeDraft(
    id: row.id,
    accountId: row.accountId,
    codeHash: row.codeHash!,
    createdAt: row.createdAt,
  );

  /// A draft for a test: each value given, and for each other column that
  /// requires one, a sample its type and its rule accept.
  factory RecoveryCodeDraft.sample({
    required AccountId accountId,
    RecoveryCodeId? id,
    String? codeHash,
    DateTime? createdAt,
  }) => RecoveryCodeDraft(
    id: id ?? RecoveryCodeId(Identifier.next()),
    accountId: accountId,
    codeHash: codeHash ?? 'sample',
    createdAt: createdAt,
  );

  /// The column `id`.
  final RecoveryCodeId id;

  /// The column `account_id`.
  final AccountId accountId;

  /// The column `code_hash`.
  final String codeHash;

  /// The column `created_at`.
  final DateTime? createdAt;
}

Map<String, Object?> _$RecoveryCodeDraftToRow(RecoveryCodeDraft value) => {
  'id': value.id,
  'account_id': value.accountId,
  'code_hash': value.codeHash,
  if (value.createdAt != null)
    'created_at': pgEncodeTimestamptz(value.createdAt!),
};

/// The typed columns of [RecoveryCode], on which a `where` writes its conditions.
final class RecoveryCodeWhere extends Where<RecoveryCodeWhere> {
  @override
  RecoveryCodeWhere fresh() => RecoveryCodeWhere();

  /// The column `id`.
  Field<RecoveryCodeWhere, RecoveryCodeId> get id =>
      equality<RecoveryCodeId>('id', (json) => json! as RecoveryCodeId);

  /// The column `account_id`.
  Field<RecoveryCodeWhere, AccountId> get accountId =>
      equality<AccountId>('account_id', (json) => json! as AccountId);

  /// The column `code_hash`.
  NullableTextField<RecoveryCodeWhere, String> get codeHash =>
      nullableText<String>('code_hash', (json) => json as String?);

  /// The column `created_at`.
  OrderedField<RecoveryCodeWhere, DateTime> get createdAt =>
      ordered<DateTime>('created_at', pgDecodeTimestamptz, pgEncodeTimestamptz);
}

/// The values an update of [RecoveryCode] sets, one setter per column that may
/// be written: the key, the owner and the columns the database fills have
/// none.
final class RecoveryCodeUpdate extends Updates<RecoveryCodeUpdate> {
  /// Sets the column `account_id`.
  RecoveryCodeUpdate accountId(AccountId value) => assign('account_id', value);

  /// Sets the column `code_hash`.
  RecoveryCodeUpdate codeHash(String value) => assign('code_hash', value);

  /// Sets the column `created_at`.
  RecoveryCodeUpdate createdAt(DateTime value) =>
      assign('created_at', pgEncodeTimestamptz(value));
}

/// The table `__recovery_codes__`, whose rows are [RecoveryCode], keyed by [RecoveryCodeId]
/// and written from [RecoveryCodeDraft].
final recoveryCodeTable =
    TableClient<
      RecoveryCode,
      RecoveryCodeId,
      RecoveryCodeWhere,
      RecoveryCodeUpdate,
      RecoveryCodeDraft
    >(
      const TableSchema(
        '__recovery_codes__',
        [
          ColumnSchema(
            name: 'id',
            sqlType: 'uuid',
            catalogType: 'uuid',
            notNull: true,
            primary: true,
          ),
          ColumnSchema(
            name: 'account_id',
            sqlType: 'uuid',
            catalogType: 'uuid',
            notNull: true,
            references: ForeignKey(
              '__accounts__',
              'id',
              onDelete: OnChange.cascade,
            ),
          ),
          ColumnSchema(
            name: 'code_hash',
            sqlType: 'text',
            catalogType: 'text',
            notNull: true,
            secret: true,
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
          IndexSchema([('account_id', false)]),
        ],
      ),
      read: _$RecoveryCodeFromJson,
      write: _$RecoveryCodeDraftToRow,
      columns: RecoveryCodeWhere.new,
      updates: RecoveryCodeUpdate.new,
    );

/// The queries of [recoveryCodeTable] past its owner filter.
extension RecoveryCodeUnscoped
    on
        TableClient<
          RecoveryCode,
          RecoveryCodeId,
          RecoveryCodeWhere,
          RecoveryCodeUpdate,
          RecoveryCodeDraft
        > {
  /// The queries of this table without the owner filter, for code that
  /// [system] proves serves no account: a cron, a job, a trigger, or a
  /// route after `requireService` or `requireRole`. On a table that keeps
  /// nothing, it is the conditions on its relations that it lifts.
  TableSession<
    RecoveryCode,
    RecoveryCodeId,
    RecoveryCodeWhere,
    RecoveryCodeUpdate,
    RecoveryCodeDraft
  >
  unscoped(System system) =>
      // ignore: invalid_use_of_internal_member
      withoutOwnerFilter(system);
}

/// The rows of [recoveryCodeTable] that reference a row of [accountTable]
/// through `account_id`, read with it by `include`.
extension RecoveryCodeOfAccount on AccountWhere {
  /// The rows of [recoveryCodeTable] whose `account_id` names this row.
  HasMany<AccountWhere, Account, RecoveryCode, RecoveryCodeWhere, RecoveryCode>
  get recoveryCodes => HasMany.of(recoveryCodeTable, 'account_id', 'id', this);
}

/// The row of [accountTable] that a row of [recoveryCodeTable] names in
/// `account_id`, read with it by `include`.
extension RecoveryCodeAccountIdRow on RecoveryCodeWhere {
  /// The row of [accountTable] this row names, or null when none can be
  /// read: no key, a row of another owner, a row marked deleted.
  BelongsTo<RecoveryCodeWhere, RecoveryCode, Account, AccountWhere, Account>
  get account => BelongsTo.of(accountTable, 'account_id', 'id', this);
}

/// The identifier of a row of [Passkey].
extension type const PasskeyId(String value) implements String {}

/// A row of `__passkeys__`, declared by `passkeys` in `lib/src/capabilities/security/auth/tables/auth_tables.dart`.
final class Passkey implements JsonModel {
  /// The row of the given columns.
  const Passkey({
    required this.id,
    required this.accountId,
    required this.credentialId,
    required this.publicKey,
    required this.algorithm,
    required this.signCount,
    required this.backedUp,
    required this.createdAt,
    this.name,
    this.lastUsedAt,
  });

  /// The row [json] holds, as Postgres writes it.
  factory Passkey.fromJson(Map<String, Object?> json) =>
      _$PasskeyFromJson(json);

  /// The column `id` of `__passkeys__`.
  final PasskeyId id;

  /// The column `account_id` of `__passkeys__`.
  final AccountId accountId;

  /// The column `credential_id` of `__passkeys__`.
  final String credentialId;

  /// The column `public_key` of `__passkeys__`.
  final String publicKey;

  /// The column `algorithm` of `__passkeys__`.
  final int algorithm;

  /// The column `sign_count` of `__passkeys__`.
  final int signCount;

  /// The column `name` of `__passkeys__`.
  final String? name;

  /// The column `backed_up` of `__passkeys__`.
  final bool backedUp;

  /// The column `created_at` of `__passkeys__`.
  final DateTime createdAt;

  /// The column `last_used_at` of `__passkeys__`.
  final DateTime? lastUsedAt;

  @override
  Map<String, Object?> toJson() => _$PasskeyToJson(this);
}

Passkey _$PasskeyFromJson(Map<String, Object?> json) => Passkey(
  id: json['id']! as PasskeyId,
  accountId: json['account_id']! as AccountId,
  credentialId: json['credential_id']! as String,
  publicKey: json['public_key']! as String,
  algorithm: (json['algorithm']! as num).toInt(),
  signCount: (json['sign_count']! as num).toInt(),
  name: json['name'] as String?,
  backedUp: json['backed_up']! as bool,
  createdAt: pgDecodeTimestamptz(json['created_at']),
  lastUsedAt: json['last_used_at'] == null
      ? null
      : pgDecodeTimestamptz(json['last_used_at']),
);

Map<String, Object?> _$PasskeyToJson(Passkey value) => {
  'id': value.id,
  'account_id': value.accountId,
  'credential_id': value.credentialId,
  'public_key': value.publicKey,
  'algorithm': value.algorithm,
  'sign_count': value.signCount,
  'name': value.name,
  'backed_up': value.backedUp,
  'created_at': pgEncodeTimestamptz(value.createdAt),
  'last_used_at': value.lastUsedAt == null
      ? null
      : pgEncodeTimestamptz(value.lastUsedAt!),
};

/// The values an insert or an upsert of [Passkey] writes.
///
/// The columns the database fills are not here, and a column with a
/// default or the owner may be left null: the default applies, and the
/// owner is the caller.
final class PasskeyDraft {
  /// A row of [Passkey] to write.
  const PasskeyDraft({
    required this.id,
    required this.accountId,
    required this.credentialId,
    required this.publicKey,
    required this.algorithm,
    this.signCount,
    this.name,
    this.backedUp,
    this.createdAt,
    this.lastUsedAt,
  });

  /// The draft that writes [row] again, every column but those the
  /// database fills.
  factory PasskeyDraft.of(Passkey row) => PasskeyDraft(
    id: row.id,
    accountId: row.accountId,
    credentialId: row.credentialId,
    publicKey: row.publicKey,
    algorithm: row.algorithm,
    signCount: row.signCount,
    name: row.name,
    backedUp: row.backedUp,
    createdAt: row.createdAt,
    lastUsedAt: row.lastUsedAt,
  );

  /// A draft for a test: each value given, and for each other column that
  /// requires one, a sample its type and its rule accept.
  factory PasskeyDraft.sample({
    required AccountId accountId,
    PasskeyId? id,
    String? credentialId,
    String? publicKey,
    int? algorithm,
    int? signCount,
    String? name,
    bool? backedUp,
    DateTime? createdAt,
    DateTime? lastUsedAt,
  }) => PasskeyDraft(
    id: id ?? PasskeyId(Identifier.next()),
    accountId: accountId,
    credentialId: credentialId ?? 'sample',
    publicKey: publicKey ?? 'sample',
    algorithm: algorithm ?? 0,
    signCount: signCount,
    name: name,
    backedUp: backedUp,
    createdAt: createdAt,
    lastUsedAt: lastUsedAt,
  );

  /// The column `id`.
  final PasskeyId id;

  /// The column `account_id`.
  final AccountId accountId;

  /// The column `credential_id`.
  final String credentialId;

  /// The column `public_key`.
  final String publicKey;

  /// The column `algorithm`.
  final int algorithm;

  /// The column `sign_count`.
  final int? signCount;

  /// The column `name`.
  final String? name;

  /// The column `backed_up`.
  final bool? backedUp;

  /// The column `created_at`.
  final DateTime? createdAt;

  /// The column `last_used_at`.
  final DateTime? lastUsedAt;
}

Map<String, Object?> _$PasskeyDraftToRow(PasskeyDraft value) => {
  'id': value.id,
  'account_id': value.accountId,
  'credential_id': value.credentialId,
  'public_key': value.publicKey,
  'algorithm': pgLimitInt(value.algorithm, 32, 'algorithm'),
  'sign_count': ?value.signCount,
  'name': value.name,
  'backed_up': ?value.backedUp,
  if (value.createdAt != null)
    'created_at': pgEncodeTimestamptz(value.createdAt!),
  'last_used_at': value.lastUsedAt == null
      ? null
      : pgEncodeTimestamptz(value.lastUsedAt!),
};

/// The typed columns of [Passkey], on which a `where` writes its conditions.
final class PasskeyWhere extends Where<PasskeyWhere> {
  @override
  PasskeyWhere fresh() => PasskeyWhere();

  /// The column `id`.
  Field<PasskeyWhere, PasskeyId> get id =>
      equality<PasskeyId>('id', (json) => json! as PasskeyId);

  /// The column `account_id`.
  Field<PasskeyWhere, AccountId> get accountId =>
      equality<AccountId>('account_id', (json) => json! as AccountId);

  /// The column `credential_id`.
  TextField<PasskeyWhere, String> get credentialId =>
      text<String>('credential_id', (json) => json! as String);

  /// The column `public_key`.
  TextField<PasskeyWhere, String> get publicKey =>
      text<String>('public_key', (json) => json! as String);

  /// The column `algorithm`.
  OrderedField<PasskeyWhere, int> get algorithm =>
      ordered<int>('algorithm', (json) => (json! as num).toInt());

  /// The column `sign_count`.
  OrderedField<PasskeyWhere, int> get signCount =>
      ordered<int>('sign_count', (json) => (json! as num).toInt());

  /// The column `name`.
  NullableTextField<PasskeyWhere, String> get name =>
      nullableText<String>('name', (json) => json as String?);

  /// The column `backed_up`.
  Field<PasskeyWhere, bool> get backedUp =>
      equality<bool>('backed_up', (json) => json! as bool);

  /// The column `created_at`.
  OrderedField<PasskeyWhere, DateTime> get createdAt =>
      ordered<DateTime>('created_at', pgDecodeTimestamptz, pgEncodeTimestamptz);

  /// The column `last_used_at`.
  NullableOrderedField<PasskeyWhere, DateTime> get lastUsedAt =>
      nullableOrdered<DateTime>(
        'last_used_at',
        (json) => json == null ? null : pgDecodeTimestamptz(json),
        pgEncodeTimestamptz,
      );
}

/// The values an update of [Passkey] sets, one setter per column that may
/// be written: the key, the owner and the columns the database fills have
/// none.
final class PasskeyUpdate extends Updates<PasskeyUpdate> {
  /// Sets the column `account_id`.
  PasskeyUpdate accountId(AccountId value) => assign('account_id', value);

  /// Sets the column `credential_id`.
  PasskeyUpdate credentialId(String value) => assign('credential_id', value);

  /// Sets the column `public_key`.
  PasskeyUpdate publicKey(String value) => assign('public_key', value);

  /// Sets the column `algorithm`.
  PasskeyUpdate algorithm(int value) =>
      assign('algorithm', pgLimitInt(value, 32, 'algorithm'));

  /// Adds [by] to the column `algorithm` in the database, `algorithm + by`, which
  /// reads no value first and so loses no change made meanwhile.
  PasskeyUpdate incrementAlgorithm(int by) => increase('algorithm', by);

  /// Sets the column `sign_count`.
  PasskeyUpdate signCount(int value) => assign('sign_count', value);

  /// Adds [by] to the column `sign_count` in the database, `sign_count + by`, which
  /// reads no value first and so loses no change made meanwhile.
  PasskeyUpdate incrementSignCount(int by) => increase('sign_count', by);

  /// Sets the column `name`.
  PasskeyUpdate name(String? value) => assign('name', value);

  /// Sets the column `backed_up`.
  // ignore: avoid_positional_boolean_parameters
  PasskeyUpdate backedUp(bool value) => assign('backed_up', value);

  /// Sets the column `created_at`.
  PasskeyUpdate createdAt(DateTime value) =>
      assign('created_at', pgEncodeTimestamptz(value));

  /// Sets the column `last_used_at`.
  PasskeyUpdate lastUsedAt(DateTime? value) =>
      assign('last_used_at', value == null ? null : pgEncodeTimestamptz(value));
}

/// The table `__passkeys__`, whose rows are [Passkey], keyed by [PasskeyId]
/// and written from [PasskeyDraft].
final passkeyTable =
    TableClient<Passkey, PasskeyId, PasskeyWhere, PasskeyUpdate, PasskeyDraft>(
      const TableSchema(
        '__passkeys__',
        [
          ColumnSchema(
            name: 'id',
            sqlType: 'uuid',
            catalogType: 'uuid',
            notNull: true,
            primary: true,
          ),
          ColumnSchema(
            name: 'account_id',
            sqlType: 'uuid',
            catalogType: 'uuid',
            notNull: true,
            references: ForeignKey(
              '__accounts__',
              'id',
              onDelete: OnChange.cascade,
            ),
          ),
          ColumnSchema(
            name: 'credential_id',
            sqlType: 'text',
            catalogType: 'text',
            notNull: true,
            unique: true,
            collation: 'C',
          ),
          ColumnSchema(
            name: 'public_key',
            sqlType: 'text',
            catalogType: 'text',
            notNull: true,
          ),
          ColumnSchema(
            name: 'algorithm',
            sqlType: 'integer',
            catalogType: 'integer',
            notNull: true,
          ),
          ColumnSchema(
            name: 'sign_count',
            sqlType: 'bigint',
            catalogType: 'bigint',
            notNull: true,
            defaultSql: '0',
          ),
          ColumnSchema(
            name: 'name',
            sqlType: 'text',
            catalogType: 'text',
            notNull: false,
          ),
          ColumnSchema(
            name: 'backed_up',
            sqlType: 'boolean',
            catalogType: 'boolean',
            notNull: true,
            defaultSql: 'false',
          ),
          ColumnSchema(
            name: 'created_at',
            sqlType: 'timestamptz',
            catalogType: 'timestamp with time zone',
            notNull: true,
            defaultSql: 'now()',
          ),
          ColumnSchema(
            name: 'last_used_at',
            sqlType: 'timestamptz',
            catalogType: 'timestamp with time zone',
            notNull: false,
          ),
        ],

        indexes: [
          IndexSchema([('account_id', false)]),
        ],
      ),
      read: _$PasskeyFromJson,
      write: _$PasskeyDraftToRow,
      columns: PasskeyWhere.new,
      updates: PasskeyUpdate.new,
    );

/// The queries of [passkeyTable] past its owner filter.
extension PasskeyUnscoped
    on
        TableClient<
          Passkey,
          PasskeyId,
          PasskeyWhere,
          PasskeyUpdate,
          PasskeyDraft
        > {
  /// The queries of this table without the owner filter, for code that
  /// [system] proves serves no account: a cron, a job, a trigger, or a
  /// route after `requireService` or `requireRole`. On a table that keeps
  /// nothing, it is the conditions on its relations that it lifts.
  TableSession<Passkey, PasskeyId, PasskeyWhere, PasskeyUpdate, PasskeyDraft>
  unscoped(System system) =>
      // ignore: invalid_use_of_internal_member
      withoutOwnerFilter(system);
}

/// The lookups of [passkeyTable] by its unique columns.
extension PasskeyTableLookups
    on
        TableClient<
          Passkey,
          PasskeyId,
          PasskeyWhere,
          PasskeyUpdate,
          PasskeyDraft
        > {
  /// The row whose `credential_id` is [credentialId], or null; the column is unique,
  /// so there is at most one.
  Future<Passkey?> findByCredentialId(String credentialId) =>
      where((o) => o.credentialId.eq(credentialId)).one();

  /// Writes [value], replacing the row whose `credential_id` is the same, which
  /// keeps its key; every other column it writes replaces the stored one.
  Future<WriteResult<Passkey>> upsertByCredentialId(PasskeyDraft value) =>
      // ignore: invalid_use_of_internal_member
      session.upsertOn('credential_id', value);
}

/// The lookups of a session of [passkeyTable] by its unique columns.
extension PasskeySessionLookups
    on
        TableSession<
          Passkey,
          PasskeyId,
          PasskeyWhere,
          PasskeyUpdate,
          PasskeyDraft
        > {
  /// The row whose `credential_id` is [credentialId], or null; the column is unique,
  /// so there is at most one.
  Future<Passkey?> findByCredentialId(String credentialId) =>
      where((o) => o.credentialId.eq(credentialId)).one();

  /// Writes [value], replacing the row whose `credential_id` is the same, which
  /// keeps its key; every other column it writes replaces the stored one.
  Future<WriteResult<Passkey>> upsertByCredentialId(PasskeyDraft value) =>
      // ignore: invalid_use_of_internal_member
      upsertOn('credential_id', value);
}

/// The rows of [passkeyTable] that reference a row of [accountTable]
/// through `account_id`, read with it by `include`.
extension PasskeyOfAccount on AccountWhere {
  /// The rows of [passkeyTable] whose `account_id` names this row.
  HasMany<AccountWhere, Account, Passkey, PasskeyWhere, Passkey> get passkeys =>
      HasMany.of(passkeyTable, 'account_id', 'id', this);
}

/// The row of [accountTable] that a row of [passkeyTable] names in
/// `account_id`, read with it by `include`.
extension PasskeyAccountIdRow on PasskeyWhere {
  /// The row of [accountTable] this row names, or null when none can be
  /// read: no key, a row of another owner, a row marked deleted.
  BelongsTo<PasskeyWhere, Passkey, Account, AccountWhere, Account>
  get account => BelongsTo.of(accountTable, 'account_id', 'id', this);
}

/// The tables of this project, one static member per table or view it declares,
/// and the members of `DatabaseCapability` the code of the project calls while
/// it serves. `scribe generate` writes this file from the declarations; it is
/// never edited by hand.
abstract final class Database {
  /// The table `__accounts__`, declared by `accounts` in
  /// `lib/src/capabilities/security/auth/tables/auth_tables.dart`.
  static final accounts = accountTable;

  /// The table `__credentials__`, declared by `credentials` in
  /// `lib/src/capabilities/security/auth/tables/auth_tables.dart`.
  static final credentials = credentialTable;

  /// The table `__account_devices__`, declared by `devices` in
  /// `lib/src/capabilities/security/auth/tables/auth_tables.dart`.
  static final devices = deviceTable;

  /// The table `__sessions__`, declared by `sessions` in
  /// `lib/src/capabilities/security/auth/tables/auth_tables.dart`.
  static final sessions = sessionTable;

  /// The table `__account_bans__`, declared by `bans` in
  /// `lib/src/capabilities/security/auth/tables/auth_tables.dart`.
  static final bans = banTable;

  /// The table `__pending_tokens__`, declared by `pendingTokens` in
  /// `lib/src/capabilities/security/auth/tables/auth_tables.dart`.
  static final pendingTokens = pendingTokenTable;

  /// The table `__account_totp__`, declared by `accountTotp` in
  /// `lib/src/capabilities/security/auth/tables/auth_tables.dart`.
  static final accountTotp = accountTotpTable;

  /// The table `__recovery_codes__`, declared by `recoveryCodes` in
  /// `lib/src/capabilities/security/auth/tables/auth_tables.dart`.
  static final recoveryCodes = recoveryCodeTable;

  /// The table `__passkeys__`, declared by `passkeys` in
  /// `lib/src/capabilities/security/auth/tables/auth_tables.dart`.
  static final passkeys = passkeyTable;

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
