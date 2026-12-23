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
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:fiber_scribe_backend/testing.dart';

import '../../../support/clients.dart';

const int _part = 8 * 1024 * 1024;

final class _Note implements JsonModel {
  const _Note(this.caption);

  factory _Note.fromJson(Map<String, Object?> json) => switch (json) {
    {'caption': final String caption} => _Note(caption),
    _ => throw const FormatException('Expected a caption.'),
  };

  final String caption;

  @override
  Map<String, Object?> toJson() => {'caption': caption};
}

final class _Clip extends Upload<_Note?> {
  int calls = 0;
  bool failOnce = false;
  final List<String> startsSeen = [];

  @override
  int get maxFileBytes => 2 * _part;

  @override
  void start(UploadStartContext<_Note?> context) {
    startsSeen.add(context.name);
    if (context.name.endsWith('.exe')) {
      throw const Refusal.invalid('No programs.', field: 'name');
    }
  }

  @override
  Future<Result> call(UploadContext<_Note?> context) async {
    calls++;
    if (failOnce) {
      failOnce = false;
      throw StateError('the disk is full');
    }
    final digest = await sha256.bind(context.file.bytes()).first;
    return Ok({
      'name': context.file.name,
      'size': context.file.size,
      'sha256': '$digest',
      'caption': context.body?.caption,
    }, status: 201);
  }
}

final class _Required extends Upload<_Note> {
  @override
  Result call(UploadContext<_Note> context) => Ok(context.body.caption);
}

/// The status of an answer and its body, read as JSON, or null when empty.
final class _Answer {
  const _Answer(this.status, this.body);

  final int status;

  final Object? body;
}

final class _Server {
  _Server._(this._server, this._client);

  static Future<_Server> start(Map<String, Endpoints> routes) async {
    final table = RouteTable([
      for (final MapEntry(key: path, value: endpoints) in routes.entries) ScribeRoute(path, endpoints),
    ]);
    final server = await serve(table.call, InternetAddress.loopbackIPv4, 0);
    return _Server._(server, HttpClient());
  }

  final HttpServer _server;
  final HttpClient _client;

  Future<_Answer> post(
    String path, {
    Map<String, String> headers = const {},
    List<int>? body,
  }) async {
    final request = await _client.post(
      _server.address.host,
      _server.port,
      path,
    );
    headers.forEach(request.headers.set);
    if (body != null) {
      request.headers.contentLength = body.length;
      request.add(body);
    }
    final response = await request.close();
    final text = await utf8.decodeStream(response);
    return _Answer(response.statusCode, text.isEmpty ? null : jsonDecode(text));
  }

  Future<_Answer> begin(String path, Map<String, Object?> start) => post(path, body: utf8.encode(jsonEncode(start)));

  Future<_Answer> part(
    String path,
    String token,
    int offset,
    List<int> bytes,
  ) => post(
    path,
    headers: {'upload-id': token, 'upload-offset': '$offset'},
    body: bytes,
  );

  Future<void> close() async {
    _client.close(force: true);
    await _server.close(force: true);
  }
}

Uint8List _file(int size) => Uint8List.fromList([for (var i = 0; i < size; i++) i * 7 % 251]);

String _tokenOf(Object? answer) => (answer! as Map)['upload'] as String;

