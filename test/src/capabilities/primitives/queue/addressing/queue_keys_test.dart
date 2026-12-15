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

import 'package:fiber_scribe_backend/src/capabilities/primitives/queue/addressing/queue_keys.dart';
import 'package:test/test.dart';

String _tagOf(String key) {
  final open = key.indexOf('{');
  final close = open < 0 ? -1 : key.indexOf('}', open + 1);
  return close > open + 1 ? key.substring(open + 1, close) : key;
}

void main() {
  test('names the keys of an empty prefix as before any prefix', () {
    const keys = QueueKeys('');
    expect(
      [
        keys.delayed,
        keys.delayedIds,
        keys.debounce('search', 'doc-1'),
        keys.unique('reminders', 'account-1'),
        keys.stream('reminders'),
      ],
      [
        'q:delayed',
        '{q:delayed}:ids',
        '{q:delayed}:debounce:search:doc-1',
        'q:unique:reminders:account-1',
        'q:reminders',
      ],
    );
  });

  test('starts every key with the prefix', () {
    const keys = QueueKeys('staging-');
    for (final key in [
      keys.delayed,
      _tagOf(keys.delayedIds),
      _tagOf(keys.debounce('search', 'doc-1')),
      keys.unique('reminders', 'account-1'),
      keys.stream('reminders'),
    ]) {
      expect(key, startsWith('staging-q:'));
    }
  });

  test('hashes the keys of one script to the slot of the delayed set', () {
    const keys = QueueKeys('staging-');
    expect(_tagOf(keys.delayed), 'staging-q:delayed');
    expect(_tagOf(keys.delayedIds), _tagOf(keys.delayed));
    expect(_tagOf(keys.debounce('search', 'doc-1')), _tagOf(keys.delayed));
  });
}
