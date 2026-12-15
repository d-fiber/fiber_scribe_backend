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

import 'dart:convert';

import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:test/test.dart';

import '../../support/serving.dart';

final class _Todo {
  const _Todo(this.id, this.title);

  final int id;
  final String title;

  Map<String, Object> toJson() => {'id': id, 'title': title};
}

final class _TodoGet extends Get<void> {
  @override
  Future<Result> call(RequestContext<void> context) async {
    final id = context.param('id');
    if (id != '1') return Failure(Refusal.missing('No todo numbered $id.'));
    return const Ok(_Todo(1, 'Buy milk'));
  }
}

final class _TodoPost extends Post<String> {
  @override
  Future<Result> call(RequestContext<String> context) async {
    return Ok(context.body, status: 201);
  }
}

final class _TodoDelete extends Delete<void> {
  @override
  Result call(RequestContext<void> context) => const Ok(null, status: 204);
}

final class _Thrower extends Put<void> {
  @override
  Result call(RequestContext<void> context) {
    throw const Refusal.invalid('Expected a title.', field: 'title');
  }
}

final class _Raw extends Patch<void> {
  @override
  Result call(RequestContext<void> context) => Response(body: 'raw', headers: {'x-kind': 'raw'});
}

final class _Crash extends Options<void> {
  @override
  Result call(RequestContext<void> context) => throw StateError('bug');
}

final class _Rest extends Get<void> {
  @override
  Result call(RequestContext<void> context) => Ok(context.param('user'));
}

final class _OwnHead extends Head<void> {
  @override
  Result call(RequestContext<void> context) => const Ok(null, headers: {'x-head': 'own'});
}

final class _User extends JsonModel {
  const _User(this.name);

  factory _User.fromJson(Map<String, Object?> json) => _User(json['name']! as String);

  final String name;

  @override
  Map<String, Object?> toJson() => {'name': name};
}

final class _Stranger extends JsonModel {
  const _Stranger();

  @override
  Map<String, Object?> toJson() => const {};
}

final class _Body<T> extends Post<T> {
  @override
  Result call(RequestContext<T> context) => Ok({'got': context.body});
}

final class _ReadsJson extends Post<void> {
  @override
  Future<Result> call(RequestContext<void> context) async => Ok({'got': await context.request.json()});
}

String _members(int count) => '{${[for (var index = 0; index < count; index++) '"k$index":0'].join(',')}}';

final class _Sort extends Get<void> {
  @override
  Result call(RequestContext<void> context) => Ok(context.query('sort'));
}

final class _ProvidedBody extends Post<String> {
  @override
  Result call(RequestContext<String> context) {
    final copy = context.provide<int>(() => 7);
    return Ok('${copy.body} ${copy.read<int>()}');
  }
}

final class _Letters extends Pagination<String> {
  @override
  int get maxSize => 3;

  @override
  CursorPage<String> call(PaginationContext context) {
    const letters = ['a', 'b', 'c', 'd', 'e'];
    final start = int.parse(context.page.after ?? '0');
    final end = start + context.page.size;
    return end < letters.length
        ? CursorPage(letters.sublist(start, end), '$end')
        : CursorPage(letters.sublist(start), null);
  }
}

Handler _letters() {
  final router = RouteTable([
    ScribeRoute('/letters', Endpoints([_Letters()])),
  ]);
  return router.call;
}

Future<Reply> _post<T>(String body) {
  final router = RouteTable([
    ScribeRoute('/body', Endpoints([_Body<T>()])),
  ]);
  return send(router.call, 'POST', '/body', body: body);
}

Object? _got(Reply reply) => (jsonDecode(reply.body) as Map)['got'];

Handler _todos(List<Endpoint<Object?>> endpoints) {
  final router = RouteTable([ScribeRoute('/todos/<id>', Endpoints(endpoints))]);
  return router.call;
}

