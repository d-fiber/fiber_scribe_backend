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

part of 'reactions.dart';

/// The tables some client of this instance follows, and the lease that
/// tells their captures so.
///
/// A change only the realtime of a table watches costs a row of the
/// outbox, its claim and its deletion, and is worth none of them while no
/// client follows the table. The capture of such a change reads the
/// follow sequence of its table first, and copies nothing once the moment
/// it holds has passed ([Capture.followed]). An instance whose clients
/// follow a table keeps that moment [lease] ahead, extending it every
/// [renewal]; once the last of its clients leaves, the capture stops at
/// the end of the lease.
///
/// A table that was not followed may have writes in flight whose capture
/// read the sequence before it was extended, and copied nothing. A client
/// that reads the state of the table once it follows it would miss such a
/// write if it committed after that read, so [follow] waits for every
/// transaction that held an identifier when the lease began to end, as
/// Postgres waits for them before it creates a slot of logical
/// replication. A transaction still running after [settleLimit] is left
/// to run, with a warning, rather than holding the socket closed.
///
/// An instance that cannot extend the lease of a table before it ends
/// calls the `onLapse` of its followers, which closes their sockets with
/// 4503: they connect again, follow the table again and read its state,
/// rather than wait for changes nobody captures.
///
/// `Reactions.follow` drives the one instance of the server:
///
/// ```dart
/// await _TableFollows().follow(
///   'todos',
///   stillFollowed: () => bus.follows('todos'),
///   onLapse: () => bus.endFollowersOf('todos'),
/// );
/// ```
final class _TableFollows {
  /// The follows of an instance that holds none yet, each [lease] ahead,
  /// extended every [renewal].
  _TableFollows({this.lease = defaultLease, this.renewal = defaultRenewal});

  /// How far ahead of now a follow keeps the moment of its table, two
  /// minutes.
  static const Duration defaultLease = Duration(minutes: 2);

  /// How often the follows are extended while some client follows their
  /// table, every thirty seconds, so that three extensions may fail before
  /// a lease ends.
  static const Duration defaultRenewal = Duration(seconds: 30);

  /// How far ahead of now this instance keeps the moment of a table it
  /// follows, [defaultLease] outside a test; whole seconds.
  final Duration lease;

  /// How often this instance extends its follows, [defaultRenewal] outside
  /// a test.
  final Duration renewal;

  /// The longest [follow] waits for the writes in flight when a table
  /// starts being followed, five seconds.
  static const Duration settleLimit = Duration(seconds: 5);

  /// The pause between two checks of the writes in flight.
  static const Duration _settlePause = Duration(milliseconds: 10);

  /// The follow of each table this instance holds, by table.
  final Map<String, _Follow> _held = {};

  /// The start of the follow of each table not held yet, which a second
  /// caller waits for instead of starting another.
  final Map<String, Future<bool>> _starting = {};

  /// The timer of the extensions, while a follow is held.
  Timer? _renewing;

  /// Whether the last extension failed, so that a run of failures is
  /// logged once.
  bool _failing = false;

  /// Makes the capture of [table] copy every change from the moment the
  /// returned future completes, and keeps it so while [stillFollowed] says
  /// a client of this instance follows the table; [onLapse] runs when the
  /// lease ended before an extension went through.
  ///
  /// Answers whether the capture copied every change already, false when
  /// the table was followed by no instance until now: a replay of its
  /// changes across that time is not whole.
  ///
  /// Completes at once for a table this instance already follows, and for
  /// one whose capture copies every change anyway, a reaction of the
  /// project waiting for each. Throws what Postgres throws when the lease
  /// cannot be taken, so that a socket is refused rather than opened on a
  /// table nobody captures.
  Future<bool> follow(
    String table, {
    required bool Function() stillFollowed,
    required void Function() onLapse,
  }) {
    if (!Reactions._state.followable.contains(table)) return Future.value(true);
    final held = _held[table];
    if (held != null && held.until.isAfter(DateTime.now().add(renewal))) {
      held.askedAt = DateTime.now();
      return Future.value(true);
    }
    return _starting[table] ??= _start(table, stillFollowed, onLapse)
        .whenComplete(() {
          _starting.remove(table);
        });
  }

  /// Takes the lease of [table], then waits for the writes in flight, and
  /// answers whether some instance followed the table already.
  Future<bool> _start(
    String table,
    bool Function() stillFollowed,
    void Function() onLapse,
  ) async {
    final until = DateTime.now().add(lease);
    final followed = await _take(table, lease);
    await _settle(table);
    _held[table] = _Follow(stillFollowed, onLapse, until);
    _renewing ??= Timer.periodic(renewal, (_) => unawaited(_renew()));
    return followed;
  }

