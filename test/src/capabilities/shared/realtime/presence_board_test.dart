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
import 'package:scribe/src/capabilities/shared/realtime/presence.dart';
import 'package:scribe/src/capabilities/shared/realtime/presence_board.dart';
import 'package:scribe/src/capabilities/shared/realtime/topic.dart';
import 'package:scribe/src/capabilities/shared/realtime/transport/memory_transport.dart';
import 'package:test/test.dart';

void main() {
  late MemoryTransport transport;
  late PresenceBoard board;

  setUp(() {
    transport = MemoryTransport((
      onMessage: (_, _, _) {},
      onPresence: (topicId, payload) => board.received(topicId, payload),
      onGap: () {},
    ));
    board = PresenceBoard(transport);
    addTearDown(board.close);
  });

  test('removes a presence that lapsed and tells its departure once', () async {
    final lapsed = DateTime.now()
        .subtract(const Duration(minutes: 1))
        .millisecondsSinceEpoch;
    await transport.holdPresence('room:1', {
      'ghost': '{"key":"bob","state":null,"until":$lapsed}',
    }, keep: const Duration(minutes: 1));
    final changes = <PresenceChange>[];
    board.changes('room:1').listen(changes.add);

    final members = await board.join(
      Presence(Topic('room', '1'), key: 'ana'),
      'ref-ana',
    );
    await board.join(Presence(Topic('room', '1'), key: 'cleo'), 'ref-cleo');
    await pumpEventQueue();

    expect(members.keys, ['ref-ana']);
    expect(
      [
        for (final change in changes)
          if (change is PresenceLeave) change.ref,
      ],
      ['ghost'],
    );
  });

  test('drops a change of presence of another shape', () async {
    final changes = <PresenceChange>[];
    board.changes('room:1').listen(changes.add);

    board
      ..received('room:1', '{"join":{"ref":1}}')
      ..received('room:1', 'not json')
      ..received('room:1', '{"leave":{"ref":"a","key":"ana"}}');
    await pumpEventQueue();

    expect(changes.single, isA<PresenceLeave>());
  });

  test('refuses a state over 1 KiB and a key no topic holds', () {
    expect(
      () => Presence(
        Topic('room', '1'),
        key: 'ana',
        state: 'x' * Presence.maxStateBytes,
      ),
      throwsArgumentError,
    );
    expect(
      () => Presence(Topic('room', '1'), key: 'ana smith'),
      throwsArgumentError,
    );
  });
}
