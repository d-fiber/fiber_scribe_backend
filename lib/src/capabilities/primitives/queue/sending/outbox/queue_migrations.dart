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

/// The migrations of the queue, which `QueueCapability.open` registers under
/// `queue`.
///
/// `__queue_outbox__` holds the jobs pushed inside a transaction until it
/// commits and the relay publishes them: the row commits or rolls back with
/// the rows the job is about. `gate` holds the gate the job passes when it
/// leaves, as `JobGate.toJson` writes it, or `null`; `failures` counts the times
/// the job failed to leave, and `retry_at`, null until a first failure, holds
/// it back from the relay until then.
///
/// `__queue_delayed__` holds the jobs waiting for their time, written by
/// `PostgresDelayedJobs`: `job_id` is the identifier in `body`, indexed for
/// `QueueClient.cancel`; `debounce_key` is the key of a debounced job, unique
/// within its queue so that the pushes of a burst meet on one row, and null
/// for any other job; `due_at`, on the clock of Postgres, is indexed for the
/// loop that publishes the due rows; `failures` counts the publishes of the
/// job that failed, back to zero when a debounce replaces it.
const List<Migration> queueMigrations = [
  Migration('create_queue_outbox', '''
CREATE TABLE __queue_outbox__ (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  queue text NOT NULL,
  body text NOT NULL,
  due_at timestamptz NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
'''),
  Migration('add_gate_to_queue_outbox', '''
ALTER TABLE __queue_outbox__ ADD COLUMN gate jsonb;
'''),
  Migration('create_queue_delayed', '''
CREATE TABLE __queue_delayed__ (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  queue text NOT NULL,
  job_id text NOT NULL,
  body text NOT NULL,
  debounce_key text,
  due_at timestamptz NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX __queue_delayed_due__ ON __queue_delayed__ (due_at);
CREATE INDEX __queue_delayed_job__ ON __queue_delayed__ (job_id);
CREATE UNIQUE INDEX __queue_delayed_debounce__ ON __queue_delayed__ (queue, debounce_key) WHERE debounce_key IS NOT NULL;
'''),
  Migration('count_failures_of_queue_outbox', '''
ALTER TABLE __queue_outbox__
  ADD COLUMN failures integer NOT NULL DEFAULT 0,
  ADD COLUMN retry_at timestamptz;
'''),
  Migration('count_failures_of_queue_delayed', '''
ALTER TABLE __queue_delayed__ ADD COLUMN failures integer NOT NULL DEFAULT 0;
'''),
];
