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

import 'dart:io';

/// The value of the test variable [name], or a failure that says how to
/// start what it points at.
String testUrl(String name, String example) {
  final url = Platform.environment[name];
  if (url == null || url.isEmpty) {
    throw StateError(
      '$name is not set. Start the dev stack with\n'
      'docker compose -f dev/compose.yaml up -d --wait\n'
      'and set $name to $example',
    );
  }
  return url;
}

/// The Valkey of the dev stack.
String valkeyTestUrl() =>
    testUrl('VALKEY_TEST_URL', 'valkey://:backend@127.0.0.1:56379');

/// The SQS emulator of the dev stack.
String sqsTestUrl() => testUrl(
  'SQS_TEST_URL',
  'sqs://us-east-1?endpoint=http://127.0.0.1:59400&create=true',
);

/// The Pub/Sub emulator of the dev stack.
String pubSubTestUrl() => testUrl(
  'PUBSUB_TEST_URL',
  'pubsub://fiber-test?emulator=127.0.0.1:59401&create=true',
);
