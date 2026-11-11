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

import 'dart:async';
import 'dart:convert';

import 'package:scribe/src/capabilities/primitives/queue/declaration/queue_name.dart';
import 'package:scribe/src/capabilities/primitives/queue/job/envelope.dart';
import 'package:scribe/src/capabilities/primitives/queue/loop/polling_loop.dart';
import 'package:scribe/src/capabilities/primitives/queue/sending/departure.dart';
import 'package:scribe/src/capabilities/primitives/queue/sending/gate/job_gate.dart';
import 'package:scribe/src/capabilities/primitives/queue/sending/outgoing_job.dart';
import 'package:scribe/src/clients/postgres/database/database.dart';
import 'package:scribe/src/clients/postgres/sql/raw/column.dart';
import 'package:scribe/src/clients/postgres/sql/raw/row.dart';
import 'package:scribe/src/process/logging/logger.dart';
import 'package:scribe/src/types/values/backoff.dart';

/// The logger of the queue package, whose lines carry `queue` as their
/// subject.
const Logger _log = Logger('queue');

/// The jobs pushed inside a transaction, held in Postgres until it commits.
///
/// A job pushed to the broker from inside `Database.transaction` is
/// out before the transaction ends. If the transaction rolls back, the job
/// still runs, about rows that do not exist; if the job runs before the
/// commit, it does not see them yet. Writing the job in the same
/// transaction ties it to the rows: it exists exactly when they do.
///
/// [write] inserts the job in `__queue_outbox__`, inside the caller's
/// transaction. A loop on each instance, [relay], takes the committed rows,
/// publishes each job, or parks it in `DelayedJobs` for what is left of its
/// delay, and deletes the rows of the jobs that left, all in one
/// transaction. A job parked in `__queue_delayed__` is written by that same
/// transaction, so it leaves the outbox for the delayed jobs exactly once.
///
/// Nothing to call. `QueueClient.push` writes here on its own when a
/// transaction is open, and publishes at once otherwise.
///
/// ```dart
/// await Database.transaction(() async {
///   await Database.orders.insert(order);
///   await receipts.push(Receipt(orderId: order.id)); // sent once committed
/// });
/// ```
final class QueueOutbox {
  /// An outbox whose jobs leave by [_departure], one turn giving up
  /// after [turnTimeout].
  QueueOutbox(this._departure, {this.turnTimeout = defaultTurnTimeout});

  /// The most rows one turn of the relay takes.
  static const int turnSize = 100;

  /// How many jobs of a turn leave at once: enough to hide the round trips
  /// to the broker, few enough not to open a connection per job.
  static const int sendConcurrency = 16;

  /// The wait after a turn that found less than [turnSize] rows.
  ///
  /// It is the delay a job pushed inside a transaction may wait after the
  /// commit. A `NOTIFY` at commit would wake the relay sooner, but it takes
  /// a lock that serializes every committing transaction that notifies.
  static const Duration idle = Duration(milliseconds: 500);

  /// The [turnTimeout] of the outbox `QueueCapability.open` builds, thirty seconds.
  static const Duration defaultTurnTimeout = Duration(seconds: 30);

  /// How many times a job fails to leave before its next failure buries it
  /// in the dead-letter queue of its queue, ten.
  ///
  /// With [retryWait] between two tries, the failure that buries a job
  /// comes about thirteen minutes after its first.
  static const int maxFailures = 10;

  /// The wait before a job that failed to leave is tried again: one second
  /// after the first failure, doubled at each one that follows up to five
  /// minutes.
  static const Backoff retryWait = Backoff(
    Duration(seconds: 1),
    max: Duration(minutes: 5),
  );

  /// The longest one turn may send before it stops, leaving the jobs it
  /// did not send to the next turn.
  final Duration turnTimeout;

  /// The key of an outbox row.
  static const Column<int> _id = Column('id');

  /// The queue an outbox row is published to.
  static const Column<String> _queue = Column('queue');

