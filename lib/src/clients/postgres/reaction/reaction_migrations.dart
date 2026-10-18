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

/// The outbox of the reactions, applied by `Postgres.migrate` under the
/// owner `trigger`.
///
/// The first three keep the names and the text a database already
/// recorded under the owner `trigger`, so that it goes on without
/// re-running them. Version 1 is a shared capture function; version 2
/// drops it, since each watched table gets a function of its own, and
/// recreates the outbox; version 3 adds the claim of a change. Version 4
/// gives each change its attempts: the reactions run straight from the
/// outbox, and a change waits there between attempts and, once failed, for
/// a fix. Version 5 records which table and operation some release still
/// reacts to, and when an instance last said so, seeded from the Postgres
/// triggers already installed, so that an instance of one release never
/// removes what an instance of another release captures. Version 6 records
/// when a release last reacted to each, rather than only watching it, so
/// that an operation only the realtime of a table watches is captured
/// while the table is followed; the rows already there count as reacted
/// to, and keep their capture whole until no release declares them for a
/// day. Everything is
/// standard PL/pgSQL, without any extension, so that it runs the same on a
/// container, Cloud SQL and RDS, and travels in a dump.
const List<Migration> reactionMigrations = [
  Migration('create_trigger_outbox', r'''
CREATE TABLE __trigger_outbox__ (
  id bigserial PRIMARY KEY,
  table_name text NOT NULL,
  operation text NOT NULL,
  old_row jsonb,
  new_row jsonb,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE FUNCTION __trigger_capture__() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  INSERT INTO __trigger_outbox__ (table_name, operation, old_row, new_row)
  VALUES (
    TG_TABLE_NAME,
    TG_OP,
    CASE WHEN TG_OP IN ('UPDATE', 'DELETE') THEN to_jsonb(OLD) END,
    CASE WHEN TG_OP IN ('INSERT', 'UPDATE') THEN to_jsonb(NEW) END
  );
  RETURN NULL;
END;
$$;
'''),
  Migration('recreate_trigger_outbox_per_table', '''
DROP FUNCTION __trigger_capture__() CASCADE;
DROP TABLE __trigger_outbox__;

CREATE TABLE __trigger_outbox__ (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  table_name text NOT NULL,
  operation text NOT NULL CHECK (operation IN ('INSERT', 'UPDATE', 'DELETE')),
  old_row jsonb,
  new_row jsonb,
  created_at timestamptz NOT NULL DEFAULT now(),
  relayed_at timestamptz
);

CREATE INDEX __trigger_outbox_waiting__ ON __trigger_outbox__ (id) WHERE relayed_at IS NULL;
CREATE INDEX __trigger_outbox_relayed__ ON __trigger_outbox__ (relayed_at) WHERE relayed_at IS NOT NULL;
'''),
  Migration(
    'claim_trigger_outbox',
    'ALTER TABLE __trigger_outbox__ ADD COLUMN claimed_until timestamptz',
  ),
  Migration('deliver_from_trigger_outbox', '''
ALTER TABLE __trigger_outbox__
  DROP COLUMN relayed_at,
  ADD COLUMN attempts integer NOT NULL DEFAULT 0,
  ADD COLUMN next_attempt_at timestamptz NOT NULL DEFAULT now(),
  ADD COLUMN failed_at timestamptz,
  ADD COLUMN last_error text;

CREATE INDEX __trigger_outbox_due__ ON __trigger_outbox__ (id) WHERE failed_at IS NULL;
CREATE INDEX __trigger_outbox_failed__ ON __trigger_outbox__ (id) WHERE failed_at IS NOT NULL;
'''),
  Migration('track_trigger_declarations', '''
CREATE TABLE __trigger_declared__ (
  table_name text NOT NULL,
  operation text NOT NULL CHECK (operation IN ('INSERT', 'UPDATE', 'DELETE')),
  seen_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (table_name, operation)
);

INSERT INTO __trigger_declared__ (table_name, operation)
SELECT c.relname::text, o.operation
FROM pg_trigger t
JOIN pg_class c ON c.oid = t.tgrelid
CROSS JOIN (VALUES (4, 'INSERT'), (8, 'DELETE'), (16, 'UPDATE')) AS o (bit, operation)
WHERE NOT t.tgisinternal AND t.tgparentid = 0
  AND c.relnamespace = current_schema()::regnamespace
  AND t.tgname = '__trigger_row__' AND t.tgtype & o.bit <> 0;
'''),
  Migration(
    'record_reacted_declarations',
    'ALTER TABLE __trigger_declared__ ADD COLUMN reacted_at timestamptz '
        'DEFAULT now()',
  ),
];
