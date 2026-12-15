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

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:fiber_scribe_backend/testing.dart';
import 'package:test/test.dart';

import '../../../support/clients.dart';
import '../../../support/serving.dart';

const _standard = WebhookSignature.standard('STANDARD_SECRET');
const _hmac = WebhookSignature.hmacSha256(
  header: 'x-signature',
  secret: 'HMAC_SECRET',
);

const _specSecret = 'whsec_MfKQ9r8GKYqrTwjUPD8ILPZIo2LaLaSw';
const _specId = 'msg_p5jXN8AQM9LWM0D4loKWxJek';
const _specTimestamp = 1614265330;
const _specBody = '{"test": 2432232314}';
const _specSignature = 'v1,g0hM9SsE+OTPJTGt/tmIKtSyZlE3uFJELVlNIOLJ1OE=';

final _specSentAt = DateTime.fromMillisecondsSinceEpoch(_specTimestamp * 1000);

Map<String, String> _specHeaders({String signature = _specSignature}) => {
  'webhook-id': _specId,
  'webhook-timestamp': '$_specTimestamp',
  'webhook-signature': signature,
};

String _hmacOf(String body) => Hmac(
  sha256,
  utf8.encode('hmac-key'),
).convert(utf8.encode(body)).toString();

final class _Events extends Webhook<Map<String, Object?>> {
  @override
  WebhookSignature get signature => _hmac;

  @override
  Result call(RequestContext<Map<String, Object?>> context) => Ok({
    'got': context.body,
    'caller': '${context.caller.runtimeType}',
  });
}

final class _Counted extends Webhook<Map<String, Object?>> {
  int calls = 0;
  final events = <Object?>[];

  @override
  WebhookSignature get signature => const WebhookSignature.hmacSha256(
    header: 'x-signature',
    secret: 'HMAC_SECRET',
    id: 'x-delivery',
  );

  @override
  Result call(RequestContext<Map<String, Object?>> context) {
    calls++;
    events.add(context.body['event']);
    return switch (context.body) {
      {'fail': true} => throw StateError('down'),
      {'refuse': true} => throw const Refusal.invalid('Unknown event.'),
      _ => const Ok({'handled': true}),
    };
  }
}

final class _Standard extends Webhook<Map<String, Object?>> {
  int calls = 0;

  @override
  WebhookSignature get signature => _standard;

  @override
  Result call(RequestContext<Map<String, Object?>> context) {
    calls++;
    return const Ok(null);
  }
}

Future<Reply> _deliver(
  Endpoint<Object?> route,
  String body, {
  String? delivery,
}) {
  final router = RouteTable([
    ScribeRoute('/hooks', Endpoints([route])),
  ]);
  return send(
    router.call,
    'POST',
    '/hooks',
    body: body,
    headers: {'x-signature': _hmacOf(body), 'x-delivery': ?delivery},
  );
}

String _withPrefix(String prefix) {
  final url = Uri.parse(
    Platform.environment['VALKEY_TEST_URL'] ?? (throw StateError('VALKEY_TEST_URL is not set')),
  );
  return '${url.replace(queryParameters: {...url.queryParameters, 'prefix': prefix})}';
}

Future<void> _openUnprefixed() => Valkey.open(
  Platform.environment['VALKEY_TEST_URL'] ?? (throw StateError('VALKEY_TEST_URL is not set')),
);

var _deliveries = 0;

String _newDelivery() => 'delivery-${DateTime.now().microsecondsSinceEpoch}-${_deliveries++}';

String _keyOf(String secret, String delivery, String body) =>
    'scribe:webhook:$secret:${sha256.convert(utf8.encode('$delivery\n$body'))}';

final class _Valve {
  _Valve(this._server, this._target);

  static Future<_Valve> open(String url) async {
    final valve = _Valve(
      await ServerSocket.bind(InternetAddress.loopbackIPv4, 0),
      Uri.parse(url),
    );
    valve._server.listen(valve._accept);
    return valve;
  }

