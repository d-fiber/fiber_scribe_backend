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

/// Which server the suite runs on, and the reasons the tests that only
/// hold on one of them give when they are skipped on the other.
///
/// The suite runs twice: on shelf_io, the default, and on the engine of
/// `scribe/core/` with `SCRIBE_ENGINE=1`. Most tests hold on both; a test
/// of a mechanism only one server has, such as the drain of a body by
/// dart:io or the bounds the engine sets itself, passes [shelfOnly] or
/// [engineOnly] as its `skip`, with the reason the other server does not
/// run it, so the skip shows in the report instead of a silent pass.
///
/// ```dart
/// test('closes a connection whose headers never end', () async {
///   ...
/// }, skip: shelfOnly('the engine bounds the head itself'));
/// ```
library;

import 'dart:io';

/// Whether this run of the suite serves on the engine, `SCRIBE_ENGINE=1`.
final bool onEngine = Platform.environment['SCRIBE_ENGINE'] == '1';

/// The `skip` of a test that holds under shelf_io only: [reason], why the
/// engine does not run it, said in the report on the engine, and null
/// otherwise.
String? shelfOnly(String reason) => onEngine ? reason : null;

/// The `skip` of a test that holds on the engine only: [reason], why
/// shelf_io does not run it, under shelf_io, and null on the engine.
String? engineOnly(String reason) => onEngine ? null : reason;

/// The `skip` of a test that opens a WebSocket: the engine does not serve
/// the sockets of scribe yet, so such a test runs under shelf_io only.
final String? socketsOnShelfOnly = shelfOnly(
  'scribe does not serve WebSockets on the engine yet, and answers 501',
);

/// The body the engine answers a method no route of its table serves on
/// a known path, or a method it does not know, with its 405.
const engineMethodNotAllowed =
    '{"error":{"kind":"methodNotAllowed",'
    '"message":"This route does not answer this method."}}';
