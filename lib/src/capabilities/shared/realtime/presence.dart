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

/// Who is on a topic: the presence a socket holds, and how it changes.
library;

import 'dart:convert';

import 'package:meta/meta.dart';
import 'package:scribe/src/capabilities/shared/realtime/topic.dart';

/// The presence a socket of a `Subscription` holds on a [topic] while it is
/// open: under [key], usually the account of its caller, with [state].
///
/// A room, a document or a list shows who is on it, and a client that
/// would publish its own arrival and departure leaves a ghost behind when
/// its connection drops. The server holds the presence of each socket
/// instead: it arrives when the socket opens, leaves when it closes, and
/// leaves within a minute when its instance stops without saying so. Every
/// socket on [topic] that holds a presence receives who is there when it
/// opens, then each arrival and departure, as `presence` frames; the
/// sockets of one [key] are each listed under it, so a person with two tabs
/// is one key with two states.
///
/// A route returns one from `presence`, beside the topics it follows:
///
/// ```dart
/// @override
/// Presence? presence(SendContext context) => Presence(
///   Realtime.room.topic(context.param('id')),
///   key: context.caller.account!.id,
///   state: {'name': 'Ada'},
///   tracks: true,
/// );
/// ```
@immutable
final class Presence {
  /// The presence on [topic] under [key], with [state], which the client
  /// may replace when [tracks].
  ///
  /// Throws an [ArgumentError] when [key] is not letters, digits, `_`, `.`,
  /// `@` and `-`, up to 128 characters, and what [encodeState] throws for
  /// [state].
  Presence(this.topic, {required this.key, Object? state, this.tracks = false})
    : state = encodeState(state) {
    if (!Topic.isKey(key)) {
      throw ArgumentError.value(
        key,
        'key',
        'Expected letters, digits, _, ., @ and -, up to 128 characters',
      );
    }
  }

  /// The largest state a presence holds, 1 KiB once encoded: a presence
  /// says who is there and what they do, not the content they work on.
  static const int maxStateBytes = 1024;

  /// The topic the presence is on, such as `room:7`.
  final Topic topic;

  /// Whose presence it is, such as the identifier of an account; every
  /// socket of one key is listed under it.
  final String key;

  /// The state of the presence, encoded as JSON once.
  final String state;

  /// Whether the client may replace [state] by a `track` frame, a state it
  /// chose itself: off unless the route says so, since every socket on the
  /// topic sees it.
  final bool tracks;

  /// [state] encoded as JSON.
  ///
  /// Throws what `jsonEncode` throws for a state that is not JSON, and an
  /// [ArgumentError] for one over [maxStateBytes] once encoded.
  @internal
  static String encodeState(Object? state) {
    final encoded = jsonEncode(state);
    if (utf8.encode(encoded).length > maxStateBytes) {
      throw ArgumentError.value(
        state,
        'state',
        'is over $maxStateBytes bytes once encoded',
      );
    }
    return encoded;
  }
}

/// A change of who is on a topic, as the bus hands it to the sockets that
/// hold a presence there.
sealed class PresenceChange {
  /// The change of the socket [ref] under [key].
  const PresenceChange(this.ref, this.key);

  /// The socket the presence belongs to, unique across instances.
  final String ref;

  /// Whose presence it is.
  final String key;
}

/// A socket that arrived, or replaced its state.
final class PresenceJoin extends PresenceChange {
  /// The arrival of [ref] under [key] with [state], encoded as JSON.
  const PresenceJoin(super.ref, super.key, this.state);

  /// The state, encoded as JSON.
  final String state;
}

/// A socket that left, closed or gone with its instance.
final class PresenceLeave extends PresenceChange {
  /// The departure of [ref] under [key].
  const PresenceLeave(super.ref, super.key);
}
