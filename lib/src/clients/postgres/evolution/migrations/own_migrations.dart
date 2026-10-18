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

/// The migrations this package needs for itself, applied before any other.
///
/// `__audit__` holds the history of the audited tables, and `__audit_row__()`
/// is the trigger function each audited table calls: it writes the row before
/// and after the change, without the columns given after the key column,
/// with the account of `fiber.owner` and whether `fiber.scope` was `system`,
/// and skips an `UPDATE` that changed nothing.
///
/// `scribe_uuidv7()` is the default `default: uuid` writes: a UUID version 7
/// (RFC 9562) laid out as `Identifier.next()` lays out its own, 48 bits of
/// Unix time in milliseconds from `clock_timestamp()`, the version, then
/// the random bits of `gen_random_uuid()` with its variant, 74 in all.
/// PostgreSQL 17 has no `uuidv7()`, which only arrives in 18, so scribe
/// writes its own; keys drawn by the database then sort by time as those
/// drawn by the code do, and an index on them stays compact. Its name
/// carries no underscores around it, unlike the tables and functions a
/// project never names, since a project's own migrations write it in their
/// `DEFAULT`. It reads only `pg_catalog`, whatever `search_path` a session
/// or a restored dump sets.
///
/// Like any migration, a step is added at the end and never edited, so a
/// database migrated before a step was added gets it at its next start.
///
/// ```sql
/// CREATE TABLE notes (id uuid PRIMARY KEY DEFAULT scribe_uuidv7(), body text);
/// ```
const List<Migration> ownMigrations = [
  Migration('create_audit', r'''
CREATE TABLE __audit__ (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  table_name text NOT NULL,
  row_key text NOT NULL,
  operation text NOT NULL CHECK (operation IN ('INSERT', 'UPDATE', 'DELETE')),
  actor text,
  by_system boolean NOT NULL,
  before jsonb,
  after jsonb,
  at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX __audit_row__ ON __audit__ (table_name, row_key, id);
CREATE INDEX __audit_at__ ON __audit__ (at);
CREATE FUNCTION __audit_row__() RETURNS trigger LANGUAGE plpgsql
SET search_path FROM CURRENT AS $$
DECLARE
  hidden text[] := CASE WHEN TG_NARGS > 1 THEN TG_ARGV[1:TG_NARGS - 1] ELSE '{}' END;
  old_row jsonb;
  new_row jsonb;
BEGIN
  IF TG_OP <> 'INSERT' THEN old_row := to_jsonb(OLD) - hidden; END IF;
  IF TG_OP <> 'DELETE' THEN new_row := to_jsonb(NEW) - hidden; END IF;
  IF TG_OP = 'UPDATE' AND old_row = new_row THEN RETURN NULL; END IF;
  INSERT INTO __audit__ (table_name, row_key, operation, actor, by_system, before, after)
  VALUES (
    TG_TABLE_NAME,
    coalesce(new_row, old_row) ->> TG_ARGV[0],
    TG_OP,
    nullif(current_setting('fiber.owner', true), ''),
    coalesce(current_setting('fiber.scope', true), '') = 'system',
    old_row,
    new_row
  );
  RETURN NULL;
END
$$;
'''),
  Migration('create_uuidv7', r'''
CREATE OR REPLACE FUNCTION scribe_uuidv7() RETURNS uuid
LANGUAGE sql VOLATILE PARALLEL SAFE
SET search_path = pg_catalog, pg_temp AS $$
SELECT encode(
  set_bit(
    set_bit(
      overlay(
        uuid_send(gen_random_uuid())
        PLACING substring(
          int8send(floor(extract(epoch FROM clock_timestamp()) * 1000)::bigint)
          FROM 3
        )
        FROM 1 FOR 6
      ),
      52, 1
    ),
    53, 1
  ),
  'hex'
)::uuid
$$;
'''),
];