  /// The envelope an outbox row carries, as the broker will.
  static const Column<String> _body = Column('body');

  /// The gate of an outbox row, as JSON, or `null`.
  static const Column<String?> _gate = Column('gate');

  /// The milliseconds an outbox row has left to wait, zero once due.
  static const Column<int> _wait = Column('wait');

  /// How many times the job of an outbox row failed to leave.
  static const Column<int> _failures = Column('failures');

  /// The way out of a relayed job: its gate, then the broker or the delayed
  /// jobs.
  final Departure _departure;

  /// The loop that relays every [idle], and longer while relaying fails.
  late final PollingLoop _loop = PollingLoop(
    failure: 'queue outbox not relayed',
    recovery: 'queue outbox relayed again',
    turn: () async {
      await relay();
      return idle;
    },
  );

  /// Whether this instance wrote to the outbox since its last relay.
  ///
  /// `QueueCapability.drain` relays only then: a test that never opens a
  /// transaction does not need a database to drain its queues.
  bool get written => _written;

  /// Whether [write] ran since the last [relay], which [written] reads.
  bool _written = false;

  /// Writes [jobs] for [queue], due after [delay], in the transaction of
  /// the current zone, in one statement and in their order.
  ///
  /// The delay counts from the push, on `clock_timestamp()`, the clock of
  /// Postgres when the statement runs: `now()` is the start of the
  /// transaction, and a transaction that pushes after a minute of work
  /// would otherwise lose that minute from the delay.
  ///
  /// Throws a [StateError] outside a transaction, where the job would be
  /// committed alone and the outbox would only add a delay.
  Future<void> write(
    String queue,
    List<OutgoingJob> jobs,
    Duration delay,
  ) async {
    if (!Postgres.inTransaction) {
      throw StateError('The outbox is written inside a transaction.');
    }
    await Postgres.internalSql(
      'INSERT INTO __queue_outbox__ (queue, body, gate, due_at) '
      r"SELECT $1::text, j.job->>'body', NULLIF(j.job->'gate', 'null'), "
      r"clock_timestamp() + $3::bigint * interval '1 ms' "
      r'FROM jsonb_array_elements($2::jsonb) WITH ORDINALITY AS j(job, n) '
      'ORDER BY j.n',
      [
        queue,
        jsonEncode([
          for (final job in jobs)
            {'body': job.body, 'gate': job.gate?.toJson()},
        ]),
        delay.inMilliseconds,
      ],
    );
    _written = true;
  }

  /// Removes the job [id] of [queue] from the outbox, and answers whether
  /// it was there.
  ///
  /// It sees the rows committed, and those of the current transaction
  /// when there is one. A row is matched by the start of its body,
  /// [Envelope.startOf], rather than by reading the body as JSON in
  /// Postgres: `jsonb` and `json` both refuse the escape `\u0000`, which
  /// any job whose data holds a NUL character carries, and one such row
  /// would make every cancel of its queue fail.
  Future<bool> cancel(String queue, String id) async {
    final rows = await Postgres.internalSql(
      'DELETE FROM __queue_outbox__ '
      r'WHERE queue = $1::text AND starts_with(body, $2::text) '
      'RETURNING id',
      [queue, Envelope.startOf(id)],
    );
    return rows.isNotEmpty;
  }

