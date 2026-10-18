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

/// The SMTP side of the Mailpit of the dev stack.
String smtpTestUrl() =>
    testUrl('SMTP_TEST_URL', 'smtp://tester:secret@localhost:59425');

/// The API of the Mailpit of the dev stack.
Uri mailpitApi() =>
    Uri.parse(testUrl('MAILPIT_TEST_URL', 'http://127.0.0.1:59426'));

/// The message [id] as Mailpit stored it, read through its API: the
/// lines Mailpit adds on top, `Bcc` with the envelope recipients no header
/// names, `Return-Path` and `Received`, then the message as it was sent,
/// from its `From` header on.
Future<String> receivedSource(String id) async {
  final client = HttpClient();
  try {
    final response = await (await client.getUrl(
      mailpitApi().replace(path: '/api/v1/message/$id/raw'),
    )).close();
    return await response.transform(utf8.decoder).join();
  } finally {
    client.close(force: true);
  }
}

/// The message Mailpit received with [subject], read through its API.
Future<Map<String, Object?>> receivedWithSubject(String subject) async {
  final client = HttpClient();
  try {
    Future<Object?> get(String path, [Map<String, String>? query]) async {
      final response = await (await client.getUrl(
        mailpitApi().replace(path: path, queryParameters: query),
      )).close();
      return jsonDecode(await response.transform(utf8.decoder).join());
    }

    for (var attempt = 0; attempt < 20; attempt++) {
      final found =
          (await get('/api/v1/search', {'query': 'subject:"$subject"'}))!
              as Map<String, Object?>;
      final messages = found['messages'] as List<Object?>? ?? const [];
      if (messages.isNotEmpty) {
        final id = (messages.first! as Map<String, Object?>)['ID'];
        return (await get('/api/v1/message/$id'))! as Map<String, Object?>;
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    throw StateError('Mailpit received no message with the subject $subject');
  } finally {
    client.close(force: true);
  }
}