void main() {
  group('Endpoints', () {
    test('sends an Ok value with toJson as JSON', () async {
      final reply = await send(_todos([_TodoGet()]), 'GET', '/todos/1');

      expect(reply.status, 200);
      expect(reply.headers['content-type'], contains('application/json'));
      expect(jsonDecode(reply.body), {'id': 1, 'title': 'Buy milk'});
    });

    test('sends a string as text, with the status the route chose', () async {
      final reply = await send(
        _todos([_TodoPost()]),
        'POST',
        '/todos/1',
        body: 'hello',
      );

      expect(reply.status, 201);
      expect(reply.headers['content-type'], contains('text/plain'));
      expect(reply.body, 'hello');
    });

    test('sends no body for a null value', () async {
      final reply = await send(_todos([_TodoDelete()]), 'DELETE', '/todos/1');

      expect(reply.status, 204);
      expect(reply.body, isEmpty);
    });

    test('answers a Failure with its status and error', () async {
      final reply = await send(_todos([_TodoGet()]), 'GET', '/todos/2');

      expect(reply.status, 404);
      expect(jsonDecode(reply.body), {
        'error': {'kind': 'missing', 'message': 'No todo numbered 2.'},
      });
    });

    test('answers a thrown Refusal like its Failure', () async {
      final reply = await send(_todos([_Thrower()]), 'PUT', '/todos/1');

      expect(reply.status, 400);
      expect(jsonDecode(reply.body), {
        'error': {
          'kind': 'invalid',
          'message': 'Expected a title.',
          'field': 'title',
        },
      });
    });

    test('sends a Response as it is', () async {
      final reply = await send(_todos([_Raw()]), 'PATCH', '/todos/1');

      expect(reply.body, 'raw');
      expect(reply.headers['x-kind'], 'raw');
    });

    test('lets any other exception become a 500', () async {
      final reply = await send(_todos([_Crash()]), 'OPTIONS', '/todos/1');

      expect(reply.status, 500);
    });

    test('answers 405 with the methods the file answers', () async {
      final reply = await send(
        _todos([_TodoGet(), _TodoPost()]),
        'DELETE',
        '/todos/1',
      );

      expect(reply.status, 405);
      expect(reply.headers['allow'], 'GET, HEAD, POST');
    });

    test('answers HEAD with the GET endpoint, without its body', () async {
      final reply = await send(_todos([_TodoGet()]), 'HEAD', '/todos/1');

      expect(reply.status, 200);
      expect(reply.body, isEmpty);
    });

    test('prefers a Head endpoint to the GET one', () async {
      final reply = await send(
        _todos([_TodoGet(), _OwnHead()]),
        'HEAD',
        '/todos/1',
      );

      expect(reply.headers['x-head'], 'own');
    });

    test('gives a mounted file the parameters of its folder', () {
      final router = RouteTable([
        ScribeRoute('/users/<user>', Endpoints([_Rest()]), folder: '/users/<user>'),
      ]);

      expect(
        send(router.call, 'GET', '/users/ana'),
        completion(isA<Reply>().having((reply) => reply.body, 'body', 'ana')),
      );
    });

    test('refuses two endpoints of one method', () {
      expect(() => Endpoints([_TodoGet(), _Rest()]), throwsArgumentError);
    });
  });

  group('the body', () {
    setUpAll(() => Models.register<_User>(_User.fromJson));

    test('is the text as it is for String', () async {
      expect(_got(await _post<String>('hello')), 'hello');
    });

    test('is decoded JSON when it already has the type', () async {
      expect(_got(await _post<Map<String, Object?>>('{"a":1}')), {'a': 1});
      expect(_got(await _post<int>('42')), 42);
      expect(_got(await _post<double>('2')), 2.0);
      expect(_got(await _post<List<Object?>>('[1,"x"]')), [1, 'x']);
    });

    test('is read as a registered JsonModel', () async {
      expect(_got(await _post<_User>('{"name":"Ana"}')), {'name': 'Ana'});
    });

    test('is null when empty for a nullable type', () async {
      expect(_got(await _post<_User?>('')), isNull);
      expect(_got(await _post<_User?>('{"name":"Ana"}')), {'name': 'Ana'});
    });

    test('is ignored for void', () async {
      expect(_got(await _post<void>('{"anything":true}')), isNull);
    });

    test('is refused with a 400 before call when it does not fit', () async {
      final cases = {
        'empty for a required model': await _post<_User>(''),
        'not JSON': await _post<Map<String, Object?>>('{oops'),
        'a string for an int': await _post<int>('"x"'),
        'a list for a model': await _post<_User>('[1]'),
        'a model missing a field': await _post<_User>('{"nom":"Ana"}'),
      };

      for (final MapEntry(key: label, value: reply) in cases.entries) {
        expect(reply.status, 400, reason: label);
        expect(
          (jsonDecode(reply.body) as Map)['error'],
          containsPair('kind', 'invalid'),
          reason: label,
        );
      }
    });

    test('says what the model said, and nothing of a failed cast', () async {
      final missing = await _post<_User>('{"nom":"Ana"}');

      expect((jsonDecode(missing.body) as Map)['error'], {
        'kind': 'invalid',
        'message': 'The JSON object is not a valid _User.',
      });
    });

    test('is refused with a 400 when it nests deeper than 128 levels, and '
        'read at 128', () async {
      final deep = await _post<List<Object?>>('${'[' * 129}${']' * 129}');
      final deepObject = await _post<Map<String, Object?>>(
        '${'{"a":' * 129}0${'}' * 129}',
      );
      final held = await _post<List<Object?>>('${'[' * 128}${']' * 128}');

      expect(deep.status, 400);
      expect((jsonDecode(deep.body) as Map)['error'], {
        'kind': 'invalid',
        'message': 'The JSON body nests deeper than 128 levels.',
      });
      expect(deepObject.status, 400);
      expect(held.status, 200);
    });

    test('is refused with a 400 when one object holds more than 1000 '
        'members, and read at 1000', () async {
      final crowded = await _post<Map<String, Object?>>(_members(1001));
      final nested = await _post<List<Object?>>('[1,{"a":${_members(1001)}}]');
      final held = await _post<Map<String, Object?>>(_members(1000));
      final spread = await _post<List<Object?>>(
        '[${List.filled(3, _members(1000)).join(',')}]',
      );

      expect(crowded.status, 400);
      expect((jsonDecode(crowded.body) as Map)['error'], {
        'kind': 'invalid',
        'message': 'An object of the JSON body holds more than 1000 members.',
      });
      expect(nested.status, 400);
      expect(held.status, 200);
      expect(spread.status, 200);
    });

    test('counts no bracket, colon or escaped quote inside a string', () async {
      final text = '["${'[{:' * 200}\\\\\\"${'{' * 200}"]';
      final reply = await _post<List<Object?>>(text);

      expect(reply.status, 200);
      expect(_got(reply), ['${'[{:' * 200}\\"${'{' * 200}']);
    });

    test('read by request.json() is held to the same bounds', () async {
      final router = RouteTable([
        ScribeRoute('/json', Endpoints([_ReadsJson()])),
      ]);

      final deep = await send(
        router.call,
        'POST',
        '/json',
        body: '${'[' * 129}${']' * 129}',
      );
      final held = await send(router.call, 'POST', '/json', body: '[[1]]');

      expect(deep.status, 400);
      expect(held.status, 200);
      expect(_got(held), [
        [1],
      ]);
    });

    test('fails with a 500 for a model no one registered', () async {
      expect((await _post<_Stranger>('{}')).status, 500);
    });
  });

  group('Pagination', () {
    test('hands call the page of the query, and writes it as JSON', () async {
      final first = await send(_letters(), 'GET', '/letters?size=2');
      final last = await send(_letters(), 'GET', '/letters?size=3&after=2');

      expect(first.status, 200);
      expect(jsonDecode(first.body), {
        'items': ['a', 'b'],
        'pagination': {'next': '2'},
      });
      expect(jsonDecode(last.body), {
        'items': ['c', 'd', 'e'],
        'pagination': {'next': null},
      });
    });

    test('takes twenty without a size, up to its maxSize', () async {
      final reply = await send(_letters(), 'GET', '/letters');

      expect(reply.status, 400);
      expect(reply.body, contains('size must be 1 to 3'));
    });

    test('refuses with a 400 a query that is not UTF-8 once decoded', () async {
      final page = await send(_letters(), 'GET', '/letters?size=1&after=%ff');
      final query = await send(
        Endpoints([_Sort()]).call,
        'GET',
        '/?sort=%c3%28',
      );
      final read = await send(
        Endpoints([_Sort()]).call,
        'GET',
        '/?sort=%C3%A9',
      );

      expect(page.status, 400);
      expect((jsonDecode(page.body) as Map)['error'], {
        'kind': 'invalid',
        'message': 'The query is not UTF-8 once decoded.',
      });
      expect(query.status, 400);
      expect(read.body, 'é');
    });

    test('refuses a size that is not a number, and other methods', () async {
      expect((await send(_letters(), 'GET', '/letters?size=x')).status, 400);
      expect((await send(_letters(), 'POST', '/letters')).status, 405);
      expect((await send(_letters(), 'HEAD', '/letters?size=1')).status, 200);
    });
  });

  group('RequestContext.body', () {
    test('stays on a copy that provides a value', () async {
      final router = RouteTable([
        ScribeRoute('/body', Endpoints([_ProvidedBody()])),
      ]);

      final reply = await send(router.call, 'POST', '/body', body: 'hi');

      expect(reply.body, 'hi 7');
    });

    test('fails a handler, whose context no route decoded', () async {
      final handler = routesByPath({'/raw': (context) => Response(body: '${context.body}')});

      expect((await send(handler, 'POST', '/raw', body: 'hi')).status, 500);
    });
  });

  group('RequestContext.param', () {
    test('fails the request for a parameter the route lacks', () async {
      final reply = await send(_todos([_Rest()]), 'GET', '/todos/1');

      expect(reply.status, 500);
    });
  });
}
