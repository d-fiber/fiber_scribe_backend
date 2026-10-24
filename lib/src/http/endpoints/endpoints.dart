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

/// The endpoints of one route file, as one handler.
///
/// The generated server builds one per route file and adds its [call] to
/// the router; a test can build one to check what a whole file answers.
/// A request whose method has an endpoint goes to it; a `HEAD` without
/// its own endpoint goes to the `GET` one and is sent without its body;
/// any other request gets a 405 whose `Allow` header lists the methods
/// the file answers.
///
/// ```dart
/// final todo = Endpoints([TodoGet(), TodoPatch()]);
/// router.all('/todos/<id>', todo.call);
/// ```
final class Endpoints {
  /// The handler of [endpoints], whose methods must differ.
  ///
  /// Throws an [ArgumentError] when two endpoints answer the same method,
  /// when the [Endpoint.rateLimit] of one cannot limit anything, such as
  /// a limit of zero calls, when the [Endpoint.deadline] of one is not
  /// positive, or when the [Upload.maxFileBytes] of one is outside 1 to
  /// 80 GiB.
  Endpoints(List<Endpoint<Object?>> endpoints)
    : _byMethod = {
        for (final endpoint in endpoints) endpoint.method: endpoint,
      } {
    if (_byMethod.length != endpoints.length) {
      throw ArgumentError.value(
        [for (final endpoint in endpoints) endpoint.runtimeType],
        'endpoints',
        'Two endpoints answer the same method',
      );
    }
    for (final endpoint in endpoints) {
      endpoint.rateLimit?.check();
      if (endpoint is Upload) endpoint._check();
      if (endpoint.deadline case final deadline?
          when deadline <= Duration.zero) {
        throw ArgumentError.value(
          deadline,
          '${endpoint.runtimeType}.deadline',
          'must be positive',
        );
      }
    }

    _allow = [
      for (final method in HttpMethod.values)
        if (_byMethod.containsKey(method) ||
            (method == HttpMethod.head &&
                _byMethod.containsKey(HttpMethod.get)))
          method.value,
    ].join(', ');
  }

  /// The endpoints, by the method they answer.
  final Map<HttpMethod, Endpoint<Object?>> _byMethod;

  /// The value of the `Allow` header of a 405.
  late final String _allow;

  /// Answers the request of [context] with the endpoint of its method.
  Future<Response> call(RequestContext context) async {
    final method = context.request.method;
    final endpoint = _byMethod[method];
    if (endpoint != null) return _answer(endpoint, context);
    final get = _byMethod[HttpMethod.get];
    if (method == HttpMethod.head && get != null) {
      return _headOf(await _answer(get, context));
    }
    return methodNotAllowedAnswer.copyWith(
      headers: {HttpHeaders.allowHeader: _allow},
    );
  }

  /// The response of [endpoint] to [context], once [_Admission] let the
  /// call in, a thrown [Refusal] answered as its [Failure].
  ///
  /// The body of the request is bound to the [Endpoint.maxBodyBytes] and
  /// the [Endpoint.bodyTimeout] of [endpoint] first, so the signature
  /// check, the decoding and the route itself all read it within both; the
  /// engine bounds them first, with the same values ([engineRoutesOf]).
  static Future<Response> _answer(
    Endpoint<Object?> endpoint,
    RequestContext context,
  ) async {
    context.request
      .._maxBodyBytes = endpoint.maxBodyBytes
      .._bodyTimeout = endpoint.bodyTimeout;
    try {
      final admission = _Admission(endpoint, context);
      if (await admission.refusal() case final refused?) {
        return await _refusedOpening(endpoint, context, refused) ?? refused;
      }
      if (endpoint is! Webhook) {
        final ledger = await _IdempotencyLedger.of(
          context,
          endpoint.method.value,
        );
        if (ledger != null) {
          return await ledger.answer(
            () async => _resultOf(endpoint, ledger.context),
          );
        }
      }
      final result = await endpoint._run(context);
      if (endpoint.method == HttpMethod.get && result is Ok) {
        return _conditional(context, result.toResponse());
      }
      return result.toResponse();
    } on Refusal catch (refusal) {
      final refused = Failure(refusal).toResponse();
      return await _refusedOpening(endpoint, context, refused) ?? refused;
    }
  }

  /// [response], the answer of a `GET`, with the `ETag` of its body, or a
  /// `304` without a body when the request already holds that body.
  ///
  /// A client that keeps the body of a read sends its `ETag` again in
  /// `If-None-Match`; an answer that did not change then costs a status
  /// and a header instead of the whole body, a page of a list read again
  /// on every return to a screen. Only a `200` in JSON gets one, the value
  /// of an `Ok`, held whole in memory: a stream, such as server-sent
  /// events, is never read to the end to be hashed. The tag is the SHA-256
  /// of the bytes, so two instances give the same. The chunks are gathered
  /// without a copy of each ([BytesBuilder] with `copy: false`), which
  /// costs a sixtieth of a list of integers grown chunk by chunk. Each
  /// header keeps all its values, so two `Set-Cookie` stay two cookies.
  static Future<Response> _conditional(
    RequestContext context,
    Response response,
  ) async {
    final type = response.headers['content-type'] ?? '';
    if (response.statusCode != 200 || !type.startsWith('application/json')) {
      return response;
    }
    final builder = BytesBuilder(copy: false);
    await response.bytes().forEach(builder.add);
    final bytes = builder.takeBytes();
    final tag = '"${sha256.convert(bytes)}"';
    final presented = context.request.headers['if-none-match'];
    final held =
        presented != null &&
        presented.split(',').any((each) {
          final value = each.trim();
          return value == '*' || value == tag || value == 'W/$tag';
        });
    if (held) {
      return Response(statusCode: 304, headers: {'etag': tag});
    }
    return Response.bytes(
      body: bytes,
      headers: <String, Object>{...response._headers, 'etag': tag},
    );
  }

  /// The response of [endpoint] to [context], a thrown [Refusal] answered
  /// as its [Failure], for an [_IdempotencyLedger] to remember.
  static Future<Response> _resultOf(
    Endpoint<Object?> endpoint,
    RequestContext context,
  ) async {
    try {
      return (await endpoint._run(context)).toResponse();
    } on Refusal catch (refusal) {
      return Failure(refusal).toResponse();
    }
  }

  /// The socket that closes with the refusal [refused] when [endpoint] is
  /// a [Subscription] and [context] asks for a WebSocket upgrade, or null
  /// for any other call, which [refused] answers as it is.
  ///
  /// A browser lets no page read the status of a refused upgrade, so the
  /// refusal goes in the close code and reason instead
  /// ([Subscription.refusedCodeBase]).
  static Future<Response?> _refusedOpening(
    Endpoint<Object?> endpoint,
    RequestContext context,
    Response refused,
  ) async {
    if (endpoint is! Subscription ||
        context.request.headers['upgrade']?.toLowerCase() != 'websocket') {
      return null;
    }
    final message = switch (await refused.json()) {
      {'error': {'message': final String message}} => message,
      _ => '',
    };
    return endpoint._refuseOpening(
      context,
      status: refused.statusCode,
      message: message,
    );
  }
}