  final ServerSocket _server;
  final Uri _target;
  final _sockets = <Socket>[];
  bool passing = true;

  String urlFor(String url) => url.replaceFirst(
    '${_target.host}:${_target.port}',
    '127.0.0.1:${_server.port}',
  );

  void shut() {
    passing = false;
    for (final socket in _sockets) {
      socket.destroy();
    }
    _sockets.clear();
  }

  Future<void> _accept(Socket client) async {
    if (!passing) {
      client.destroy();
      return;
    }
    final upstream = await Socket.connect(_target.host, _target.port);
    _sockets.addAll([client, upstream]);
    unawaited(client.cast<List<int>>().pipe(upstream).catchError((_) {}));
    unawaited(upstream.cast<List<int>>().pipe(client).catchError((_) {}));
  }

  Future<void> close() => _server.close();
}

final class _ShutsValkey extends Webhook<Map<String, Object?>> {
  _ShutsValkey(this._valve);

  final _Valve _valve;

  @override
  WebhookSignature get signature => const WebhookSignature.hmacSha256(
    header: 'x-signature',
    secret: 'HMAC_SECRET',
    id: 'x-delivery',
  );

  @override
  Result<Map<String, Object?>> call(
    RequestContext<Map<String, Object?>> context,
  ) {
    _valve.shut();
    return const Ok({'charged': true});
  }
}

Handler _serving() {
  final router = RouteTable([
    ScribeRoute('/hooks', Endpoints([_Events()])),
  ]);
  return const Pipeline().addMiddleware(requestScope()).addHandler(router.call);
}

