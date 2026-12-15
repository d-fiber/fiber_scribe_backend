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

import 'package:fiber_scribe_backend/capabilities.dart';
import 'package:fiber_scribe_backend/types.dart';
import 'package:test/test.dart';

void main() {
  group('QueueUrl', () {
    test('picks Valkey Streams for valkey and valkeys', () {
      expect(QueueUrl.parse('valkey://:pw@queue:6379'), isA<ValkeyQueueUrl>());
      expect(QueueUrl.parse('valkeys://queue:6380'), isA<ValkeyQueueUrl>());
    });

    test('hands a Sentinel or a cluster of Valkey to Valkey Streams, with its '
        'prefix', () {
      final sentinel =
          QueueUrl.parse(
                'valkey+sentinel://:pw@s1:26379,s2:26379/2'
                '?master=main&prefix=dev-',
              )
              as ValkeyQueueUrl;
      final cluster = QueueUrl.parse('valkeys+cluster://:pw@n1:6379,n2:6379?prefix=ci') as ValkeyQueueUrl;

      expect(
        (sentinel.valkey.master, sentinel.valkey.nodes.length),
        ('main', 2),
      );
      expect(sentinel.prefix, 'dev-');
      expect((cluster.valkey.secure, cluster.valkey.nodes.length), (true, 2));
      expect(cluster.prefix, 'ci');
    });

    test('reads the prefix of every case, empty when absent', () {
      expect(QueueUrl.parse('valkey://queue:6379?prefix=dev-').prefix, 'dev-');
      expect(QueueUrl.parse('sqs://eu-west-3?prefix=dev-').prefix, 'dev-');
      expect(QueueUrl.parse('valkey://queue:6379').prefix, isEmpty);
    });

    test('reads a Pub/Sub project and its options', () {
      final url =
          QueueUrl.parse(
                'pubsub://my-project-1?emulator=127.0.0.1:8085&create=true&prefix=dev-',
              )
              as PubSubQueueUrl;
      expect(
        (url.project, url.emulator, url.create, url.prefix),
        ('my-project-1', '127.0.0.1:8085', true, 'dev-'),
      );
    });

    test(
      'reads an SQS region, with the endpoint of that region by default',
      () {
        final url = QueueUrl.parse('sqs://eu-west-3') as SqsQueueUrl;
        expect(url.endpoint, Uri.https('sqs.eu-west-3.amazonaws.com', '/'));
        expect(url.create, isFalse);
      },
    );

    test('refuses what it cannot use, without quoting the address', () {
      for (final raw in [
        'kafka://broker',
        'sqs://nowhere',
        'pubsub://X',
        'sqs://eu-west-3?create=yes',
        'sqs://eu-west-3?prefix=Upper',
        'valkey://queue:6379?prefix=Upper',
        'sqs://eu-west-3?endpoint=ftp://x',
      ]) {
        expect(
          () => QueueUrl.parse(raw),
          throwsA(
            isA<ConfigurationError>().having(
              (e) => e.message,
              'message',
              isNot(contains(raw)),
            ),
          ),
          reason: raw,
        );
      }
    });
  });
}
