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

import 'package:meta/meta.dart';
import 'package:scribe/src/capabilities/shared/realtime/realtime_event.dart';

/// What a transport tells the bus that built it: each event that arrives,
/// with its topic id, its payload and its place among the events its family
/// keeps, null for a family that keeps none, and each gap, when the connection to
/// the other instances broke and came back and events may have been missed.
///
/// The bus gives it to the transport's constructor, so a transport never
/// exists without someone to tell.
///
/// ```dart
/// final transport = MemoryTransport((
///   onMessage: (topicId, payload, id) => print('$topicId $payload'),
///   onPresence: (topicId, payload) {},
///   onGap: () {},
/// ));
/// ```
typedef TransportListener = ({
  void Function(String topicId, String payload, String? id) onMessage,
  void Function(String topicId, String payload) onPresence,
  void Function() onGap,
});

/// The events a family kept after a place, oldest first, and whether they
/// are every event published since: a replay that is not `complete` tells
/// its client to read the state again.
typedef KeptEvents = ({List<RealtimeEvent> events, bool complete});

/// How a realtime bus reaches the other instances: Valkey in production,
/// the process itself in a test.
///
/// The bus keeps the clients of this instance and their topics; the
/// transport only carries payloads between instances and reports, through
/// its [TransportListener], what arrives. `RealtimeBus.over` builds a
/// `ValkeyTransport`, and `RealtimeBus.memory` a `MemoryTransport`.
///
/// ```dart
/// await transport.ready;
/// await transport.publish('todo:7', '{"done":true}');
/// ```
@internal
abstract interface class RealtimeTransport {
  /// Completes once messages from the other instances arrive.
  Future<void> get ready;

  /// Sends [payload] on [topicId] to every instance, this one included.
  Future<void> publish(String topicId, String payload);

  /// Keeps [payload] among the last [keep] events of [family], then sends
  /// it on [topicId] to every instance with its place, in one step, and
  /// answers that place.
  ///
  /// Keeping and sending go together, so no instance receives an event a
  /// replay would not find, nor finds one no instance received.
  Future<String> publishKept(
    String topicId,
    String payload, {
    required String family,
    required int keep,
  });

  /// The events [family] kept after the place [after], oldest first, at
  /// most [limit], and whether they are every event published since.
  ///
  /// They are not when events after [after] were dropped to keep the
  /// family to its bound, when a gap was marked since ([markGap]), when more than
  /// [limit] wait, or when the family keeps nothing at all any more.
  Future<KeptEvents> keptAfter(
    String family,
    String after, {
    required int limit,
  });

  /// Marks among the events of [family] that some were never published,
  /// so that a replay across this moment says it is not whole.
  Future<void> markGap(String family, {required int keep});

  /// Sends [payload], a change of who is on [topicId], to every instance,
  /// this one included, on a channel of its own.
  Future<void> publishPresence(String topicId, String payload);

  /// The presences held on [topicId], each a JSON text by the reference of
  /// its socket.
  Future<Map<String, String>> presenceOn(String topicId);

  /// Holds [entries] on [topicId], JSON texts by the reference of their
  /// socket, and keeps the whole topic [keep] long unless held again.
  Future<void> holdPresence(
    String topicId,
    Map<String, String> entries, {
    required Duration keep,
  });

  /// Removes the presence of the socket [ref] from [topicId], and answers
  /// whether it was there, so that only one instance tells its departure.
  Future<bool> dropPresence(String topicId, String ref);

  /// Stops sending and receiving.
  Future<void> close();
}
