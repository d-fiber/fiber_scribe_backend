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

/// What the generated tables of a project and its routes name to query
/// them: `DatabaseCapability`, the `TableRealtime` the generated code of a
/// table declared with `realtime` builds, and the surface of the client of
/// Postgres, such as `TableClient`, `Where`, `Updates`, `WriteResult`,
/// `Migration`, `OnChange` and the codecs. The tables themselves are
/// declared in `scribe.xml`.
///
/// The client itself, its pools and its sessions, stays inside scribe; this
/// library is the one door a project has to it, and `capabilities.dart`
/// exports it whole.
///
/// ```dart
/// import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
///
/// final done = await Database.todos.where((t) => t.done.eq(true)).count();
/// ```
library;

export 'package:decimal/decimal.dart' show Decimal;

export 'package:engine/kit.dart'
    show
        ColumnSchema,
        CompositeForeignKey,
        CompositeSchema,
        EnumSchema,
        ForeignKey,
        Generated,
        Identity,
        IndexSchema,
        MembershipSchema,
        OnChange,
        PolicyGrantee,
        PolicySchema,
        PolicyTest,
        SoftCascade,
        TableSchema,
        ViewSchema;
export 'package:fiber_scribe_backend/src/capabilities/storage/database/database_capability.dart'
    show DatabaseCapability;
export 'package:fiber_scribe_backend/src/capabilities/storage/database/realtime/table_realtime.dart' show TableRealtime;
export 'package:fiber_scribe_backend/src/capabilities/storage/database/realtime/table_topic.dart' show TableTopic;
export 'package:fiber_scribe_backend/src/clients/postgres/codec/column_limits.dart'
    show
        pgCheckLength,
        pgCheckMatches,
        pgCheckNotBlank,
        pgCheckOneOf,
        pgCheckRange,
        pgLimitBits,
        pgLimitDecimal,
        pgLimitInt,
        pgLimitLength,
        pgLimitNumeric;
export 'package:fiber_scribe_backend/src/clients/postgres/codec/json_codec.dart'
    show
        PgPoint,
        pgDecodeBytea,
        pgDecodeDate,
        pgDecodeFloat,
        pgDecodeInterval,
        pgDecodeNumeric,
        pgDecodeTime,
        pgDecodeTimestamp,
        pgDecodeTimestamptz,
        pgEncodeBytea,
        pgEncodeDate,
        pgEncodeFloat,
        pgEncodeInterval,
        pgEncodeNumeric,
        pgEncodeTime,
        pgEncodeTimestamp,
        pgEncodeTimestamptz;
export 'package:fiber_scribe_backend/src/clients/postgres/codec/network.dart'
    show MacAddress, PgCidr, pgDecodeCidr, pgDecodeInet, pgDecodeMacaddr, pgEncodeCidr, pgEncodeInet;
export 'package:fiber_scribe_backend/src/clients/postgres/codec/pg_range.dart'
    show
        PgRange,
        pgDecodeDateRange,
        pgDecodeIntRange,
        pgDecodeNumericRange,
        pgDecodeTimestampRange,
        pgDecodeTimestamptzRange,
        pgEncodeDateRange,
        pgEncodeIntRange,
        pgEncodeNumericRange,
        pgEncodeTimestampRange,
        pgEncodeTimestamptzRange;
export 'package:fiber_scribe_backend/src/clients/postgres/errors/migration_error.dart' show MigrationError;
export 'package:fiber_scribe_backend/src/clients/postgres/errors/schema_mismatch_error.dart' show SchemaMismatchError;
export 'package:fiber_scribe_backend/src/clients/postgres/errors/unsafe_query_error.dart' show UnsafeQueryError;
export 'package:fiber_scribe_backend/src/clients/postgres/errors/unscoped_access_error.dart' show UnscopedAccessError;
export 'package:fiber_scribe_backend/src/clients/postgres/evolution/migrations/migration.dart' show Migration;
export 'package:fiber_scribe_backend/src/clients/postgres/evolution/migrations/migration_draft.dart'
    show MigrationDraft;
export 'package:fiber_scribe_backend/src/clients/postgres/evolution/migrations/migrations.dart' show Migrations;
export 'package:fiber_scribe_backend/src/clients/postgres/protection/audit/audit_entry.dart'
    show AuditEntry, AuditOperation;
export 'package:fiber_scribe_backend/src/clients/postgres/protection/encryption/column_keys.dart'
    show ColumnKeys, pgDecrypt, pgEncrypt;
export 'package:fiber_scribe_backend/src/clients/postgres/protection/encryption/search_key.dart'
    show SearchKey, pgBlindIndex;
export 'package:fiber_scribe_backend/src/clients/postgres/reaction/change_backlog.dart' show ChangeBacklog;
export 'package:fiber_scribe_backend/src/clients/postgres/reaction/row_change.dart'
    show CreatedRow, DeletedRow, RowChange, UpdatedRow;
export 'package:fiber_scribe_backend/src/clients/postgres/sql/raw/column.dart' show Column;
export 'package:fiber_scribe_backend/src/clients/postgres/sql/raw/row.dart' show Row;
export 'package:fiber_scribe_backend/src/clients/postgres/sql/sql_identifier.dart' show SqlIdentifier;
export 'package:fiber_scribe_backend/src/clients/postgres/table/condition/condition.dart'
    show
        Comparison,
        ComparisonOperator,
        Condition,
        Conjunction,
        Disjunction,
        MatchesNothing,
        Membership,
        NullCheck,
        Prefix;
export 'package:fiber_scribe_backend/src/clients/postgres/table/field/field.dart'
    show
        ArrayField,
        BlindField,
        Field,
        Filter,
        JsonField,
        NullableArrayField,
        NullableBlindField,
        NullableField,
        NullableJsonField,
        NullableOpaqueField,
        NullableOrderedField,
        NullableTextField,
        OpaqueField,
        OrderedField,
        TextField,
        Where;
export 'package:fiber_scribe_backend/src/clients/postgres/table/query/query.dart'
    show
        BelongsTo,
        BelongsToAnd,
        BelongsToAndMore,
        BelongsToInclude,
        FilteredQuery,
        FilteredSortedQuery,
        GroupedQuery,
        HasMany,
        HasManyAnd,
        HasManyAndMore,
        HasManyInclude,
        HasManyThrough,
        Having,
        HavingValue,
        IncludedQuery,
        IncludedQueryAnd,
        IncludedQueryAndMore,
        Nulls,
        Query,
        QueryBase,
        RelatedCount,
        RelationLink,
        Selection,
        SortedQuery,
        Through,
        TimeUnit;
export 'package:fiber_scribe_backend/src/clients/postgres/table/session/table_session.dart' show TableSession;
export 'package:fiber_scribe_backend/src/clients/postgres/table/table.dart' show TableClient;
export 'package:fiber_scribe_backend/src/clients/postgres/table/updates.dart' show Updates;
export 'package:fiber_scribe_backend/src/clients/postgres/table/write/write_result.dart'
    show Rejected, WriteResult, Written;
