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

import 'package:fiber_scribe_backend/capabilities.dart';
import 'package:test/test.dart';

void main() {
  test('renders its arguments in the order of its parameters', () {
    final parent = KeyTemplate.parse('users/{userId}');
    final template = KeyTemplate.parse(
      'documents/{documentId}/contract',
      parent: parent,
    );
    expect(template.parameters, ['userId', 'documentId']);
    expect(template.render(['42', 'a-1']), 'users/42/documents/a-1/contract');
  });

  test('names the template when the count of arguments is wrong', () {
    final template = KeyTemplate.parse('users/{userId}');
    expect(
      () => template.render([]),
      throwsA(
        isA<ArgumentError>().having(
          (e) => e.message,
          'message',
          contains('users/{userId}'),
        ),
      ),
    );
  });

  test(
    'refuses an argument that would leave its folder or read differently',
    () {
      final template = KeyTemplate.parse('users/{userId}');
      for (final argument in [
        '',
        '.',
        '..',
        'a/b',
        r'a\b',
        'a b',
        'a%2Fb',
        'é',
        '\u0000',
        'x' * 201,
      ]) {
        expect(
          () => template.render([argument]),
          throwsArgumentError,
          reason: argument,
        );
      }
      expect(template.render(['A.b_c~d-1']), 'users/A.b_c~d-1');
    },
  );

  test('refuses a template it could not address the same way everywhere', () {
    for (final source in [
      '{userId}/x',
      'Users',
      'users/{a b}',
      'users//x',
      'users/{id}/{id}',
    ]) {
      expect(
        () => KeyTemplate.parse(source),
        throwsArgumentError,
        reason: source,
      );
    }
    expect(
      () => KeyTemplate.parse(
        'docs/{userId}',
        parent: KeyTemplate.parse('users/{userId}'),
      ),
      throwsArgumentError,
    );
  });

  test('gives the folder of the first parameters it is given', () {
    final template = KeyTemplate.parse('users/{userId}/documents/{documentId}');
    expect(template.prefix([]), 'users/');
    expect(template.prefix(['42']), 'users/42/documents/');
  });

  test('refuses a folder of as many arguments as the key, or a bad one', () {
    final template = KeyTemplate.parse('users/{userId}/avatar');
    expect(() => template.prefix(['42']), throwsArgumentError);
    expect(
      () => KeyTemplate.parse('users/{userId}/{id}').prefix(['..']),
      throwsArgumentError,
    );
  });
}
