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

import 'package:scribe/src/capabilities/shared/realtime/realtime_bus.dart';

/// The realtime events of the server: the bus every `RealtimeClient`
/// publishes through, and the limit they share.
///
/// A family holds only its name and its type, and publishes through the
/// bus of the process, which opens its subscription to Valkey at its first
/// use, so a server opens nothing for it. What remains is shared by every
/// family: the size of an event, and the way a test runs them without
/// Valkey.
///
/// A project calls it from its tests only, through [useMemory]:
///
/// ```dart
/// setUp(RealtimeCapability.useMemory);
/// ```
abstract final class RealtimeCapability {
  /// The largest event, once encoded, 64 KiB: an event says what changed,
  /// and the client reads anything larger from a route.
  static const int maxEventBytes = RealtimeBus.maxEventBytes;

  /// Keeps the events of every family in this process from now on, for a
  /// test that runs without Valkey.
  static void useMemory() => RealtimeBus.current = RealtimeBus.memory();
}
