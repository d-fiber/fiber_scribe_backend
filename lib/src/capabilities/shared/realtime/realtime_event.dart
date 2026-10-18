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

import 'package:scribe/src/capabilities/shared/realtime/topic.dart';

/// One event as a client receives it: the [topicId] it was published on
/// and its [data], already encoded as JSON.
///
/// The bus hands the same event to every client of the instance that
/// follows its topic, so what is encoded for one, [data] and the WebSocket
/// [frame], is encoded once for all of them.
///
/// ```dart
/// final event = await todos.events().first;
/// event.topicId; // todos
/// ```
final class RealtimeEvent {
  /// The event of [data] on the topic [topicId], kept by its family under
  /// [id] when it keeps its events.
  RealtimeEvent(this.topicId, this.data, {this.id});

  /// The [Topic.id] of the topic, such as `todo:7`.
  final String topicId;

  /// The published value, encoded as JSON once for every client.
  final String data;

  /// The place of this event among those its family keeps for a replay,
  /// such as `1729150000000-0`: the moment Valkey kept it, in milliseconds,
  /// and its rank in that millisecond; null for a family that keeps none.
  ///
  /// A client hands back the last one it received when it connects again,
  /// and receives what it missed since.
  final String? id;

  /// Whether [text] is the place of a kept event, two whole numbers joined
  /// by a dash, as Valkey writes the identifier of a stream entry.
  ///
  /// ```dart
  /// RealtimeEvent.isId('1729150000000-0'); // true
  /// RealtimeEvent.isId('1729150000000'); // false
  /// ```
  static bool isId(String text) => _id.hasMatch(text);

  /// The order of the places [a] and [b] of two kept events, by their
  /// millisecond then their rank, both of the form [isId] checks.
  ///
  /// ```dart
  /// RealtimeEvent.compareIds('5-1', '5-0'); // 1
  /// ```
  static int compareIds(String a, String b) {
    final [aTime, aRank] = a.split('-').map(int.parse).toList();
    final [bTime, bRank] = b.split('-').map(int.parse).toList();
    return aTime != bTime ? aTime.compareTo(bTime) : aRank.compareTo(bRank);
  }

  /// The form of [id].
  static final RegExp _id = RegExp(r'^\d{1,20}-\d{1,20}$');

  /// The text of the WebSocket frame of this event,
  /// `{"type":"event","topic":"todo:7","data":...}`, with `"id":"..."`
  /// after the topic for an event its family keeps, built at its first use
  /// and shared by every socket that sends it.
  ///
  /// A topic id holds only letters, digits and `_.@:-`, and an [id] only
  /// digits and a dash, so both go into the JSON text as they are, and
  /// [data] is one JSON value, which the bus checks before it hands an
  /// event over, so no payload adds members of its own to the frame.
  late final String frame = id == null
      ? '{"type":"event","topic":"$topicId","data":$data}'
      : '{"type":"event","topic":"$topicId","id":"$id","data":$data}';
}
