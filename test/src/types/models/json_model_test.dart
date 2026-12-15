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

import 'package:fiber_scribe_backend/types.dart';
import 'package:test/test.dart';

final class _Note extends JsonModel {
  const _Note(this.text);

  factory _Note.fromJson(Map<String, Object?> json) => _Note(json['text']! as String);

  factory _Note.shouting(Map<String, Object?> json) => _Note((json['text']! as String).toUpperCase());

  final String text;

  @override
  Map<String, Object?> toJson() => {'text': text};
}

final class _Tag extends JsonModel {
  const _Tag();

  @override
  Map<String, Object?> toJson() => const {};
}

void main() {
  group('Models', () {
    test('reads a registered model, asked as nullable or not', () {
      Models.register<_Note>(_Note.fromJson);

      expect(Models.read<_Note>({'text': 'hi'}).text, 'hi');
      expect(Models.read<_Note?>({'text': 'hi'})?.text, 'hi');
      expect(Models.has<_Note?>(), isTrue);
    });

    test('reads with the reader registered last, once it has read', () {
      Models.register<_Note>(_Note.fromJson);
      expect(Models.read<_Note>({'text': 'hi'}).text, 'hi');

      Models.register<_Note>(_Note.shouting);

      expect(Models.read<_Note>({'text': 'hi'}).text, 'HI');
      expect(Models.read<_Note?>({'text': 'hi'})?.text, 'HI');
    });

    test('refuses a type never registered, even after others were read', () {
      Models.register<_Note>(_Note.fromJson);
      Models.read<_Note>({'text': 'hi'});

      expect(
        () => Models.read<_Tag>(const <String, Object?>{}),
        throwsA(isA<UnregisteredModelError>()),
      );
    });

    test('turns a body that is not the model into a FormatException', () {
      Models.register<_Note>(_Note.fromJson);

      expect(
        () => Models.read<_Note>({'text': 42}),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            'The JSON object is not a valid _Note.',
          ),
        ),
      );
      expect(
        () => Models.read<_Note>(['text']),
        throwsA(isA<FormatException>()),
      );
    });
  });
}
