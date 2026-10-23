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

import 'package:mocktail/mocktail.dart';
import 'package:scribe/scribe.dart';

/// The mocked context a [TestRequestContext] hands to a route, whose
/// decoded body is a [T].
final class _MockRequestContext<T> extends Mock implements RequestContext<T> {}

/// A request context to call a route with in a unit test, without a
/// server.
///
/// It builds the request from [path], [basePath], [method], [headers] and
/// [body], answers `param` from [params], and answers `read<T>()` with
/// what [provide] registered, so a route that reads a dependency gets the
/// double the test chose. The route sees [caller] as `context.caller`,
/// with `account`, `requireRole` and `requireService` following the rules
/// of the server, and [requestId] and [ip] as if a scope had been opened.
///
/// ```dart
/// final context = TestRequestContext(path: '/items/42', params: {'id': '42'})
///   ..provide<Items>(FakeItems());
/// final result = await ItemGet().call(context.route(null));
/// expect(result, isOk);
/// ```
class TestRequestContext {
  /// A context for a request to [path] under [basePath], sent with
  /// [method], [headers] and [body], whose route captured [params].
  TestRequestContext({
    required this.path,
    this.basePath = 'https://test.com',
    this.method = HttpMethod.get,
    this.headers,
    this.body,
    this.params = const {},
    this.caller = Caller.anonymous,
    this.requestId = 'test-request',
    this.ip = '127.0.0.1',
  });

  /// Who makes the request, anonymous unless a test signs it in, such as
  /// `AuthenticatedCaller(id: 'ana', role: 'admin')`.
  final Caller caller;

  /// The identifier `context.requestId` answers.
  final String requestId;

  /// The address `context.ip` answers.
  final String? ip;

  /// The path of the request, such as `/items/42`.
  final String path;

  /// The scheme and host the path is appended to.
  final String basePath;

  /// The method of the request.
  final HttpMethod method;

  /// The headers of the request, none when null.
  final Map<String, String>? headers;

  /// The body of the request: a string, bytes or a byte stream.
  final Object? body;

  /// The path parameters `param` answers, by name, such as `{'id': '42'}`
  /// for a route `[id].dart`; asking for another one throws a
  /// [StateError], as the server does.
  final Map<String, String> params;

  /// The stubs of `read<T>()` that [provide] registered, applied to each
  /// context this object builds.
  final _provided = <void Function(RequestContext mock)>[];

  /// Makes `read<T>()` on the contexts of this object return [dependency].
  void provide<T>(T dependency) {
    _provided.add((mock) => when(() => mock.read<T>()).thenReturn(dependency));
  }

  /// The context a middleware or a handler receives, whose request is built
  /// from the fields of this object; it has no decoded body, as on the
  /// server.
  RequestContext get context {
    final mock = _stubbed(_MockRequestContext<Object?>());
    when(() => mock.body).thenThrow(
      StateError('context.body is the body a route decoded.'),
    );
    return mock;
  }

  /// [mock] answering `request`, `param` and the provided values from the
  /// fields of this object.
  RequestContext<T> _stubbed<T>(_MockRequestContext<T> mock) {
    final request = Request(
      method.value,
      Uri.parse('$basePath$path'),
      headers: headers,
      body: body,
    );
    when(() => mock.request).thenReturn(request);
    when(() => mock.caller).thenReturn(caller);
    when(() => mock.account).thenReturn(caller.account);
    when(() => mock.requestId).thenReturn(requestId);
    when(() => mock.ip).thenReturn(ip);
    when(() => mock.method).thenReturn(method);
    when(() => mock.path).thenReturn(request.uri.path);
    when(() => mock.headers).thenReturn(request.headers);
    when(() => mock.header(any())).thenAnswer(
      (invocation) =>
          request.headers[invocation.positionalArguments.single as String],
    );
    when(() => mock.query(any())).thenAnswer(
      (invocation) =>
          request.uri.queryParameters[invocation.positionalArguments.single
              as String],
    );
    when(() => mock.requireRole(any())).thenAnswer(
      (invocation) =>
          caller.requireRole(invocation.positionalArguments.single as String),
    );
    when(mock.requireService).thenAnswer((_) => caller.requireService());
    when(() => mock.param(any())).thenAnswer((invocation) {
      final name = invocation.positionalArguments.single as String;
      return params[name] ??
          (throw StateError('No path parameter $name in this context.'));
    });
    for (final stub in _provided) {
      stub(mock);
    }
    return mock;
  }

  /// The context the `call` of a [Get], [Post] or another method base
  /// receives, whose decoded body is [decoded]: null for a route of `void`.
  ///
  /// ```dart
  /// await UserAdd().call(TestRequestContext(path: '/users').route(ana));
  /// ```
  RequestContext<T> route<T>(T decoded) {
    final mock = _stubbed(_MockRequestContext<T>());
    when(() => mock.body).thenReturn(decoded);
    return mock;
  }

  /// The context the `call` of a [Pagination] receives, asking for [size]
  /// items after the cursor [after], or the first ones.
  ///
  /// Throws a [Refusal] for a [size] outside 1 to 100, as the server does.
  PaginationContext page({int size = 20, String? after}) =>
      PaginationContext(context, CursorRequest(size: size, after: after));

  /// The context [Subscription.send] takes.
  SendContext send() => SendContext(context);

  /// The context [Subscription.receive] takes for the client message
  /// [message], already decoded as the [M] of the route.
  ReceiveContext<M> receive<M>(M message) => ReceiveContext(context, message);

  /// The context [Upload.start] takes for a file of [size] bytes named
  /// [name], with the data [data], already decoded as the [T] of the route.
  ///
  /// ```dart
  /// await VideoUpload().start(TestRequestContext(path: '/videos').uploadStart(null, name: 'clip.mp4', size: 1024));
  /// ```
  UploadStartContext<T> uploadStart<T>(
    T data, {
    required String name,
    required int size,
  }) => UploadStartContext(context, data, name: name, size: size);

  /// The context [Upload.call] takes once the file named [name] holding
  /// [bytes] arrived whole, with the data [data], already decoded as the
  /// [T] of the route.
  ///
  /// The parts and the store are left out: the route sees the file as the
  /// server hands it, a stream of its bytes.
  ///
  /// ```dart
  /// final result = await VideoUpload().call(TestRequestContext(path: '/videos').upload(null, name: 'clip.mp4', bytes: clip));
  /// ```
  UploadContext<T> upload<T>(
    T data, {
    required String name,
    required List<int> bytes,
  }) => UploadContext(context, data, ReceivedFile.fromBytes(name, bytes));
}
