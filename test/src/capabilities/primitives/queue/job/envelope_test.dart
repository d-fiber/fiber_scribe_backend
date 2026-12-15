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

import 'package:fiber_scribe_backend/src/capabilities/primitives/queue/job/envelope.dart';
import 'package:test/test.dart';

void main() {
  group('Envelope', () {
    test('reads back what it wrote', () {
      const envelope = Envelope(id: 'job-1', data: {'n': 1}, attempt: 2);
      final read = Envelope.decode(envelope.encode());
      expect((read.id, read.attempt), ('job-1', 2));
      expect(read.data, {'n': 1});
    });

    test('keeps its identifier and data at another attempt', () {
      final next = const Envelope(id: 'job-1', data: 'x', attempt: 1).at(3);
      expect((next.id, next.data, next.attempt), ('job-1', 'x', 3));
    });

    test('writes the noncharacters SQS refuses as escapes it reads back', () {
      const text = 'a￾b￿c';
      final body = const Envelope(
        id: 'job-1',
        data: {'text': text},
        attempt: 1,
      ).encode();
      expect(body, isNot(contains('￾')));
      expect(body, isNot(contains('￿')));
      expect(Envelope.decode(body).data, {'text': text});
    });

    test('refuses a body that is not an envelope', () {
      for (final body in [
        '{}',
        '[]',
        'nope',
        '{"id":"a","attempt":0,"data":1}',
        '{"id":1,"attempt":1,"data":1}',
      ]) {
        expect(
          () => Envelope.decode(body),
          throwsFormatException,
          reason: body,
        );
      }
    });
  });
}
