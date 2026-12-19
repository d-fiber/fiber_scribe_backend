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

part of '../../runtime.dart';

/// The deliveries of one webhook sender that a [Webhook] took or handled,
/// kept in Valkey by the engine so every instance sees them.
///
/// A sender delivers an event again when it saw no answer in time, and
/// two instances may receive the two deliveries at once; a mark in Valkey,
/// taken with `SET NX`, lets only one of them run the route. A delivery is
/// being handled while the route runs, for at most the time [claim]
/// gives, then handled for the time [settle] gives, or forgotten when the
/// route failed, so the retry runs. The key is
/// `<prefix>scribe:webhook:<secret>:<digest>`, after the `prefix` of
/// `VALKEY_URL`, so two deployments that share a database never take each
/// other's deliveries, and the digest a SHA-256 of what identifies the
/// delivery. The engine keeps the key, the marks and their durations
/// (`WebhookDeliveries`), the same for every instance.
///
/// ```dart
/// final ledger = _DeliveryLedger(signature, 'msg_1');
/// await ledger.claim(const Duration(minutes: 5)); // WebhookDeliveryClaim.taken
/// await ledger.claim(const Duration(minutes: 5)); // WebhookDeliveryClaim.handling
/// await ledger.settle(200, const Duration(days: 7));
/// await ledger.claim(const Duration(minutes: 5)); // WebhookDeliveryClaim.handled
/// ```
final class _DeliveryLedger {
  /// The ledger entry of the delivery [signed] identifies, among those
  /// of the sender that signs with [signature], under the `prefix` of the
  /// open Valkey.
  _DeliveryLedger(WebhookSignature signature, String signed)
    : key = WebhookDeliveries.keyOf(prefix: Valkey.client.url.prefix, secret: signature.secret, signed: signed);

  /// The Valkey key of this delivery.
  final String key;

  /// The deliveries kept through the open Valkey.
  static WebhookDeliveries get _deliveries => WebhookDeliveries(Valkey.client);

  /// Takes this delivery for [handlingFor], unless an instance already
  /// took or handled it.
  ///
  /// Throws a [ValkeyException] when Valkey cannot be reached: a delivery
  /// that cannot be taken is not handled, and the sender retries it.
  Future<WebhookDeliveryClaim> claim(Duration handlingFor) => _deliveries.claim(key, handlingFor: handlingFor);

  /// Marks this delivery handled for [rememberFor] after an answer of
  /// [status] below 500, and gives it back otherwise, so the retry of the
  /// sender runs the route again.
  Future<void> settle(int status, Duration rememberFor) =>
      _deliveries.settle(key, status: status, rememberFor: rememberFor);
}
