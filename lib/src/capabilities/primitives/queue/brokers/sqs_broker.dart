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
import 'package:scribe/src/capabilities/shared/whole_seconds.dart';
import 'package:scribe/src/clients/cloud/aws/aws_api.dart';
import 'package:scribe/src/clients/cloud/aws/aws_credential_chain.dart';
import 'package:scribe/src/clients/cloud/http/cloud_client.dart';
import 'package:scribe/src/clients/cloud/http/cloud_exception.dart';

/// A broker on Amazon SQS, for AWS.
///
/// On AWS, SQS is the queue service that needs nothing to run or back
/// up, and the role of the container signs its calls without a secret in
/// the environment.
///
/// It speaks the JSON protocol of SQS through `cloud`. Each queue is
/// a standard queue named `<prefix><name>`, and [ReceivedMessage.redeliveries]
/// comes from `ApproximateReceiveCount`. A read waits up to twenty seconds
/// (`WaitTimeSeconds`), and hides the messages for the visibility asked
/// (`VisibilityTimeout`, in whole seconds rounded up), which [extend]
/// pushes with `ChangeMessageVisibility`. A queue that does not exist stops the start
/// unless the address says `create=true`.
///
/// `QueueCapability.open` builds it from an `sqs://` address.
///
/// ```dart
/// final broker = SqsBroker(QueueUrl.parse('sqs://eu-west-3') as SqsQueueUrl);
/// await QueueCapability.openWith(broker, queues: [welcomeEmails]);
/// ```
final class SqsBroker implements Broker {
  /// A broker on the SQS its address names, signing with [credentials].
  SqsBroker(this._url, {AwsCredentialChain? credentials, CloudClient? client})
    : _api = AwsApi(
        region: _url.region,
        service: 'sqs',
        credentials: credentials,
        client: client,
      );

  /// The region, endpoint, prefix and creation rule of this broker.
  final SqsQueueUrl _url;

  /// SQS in the region of [_url], every call signed with the credentials
  /// of the container on AWS, or of the environment elsewhere.
  final AwsApi _api;

  /// The address of each queue at SQS, looked up once, by queue name
  /// without its prefix.
  final Map<String, Future<String>> _addresses = {};

  @override
  Future<void> declare(String queue) async {
    _addresses.remove(queue)?.ignore();
    await _address(queue);
  }

  @override
  Future<void> publish(String queue, String body) async {
    await _call('SendMessage', {
      'QueueUrl': await _address(queue),
      'MessageBody': body,
    });
  }

  @override
  Future<List<ReceivedMessage>> receive(
    String queue, {
    required int max,
    required Duration visibility,
    required Duration wait,
  }) async {
    final reply = await _call(
      'ReceiveMessage',
      {
        'QueueUrl': await _address(queue),
        'MaxNumberOfMessages': max.clamp(1, 10),
        'WaitTimeSeconds': wait.inSeconds.clamp(0, 20),
        'VisibilityTimeout': visibility.wholeSeconds,
        'MessageSystemAttributeNames': ['ApproximateReceiveCount'],
      },
      held: wait,
    );
    final messages = reply['Messages'] as List<Object?>? ?? const [];
    return [
      for (final message in messages.cast<Map<String, Object?>>())
        ReceivedMessage(
          body: message['Body']! as String,
          redeliveries: _receiveCount(message) - 1,
          receipt: message['ReceiptHandle']! as String,
        ),
    ];
  }

  /// Sets the visibility timeout of [message] to [visibility] from now.
  ///
  /// SQS refuses to hide a message for more than twelve hours after its
  /// first receive, far beyond `QueueClient.maxProcessingTimeout`.
  @override
  Future<void> extend(
    String queue,
    ReceivedMessage message,
    Duration visibility,
  ) async {
    await _call('ChangeMessageVisibility', {
      'QueueUrl': await _address(queue),
      'ReceiptHandle': message.receipt,
      'VisibilityTimeout': visibility.wholeSeconds,
    });
  }

  @override
  Future<void> acknowledge(String queue, ReceivedMessage message) async {
    await _call('DeleteMessage', {
      'QueueUrl': await _address(queue),
      'ReceiptHandle': message.receipt,
    });
  }

  @override
  Future<int?> waiting(String queue) async {
    final reply = await _call('GetQueueAttributes', {
      'QueueUrl': await _address(queue),
      'AttributeNames': ['ApproximateNumberOfMessages'],
    });
    final attributes = reply['Attributes'] as Map<String, Object?>?;
    return int.tryParse('${attributes?['ApproximateNumberOfMessages']}');
  }

  @override
  Future<void> close() async {
    _api.close();
  }

  /// How many times SQS handed [message] out, this time included, or one
  /// when SQS did not say.
  static int _receiveCount(Map<String, Object?> message) {
    final attributes = message['Attributes'] as Map<String, Object?>?;
    return int.tryParse('${attributes?['ApproximateReceiveCount']}') ?? 1;
  }

  /// The address of [queue] at SQS, looked up once and kept.
  ///
  /// A failed lookup is forgotten, so the next call asks again.
  Future<String> _address(String queue) async {
    final pending = _addresses[queue] ??= _lookUp('${_url.prefix}$queue');
    try {
      return await pending;
    } on Object {
      _addresses.remove(queue)?.ignore();
      rethrow;
    }
  }

  /// The address of the SQS queue [name], prefix included, created when
  /// the address of this broker allows it.
  ///
  /// Throws a [StateError] naming the queue and the region when it does
  /// not exist and may not be created.
  Future<String> _lookUp(String name) async {
    try {
      final reply = await _call('GetQueueUrl', {'QueueName': name});
      return reply['QueueUrl']! as String;
    } on CloudRefusal catch (refusal) {
      if (!refusal.message.contains('QueueDoesNotExist')) rethrow;
      if (!_url.create) {
        throw StateError(
          'The SQS queue $name does not exist in ${_url.region}. Create it '
          'with the deployment, or add create=true to QUEUE_URL.',
        );
      }
      final reply = await _call('CreateQueue', {'QueueName': name});
      return reply['QueueUrl']! as String;
    }
  }

  /// The JSON answer of the SQS [action] called with [body], signed with
  /// the current credentials, and held by SQS up to [held].
  ///
  /// Throws a `CloudRefusal` when SQS refuses, with its error code in the
  /// message, and a `CloudUnavailable` when it answers 429 or 5xx.
  Future<Map<String, Object?>> _call(
    String action,
    Map<String, Object?> body, {
    Duration held = Duration.zero,
  }) async {
    final response = await _post(action, utf8.encode(jsonEncode(body)), held)
      ..ensureSuccess('SQS $action');
    return response.json as Map<String, Object?>? ?? const {};
  }

  /// The answer of SQS to [action] with [bytes], whatever its status.
  ///
  /// A call SQS may hold open for [held], a receive that waits for
  /// messages, goes through `AwsApi.poll`, on connections of its own so
  /// that the sends of the process never queue behind it, and is waited
  /// for ten seconds more than it is held. Any other call goes through
  /// `AwsApi.send`, waited for the timeout of the client.
  Future<CloudResponse> _post(String action, List<int> bytes, Duration held) {
    final headers = {
      'content-type': 'application/x-amz-json-1.0',
      'x-amz-target': 'AmazonSQS.$action',
    };
    if (held <= Duration.zero) {
      return _api.send('POST', _url.endpoint, headers: headers, body: bytes);
    }
    return _api.poll(
      'POST',
      _url.endpoint,
      headers: headers,
      body: bytes,
      timeout: held + const Duration(seconds: 10),
    );
  }
}
