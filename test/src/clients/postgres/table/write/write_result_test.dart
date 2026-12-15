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

import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:test/test.dart';

const _taken = Refusal.conflict('taken');

void main() {
  test('maps the value of a write, and keeps a refusal', () {
    expect(
      const Written([1, 2]).map((rows) => rows.length),
      isA<Written<int>>().having((result) => result.value, 'value', 2),
    );
    expect(
      const Rejected<List<int>>(_taken).map((rows) => rows.length),
      isA<Rejected<int>>().having((r) => r.refusal, 'refusal', _taken),
    );
  });

  test('runs the next write only after one that happened', () async {
    var ran = false;
    Future<WriteResult<String>> next(int value) async {
      ran = true;
      return Written('after $value');
    }

    expect(
      await const Written(1).then(next),
      isA<Written<String>>().having((r) => r.value, 'value', 'after 1'),
    );
    ran = false;
    expect(
      await const Rejected<int>(_taken).then(next),
      isA<Rejected<String>>().having((r) => r.refusal, 'refusal', _taken),
    );
    expect(ran, isFalse, reason: 'a refused write must not run the next one');
  });
}