  /// Moves the moment of [table] [lease] ahead of the clock of Postgres,
  /// and answers whether it was still to come, the table followed by some
  /// instance already; true for a table whose sequence is gone.
  ///
  /// The moment is read before it moves, in a `MATERIALIZED` step, so the
  /// answer is the one of before this follow.
  static Future<bool> _take(String table, Duration lease) async {
    final rows = await Postgres.internalSql(
      'WITH s AS MATERIALIZED (SELECT r, coalesce(pg_sequence_last_value(r), 0) '
      "AS before FROM (SELECT to_regclass(format('%I.%I', current_schema(), "
      r"'__follow_' || $1 || '__')) AS r) found WHERE r IS NOT NULL) "
      'SELECT before > extract(epoch FROM clock_timestamp()) AS followed, '
      r'setval(r, greatest(before, extract(epoch FROM clock_timestamp())::bigint + $2)) '
      'FROM s',
      [table, lease.inSeconds],
    );
    return rows.isEmpty || rows.single.get(const Column<bool>('followed'));
  }

  /// Extends the lease of every table still followed, forgets the others,
  /// and tells the followers of a table whose lease ended that it lapsed.
  ///
  /// An extension that has not answered after [renewal], held behind a
  /// lock or a database that does not answer, counts as failed, so that
  /// the followers of a lease that ends meanwhile are told.
  ///
  /// A table [follow] was asked for within the last [renewal] is kept even
  /// when nothing follows it yet: a socket follows its topics a moment
  /// after the follow completes, and a table forgotten in between would
  /// never be extended again while that socket waits for its changes.
  Future<void> _renew() async {
    final recent = DateTime.now().subtract(renewal);
    _held.removeWhere(
      (_, follow) => !follow.stillFollowed() && follow.askedAt.isBefore(recent),
    );
    if (_held.isEmpty) {
      _renewing?.cancel();
      _renewing = null;
      return;
    }
    final tables = [..._held.keys];
    final until = DateTime.now().add(lease);
    try {
      await _extend(tables, lease).timeout(renewal);
      if (_failing) _log.info('follows extended again');
      _failing = false;
      for (final table in tables) {
        _held[table]?.until = until;
      }
    } on Object catch (error) {
      if (!_failing) {
        _log.warning('follows not extended', fields: {'reason': '$error'});
      }
      _failing = true;
      final now = DateTime.now();
      for (final table in tables) {
        final follow = _held[table];
        if (follow == null || follow.until.isAfter(now.add(renewal))) {
          continue;
        }
        _held.remove(table);
        _log.warning('follow lapsed', fields: {'table': table});
        follow.onLapse();
      }
    }
  }

  /// Moves the moment of each of [tables] [lease] ahead of the clock of
  /// Postgres, never back; a table whose sequence is gone is skipped.
  static Future<void> _extend(List<String> tables, Duration lease) =>
      Postgres.internalSql(
        'SELECT setval(r, greatest(coalesce(pg_sequence_last_value(r), 0), '
        r'extract(epoch FROM clock_timestamp())::bigint + $2)) FROM '
        "(SELECT to_regclass(format('%I.%I', current_schema(), "
        r"'__follow_' || t || '__')) AS r FROM unnest($1::text[]) AS t) s "
        'WHERE r IS NOT NULL',
        [tables, lease.inSeconds],
      );

  /// Waits for every transaction that held an identifier now to end, up
  /// to [settleLimit] for [table].
  static Future<void> _settle(String table) async {
    final xmax = (await Postgres.internalSql(
      'SELECT pg_snapshot_xmax(pg_current_snapshot())::text AS xmax',
    )).single.get(const Column<String>('xmax'));
    final clock = Stopwatch()..start();
    while (true) {
      final settled = (await Postgres.internalSql(
        r'SELECT pg_snapshot_xmin(pg_current_snapshot()) >= $1::xid8 AS settled',
        [xmax],
      )).single.get(const Column<bool>('settled'));
      if (settled) return;
      if (clock.elapsed >= settleLimit) {
        _log.warning(
          'table followed before every write in flight ended',
          fields: {'table': table},
        );
        return;
      }
      await Future<void>.delayed(_settlePause);
    }
  }

  /// Forgets every follow and stops extending them.
  void stop() {
    _renewing?.cancel();
    _renewing = null;
    _held.clear();
  }
}

/// The follow of one table by this instance.
final class _Follow {
  /// The follow whose clients [stillFollowed] counts, [onLapse] told when
  /// it lapses, its lease ending at [until].
  _Follow(this.stillFollowed, this.onLapse, this.until)
    : askedAt = DateTime.now();

  /// Whether a client of this instance still follows the table.
  final bool Function() stillFollowed;

  /// What closes the sockets of the followers once the lease ended.
  final void Function() onLapse;

  /// When the lease ends, on the clock of this instance, measured from
  /// before the extension that set it.
  DateTime until;

  /// When a socket last asked for this follow, which keeps it held for a
  /// renewal before its socket follows the topics.
  DateTime askedAt;
}
