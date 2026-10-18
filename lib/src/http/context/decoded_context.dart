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

part of '../runtime.dart';

/// A context that answers like the one it wraps, with a decoded [body]:
/// the one an endpoint hands to its `call`, and the base of
/// [PaginationContext], [SendContext] and [ReceiveContext].
///
/// Wrapping rather than copying keeps every provided value, the path
/// parameters and the request of the wrapped context, and works the same
/// around a double of [RequestContext] in a test, which has no state to
/// copy.
base class _DecodedContext<T> implements RequestContext<T> {
  /// [_context] with the decoded body [body].
  _DecodedContext(this._context, this.body);

  /// The context of the request, which every member but [body] forwards
  /// to.
  final RequestContext _context;

  @override
  final T body;

  @override
  Request get request => _context.request;

  @override
  _ContextState get _state => _context._state;

  @override
  RequestContext<T> provide<V extends Object?>(V Function() create) =>
      _DecodedContext(_context.provide<V>(create), body);

  @override
  R read<R>() => _context.read<R>();

  @override
  String param(String name) => _context.param(name);

  @override
  Map<String, String> get mountedParams => _context.mountedParams;

  @override
  Caller get caller => _context.caller;

  @override
  AuthenticatedCaller? get account => _context.account;

  @override
  String get requestId => _context.requestId;

  @override
  String? get ip => _context.ip;

  @override
  HttpMethod get method => _context.method;

  @override
  String get path => _context.path;

  @override
  String? header(String name) => _context.header(name);

  @override
  Map<String, String> get headers => _context.headers;

  @override
  String? query(String name) => _context.query(name);

  @override
  System requireRole(String role) => _context.requireRole(role);

  @override
  System requireService() => _context.requireService();
}

/// What the `call` of a [Pagination] receives: the request, its path
/// parameters, the values middleware provided, and the [page] the client
/// asks for, read from `?after=` and `?size=` and already checked.
///
/// ```dart
/// class TodoList extends Pagination<Todo> {
///   @override
///   Future<CursorPage<Todo>> call(PaginationContext context) {
///     return Database.todos.all.order((t) => t.createdAt).pageAfter(context.page);
///   }
/// }
/// ```
final class PaginationContext extends _DecodedContext<void> {
  /// The context of a request, wrapped, whose query asks for [page].
  PaginationContext(RequestContext context, this.page) : super(context, null);

  /// The page the client asks for: [CursorRequest.size] items after the
  /// cursor [CursorRequest.after], or the first ones when it is null.
  final CursorRequest page;
}

/// What [Subscription.send] takes before the WebSocket opens: the
/// request, its path parameters and the values middleware provided.
///
/// It adds nothing to [RequestContext] yet; having its own type lets a
/// later version add what only a connection that opens knows without
/// changing the signature of [Subscription.send].
///
/// ```dart
/// class ChatLive extends Subscription {
///   @override
///   List<Topic> send(SendContext context) =>
///       [chat.topic(context.param('room'))];
/// }
/// ```
final class SendContext extends _DecodedContext<void> {
  /// The context of a request, wrapped, for [Subscription.send].
  SendContext(RequestContext context) : super(context, null);
}

/// What [Subscription.receive] takes for each message of the client: the
/// [message], decoded as the [M] the route writes in the signature of
/// `receive`, and the request that opened the WebSocket.
///
/// A message that does not fit [M] never reaches `receive`: scribe answers it
/// with an `error` frame and the socket stays open. A route that writes
/// `ReceiveContext<Object?>` receives any JSON value.
///
/// ```dart
/// class ChatLive extends Subscription {
///   @override
///   Future<Object?> receive(ReceiveContext<ChatMessage> context) async {
///     await chat.publish(context.message, key: context.param('room'));
///     return null;
///   }
/// }
/// ```
final class ReceiveContext<M> extends _DecodedContext<void> {
  /// The context of the request that opened the WebSocket, wrapped, for
  /// the client message [message].
  ReceiveContext(RequestContext context, this.message) : super(context, null);

  /// The message the client wrote, decoded from JSON as an [M]: a
  /// `String`, a JSON type such as `Map<String, Object?>` or `int`, or a
  /// [JsonModel] of the project.
  final M message;
}
