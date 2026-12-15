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

import 'package:fiber_scribe_backend/src/capabilities/primitives/queue/declaration/queue_name.dart';
import 'package:test/test.dart';

void main() {
  test('names the dead-letter queue of a queue, and tells it apart', () {
    final name = QueueName('emails');

    expect(name.dead, 'emails-dead');
    expect(name.isDead, isFalse);
    expect(name.dead.isDead, isTrue);
  });

  test('refuses to declare a name that ends like a dead-letter queue', () {
    expect(() => QueueName('emails-dead'), throwsArgumentError);
  });

  test('takes the name a broker is handed as it is', () {
    expect(const QueueName.trusted('emails-dead').isDead, isTrue);
    expect(const QueueName.trusted('emails-dead').dead, 'emails-dead-dead');
  });

  test('accepts 3 to 58 characters, starting with a letter', () {
    expect(QueueName('a' * 58), 'a' * 58);
    expect(() => QueueName('a' * 59), throwsArgumentError);
    expect(QueueName('abc'), 'abc');
    expect(() => QueueName('ab'), throwsArgumentError);
  });
}
