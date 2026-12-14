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

import 'package:meta/meta.dart';
import 'package:scribe/src/capabilities/primitives/cron/cron_client.dart';
import 'package:scribe/src/capabilities/primitives/queue/queue_client.dart';
import 'package:scribe/src/process/config/environment.dart';
import 'package:scribe/src/types/models/json_model.dart';

/// One capability a scribe server opens from its environment: how it
/// opens, how its background work starts, and how it closes.
///
/// Every capability goes through the same steps in a server: it opens when
/// the variable that turns it on is set, its work starts once the database
/// has migrated, and it closes on the way down, after what still uses it.
/// The server holds them in one list, in the order they open, so it opens
/// and starts them in that order and closes them in the reverse one, rather
/// than writing each step by hand for each capability.
///
/// A capability that brings work of its own, such as the queue of the mail
/// or the sweep of `auth`, adds it to the [CapabilityOpening] it opens
/// with, so that the queues and the crons, which open after it, run it.
///
/// ```dart
/// final opening = CapabilityOpening(environment, isolates: 1);
/// if (await const SmsOpening().open(opening)) {
///   // SMS_URL is set, and the queue of the SMS is in opening.queues.
/// }
/// ```
@internal
abstract interface class Capability {
  /// The name of the capability, the owner of the tables it registers,
  /// such as `mail`.
  String get name;

  /// Opens the capability from what [opening] holds, and returns whether
  /// it opened: false when the project does not use it, such as a server
  /// without `SMS_URL`.
  ///
  /// Throws a `ConfigurationError` that names the variable when a variable
  /// it needs is missing or unusable.
  Future<bool> open(CapabilityOpening opening);

  /// Starts the work the capability runs in the background, once the
  /// database has migrated; does nothing for one that runs none.
  void start();

  /// Closes what the capability opened, once what uses it has stopped;
  /// does nothing when it did not open.
  Future<void> close();
}

/// What the capabilities of a server open with: the environment, the
/// number of isolates that share the process, and the queues and crons
/// gathered so far.
///
/// The queues and the crons of the project are given first; each
/// capability that opens then adds its own, so that the queues and the
/// crons, which open last, run all of them.
///
/// ```dart
/// final opening = CapabilityOpening(
///   environment,
///   isolates: 4,
///   queues: server.queues,
///   crons: server.crons,
/// );
/// ```
@internal
final class CapabilityOpening {
  /// What a server of [isolates] isolates opens with, reading
  /// [environment], with the [queues] and the [crons] of the project.
  CapabilityOpening(
    this.environment, {
    required this.isolates,
    List<QueueClient<JsonModel>> queues = const [],
    List<CronClient> crons = const [],
  }) : _projectQueues = queues,
       _projectCrons = crons;

  /// The variables of the server.
  final Environment environment;

  /// The number of isolates of the process, among which the pools are
  /// divided.
  final int isolates;

  /// The queues of the project.
  final List<QueueClient<JsonModel>> _projectQueues;

  /// The crons of the project.
  final List<CronClient> _projectCrons;

  /// The queues the capabilities opened so far brought.
  final List<QueueClient<JsonModel>> _queues = [];

  /// The crons the capabilities opened so far brought.
  final List<CronClient> _crons = [];

  /// The queues to consume: those the capabilities brought, then those of
  /// the project.
  List<QueueClient<JsonModel>> get queues =>
      List.unmodifiable([..._queues, ..._projectQueues]);

  /// The crons to run: those of the project, then those the capabilities
  /// brought.
  List<CronClient> get crons =>
      List.unmodifiable([..._projectCrons, ..._crons]);

  /// Adds [queue], which a capability brings, to [queues].
  void addQueue(QueueClient<JsonModel> queue) => _queues.add(queue);

  /// Adds [cron], which a capability brings, to [crons].
  void addCron(CronClient cron) => _crons.add(cron);
}
