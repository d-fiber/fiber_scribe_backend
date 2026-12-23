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

import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:fiber_scribe_backend/src/http/runtime.dart' show refusedSocketOpenings;
import 'package:fiber_scribe_services/backend.dart';
import 'package:test/test.dart';

import '../../../support/clients.dart';

final class _TodoLive extends Subscription {
  @override
  Duration get heartbeat => const Duration(milliseconds: 100);

  @override
  List<Topic> send(SendContext context) {
    final id = context.param('id');
    if (id == 'secret') throw const Refusal.denied('Not yours.');
    if (id == 'wordy') throw Refusal.denied('é' * 100);
    if (id == 'broken') throw StateError('bug');
    return [Topic('todo', id), Topic('todos')];
  }
}

final _shouts = RealtimeClientBuilder<Map<String, Object?>>('todos');

final class _Chat extends Subscription {
  @override
  Future<Object?> receive(ReceiveContext<Object?> context) async {
    return switch (context.message) {
      {'say': final String text} => {'heard': text},
      {'shout': final String text} => _shouts.publish({'shouted': text}).then((_) => null),
      {'quiet': true} => null,
      {'refuse': true} => throw const Refusal.conflict('Taken.'),
      {'throw': true} => throw const Refusal.invalid('Bad.', field: 'throw'),
      _ => throw StateError('bug'),
    };
  }
}

final class _Private extends Subscription {
  @override
  AllowedCaller get caller => AllowedCaller.authenticated;

  @override
  Object? receive(ReceiveContext<Object?> context) => context.message;
}

final class _Counter extends Subscription {
  @override
  int receive(ReceiveContext<int> context) => context.message + 1;
}

String get _valkeyUrl => Platform.environment['VALKEY_TEST_URL'] ?? (throw StateError('VALKEY_TEST_URL is not set'));

final class _Slow extends Subscription {
  @override
  Future<Object?> receive(ReceiveContext<Object?> context) async {
    await Future<void>.delayed(const Duration(milliseconds: 200));
    return context.message;
  }
}

final class _Roomy extends Subscription {
  @override
  int get maxMessageBytes => 128 * 1024;

  @override
  int receive(ReceiveContext<String> context) => context.message.length;
}

final class _Crowd extends Subscription {
  @override
  List<Topic> send(SendContext context) => [
    for (var i = 0; i <= Subscription.maxTopics; i++) Topic('todo', '$i'),
  ];
}

final class _KeptLive extends Subscription {
  @override
  List<Topic> send(SendContext context) => [Topic('kept-live')];
}

final class _RoomLive extends Subscription {
  @override
  Presence? presence(SendContext context) => Presence(
    Topic('room', '1'),
    key: context.request.url.queryParameters['who']!,
    state: {'name': context.request.url.queryParameters['who']},
    tracks: true,
  );
}

final class _Guarded extends Subscription {
  @override
  List<String> get allowedOrigins => ['https://app.test'];

  @override
  Object? receive(ReceiveContext<Object?> context) => context.message;
}

Future<HttpServer> _serve(RealtimeBus hub) {
  RealtimeBus.current = hub;
  final router = RouteTable([
    ScribeRoute('/todos/<id>/live', Endpoints([_TodoLive()])),
    ScribeRoute('/slow', Endpoints([_Slow()])),
    ScribeRoute('/crowd', Endpoints([_Crowd()])),
    ScribeRoute('/kept/live', Endpoints([_KeptLive()])),
    ScribeRoute('/room', Endpoints([_RoomLive()])),
    ScribeRoute(
      '/roomy',
      Endpoints([
        Subscription.typed(_Roomy(), (route) => route.receive),
      ]),
    ),
    ScribeRoute('/guarded', Endpoints([_Guarded()])),
    ScribeRoute('/chat', Endpoints([_Chat()])),
    ScribeRoute('/private', Endpoints([_Private()])),
    ScribeRoute(
      '/members/chat',
      Endpoints([_Chat()]),
      folder: '/members',
      middleware: [
        refusedSocketOpenings(),
        bearerAuthentication<String>(
          authenticator: (context, token) async => token == 'good' ? 'ada' : null,
        ),
      ],
    ),
    ScribeRoute(
      '/count',
      Endpoints([
        Subscription.typed(_Counter(), (route) => route.receive),
      ]),
    ),
  ]);
  return serve(
    const Pipeline().addHandler(router.call),
    InternetAddress.loopbackIPv4,
    0,
  );
}