void main() {
  setUpAll(() {
    Environment.current = Environment({
      'STANDARD_SECRET': _specSecret,
      'HMAC_SECRET': 'hmac-key',
    });
  });

  group('WebhookSignature.standard', () {
    test('accepts the example of the specification', () {
      expect(
        _standard.verifies(_specHeaders(), _specBody, _specSentAt),
        isTrue,
      );
    });

    test('accepts one matching entry among several', () {
      final headers = _specHeaders(signature: 'v1,bm90IGl0 $_specSignature');

      expect(_standard.verifies(headers, _specBody, _specSentAt), isTrue);
    });

    test('refuses another body, signature or missing header', () {
      expect(
        _standard.verifies(_specHeaders(), '{"test": 1}', _specSentAt),
        isFalse,
      );
      expect(
        _standard.verifies(
          _specHeaders(signature: 'v1,bm90IGl0'),
          _specBody,
          _specSentAt,
        ),
        isFalse,
      );
      expect(
        _standard.verifies(
          {..._specHeaders()}..remove('webhook-id'),
          _specBody,
          _specSentAt,
        ),
        isFalse,
      );
    });

    test('refuses a timestamp too old or too far ahead', () {
      bool at(Duration shift) => _standard.verifies(_specHeaders(), _specBody, _specSentAt.add(shift));

      expect(at(const Duration(minutes: 4)), isTrue);
      expect(at(const Duration(minutes: 6)), isFalse);
      expect(at(const Duration(seconds: -20)), isTrue);
      expect(at(const Duration(minutes: -1)), isFalse);
    });

    test('refuses everything without its variable', () {
      const unset = WebhookSignature.standard('NOT_SET');

      expect(unset.verifies(_specHeaders(), _specBody, _specSentAt), isFalse);
    });
  });

  group('WebhookSignature.hmacSha256', () {
    test(
      'accepts the hexadecimal HMAC of the body, with or without sha256=',
      () {
        final now = DateTime.now();
        final hex = _hmacOf('{"a":1}');

        expect(_hmac.verifies({'x-signature': hex}, '{"a":1}', now), isTrue);
        expect(
          _hmac.verifies({'x-signature': 'sha256=$hex'}, '{"a":1}', now),
          isTrue,
        );
        expect(
          _hmac.verifies({'x-signature': hex.toUpperCase()}, '{"a":1}', now),
          isTrue,
        );
        expect(_hmac.verifies({'x-signature': hex}, '{"a":2}', now), isFalse);
        expect(_hmac.verifies({}, '{"a":1}', now), isFalse);
      },
    );
  });

  group('Webhook', () {
    test('answers a signed request, as a webhook caller', () async {
      final reply = await send(
        _serving(),
        'POST',
        '/hooks',
        body: '{"a":1}',
        headers: {'x-signature': _hmacOf('{"a":1}')},
      );

      expect(reply.status, 200);
      expect(jsonDecode(reply.body), {
        'got': {'a': 1},
        'caller': 'WebhookCaller',
      });
    });

    test(
      'answers 401 to an unsigned request, 400 to a signed bad body',
      () async {
        final unsigned = await send(_serving(), 'POST', '/hooks', body: '{}');
        final notJson = await send(
          _serving(),
          'POST',
          '/hooks',
          body: 'not json',
          headers: {'x-signature': _hmacOf('not json')},
        );

        expect(unsigned.status, 401);
        expect(notJson.status, 400);
      },
    );

    test('answers 400 to a signed body nested too deep or too wide', () async {
      final deep = await _deliver(_Events(), '{"a":${'[' * 128}${']' * 128}}');
      final wide = await _deliver(
        _Events(),
        jsonEncode({for (var i = 0; i < 1001; i++) 'k$i': i}),
      );

      expect((deep.status, wide.status), (400, 400));
      expect(deep.body, contains('nests deeper'));
      expect(wide.body, contains('1000'));
    });

    test('answers POST only, as a webhook caller only', () async {
      expect((await send(_serving(), 'GET', '/hooks')).status, 405);
      expect(_Events().caller, AllowedCaller.webhook);
    });
  });

  group('Webhook deliveries', () {
    setUpAll(() async {
      await Valkey.open(
        Platform.environment['VALKEY_TEST_URL'] ?? (throw StateError('VALKEY_TEST_URL is not set')),
      );
    });

    tearDownAll(Valkey.close);

    test(
      'answers 400 to a delivery nested too deep, without its route',
      () async {
        final route = _Counted();

        final reply = await _deliver(
          route,
          '{"a":${'[' * 128}${']' * 128}}',
          delivery: 'deep-${DateTime.now().microsecondsSinceEpoch}',
        );

        expect(reply.status, 400);
        expect(reply.body, contains('nests deeper'));
        expect(route.calls, 0);
      },
    );

    test('handles a delivery once, and answers 200 to its retry', () async {
      final route = _Counted();
      final delivery = _newDelivery();

      final first = await _deliver(route, '{}', delivery: delivery);
      final retry = await _deliver(route, '{}', delivery: delivery);

      expect(first.body, '{"handled":true}');
      expect(retry.status, 200);
      expect(retry.body, isEmpty);
      expect(route.calls, 1);
    });

    test(
      'keeps the deliveries of two prefixes on one database apart',
      () async {
        final route = _Counted();
        final delivery = _newDelivery();
        addTearDown(_openUnprefixed);

        await Valkey.open(_withPrefix('staging-'));
        final staging = await _deliver(route, '{}', delivery: delivery);
        final stored = await Valkey.client.command([
          'EXISTS',
          'staging-${_keyOf('HMAC_SECRET', delivery, '{}')}',
        ]);
        await Valkey.open(_withPrefix('production-'));
        final production = await _deliver(route, '{}', delivery: delivery);

        expect(staging.body, '{"handled":true}');
        expect(
          production.body,
          '{"handled":true}',
          reason: 'production took the delivery staging handled',
        );
        expect(route.calls, 2);
        expect(
          stored,
          1,
          reason: 'the delivery of staging is not under its prefix',
        );
      },
    );

    test('handles the retry of a delivery that failed', () async {
      final route = _Counted();
      final delivery = _newDelivery();

      final failed = await _deliver(route, '{"fail":true}', delivery: delivery);
      final retry = await _deliver(route, '{}', delivery: delivery);

      expect(failed.status, 500);
      expect(retry.body, '{"handled":true}');
      expect(route.calls, 2);
    });

    test('lets a replayed body take no other delivery id', () async {
      final route = _Counted();
      final first = _newDelivery();
      final next = _newDelivery();

      await _deliver(route, '{"event":"refund-1"}', delivery: first);
      await _deliver(route, '{"event":"refund-1"}', delivery: next);
      final real = await _deliver(
        route,
        '{"event":"payment-2"}',
        delivery: next,
      );

      expect(real.body, '{"handled":true}');
      expect(route.events, contains('payment-2'));
    });

    test('remembers a delivery it refused below 500', () async {
      final route = _Counted();
      final delivery = _newDelivery();

      final refused = await _deliver(
        route,
        '{"refuse":true}',
        delivery: delivery,
      );
      final retry = await _deliver(
        route,
        '{"refuse":true}',
        delivery: delivery,
      );

      expect(refused.status, 400);
      expect(retry.status, 200);
      expect(route.calls, 1);
    });

    test('answers 409 to a delivery still being handled', () async {
      final route = _Counted();
      final delivery = _newDelivery();
      await Valkey.client.command([
        'SET',
        _keyOf('HMAC_SECRET', delivery, '{}'),
        'handling',
        'EX',
        '60',
      ]);

      final reply = await _deliver(route, '{}', delivery: delivery);

      expect(reply.status, 409);
      expect(route.calls, 0);
    });

    test('handles every delivery that carries no identifier', () async {
      final route = _Events();
      final router = RouteTable([
        ScribeRoute('/hooks', Endpoints([route])),
      ]);
      for (var i = 0; i < 2; i++) {
        final reply = await send(
          router.call,
          'POST',
          '/hooks',
          body: '{}',
          headers: {'x-signature': _hmacOf('{}')},
        );
        expect(reply.status, 200, reason: 'delivery $i');
      }
    });

    test('reads the identifier of Standard Webhooks', () async {
      final route = _Standard();
      final delivery = _newDelivery();
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final key = base64.decode(_specSecret.substring(6));
      final signature = base64.encode(
        Hmac(sha256, key).convert(utf8.encode('$delivery.$now.{}')).bytes,
      );
      final router = RouteTable([
        ScribeRoute('/hooks', Endpoints([route])),
      ]);
      Future<Reply> deliver() => send(
        router.call,
        'POST',
        '/hooks',
        body: '{}',
        headers: {
          'webhook-id': delivery,
          'webhook-timestamp': '$now',
          'webhook-signature': 'v1,$signature',
        },
      );

      expect((await deliver()).status, 200);
      expect((await deliver()).status, 200);
      expect(route.calls, 1);
    });
  });

  group('Webhook deliveries without Valkey at the end', () {
    test('answers the work it did when Valkey fails to mark it', () async {
      final url = Platform.environment['VALKEY_TEST_URL'] ?? (throw StateError('VALKEY_TEST_URL is not set'));
      final valve = await _Valve.open(url);
      addTearDown(valve.close);
      await Valkey.open(valve.urlFor(url));
      addTearDown(Valkey.close);
      final log = LogRecorder();
      Logger.configure(sink: log.call);
      addTearDown(Logger.reset);

      final reply = await _deliver(
        _ShutsValkey(valve),
        '{}',
        delivery: _newDelivery(),
      );

      expect(reply.status, 200);
      expect(reply.body, '{"charged":true}');
      expect(log.entries, [
        containsPair(
          'message',
          'a webhook delivery was handled but could not be marked',
        ),
      ]);
      expect(log.entries.single['delivery'], startsWith('scribe:webhook:'));
    });
  });
}
