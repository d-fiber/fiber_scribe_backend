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
import 'dart:io';

import 'package:fiber_scribe_backend/capabilities.dart';
import 'package:fiber_scribe_backend/testing.dart';
import 'package:fiber_scribe_backend/types.dart';
import 'package:test/test.dart';

import '../support/environment.dart';

PubSubBroker _broker(String url) => PubSubBroker(QueueUrl.parse(url) as PubSubQueueUrl);

Future<void> _publishRaw(String topic, String data) async {
  final url = QueueUrl.parse(pubSubTestUrl()) as PubSubQueueUrl;
  final client = HttpClient();
  try {
    final request = await client.postUrl(
      Uri.parse(
        'http://${url.emulator}/v1/projects/${url.project}/topics/$topic:publish',
      ),
    );
    request.headers.contentType = ContentType.json;
    request.write(
      jsonEncode({
        'messages': [
          {'data': data},
        ],
      }),
    );
    final response = await request.close();
    await response.drain<void>();
    expect(response.statusCode, 200, reason: 'the emulator took the message');
  } finally {
    client.close();
  }
}

void main() {
  brokerConformity('PubSubBroker', () => _broker(pubSubTestUrl()));

  test('names the subscription to create when it does not exist', () async {
    final broker = _broker(
      pubSubTestUrl().replaceFirst('create=true', 'create=false'),
    );
    addTearDown(broker.close);
    expect(
      () => broker.declare('missing-queue'),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('missing-queue'),
        ),
      ),
    );
  });

  test('hands out a message that is not UTF-8 with the others', () async {
    final broker = _broker(pubSubTestUrl());
    addTearDown(broker.close);
    final queue = 'poison-${Identifier.next().substring(24)}';
    await broker.declare(queue);
    await _publishRaw(queue, base64.encode([0xff, 0xfe, 0xfd]));
    await broker.publish(queue, 'a good job');

    final received = <ReceivedMessage>[];
    for (var round = 0; round < 10 && received.length < 2; round++) {
      received.addAll(
        await broker.receive(
          queue,
          max: 10,
          visibility: const Duration(seconds: 30),
          wait: const Duration(seconds: 1),
        ),
      );
    }

    expect(
      [for (final message in received) message.body],
      unorderedEquals(['\u{FFFD}\u{FFFD}\u{FFFD}', 'a good job']),
    );
  });
}