Future<Socket> _silentClient(HttpServer server, String path) async {
  final socket = await Socket.connect('127.0.0.1', server.port);
  socket.write(
    'GET $path HTTP/1.1\r\n'
    'Host: 127.0.0.1:${server.port}\r\n'
    'Upgrade: websocket\r\n'
    'Connection: Upgrade\r\n'
    'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n'
    'Sec-WebSocket-Version: 13\r\n\r\n',
  );
  return socket;
}

Future<HttpClientResponse> _get(HttpServer server, String path) async {
  final client = HttpClient();
  addTearDown(() => client.close(force: true));
  final request = await client.get('127.0.0.1', server.port, path);
  return request.close();
}

/// A socket opened on a realtime route and the frames it reads, decoded,
/// its `open` frame already read.
final class _Connected {
  const _Connected(this.socket, {required this.frames});

  final WebSocket socket;

  final StreamIterator<Object?> frames;
}

Future<_Connected> _connect(
  HttpServer server,
  String path,
) async {
  final socket = await WebSocket.connect('ws://127.0.0.1:${server.port}$path');
  addTearDown(socket.close);
  final frames = StreamIterator(socket.map((frame) => jsonDecode('$frame')));
  expect(await _next(frames), {'type': 'open'});
  return _Connected(socket, frames: frames);
}

Future<Object?> _next(StreamIterator<Object?> frames) async {
  expect(await frames.moveNext(), isTrue, reason: 'the socket closed');
  return frames.current;
}

