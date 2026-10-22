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

import 'package:engine/services.dart' show QueueBrokerHandle;
import 'package:scribe/src/capabilities/primitives/queue/addressing/queue_url.dart';
import 'package:scribe/src/capabilities/primitives/queue/brokers/broker.dart';
import 'package:scribe/src/capabilities/primitives/queue/declaration/queue_name.dart';
import 'package:scribe/src/clients/cloud/google/google_api.dart';
import 'package:scribe/src/clients/cloud/google/google_service_account.dart';
import 'package:scribe/src/clients/cloud/http/cloud_client.dart';
import 'package:scribe/src/process/logging/logger.dart';
import 'package:scribe/src/types/values/clock.dart';

/// The logger of the package, for the warning on a subscription without
/// a dead-letter policy.
const Logger _log = Logger('queue');

/// A broker on Google Cloud Pub/Sub, for Google Cloud.
///
/// On Google Cloud, Pub/Sub is the queue service that needs nothing to
/// run or back up, and the service account of the container authorizes its
/// calls without a secret in the environment.
///
/// Each queue is a topic and one subscription of the same name,
/// `<prefix><name>`, which every instance pulls from. A message is hidden
/// for its visibility by pushing its acknowledgement deadline after the
/// pull, in whole seconds rounded up, from one second to ten minutes.
///
/// [ReceivedMessage.redeliveries] comes from `deliveryAttempt`, which
/// Pub/Sub only fills when the subscription has a dead-letter policy. A
/// subscription this broker creates has one, toward the dead-letter topic
/// of the queue, at a hundred deliveries; one created by the deployment
/// must have it too, and [declare] logs a warning when it does not.
///
/// A topic without a subscription drops what is published to it, so the
/// dead-letter queue is declared like the others. Counting what waits
/// takes Cloud Monitoring, so [waiting] answers `null`.
///
/// `QueueCapability.open` builds it from a `pubsub://` address.
///
/// ```dart
/// final broker = PubSubBroker(
///   QueueUrl.parse('pubsub://my-project?prefix=staging-') as PubSubQueueUrl,
/// );
/// await QueueCapability.openWith(broker, queues: [welcomeEmails]);
/// ```
final class PubSubBroker implements Broker {
  /// A broker of the topics and subscriptions [url] names, with the token
  /// of [account] and calling through [client], new ones by default.
  PubSubBroker(
    PubSubQueueUrl url, {
    GoogleServiceAccount? account,
    CloudClient? client,
  }) : this._(
         url,
         GoogleApi(
           host: 'pubsub.googleapis.com',
           path: '/v1/projects/${url.project}',
           emulator: url.emulator,
           account: account,
           client: client,
         ),
       );

  /// The broker of [url] over [_api].
  PubSubBroker._(PubSubQueueUrl url, this._api)
    : _prefix = url.prefix,
      _broker = QueueBrokerHandle.pubsub(
        _api.engine,
        project: url.project,
        emulator: url.emulator,
        prefix: url.prefix,
        create: url.create,
      );

  /// The calls to Pub/Sub, which [close] releases.
  final GoogleApi _api;

  /// What every topic and subscription name starts with.
  final String _prefix;

  /// The broker in Rust, which speaks the REST API of Pub/Sub.
  final QueueBrokerHandle _broker;

  /// Declares [queue]: a subscription that exists is kept, and a warning
  /// is logged when a queue that has dead letters lacks the policy that
  /// counts its redeliveries; one that does not exist is created with its
  /// topics when the address of the broker says `create=true`.
  ///
  /// Throws a [StateError] for a subscription that does not exist and may
  /// not be created, saying how to create it.
  @override
  Future<void> declare(String queue) async {
    final name = QueueName.trusted(queue);
    final warn = await cloudCall(
      () => _broker.declare(
        queue,
        now: Clock.now(),
        dead: name.isDead ? null : name.dead.value,
      ),
    );
    if (warn) {
      _log.warning(
        'subscription without a dead-letter policy, redeliveries are not '
        'counted',
        fields: {'subscription': '$_prefix$queue'},
      );
    }
  }

  @override
  Future<void> publish(String queue, String body) =>
      cloudCall(() => _broker.publish(queue, body, now: Clock.now()));

  /// At most [max] messages of [queue], pulled every second until one
  /// comes or [wait] passes, then hidden for [visibility], at most ten
  /// minutes.
  @override
  Future<List<ReceivedMessage>> receive(
    String queue, {
    required int max,
    required Duration visibility,
    required Duration wait,
  }) async => [
    for (final message in await cloudCall(
      () => _broker.receive(
        queue,
        now: Clock.now(),
        max: max,
        visibility: visibility,
        wait: wait,
      ),
    ))
      ReceivedMessage(
        body: message.body,
        redeliveries: message.redeliveries,
        receipt: message.receipt,
      ),
  ];

  @override
  Future<void> extend(
    String queue,
    ReceivedMessage message,
    Duration visibility,
  ) => cloudCall(
    () => _broker.extend(
      queue,
      message.receipt as String,
      now: Clock.now(),
      visibility: visibility,
    ),
  );

  @override
  Future<void> acknowledge(String queue, ReceivedMessage message) => cloudCall(
    () =>
        _broker.acknowledge(queue, message.receipt as String, now: Clock.now()),
  );

  /// Null: Pub/Sub does not count the messages of a subscription through
  /// this API.
  @override
  Future<int?> waiting(String queue) async => null;

  @override
  Future<void> close() async {
    _api.close();
  }
}
