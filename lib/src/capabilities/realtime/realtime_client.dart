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

/// A family of realtime topics, whose events are all of one type.
library;

import 'package:scribe/src/capabilities/realtime/realtime_capability.dart';
import 'package:scribe/src/capabilities/shared/realtime/realtime_bus.dart';
import 'package:scribe/src/capabilities/shared/realtime/realtime_event.dart';
import 'package:scribe/src/capabilities/shared/realtime/topic.dart';

/// A family of realtime topics named [name], on which every event is a
/// [T].
///
/// A project declares its families once, and a route publishes on one
/// after it changed something: the compiler refuses an event of another
/// type, so a client of the family always receives the same shape. The
/// family is the whole [name], `todos`, or one of its keys, `todo:7` for
/// [publish] with `key: '7'`; a `Subscription` returns the [topic]s its
/// client follows. Every family goes through the one bus of the process,
/// over the `Valkey.client` the generated server opened, so a project
/// opens nothing and an event reaches the clients of every instance. Each
/// [T] is encoded with `jsonEncode`, so a model with `toJson` goes out as
/// itself.
///
/// A project declares it as a top-level function annotated `@realtime`,
/// whose name, in kebab case, names the family, and which receives a
/// [RealtimeClientBuilder]: the generator of `scribe_cli` writes
/// `Realtime.todo` in `lib/gen/capabilities/realtime.dart`, typed by the
/// return of the function.
///
/// ```dart
/// @realtime
/// RealtimeClient<Todo> todo(RealtimeClientBuilder<Todo> r) => r;
///
/// // in a route, after a change
/// await Realtime.todo.publish(changed, key: changed.id);
///
/// // in a Subscription
/// @override
/// List<Topic> send(SendContext context) =>
///     [Realtime.todo.topic(context.param('id'))];
/// ```
final class RealtimeClient<T> {
  /// The family [name], which only [RealtimeClientBuilder.new] builds:
  /// lower-case letters, digits and dashes, up to 64 characters.
  ///
  /// Throws an [ArgumentError] for another [name].
  RealtimeClient._(this.name) {
    Topic.checkName(name);
  }

  /// The name of this family, such as `todo`.
  final String name;

  /// The topic of this whole family, or of its [key] when given, such as
  /// `todo:7` for the key `7`.
  ///
  /// Throws an [ArgumentError] when [key] is not letters, digits, `_`,
  /// `.`, `@` and `-`, up to 128 characters.
  Topic topic([String? key]) => Topic(name, key);

  /// Sends [data] to every client following this family, or its [key]
  /// when given, on any instance.
  ///
  /// It completes once the event left this instance, not once clients received
  /// it. Throws an [ArgumentError] when the encoded event is over
  /// [RealtimeCapability.maxEventBytes], and a `Refusal.unavailable` when
  /// Valkey cannot take it, which a route answers with a 503.
  Future<void> publish(T data, {String? key}) =>
      RealtimeBus.current.publish(topic(key), data);

  /// The events published on this family, or its [key] when given, from
  /// now on, each with its data encoded as JSON; for a test that checks
  /// what a route announced.
  ///
  /// ```dart
  /// final announced = Realtime.todo.events().first;
  /// ```
  Stream<RealtimeEvent> events([String? key]) =>
      RealtimeBus.current.listen([topic(key)]);
}

/// What the declaration of a realtime family receives: a family is its
/// name and the type of its events, and keeps them for a [replay] when it
/// says so.
///
/// Every capability is declared the same way, a function that receives the
/// builder of its capability and returns its client, so that the generator
/// reads one shape and a project writes one.
///
/// ```dart
/// @realtime
/// RealtimeClient<Todo> todos(RealtimeClientBuilder<Todo> r) => r;
///
/// @realtime
/// RealtimeClient<Typing> typing(RealtimeClientBuilder<Typing> r) =>
///     r..replay(const Duration(minutes: 5));
/// ```
final class RealtimeClientBuilder<T> extends RealtimeClient<T> {
  /// The family [name], which the generated code passes: lower-case
  /// letters, digits and dashes, up to 64 characters.
  ///
  /// Throws an [ArgumentError] for another [name].
  RealtimeClientBuilder(super.name) : super._();

  /// Keeps the events of this family [keep] long, at most
  /// `RealtimeBus.maxKept`, so that a client that connects again within
  /// that time receives the events it missed, in order, before the new
  /// ones; a client further behind is told to read the state again.
  ///
  /// The events go through a stream of Valkey, which costs its memory
  /// there: a family whose events are only worth seeing live keeps none.
  void replay(Duration keep) => RealtimeBus.keepFor(name, keep);
}