  /// Publishes the committed jobs, and answers how many left the outbox.
  ///
  /// Rows are taken with `FOR UPDATE SKIP LOCKED`, so two instances relay
  /// different rows, and the row of each job that left is deleted in the
  /// same transaction. A job that fails to leave does not hold the others
  /// back: the rows that left are deleted all the same, and the failed one
  /// counts one more failure and waits [retryWait] before a turn takes it
  /// again. A job the broker refuses for good, one of a queue removed from
  /// the provider for instance, therefore neither blocks the outbox nor is
  /// sent again every half second.
  ///
  /// A job that already failed [maxFailures] times and fails once more is
  /// published to the dead-letter queue of its queue instead, and its row
  /// deleted, with an error in the log. A broker out of reach refuses the
  /// dead-letter queue as well, so an outage keeps the rows rather than
  /// burying them, and the first turn after it publishes them as usual.
  ///
  /// The jobs of a turn leave [sendConcurrency] at a time, so that a turn
  /// of a hundred rows costs seven waits on the broker rather than a
  /// hundred. Once [turnTimeout] has passed, a turn sends no further group:
  /// the jobs of the group still on their way count as failed, though they
  /// may still reach the broker afterwards, which is a duplicate rather
  /// than a loss. A failure of the database rolls the whole turn back, and
  /// the next turn may publish again the jobs that went out.
  ///
  /// A turn in which no job left while some failed throws the first
  /// failure once the failures are written, so that the loop waits longer
  /// and logs the outage once.
  Future<int> relay() async {
    _written = false;
    var relayed = 0;
    while (true) {
      final deadline = DateTime.now().add(turnTimeout);
      final turn = await Postgres.transaction(() => _turn(deadline));
      relayed += turn.left;
      if (turn.failure case (
        final error,
        final stackTrace,
      ) when turn.left == 0) {
        Error.throwWithStackTrace(error, stackTrace);
      }
      if (turn.taken < turnSize) return relayed;
    }
  }

  /// Relays one turn of rows inside the current transaction.
  Future<_Turn> _turn(DateTime deadline) async {
    final rows = await Postgres.internalSql('''
SELECT id, queue, body, gate::text AS gate, failures,
  GREATEST(0, floor(EXTRACT(EPOCH FROM due_at - now()) * 1000))::bigint AS wait
FROM __queue_outbox__
WHERE retry_at IS NULL OR retry_at <= now()
ORDER BY id
LIMIT $turnSize
FOR UPDATE SKIP LOCKED
''');
    if (rows.isEmpty) return const _Turn(0, 0, null);
    final sent = await _sendAll(rows, deadline);
    final buried = await _bury([
      for (final index in sent.failed.keys)
        if (rows[index].get(_failures) >= maxFailures) rows[index],
    ], deadline);
    final left = [
      for (final index in sent.left) rows[index].get(_id),
      ...buried,
    ];
    final failed = [
      for (final index in sent.failed.keys)
        if (!buried.contains(rows[index].get(_id))) rows[index],
    ];
    await _delete(left);
    await _countFailures(failed);
    final failure = sent.failed.values.firstOrNull;
    if (failure != null && left.isNotEmpty && failed.isNotEmpty) {
      _log.warning(
        'queue outbox jobs not sent, tried again later',
        fields: {'count': failed.length, 'reason': '${failure.$1}'},
      );
    }
    return _Turn(rows.length, left.length, failure);
  }

  /// Sends the job of each of [rows], [sendConcurrency] at a time, and
  /// answers the indexes of those that left and of those that failed, with
  /// their error.
  ///
  /// Once [deadline] has passed, no further group is sent, and the jobs of
  /// the group still on their way fail with a [TimeoutException].
  Future<_Sent> _sendAll(List<Row> rows, DateTime deadline) async {
    final sent = _Sent();
    for (var start = 0; start < rows.length; start += sendConcurrency) {
      final left = _left(deadline);
      if (left == Duration.zero) break;
      await Future.wait([
        for (final (index, row)
            in rows.indexed
                .skip(start)
                .take(
                  sendConcurrency,
                ))
          Future.sync(() => _send(row))
              .timeout(left)
              .then<void>(
                (_) => sent.left.add(index),
                onError: (Object error, StackTrace stackTrace) =>
                    sent.failed[index] = (error, stackTrace),
              ),
      ]);
    }
    return sent;
  }

