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

/// Helpers to test the routes of a scribe project without a server: a
/// request context to call a route with, and matchers of what it returns.
///
/// `TestRequestContext` builds the context and provides the doubles of
/// what the route reads; `isOk`, `isNotFound`, `hasStatus` and their
/// siblings match the status of a `Result`; `expectBody` and `expectJsonBody` check a body;
/// `expectNotAllowedMethods` checks the methods a route refuses.
///
/// ```dart
/// test('GET / says welcome', () async {
///   final context = TestRequestContext(path: '/');
///   final result = await Welcome().call(context.context, null);
///   expect(result, isOk);
///   expectBody(result, 'Welcome to scribe!');
/// });
/// ```
library;

export 'src/capabilities/messages/sms/testing/sms_outbox.dart'
    show SentSms, SmsOutbox;
export 'src/capabilities/messages/smtp/testing/mail_outbox.dart'
    show MailOutbox, SentMail;
export 'src/capabilities/messages/smtp/testing/memory_mailer.dart'
    show MemoryMailer;
export 'src/capabilities/messages/smtp/testing/memory_suppression_list.dart'
    show MemorySuppressionList;
export 'src/capabilities/primitives/queue/testing/broker_conformity.dart'
    show brokerConformity;
export 'src/capabilities/primitives/queue/testing/memory_broker.dart'
    show MemoryBroker;
export 'src/capabilities/primitives/queue/testing/pushed_jobs.dart'
    show PushedJob, PushedJobs;
export 'src/capabilities/storage/bucket/testing/memory_object_store.dart'
    show MemoryObjectStore;
export 'src/capabilities/storage/bucket/testing/object_store_conformity.dart'
    show objectStoreConformity;
export 'src/capabilities/storage/cache/testing/cache_store_conformity.dart'
    show cacheStoreConformity;
export 'src/capabilities/storage/cache/testing/memory_cache_store.dart'
    show MemoryCacheStore;
export 'src/http/rate_limit/drivers/memory_rate_limiter.dart'
    show MemoryRateLimiter;
export 'src/testing/context_double.dart' show TestRequestContext;
export 'src/testing/database/test_database.dart' show TestDatabase;
export 'src/testing/doubles/fixed_clock.dart' show FixedClock;
export 'src/testing/doubles/log_recorder.dart' show LogRecorder;
export 'src/testing/matchers/body.dart' show expectBody, expectJsonBody;
export 'src/testing/matchers/methods.dart' show expectNotAllowedMethods;
export 'src/testing/matchers/status.dart';
