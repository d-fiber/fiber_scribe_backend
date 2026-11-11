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

import 'package:scribe/src/capabilities/primitives/queue/brokers/broker.dart';
import 'package:scribe/src/process/logging/logger.dart';

/// The logger of the queue package, whose lines carry `queue` as their
/// subject.
const Logger _log = Logger('queue');

/// The visibility of the messages whose handlers run, renewed until they
/// end.
///
/// A broker hands a message to another reader once its visibility
/// runs out. A visibility as long as the longest handler would leave the
/// job of a dead instance waiting that long; a short one would hand a long
/// job to a second instance while the first still runs it.
///
/// A message is hidden from other instances for one [lease] at a time,
/// extended every third of it while its handler runs: a long job is never
/// handed to a second instance, and the job of an instance that dies comes
/// back after one lease rather than after the whole timeout. A renewal
/// that fails is logged and left: the next one may pass, and a message
/// handed out twice is what a handler is written for.
///
/// The worker holds the messages of a group while their handler runs,
/// and cancels every renewal when it stops.
///
/// ```dart
/// await leases.hold(deliveries, () => handler.run(messages));
/// ```
final class Leases {
  /// The leases of the messages of [queue] at [broker], [lease] at a time.
  Leases(this.queue, this.broker, this.lease);

  /// The name of the queue the messages come from.
  final String queue;

  /// The broker that hides the messages.
  final Broker broker;

  /// How long a message stays hidden without news of its handler.
  final Duration lease;

  /// The renewals running, cancelled by [cancelAll].
  final Set<Timer> _renewals = {};

  /// Runs [work], keeping [deliveries] hidden until it ends.
  Future<void> hold(
    List<ReceivedMessage> deliveries,
    Future<void> Function() work,
  ) async {
    final renewal = Timer.periodic(lease ~/ 3, (_) => _renew(deliveries));
    _renewals.add(renewal);
    try {
      await work();
    } finally {
      renewal.cancel();
      _renewals.remove(renewal);
    }
  }

  /// Stops every renewal, so that the messages of handlers left behind come
  /// back after one lease.
  void cancelAll() {
    for (final renewal in _renewals) {
      renewal.cancel();
    }
    _renewals.clear();
  }

  /// Extends the visibility of each of [deliveries] by one [lease].
  void _renew(List<ReceivedMessage> deliveries) {
    for (final delivery in deliveries) {
      unawaited(
        broker.extend(queue, delivery, lease).catchError((Object error) {
          _log.warning(
            'job visibility not extended',
            fields: {'queue': queue, 'reason': '$error'},
          );
        }),
      );
    }
  }
}
