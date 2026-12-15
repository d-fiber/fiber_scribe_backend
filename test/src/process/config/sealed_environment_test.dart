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

import 'package:engine/kit.dart';
import 'package:fiber_scribe_backend/src/process/config/environment.dart';
import 'package:fiber_scribe_backend/src/process/config/sealed_environment.dart';
import 'package:fiber_scribe_backend/src/types/errors/programming_error.dart';
import 'package:test/test.dart';

void main() {
  late Directory directory;
  final keys = generateSealedKeys();

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('sealed_environment_');
    addTearDown(() => directory.delete(recursive: true));
  });

  String sealed(
    String value,
    String variable, [
    String environment = 'production',
  ]) => sealValue(
    value,
    variable: variable,
    environment: environment,
    publicKey: keys.publicKey,
  );

  void writeSealed(
    Map<String, String> values, [
    String environment = 'production',
  ]) => File('${directory.path}/$sealedFileName').writeAsStringSync(
    jsonEncode({'environment': environment, 'values': values}),
  );

  Map<String, String> read(Map<String, String> variables) => sealedVariables(variables, directory: directory);

  final withKey = {'SCRIBE_PRIVATE_KEY_PRODUCTION': keys.privateKey};

  test('gives nothing without a sealed file', () {
    expect(read(withKey), isEmpty);
  });

  test('opens each value of the file with the key of its environment', () {
    writeSealed({
      'MAIL_FROM': sealed('hello@example.com', 'MAIL_FROM'),
      'PORT': sealed('9090', 'PORT'),
    });

    expect(read(withKey), {'MAIL_FROM': 'hello@example.com', 'PORT': '9090'});
  });

  test('leaves the variables absent without the key', () {
    writeSealed({'PORT': sealed('9090', 'PORT')});

    expect(read({}), isEmpty);
    expect(read({'SCRIBE_PRIVATE_KEY_PRODUCTION': '  '}), isEmpty);
  });

  test('reads nothing of a file sealed for another environment', () {
    writeSealed({'PORT': sealed('9090', 'PORT')});

    expect(
      read({
        ...withKey,
        'SCRIBE_PRIVATE_KEY_STAGING': keys.privateKey,
        'SCRIBE_ENVIRONMENT': 'staging',
      }),
      isEmpty,
    );
    expect(read({...withKey, 'SCRIBE_ENVIRONMENT': 'production'}), {
      'PORT': '9090',
    });
  });

  test('stops on a value that does not open, naming it but not its value', () {
    writeSealed({'PORT': sealed('9090', 'HTTP_PORT')});

    expect(
      () => read(withKey),
      throwsA(
        isA<ConfigurationError>().having(
          (error) => error.message,
          'message',
          allOf(
            contains('PORT'),
            contains('production'),
            contains('SCRIBE_PRIVATE_KEY_PRODUCTION'),
            isNot(contains('9090')),
          ),
        ),
      ),
    );
  });

  test('stops on a key that is not one, naming its variable', () {
    writeSealed({'PORT': sealed('9090', 'PORT')});

    expect(
      () => read({'SCRIBE_PRIVATE_KEY_PRODUCTION': 'short'}),
      throwsA(
        isA<ConfigurationError>().having(
          (error) => error.message,
          'message',
          contains('SCRIBE_PRIVATE_KEY_PRODUCTION'),
        ),
      ),
    );
  });

  test('refuses a file that is not a sealed file, naming it', () {
    File(
      '${directory.path}/$sealedFileName',
    ).writeAsStringSync('{"values": 1}');
    expect(() => read(withKey), throwsFormatException);

    File('${directory.path}/$sealedFileName').writeAsStringSync('not json');
    expect(
      () => read(withKey),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains(sealedFileName),
        ),
      ),
    );
  });

  test('puts the sealed values under those of the environment file', () {
    final environment = Environment.withFile(
      {'PORT': '8080'},
      sealed: {'PORT': '9090', 'MAIL_FROM': 'hello@example.com'},
    );

    expect(environment.get<int>('PORT'), 8080);
    expect(environment.get<String>('MAIL_FROM'), 'hello@example.com');
  });
}