void main() {
  group('Topic', () {
    test('joins its name and key into its id', () {
      expect(Topic('todo', '7').id, 'todo:7');
      expect(Topic('todos').id, 'todos');
      expect(Topic('todo', '7'), Topic('todo', '7'));
    });

    test('refuses a name or a key outside its form', () {
      expect(() => Topic('Todo'), throwsArgumentError);
      expect(() => Topic('to:do'), throwsArgumentError);
      expect(() => Topic('todo', 'a b'), throwsArgumentError);
      expect(() => Topic('todo', 'x' * 129), throwsArgumentError);
    });
  });

  group('RealtimeClient', () {
    setUp(RealtimeCapability.useMemory);

    test('names its topics after the family and a key', () {
      final todo = RealtimeClientBuilder<int>('todo');

      expect(todo.topic().id, 'todo');
      expect(todo.topic('7').id, 'todo:7');
      expect(() => RealtimeClientBuilder<int>('Todo:7'), throwsArgumentError);
    });

    test('delivers what it publishes to the followers of its topic', () async {
      final todo = RealtimeClientBuilder<Map<String, Object?>>('todo');
      final seven = todo.events('7').first;
      final whole = todo.events().first;

      await todo.publish({'done': true}, key: '7');
      await todo.publish({'all': true});

      expect((await seven).data, '{"done":true}');
      expect((await whole).data, '{"all":true}');
    });
  });

  group('RealtimeBus.memory', () {
    test('hands each event to the listeners of its topic only', () async {
      final hub = RealtimeBus.memory();
      addTearDown(hub.close);
      final seven = <String>[];
      final eight = <String>[];
      final subscription = hub
          .listen([Topic('todo', '7')])
          .listen((event) => seven.add('${event.topicId} ${event.data}'));
      hub.listen([Topic('todo', '8')]).listen((event) => eight.add(event.data));

      await hub.publish(Topic('todo', '7'), {'done': true});
      await Future<void>.delayed(Duration.zero);
      await subscription.cancel();
      await hub.publish(Topic('todo', '7'), {'done': false});
      await Future<void>.delayed(Duration.zero);

      expect(seven, ['todo:7 {"done":true}']);
      expect(eight, isEmpty);
    });

    test(
      'says which family is followed, and ends its followers alone',
      () async {
        final hub = RealtimeBus.memory();
        addTearDown(hub.close);
        var todoEnded = false;
        var chatEnded = false;
        hub.listen([Topic('todo', '7')]).listen((_) {}, onDone: () => todoEnded = true);
        hub.listen([Topic('chat')]).listen((_) {}, onDone: () => chatEnded = true);
        await pumpEventQueue();

        expect(hub.follows('todo'), isTrue);
        expect(hub.follows('to'), isFalse);
        hub.endFollowersOf('todo');
        await pumpEventQueue();

        expect(todoEnded, isTrue);
        expect(chatEnded, isFalse);
        expect(hub.follows('todo'), isFalse);
        expect(hub.follows('chat'), isTrue);
      },
    );

    test(
      'replays the events a family kept after a place, and says when it cannot',
      () async {
        final hub = RealtimeBus.memory();
        addTearDown(hub.close);
        RealtimeBus.keepFor('kept-memory', const Duration(minutes: 1));
        final ids = <String>[];
        hub.listen([Topic('kept-memory')]).listen((event) => ids.add(event.id!));

        for (var number = 1; number <= 3; number++) {
          await hub.publish(Topic('kept-memory'), number);
        }
        await pumpEventQueue();
        final replay = await hub.replay('kept-memory', ids.first);

        expect(replay.isComplete, isTrue);
        expect([for (final event in replay.events) event.data], ['2', '3']);
        expect(
          (await hub.replay('kept-memory', '1-0')).isComplete,
          isFalse,
          reason: 'a place older than the family keeps',
        );
        expect((await hub.replay('never-kept', ids.first)).isComplete, isFalse);
        await hub.markGap('kept-memory');
        expect(
          (await hub.replay('kept-memory', ids.first)).isComplete,
          isFalse,
          reason: 'a gap was marked since',
        );
        expect((await hub.replay('kept-memory', ids.last)).isComplete, isFalse);
      },
    );

    test('refuses an event over 64 KiB once encoded', () {
      final hub = RealtimeBus.memory();
      addTearDown(hub.close);

      expect(
        () => hub.publish(Topic('todos'), 'x' * RealtimeCapability.maxEventBytes),
        throwsArgumentError,
      );
    });
  });

  group(
    'Subscription',
    () {
      late RealtimeBus hub;
      late HttpServer server;

      setUp(() async {
        hub = RealtimeBus.memory();
        server = await _serve(hub);
        addTearDown(() async {
          await server.close(force: true);
          await hub.close();
        });
      });

      test('sends the events of the topics send chose', () async {
        final connected = await _connect(server, '/todos/7/live');
        final frames = connected.frames;
        while (hub.followedTopics < 2) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }

        await hub.publish(Topic('todo', '8'), 'other');
        await hub.publish(Topic('todo', '7'), {'id': 7, 'done': true});
        await hub.publish(Topic('todos'), 'list changed');

        expect(await _next(frames), {
          'type': 'event',
          'topic': 'todo:7',
          'data': {'id': 7, 'done': true},
        });
        expect(await _next(frames), {
          'type': 'event',
          'topic': 'todos',
          'data': 'list changed',
        });
      });

      test(
        'opens once the family of its topics is ready to send its events',
        () async {
          final ready = Completer<void>();
          RealtimeBus.prepareWith('todos', () => ready.future);
          addTearDown(() => RealtimeBus.prepareWith('todos', () async {}));
          var opened = false;
          final connecting = _connect(server, '/todos/7/live').then((socket) {
            opened = true;
            return socket;
          });
          await Future<void>.delayed(const Duration(milliseconds: 100));

          expect(opened, isFalse, reason: 'the family is not ready yet');
          ready.complete();
          await connecting;
        },
      );

      test(
        'refuses with a 503 before opening when its topics cannot be followed',
        () async {
          RealtimeBus.prepareWith(
            'todos',
            () async => throw StateError('database down'),
          );
          addTearDown(() => RealtimeBus.prepareWith('todos', () async {}));

          final response = await _get(server, '/todos/7/live');

          expect(response.statusCode, 503);
          await response.drain<void>();
        },
      );

      test(
        'sends an event of a family with a view as its view shows it, in order',
        () async {
          RealtimeBus.viewWith('todo', (event, caller, topic) async {
            await Future<void>.delayed(
              Duration(milliseconds: event.data == '1' ? 50 : 0),
            );
            return event.data == '2' ? null : RealtimeEvent(event.topicId, '"${event.data} for $caller"');
          });
          addTearDown(
            () => RealtimeBus.viewWith('todo', (event, _, _) async => event),
          );
          final connected = await _connect(server, '/todos/7/live');
          final frames = connected.frames;
          while (hub.followedTopics < 2) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }

          for (final data in [1, 2, 3]) {
            await hub.publish(Topic('todo', '7'), data);
          }

          final caller = '${Caller.anonymous}';
          expect(await _next(frames), {
            'type': 'event',
            'topic': 'todo:7',
            'data': '1 for $caller',
          });
          expect(await _next(frames), {
            'type': 'event',
            'topic': 'todo:7',
            'data': '3 for $caller',
          });
        },
      );

      test('closes with 4503 a socket whose view fails', () async {
        RealtimeBus.viewWith(
          'todo',
          (event, caller, topic) async => throw StateError('database down'),
        );
        addTearDown(
          () => RealtimeBus.viewWith('todo', (event, _, _) async => event),
        );
        final connected = await _connect(server, '/todos/7/live');
        final socket = connected.socket;
        final frames = connected.frames;
        while (hub.followedTopics < 2) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }

        await hub.publish(Topic('todo', '7'), 1);
        while (await frames.moveNext()) {}

        expect(socket.closeCode, Subscription.goingAwayCode);
      });

      test(
        'replays to a socket the events it missed, then the new ones, each once',
        () async {
          RealtimeBus.keepFor('kept-live', const Duration(minutes: 1));
          final firstConnection = await _connect(server, '/kept/live');
          final first = firstConnection.socket;
          final frames = firstConnection.frames;
          while (hub.followedTopics < 1) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
          await hub.publish(Topic('kept-live'), 1);
          final id = (await _next(frames))! as Map<String, Object?>;
          await first.close();
          while (hub.followedTopics > 0) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
          await hub.publish(Topic('kept-live'), 2);
          await hub.publish(Topic('kept-live'), 3);

          final againConnection = await _connect(
            server,
            '/kept/live?since=kept-live:${id['id']}',
          );
          final again = againConnection.frames;
          final replayed = [
            for (var count = 0; count < 2; count++) ((await _next(again))! as Map<String, Object?>)['data'],
          ];
          await hub.publish(Topic('kept-live'), 4);

          expect(replayed, [2, 3]);
          expect(((await _next(again))! as Map<String, Object?>)['data'], 4);
        },
      );

      test('sends a gap to a socket whose missed events are gone', () async {
        RealtimeBus.keepFor('kept-live', const Duration(minutes: 1));
        final connected = await _connect(
          server,
          '/kept/live?since=kept-live:1-0',
        );
        final frames = connected.frames;

        expect(await _next(frames), {'type': 'gap', 'family': 'kept-live'});
      });

      test(
        'sends a gap, then the new events, for a place past 64 bits',
        () async {
          RealtimeBus.keepFor('kept-live', const Duration(minutes: 1));
          final connected = await _connect(
            server,
            '/kept/live?since=kept-live:99999999999999999999-0',
          );
          final frames = connected.frames;

          expect(await _next(frames), {'type': 'gap', 'family': 'kept-live'});
          await hub.publish(Topic('kept-live'), 5);
          expect(
            ((await _next(frames))! as Map<String, Object?>)['data'],
            5,
            reason: 'the events after a forged place still reach the socket',
          );
        },
      );

      test(
        'lists who is on the topic, then tells each arrival and departure',
        () async {
          final anaConnection = await _connect(server, '/room?who=ana');
          final ana = anaConnection.frames;
          expect(await _next(ana), {
            'type': 'presence',
            'topic': 'room:1',
            'state': {
              'ana': [
                {
                  'ref': isA<String>(),
                  'state': {'name': 'ana'},
                },
              ],
            },
          });

          final bobConnection = await _connect(server, '/room?who=bob');
          final bob = bobConnection.socket;
          final bobFrames = bobConnection.frames;
          final arrival = (await _next(ana))! as Map<String, Object?>;
          final listed = (await _next(bobFrames))! as Map<String, Object?>;
          await bob.close();
          final departure = (await _next(ana))! as Map<String, Object?>;
          final bobRef = switch (arrival['joins']) {
            {'bob': [{'ref': final String ref}]} => ref,
            _ => fail('no reference for bob'),
          };

          expect(arrival['joins'], {
            'bob': [
              {
                'ref': isA<String>(),
                'state': {'name': 'bob'},
              },
            ],
          });
          expect((listed['state']! as Map<String, Object?>).keys, {
            'ana',
            'bob',
          });
          expect(departure['joins'], isEmpty);
          expect(departure['leaves'], {
            'bob': [
              {'ref': bobRef},
            ],
          });
        },
      );

      test(
        'replaces the state a client tracks, and refuses one too large',
        () async {
          final anaConnection = await _connect(server, '/room?who=ana');
          final anaSocket = anaConnection.socket;
          final ana = anaConnection.frames;
          await _next(ana);
          final bobConnection = await _connect(server, '/room?who=bob');
          final bob = bobConnection.frames;
          await _next(ana);
          await _next(bob);

          anaSocket.add(
            jsonEncode({
              'type': 'track',
              'state': {'typing': true},
            }),
          );
          final tracked = (await _next(bob))! as Map<String, Object?>;
          anaSocket.add(
            jsonEncode({
              'type': 'track',
              'state': 'x' * Presence.maxStateBytes,
            }),
          );

          expect(tracked['joins'], {
            'ana': [
              {
                'ref': isA<String>(),
                'state': {'typing': true},
              },
            ],
          });
          expect(await _next(ana), {
            'type': 'presence',
            'topic': 'room:1',
            'joins': {
              'ana': [
                {
                  'ref': isA<String>(),
                  'state': {'typing': true},
                },
              ],
            },
            'leaves': <String, Object?>{},
          });
          expect(
            ((await _next(ana))! as Map<String, Object?>)['type'],
            'error',
          );
        },
      );

      test('refuses before opening when send fails', () async {
        final response = await _get(server, '/todos/secret/live');

        expect(response.statusCode, 403);
        expect(jsonDecode(await utf8.decodeStream(response)), {
          'error': {'kind': 'denied', 'message': 'Not yours.'},
        });
        final socket = await WebSocket.connect(
          'ws://127.0.0.1:${server.port}/todos/secret/live',
        );
        expect(await socket.toList(), isEmpty);
        expect(socket.closeCode, 4403);
        expect(socket.closeReason, 'Not yours.');
      });

      test('cuts a long refusal to the 123 bytes of a close frame, never '
          'inside a character', () async {
        final socket = await WebSocket.connect(
          'ws://127.0.0.1:${server.port}/todos/wordy/live',
        );

        expect(await socket.toList(), isEmpty);
        expect(socket.closeCode, 4403);
        expect(socket.closeReason, 'é' * 61);
      });

      test(
        'agrees on scribe alone, never the token offered beside it',
        () async {
          final socket = await WebSocket.connect(
            'ws://127.0.0.1:${server.port}/chat',
            protocols: ['scribe', 'bearer.abc'],
          );
          addTearDown(socket.close);

          expect(socket.protocol, 'scribe');
        },
      );

      test(
        'closes with 4401 an upgrade a middleware refuses, opens with a token',
        () async {
          final refused = await WebSocket.connect(
            'ws://127.0.0.1:${server.port}/members/chat',
          );
          expect(await refused.toList(), isEmpty);
          expect(refused.closeCode, 4401);

          final socket = await WebSocket.connect(
            'ws://127.0.0.1:${server.port}/members/chat',
            protocols: ['scribe', 'bearer.good'],
          );
          addTearDown(socket.close);
          expect(jsonDecode('${await socket.first}'), {'type': 'open'});
        },
      );

      test('closes with 4401 an upgrade its caller check refuses', () async {
        final socket = await WebSocket.connect(
          'ws://127.0.0.1:${server.port}/private',
        );

        expect(await socket.toList(), isEmpty);
        expect(socket.closeCode, 4401);
        expect(socket.closeReason, startsWith('This route allows'));
      });

      test('fails with a 500 when send throws something else', () async {
        final response = await _get(server, '/todos/broken/live');
        await response.drain<void>();

        expect(response.statusCode, 500);
      });

      test('answers each message with one reply or error, in order', () async {
        final connected = await _connect(server, '/chat');
        final socket = connected.socket;
        final frames = connected.frames;

        socket
          ..add('{"say":"hi"}')
          ..add('{"quiet":true}')
          ..add('{"refuse":true}')
          ..add('{"throw":true}')
          ..add('not json')
          ..add('{"say":"still open"}');

        expect(await _next(frames), {
          'type': 'reply',
          'data': {'heard': 'hi'},
        });
        expect(await _next(frames), {'type': 'reply', 'data': null});
        expect(await _next(frames), {
          'type': 'error',
          'error': {'kind': 'conflict', 'message': 'Taken.'},
        });
        expect(await _next(frames), {
          'type': 'error',
          'error': {'kind': 'invalid', 'message': 'Bad.', 'field': 'throw'},
        });
        expect(
          await _next(frames),
          containsPair('error', containsPair('kind', 'invalid')),
        );
        expect(await _next(frames), {
          'type': 'reply',
          'data': {'heard': 'still open'},
        });
      });

      test('publishes from receive on a RealtimeClient family', () async {
        final events = hub.listen([Topic('todos')]);
        final connected = await _connect(server, '/chat');

        connected.socket.add('{"shout":"hello"}');

        final event = await events.first;
        expect(event.topicId, 'todos');
        expect(event.data, '{"shouted":"hello"}');
      });

      test('decodes each message as the type receive names', () async {
        final connected = await _connect(server, '/count');
        final socket = connected.socket;
        final frames = connected.frames;

        socket
          ..add('41')
          ..add('"forty"')
          ..add('1');

        expect(await _next(frames), {'type': 'reply', 'data': 42});
        expect(await _next(frames), {
          'type': 'error',
          'error': {
            'kind': 'invalid',
            'message': 'Expected a value of type int.',
          },
        });
        expect(await _next(frames), {'type': 'reply', 'data': 2});
      });

      test('closes with 4500 when receive fails otherwise', () async {
        final connected = await _connect(server, '/chat');
        final socket = connected.socket;
        final frames = connected.frames;

        socket.add('{"other":1}');

        expect(await frames.moveNext(), isFalse);
        expect(socket.closeCode, Subscription.internalErrorCode);
      });

      test('refuses messages on a route that only sends', () async {
        final connected = await _connect(server, '/todos/7/live');
        final socket = connected.socket;
        final frames = connected.frames;

        socket.add('{"say":"hi"}');

        expect(await _next(frames), {
          'type': 'error',
          'error': {
            'kind': 'invalid',
            'message': 'This route takes no message.',
          },
        });
      });

      test('closes with 4429 a client that sends too far ahead', () async {
        final connected = await _connect(server, '/slow');
        final socket = connected.socket;
        final frames = connected.frames;

        for (var i = 0; i <= Subscription.maxPendingMessages + 1; i++) {
          socket.add('$i');
        }
        while (await frames.moveNext()) {}

        expect(socket.closeCode, Subscription.tooManyMessagesCode);
      });

      test('closes with 1009 a message past maxMessageBytes', () async {
        final connected = await _connect(server, '/chat');
        final socket = connected.socket;
        final frames = connected.frames;

        socket.add(jsonEncode({'say': 'x' * (70 * 1024)}));
        while (await frames.moveNext()) {}

        expect(socket.closeCode, 1009);
      });

      test('takes a larger message on a route that raises the bound', () async {
        final connected = await _connect(server, '/roomy');
        final socket = connected.socket;
        final frames = connected.frames;

        socket.add(jsonEncode('x' * (100 * 1024)));

        expect(await _next(frames), {'type': 'reply', 'data': 100 * 1024});
      });

      test('closes its sockets with 4503 when the bus closes', () async {
        final connected = await _connect(server, '/todos/7/live');
        final socket = connected.socket;
        final frames = connected.frames;
        while (hub.followedTopics < 2) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }

        await hub.close();
        while (await frames.moveNext()) {}

        expect(socket.closeCode, Subscription.goingAwayCode);
      });

      test('refuses before opening a socket of too many topics', () async {
        final response = await _get(server, '/crowd');
        await response.drain<void>();

        expect(response.statusCode, 400);
      });

      test('refuses a page of an origin it does not allow', () async {
        final url = 'ws://127.0.0.1:${server.port}/guarded';

        await expectLater(
          WebSocket.connect(url, headers: {'origin': 'https://evil.test'}),
          throwsA(isA<WebSocketException>()),
        );
        final allowed = await WebSocket.connect(
          url,
          headers: {'origin': 'https://app.test'},
        );
        await allowed.close();
      });

      test('drops an answer still running when the client left', () async {
        final socket = (await _connect(server, '/slow')).socket..add('"late"');
        await socket.close();
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });

      test('drops a client that stops answering its pings', () async {
        final socket = await _silentClient(server, '/todos/7/live');
        final closed = Completer<void>();
        socket.listen((_) {}, onDone: closed.complete);
        while (hub.followedTopics < 2) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }

        await closed.future.timeout(const Duration(seconds: 5));
        socket.destroy();
        final deadline = DateTime.now().add(const Duration(seconds: 2));
        while (hub.followedTopics > 0 && DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }

        expect(hub.followedTopics, 0);
      });

      test('stops following its topics when the client leaves', () async {
        final connected = await _connect(server, '/todos/7/live');
        final socket = connected.socket;
        while (hub.followedTopics < 2) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }

        await socket.close();
        final deadline = DateTime.now().add(const Duration(seconds: 5));
        while (hub.followedTopics > 0 && DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }

        expect(hub.followedTopics, 0);
      });
    },
  );

  group('RealtimeBus over Valkey', () {
    Future<RealtimeBus> over(String url) async {
      final client = ValkeyClient(ValkeyUrl.parse(url));
      addTearDown(client.close);
      final hub = RealtimeBus.over(client);
      addTearDown(hub.close);
      return hub;
    }

    test('carries an event from one instance to the other', () async {
      final publisher = await over(_valkeyUrl);
      final listener = await over(_valkeyUrl);
      await listener.ready;
      final received = Completer<RealtimeEvent>();
      listener.listen([Topic('todo', '42')]).listen(received.complete);

      await publisher.publish(Topic('todo', '42'), {'id': 42});
      final event = await received.future.timeout(const Duration(seconds: 5));

      expect(event.topicId, 'todo:42');
      expect(event.data, '{"id":42}');
    });

    test('keeps and replays the events of a family across instances', () async {
      final family = 'kept-${DateTime.now().microsecondsSinceEpoch}';
      RealtimeBus.keepFor(family, const Duration(minutes: 1));
      final publisher = await over(_valkeyUrl);
      final listener = await over(_valkeyUrl);
      await listener.ready;
      addTearDown(() async {
        final client = ValkeyClient(ValkeyUrl.parse(_valkeyUrl));
        final url = client.url;
        await client.command([
          'DEL',
          '${url.prefix}scribe:realtime:${url.database}:kept:$family',
        ]);
        await client.close();
      });
      final received = <RealtimeEvent>[];
      final both = Completer<void>();
      listener.listen([Topic(family)]).listen((event) {
        received.add(event);
        if (received.length == 2) both.complete();
      });

      await publisher.publish(Topic(family), 1);
      await publisher.publish(Topic(family), 2);
      await both.future.timeout(const Duration(seconds: 5));
      final replay = await listener.replay(family, received.first.id!);

      expect([for (final event in received) event.data], ['1', '2']);
      expect([for (final event in received) event.id], everyElement(isNotNull));
      expect(replay.isComplete, isTrue);
      expect([for (final event in replay.events) event.data], ['2']);
      await publisher.markGap(family);
      expect(
        (await listener.replay(family, received.first.id!)).isComplete,
        isFalse,
      );
    });

    test('tells the presence of one instance to the other', () async {
      final topic = Topic('room', '${DateTime.now().microsecondsSinceEpoch}');
      final first = await over(_valkeyUrl);
      final second = await over(_valkeyUrl);
      await second.ready;
      final arrived = second.presence.changes(topic.id).first;

      final members = await first.presence.join(
        Presence(topic, key: 'ana', state: const {'name': 'Ana'}),
        'ref-ana',
      );
      final change = await arrived.timeout(const Duration(seconds: 5));
      final leaving = second.presence.changes(topic.id).first;
      await first.presence.leave('ref-ana');

      expect(members.keys, ['ref-ana']);
      expect(
        (change as PresenceJoin).key,
        'ana',
      );
      expect(change.state, '{"name":"Ana"}');
      expect(
        await leaving.timeout(const Duration(seconds: 5)),
        isA<PresenceLeave>(),
      );
    });

    test('keeps the events of one database from the other databases', () async {
      final url = Uri.parse(_valkeyUrl);
      final database = ValkeyUrl.parse(_valkeyUrl).database;
      final elsewhere = url.replace(path: '/${(database + 1) % 16}');
      final publisher = await over(_valkeyUrl);
      final neighbour = await over(_valkeyUrl);
      final stranger = await over('$elsewhere');
      await Future.wait([neighbour.ready, stranger.ready]);
      final delivered = Completer<void>();
      final leaked = <RealtimeEvent>[];
      neighbour.listen([Topic('todo', '7')]).listen((_) => delivered.complete());
      stranger.listen([Topic('todo', '7')]).listen(leaked.add);

      await publisher.publish(Topic('todo', '7'), {'secret': true});
      await delivered.future.timeout(const Duration(seconds: 5));
      await Future<void>.delayed(const Duration(milliseconds: 200));

      expect(
        leaked,
        isEmpty,
        reason: 'an instance on database ${(database + 1) % 16} received it',
      );
    });

    test('keeps the events of one prefix from another on one database', () async {
      String prefixed(String prefix) {
        final url = Uri.parse(_valkeyUrl);
        return '${url.replace(queryParameters: {...url.queryParameters, 'prefix': prefix})}';
      }

      final publisher = await over(prefixed('staging-'));
      final colleague = await over(prefixed('staging-'));
      final production = await over(prefixed('production-'));
      final unprefixed = await over(_valkeyUrl);
      await Future.wait([colleague.ready, production.ready, unprefixed.ready]);
      final delivered = Completer<void>();
      final leaked = <RealtimeEvent>[];
      colleague.listen([Topic('todo', '8')]).listen((_) => delivered.complete());
      production.listen([Topic('todo', '8')]).listen(leaked.add);
      unprefixed.listen([Topic('todo', '8')]).listen(leaked.add);

      await publisher.publish(Topic('todo', '8'), {'secret': true});
      await delivered.future.timeout(const Duration(seconds: 5));
      await Future<void>.delayed(const Duration(milliseconds: 200));

      expect(leaked, isEmpty, reason: 'another prefix received the event');
    });

    test('drops a payload on its channel that is not JSON', () async {
      final hub = await over(_valkeyUrl);
      await hub.ready;
      final received = <String>[];
      hub.listen([Topic('todo', '9')]).listen((e) => received.add(e.frame));
      final admin = ValkeyClient(ValkeyUrl.parse(_valkeyUrl));
      addTearDown(admin.close);
      final channel = 'scribe:realtime:${ValkeyUrl.parse(_valkeyUrl).database}:todo:9';

      await admin.command(['PUBLISH', channel, '1,"type":"error"']);
      await admin.command(['PUBLISH', channel, '{"done":true}']);
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (received.isEmpty && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));

      expect(received, [
        '{"type":"event","topic":"todo:9","data":{"done":true}}',
      ], reason: 'a payload that is not JSON reached a frame');
    });

    test('ends its streams and subscribes again when Valkey cuts it', () async {
      final hub = await over(_valkeyUrl);
      await hub.ready;
      final before = Completer<void>();
      hub.listen([Topic('todo', '43')]).listen(null, onDone: before.complete);
      final admin = ValkeyClient(ValkeyUrl.parse(_valkeyUrl));
      addTearDown(admin.close);

      expect(
        await admin.command(['CLIENT', 'KILL', 'TYPE', 'pubsub']),
        greaterThanOrEqualTo(1),
      );
      await before.future.timeout(const Duration(seconds: 5));
      final received = <String>[];
      hub.listen([Topic('todo', '43')]).listen((e) => received.add(e.data));
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (received.isEmpty && DateTime.now().isBefore(deadline)) {
        await hub.publish(Topic('todo', '43'), 'again');
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }

      expect(received, isNotEmpty, reason: 'no event after the cut');
      expect(received.first, '"again"');
    });

    test(
      'closes its sockets with 4503 when the subscription broke',
      () async {
        final hub = await over(_valkeyUrl);
        await hub.ready;
        final server = await _serve(hub);
        addTearDown(() => server.close(force: true));
        final connected = await _connect(server, '/todos/7/live');
        final socket = connected.socket;
        final frames = connected.frames;
        while (hub.followedTopics < 2) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        final admin = ValkeyClient(ValkeyUrl.parse(_valkeyUrl));
        addTearDown(admin.close);

        await admin.command(['CLIENT', 'KILL', 'TYPE', 'pubsub']);
        await Future.doWhile(
          frames.moveNext,
        ).timeout(const Duration(seconds: 5));

        expect(socket.closeCode, Subscription.goingAwayCode);
      },
    );

    test('is not ready when Valkey refuses the password', () async {
      final wrong = Uri.parse(_valkeyUrl).replace(userInfo: ':wrong');

      await expectLater((await over('$wrong')).ready, throwsA(isA<Refusal>()));
    });

    test('is not ready when Valkey is unreachable', () async {
      await expectLater(
        (await over('valkey://127.0.0.1:1')).ready,
        throwsA(isA<Refusal>()),
      );
    });

    test('carries a family through the client the server opened', () async {
      await Valkey.open(_valkeyUrl);
      addTearDown(Valkey.close);
      final bus = RealtimeBus.over(Valkey.client);
      addTearDown(bus.close);
      RealtimeBus.current = bus;
      await bus.ready;
      final todo = RealtimeClientBuilder<String>('todo');
      final received = Completer<RealtimeEvent>();
      todo.events('44').listen(received.complete);

      await todo.publish('shared', key: '44');

      expect(
        (await received.future.timeout(const Duration(seconds: 5))).data,
        '"shared"',
      );
    });
  });
}
