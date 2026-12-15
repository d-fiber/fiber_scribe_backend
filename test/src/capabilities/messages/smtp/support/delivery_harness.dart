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
import 'package:fiber_scribe_backend/process.dart';
import 'package:fiber_scribe_backend/testing.dart';
import 'package:test/test.dart';

/// A mailer that fails every send with [failure], counting the tries.
final class FailingMailer implements Mailer {
  /// A mailer that throws [failure].
  FailingMailer(this.failure);

  /// What every send throws.
  final MailException failure;

  /// How many sends were tried.
  int attempts = 0;

  @override
  Future<void> send(Email email) async {
    attempts++;
    throw failure;
  }

  @override
  Future<void> close() async {}
}

/// A cache store that fails every read and write, as Valkey does when it is
/// down.
final class BrokenCacheStore implements CacheStore {
  @override
  Future<String?> get(String key) async => throw const FormatException('store down');

  @override
  Future<void> set(String key, String value, Duration ttl) async => throw const FormatException('store down');

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The recorded log and the sender every delivery test runs with.
final class DeliveryHarness {
  /// The lines logged during the test.
  late LogRecorder log;

  /// The messages logged during the test, in order.
  Iterable<Object?> get messages => log.entries.map((e) => e['message']);

  /// The default sender of the mail.
  final MailAddress sender = MailAddress('no-reply@fiber.dev');

  /// The address the tests mostly send to.
  final MailAddress ada = MailAddress('ada@example.com');

  /// A template that greets a name.
  final SmtpClient<String> hello = SmtpClientBuilder<String>('hello')
    ..subject((name) => 'Hello')
    ..text((name) => 'Hi $name');
}

/// A [DeliveryHarness] set up before each test of the calling file, with
/// the log recorded and the cache store in memory, and put back after it,
/// with `SmtpCapability` reset, its callbacks with it.
DeliveryHarness useDeliveryHarness() {
  final harness = DeliveryHarness();
  setUp(() {
    harness.log = LogRecorder();
    Logger.configure(sink: harness.log.call);
    CacheStore.use(MemoryCacheStore());
  });
  tearDown(() {
    CacheStore.use(null);
    SmtpCapability.reset();
    Logger.reset();
  });
  return harness;
}
