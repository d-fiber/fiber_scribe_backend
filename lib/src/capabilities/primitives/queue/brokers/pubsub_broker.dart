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

import 'dart:convert';

import 'package:scribe/src/capabilities/primitives/queue/addressing/queue_url.dart';
import 'package:scribe/src/capabilities/primitives/queue/brokers/broker.dart';
import 'package:scribe/src/capabilities/primitives/queue/declaration/queue_name.dart';
import 'package:scribe/src/capabilities/shared/whole_seconds.dart';
import 'package:scribe/src/clients/cloud/google/google_api.dart';
import 'package:scribe/src/clients/cloud/google/google_service_account.dart';
import 'package:scribe/src/clients/cloud/http/cloud_client.dart';
import 'package:scribe/src/process/logging/logger.dart';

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
/// of the queue, at [maxDeliveryAttempts]; one created by the deployment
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
  /// A broker on the Pub/Sub its address names, authorized by [account].
  PubSubBroker(this._url, {GoogleServiceAccount? account, CloudClient? client})
    : _api = GoogleApi(
        host: 'pubsub.googleapis.com',
        path: '/v1/projects/${_url.project}',
        emulator: _url.emulator,
        account: account,
        client: client,
      );

  /// The acknowledgement deadline of a subscription this broker creates.
  ///
  /// [receive] pushes it to the visibility of the queue right after each
  /// pull; this one only has to cover that gap.
  static const int createdDeadlineSeconds = 60;

  /// The pause between two pulls that found nothing, while [receive] waits.
  ///
  /// Each pull answers at once (`returnImmediately`) rather than holding
  /// until a message comes. A held pull that the caller gives up on keeps
  /// the message it was about to answer, hidden for the whole deadline of
  /// the subscription, as measured on the emulator; giving up is what
  /// stopping an instance does.
  static const Duration poll = Duration(seconds: 1);

  /// The deliveries after which Pub/Sub moves a message to the dead-letter
  /// topic on its own.
  ///
  /// It is the most Pub/Sub accepts, so that it never comes before the
  /// policy of the queue: retries are new messages, and only deliveries
  /// left unacknowledged by an instance count here.
  static const int maxDeliveryAttempts = 100;

  /// The longest Pub/Sub lets a message be hidden.
  static const Duration maxVisibility = Duration(minutes: 10);

  /// The project, prefix, creation rule and emulator of this broker.
  final PubSubQueueUrl _url;

  /// The project at Pub/Sub, or at the emulator, which takes no token.
  final GoogleApi _api;

  /// The name of the topic and the subscription of [queue], prefix
  /// included.
  String _name(String queue) => '${_url.prefix}$queue';

  /// The full resource name of the topic of [queue], as a subscription
  /// names it.
  String _topic(String queue) =>
      'projects/${_url.project}/topics/${_name(queue)}';

  @override
  Future<void> declare(String queue) async {
    final subscription = await _call(
      'GET',
      'subscriptions/${_name(queue)}',
      operation: 'Pub/Sub get subscription',
      accept: const {404},
    );
    final dead = QueueName.trusted(queue).isDead;
    if (subscription != null) {
      if (!dead && subscription['deadLetterPolicy'] == null) {
        _log.warning(
          'subscription without a dead-letter policy, redeliveries are not '
          'counted',
          fields: {'subscription': _name(queue)},
        );
      }
      return;
    }
    if (!_url.create) {
      throw StateError(
        'The Pub/Sub subscription ${_name(queue)} does not exist in '
        '${_url.project}. Create it with the deployment, or add create=true '
        'to QUEUE_URL.',
      );
    }
    final deadTopic = QueueName.trusted(queue).dead;
    for (final topic in [if (!dead) deadTopic, queue]) {
      await _call(
        'PUT',
        'topics/${_name(topic)}',
        operation: 'Pub/Sub create topic',
        accept: const {409},
      );
    }
    await _call(
      'PUT',
      'subscriptions/${_name(queue)}',
      body: {
        'topic': _topic(queue),
        'ackDeadlineSeconds': createdDeadlineSeconds,
        if (!dead)
          'deadLetterPolicy': {
            'deadLetterTopic': _topic(deadTopic),
            'maxDeliveryAttempts': maxDeliveryAttempts,
          },
      },
      operation: 'Pub/Sub create subscription',
      accept: const {409},
    );
  }

  @override
  Future<void> publish(String queue, String body) async {
    await _call(
      'POST',
      'topics/${_name(queue)}:publish',
      body: {
        'messages': [
          {'data': base64.encode(utf8.encode(body))},
        ],
      },
      operation: 'Pub/Sub publish',
    );
  }

  /// The text of the Pub/Sub [message], its data decoded from base64 then
  /// UTF-8, or an empty text when the data is not base64.
  ///
  /// Anyone allowed to publish on the topic chooses these bytes. Bytes that
  /// are not UTF-8 become replacement characters rather than an error: an
  /// error would fail the whole pull, every message of it would come back
  /// after its deadline with one more delivery counted, and the bad message
  /// would never reach the consumer that buries it as unreadable.
  static String _body(Map<String, Object?> message) {
    try {
      return utf8.decode(
        base64.decode(message['data'] as String? ?? ''),
        allowMalformed: true,
      );
    } on FormatException {
      return '';
    }
  }

  @override
  Future<List<ReceivedMessage>> receive(
    String queue, {
    required int max,
    required Duration visibility,
    required Duration wait,
  }) async {
    final deadline = DateTime.now().add(wait);
    var received = const <Object?>[];
    while (true) {
      final reply = await _call(
        'POST',
        'subscriptions/${_name(queue)}:pull',
        body: {'maxMessages': max, 'returnImmediately': true},
        operation: 'Pub/Sub pull',
      );
      received = reply?['receivedMessages'] as List<Object?>? ?? const [];
      final left = deadline.difference(DateTime.now());
      if (received.isNotEmpty || left <= Duration.zero) break;
      await Future<void>.delayed(left < poll ? left : poll);
    }
    if (received.isEmpty) return const [];
    final messages = [
      for (final item in received.cast<Map<String, Object?>>())
        ReceivedMessage(
          body: _body(item['message']! as Map<String, Object?>),
          redeliveries: switch (item['deliveryAttempt']) {
            final int attempt when attempt > 0 => attempt - 1,
            _ => 0,
          },
          receipt: item['ackId']! as String,
        ),
    ];
    await _call(
      'POST',
      'subscriptions/${_name(queue)}:modifyAckDeadline',
      body: {
        'ackIds': [for (final message in messages) message.receipt],
        'ackDeadlineSeconds': _deadlineSeconds(visibility),
      },
      operation: 'Pub/Sub modify deadline',
    );
    return messages;
  }

  /// Pushes the acknowledgement deadline of [message] to [visibility] from
  /// now, ten minutes at most.
  @override
  Future<void> extend(
    String queue,
    ReceivedMessage message,
    Duration visibility,
  ) async {
    await _call(
      'POST',
      'subscriptions/${_name(queue)}:modifyAckDeadline',
      body: {
        'ackIds': [message.receipt],
        'ackDeadlineSeconds': _deadlineSeconds(visibility),
      },
      operation: 'Pub/Sub modify deadline',
    );
  }

  @override
  Future<void> acknowledge(String queue, ReceivedMessage message) async {
    await _call(
      'POST',
      'subscriptions/${_name(queue)}:acknowledge',
      body: {
        'ackIds': [message.receipt],
      },
      operation: 'Pub/Sub acknowledge',
    );
  }

  /// Always `null`: counting what waits in a subscription takes Cloud
  /// Monitoring, a service of its own.
  @override
  Future<int?> waiting(String queue) async => null;

  @override
  Future<void> close() async {
    _api.close();
  }

  /// The acknowledgement deadline that hides a message for [visibility]:
  /// whole seconds rounded up, between one and [maxVisibility].
  ///
  /// Pub/Sub counts the deadline in seconds and reads zero as a refusal
  /// that hands the message out again at once, so a visibility of half a
  /// second must become one second, never zero.
  ///
  /// ```dart
  /// _deadlineSeconds(const Duration(milliseconds: 400)); // 1
  /// _deadlineSeconds(const Duration(hours: 1)); // 600
  /// ```
  static int _deadlineSeconds(Duration visibility) =>
      visibility.wholeSeconds.clamp(1, maxVisibility.inSeconds);

  /// Sends [method] to [path] under the project, and answers the body.
  ///
  /// A status in [accept] answers `null` instead of throwing; any other
  /// failure throws a `CloudUnavailable` for a 429 or a 5xx, and a
  /// `CloudRefusal` otherwise, both naming [operation].
  Future<Map<String, Object?>?> _call(
    String method,
    String path, {
    required String operation,
    Map<String, Object?>? body,
    Set<int> accept = const {},
  }) async {
    final response = await _api.send(
      method,
      _api.at(path),
      contentType: 'application/json',
      body: body == null ? null : utf8.encode(jsonEncode(body)),
    );
    if (accept.contains(response.status)) return null;
    response.ensureSuccess(operation);
    return response.json as Map<String, Object?>? ?? const {};
  }
}