  /// Sends the job of the outbox [row] through its gate, to the broker or
  /// to the delayed jobs for what is left of its delay.
  ///
  /// The identifier of the job is read from its body here, not by the
  /// statement that takes the rows: Postgres refuses to read as JSON a body
  /// whose data holds a NUL character, and the whole turn would fail on
  /// that one row, at every turn. A body that is not a job throws a
  /// [FormatException] here, which counts as a failure of its row alone.
  Future<void> _send(Row row) {
    final body = row.get(_body);
    final gate = switch (row.get(_gate)) {
      final String json => JobGate.fromJson(
        jsonDecode(json) as Map<String, Object?>,
      ),
      null => null,
    };
    return _departure.send(
      row.get(_queue),
      OutgoingJob(Envelope.decode(body).id, body, gate),
      Duration(milliseconds: row.get(_wait)),
    );
  }

  /// Publishes the job of each of [rows] to the dead-letter queue of its
  /// queue, before [deadline], and answers the keys of the rows buried; a
  /// row whose job is refused there too stays a failure.
  Future<List<int>> _bury(List<Row> rows, DateTime deadline) async {
    final buried = <int>[];
    if (rows.isEmpty) return buried;
    final left = _left(deadline);
    await Future.wait([
      for (final row in rows)
        _departure.broker
            .publish(QueueName.trusted(row.get(_queue)).dead, row.get(_body))
            .timeout(left)
            .then<void>(
              (_) => buried.add(row.get(_id)),
              onError: (Object _) {},
            ),
    ]);
    if (buried.isNotEmpty) {
      _log.error(
        'queue outbox jobs buried after failing to leave $maxFailures times',
        fields: {'count': buried.length},
      );
    }
    return buried;
  }

  /// Deletes the outbox rows of the keys [ids], in one statement; does
  /// nothing when [ids] is empty.
  Future<void> _delete(List<int> ids) async {
    if (ids.isEmpty) return;
    await Postgres.internalSql(
      'DELETE FROM __queue_outbox__ '
      r"WHERE id = ANY(string_to_array($1::text, ',')::bigint[])",
      [ids.join(',')],
    );
  }

  /// Counts one more failure on each of [rows], and holds each back from
  /// the turns for the [retryWait] of its count, in one statement; does
  /// nothing when [rows] is empty.
  Future<void> _countFailures(List<Row> rows) async {
    if (rows.isEmpty) return;
    await Postgres.internalSql(
      'UPDATE __queue_outbox__ o '
      'SET failures = o.failures + 1, '
      "retry_at = clock_timestamp() + f.wait * interval '1 ms' "
      r'FROM jsonb_to_recordset($1::jsonb) AS f(id bigint, wait bigint) '
      'WHERE o.id = f.id',
      [
        jsonEncode([
          for (final row in rows)
            {
              'id': row.get(_id),
              'wait': retryWait.after(row.get(_failures) + 1).inMilliseconds,
            },
        ]),
      ],
    );
  }

  /// The time left before [deadline], zero once it passed.
  static Duration _left(DateTime deadline) {
    final left = deadline.difference(DateTime.now());
    return left > Duration.zero ? left : Duration.zero;
  }

  /// Starts the loop that relays committed jobs.
  void start() => _loop.start();

  /// Stops the loop, once its current turn is over.
  Future<void> stop() => _loop.stop();
}

/// What one turn of the relay did.
final class _Turn {
  /// A turn that took [taken] rows, of which [left] left the outbox, and
  /// met [failure] first when a job failed to leave.
  const _Turn(this.taken, this.left, this.failure);

  /// How many rows the turn took, which tells whether another follows.
  final int taken;

  /// How many jobs left the outbox, sent or buried.
  final int left;

  /// The first error of a job that failed to leave and stays in the
  /// outbox, with its trace, or `null` when none did.
  final (Object, StackTrace)? failure;
}

/// The outcome of the sends of one turn, by the index of their row.
final class _Sent {
  /// The indexes of the rows whose job left.
  final List<int> left = [];

  /// The error of each row whose job failed to leave, with its trace, by
  /// index.
  final Map<int, (Object, StackTrace)> failed = {};
}