void main() {
  late MemoryObjectStore store;
  late _Clip clip;
  late _Server server;

  setUp(() async {
    Models.register<_Note>(_Note.fromJson);
    await TestDatabase.open();
    store = MemoryObjectStore();
    await BucketCapability.openWith(store);
    await Postgres.migrate();
    clip = _Clip();
    server = await _Server.start({
      '/clips': Endpoints([clip]),
      '/other': Endpoints([_Clip()]),
      '/notes': Endpoints([_Required()]),
    });
  });

  tearDown(() async {
    await server.close();
    await BucketCapability.reset();
    await TestDatabase.close();
    Migrations.reset();
    Clock.reset();
  });

  test('takes a file in parts and answers its last part with call', () async {
    final file = _file(_part + 10);
    final answer = await server.begin('/clips', {
      'name': 'clip.mp4',
      'size': file.length,
      'data': {'caption': 'the sea'},
    });
    final started = answer.status;
    final opened = answer.body;
    expect(started, 201);
    expect(opened, containsPair('chunkSize', _part));
    expect(opened, containsPair('offset', 0));
    final token = _tokenOf(opened);

    final first = await server.part('/clips', token, 0, file.sublist(0, _part));
    expect(first.status, 200);
    expect(first.body, {'offset': _part});
    final state = await server.post('/clips', headers: {'upload-id': token});
    expect(state.body, containsPair('offset', _part));
    expect(state.body, containsPair('size', file.length));

    final last = await server.part('/clips', token, _part, file.sublist(_part));
    expect(last.status, 201);
    expect(last.body, {
      'name': 'clip.mp4',
      'size': file.length,
      'sha256': '${sha256.convert(file)}',
      'caption': 'the sea',
    });
    expect(store.openUploads, 0);
    expect(await pendingRows(), 0, reason: 'the row goes once call answers');
  });

  test(
    'answers the token of a new upload with Cache-Control: no-store',
    () async {
      final response = await Endpoints([clip]).call(
        TestRequestContext(
          path: '/clips',
          method: HttpMethod.post,
          body: jsonEncode({'name': 'a.bin', 'size': 10}),
        ).context,
      );

      expect(response.statusCode, 201);
      expect(response.headers['cache-control'], 'no-store');
    },
  );

  test('acknowledges a part sent again without storing it twice', () async {
    final file = _file(_part + 1);
    final token = _tokenOf(
      (await server.begin('/clips', {'name': 'a.bin', 'size': file.length})).body,
    );
    final part = file.sublist(0, _part);
    await server.part('/clips', token, 0, part);

    final again = await server.part('/clips', token, 0, part);
    expect(again.status, 200);
    expect(again.body, {'offset': _part});
  });

  test(
    'refuses a part after a gap, of the wrong length or off its place',
    () async {
      final file = _file(2 * _part);
      final token = _tokenOf(
        (await server.begin('/clips', {
          'name': 'a.bin',
          'size': file.length,
        })).body,
      );

      final gap = await server.part(
        '/clips',
        token,
        _part,
        file.sublist(_part),
      );
      final short = await server.part('/clips', token, 0, file.sublist(0, 10));
      final unread = await server.post(
        '/clips',
        headers: {'upload-id': token, 'upload-offset': 'ten'},
        body: [1],
      );

      expect(gap.status, 409);
      expect(short.status, 400);
      expect((short.body! as Map)['error'], containsPair('field', 'length'));
      expect((unread.body! as Map)['error'], containsPair('field', 'offset'));
    },
  );

  test(
    'answers 404 to an unknown token and to a token of another route',
    () async {
      final token = _tokenOf(
        (await server.begin('/clips', {'name': 'a.bin', 'size': 5})).body,
      );

      final unknown = await server.part('/clips', 'x' * 43, 0, [1, 2, 3, 4, 5]);
      final elsewhere = await server.part('/other', token, 0, [1, 2, 3, 4, 5]);

      expect(unknown.status, 404);
      expect(elsewhere.status, 404);
    },
  );

  test(
    'refuses a start nested too deep or too wide before decoding it',
    () async {
      final deep = await server.post(
        '/clips',
        body: utf8.encode(
          '{"name":"a.bin","size":1,"data":${'[' * 128}${']' * 128}}',
        ),
      );
      final wide = await server.begin('/clips', {
        'name': 'a.bin',
        'size': 1,
        'data': {for (var i = 0; i < 1001; i++) 'k$i': i},
      });

      expect(deep.status, 400);
      expect(
        (deep.body! as Map)['error'],
        containsPair('message', contains('nests deeper')),
      );
      expect(wide.status, 400);
      expect(
        (wide.body! as Map)['error'],
        containsPair('message', contains('1000')),
      );
      expect(await pendingRows(), 0);
    },
  );

  test('hands a route only a name and a size the kit accepts', () async {
    final tooLarge = await server.begin('/clips', {
      'name': 'large.bin',
      'size': 2 * _part + 1,
    });
    final empty = await server.begin('/clips', {
      'name': 'empty.bin',
      'size': 0,
    });
    final traversal = await server.begin('/clips', {
      'name': '../outside.bin',
      'size': 1,
    });

    expect([tooLarge.status, empty.status, traversal.status], [413, 400, 400]);
    expect(clip.startsSeen, isEmpty, reason: 'the route saw a refused start');
  });

  test('refuses a start the kit or the route turns down', () async {
    final large = await server.begin('/clips', {
      'name': 'a.bin',
      'size': 2 * _part + 1,
    });
    final empty = await server.begin('/clips', {'name': 'a.bin', 'size': 0});
    final program = await server.begin('/clips', {'name': 'a.exe', 'size': 1});
    final nameless = await server.begin('/clips', {'size': 1});
    final missing = await server.begin('/notes', {'name': 'a.txt', 'size': 1});
    final mistyped = await server.begin('/notes', {
      'name': 'a.txt',
      'size': 1,
      'data': {'caption': 3},
    });

    expect(large.status, 413);
    expect(empty.status, 400);
    expect(
      (program.body! as Map)['error'],
      containsPair('message', 'No programs.'),
    );
    expect((nameless.body! as Map)['error'], containsPair('field', 'name'));
    expect((missing.body! as Map)['error'], containsPair('field', 'data'));
    expect((mistyped.body! as Map)['error'], containsPair('field', 'data'));
    expect(await pendingRows(), 0);
  });

  test(
    'keeps the file after a 500 so that the last part runs call again',
    () async {
      clip.failOnce = true;
      final file = _file(20);
      final token = _tokenOf(
        (await server.begin('/clips', {
          'name': 'a.bin',
          'size': file.length,
        })).body,
      );

      final failed = await server.part('/clips', token, 0, file);
      final again = await server.part('/clips', token, 0, file);

      expect(failed.status, 500);
      expect(again.status, 201);
      expect(clip.calls, 2);
      expect(await pendingRows(), 0);
    },
  );

  test('abandons an upload its client cancels', () async {
    final file = _file(_part + 1);
    final token = _tokenOf(
      (await server.begin('/clips', {'name': 'a.bin', 'size': file.length})).body,
    );
    await server.part('/clips', token, 0, file.sublist(0, _part));

    final cancelled = await server.post(
      '/clips',
      headers: {'upload-id': token, 'upload-cancel': 'true'},
    );
    final after = await server.post('/clips', headers: {'upload-id': token});

    expect(cancelled.status, 204);
    expect(after.status, 404);
    expect(store.openUploads, 0);
  });

  test(
    'sweeps an upload no part reached for a day at the next start',
    () async {
      final started = DateTime.now().toUtc();
      Clock.use(() => started);
      await server.begin('/clips', {'name': 'old.bin', 'size': 10});
      expect(store.openUploads, 1);

      Clock.use(() => started.add(const Duration(days: 1, minutes: 1)));
      await server.begin('/clips', {'name': 'new.bin', 'size': 10});

      expect(store.openUploads, 1);
      expect(await pendingRows(), 1);
    },
  );

  test('refuses a route whose largest file the store cannot take', () {
    expect(() => Endpoints([_Huge()]), throwsArgumentError);
  });
}

final class _Huge extends Upload<void> {
  @override
  int get maxFileBytes => 81 << 30;

  @override
  Result call(UploadContext<void> context) => const Ok(null);
}

Future<int> pendingRows() async {
  final rows = await Postgres.unscopedSql(
    const System.trusted('upload test'),
    'SELECT count(*)::int AS n FROM __storage_uploads__',
  );
  return rows.single.get(const Column<int>('n'));
}
