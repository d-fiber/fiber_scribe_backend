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

import 'dart:io';

import 'package:fiber_scribe_backend/capabilities.dart';
import 'package:test/test.dart';

import '../../../../../../tools/generate_languages.dart' show identifierOf;

void main() {
  test('names every language of the list, and nothing else', () {
    final row = RegExp(r'^"([a-z]{2})","(.*)"$');
    final listed = {
      for (final line in File('tools/iso_639_1.csv').readAsLinesSync().skip(1))
        if (row.firstMatch(line.trim()) case final match?) match[1]!,
    };
    expect(
      {for (final language in MailLanguage.values) language.tag},
      listed,
      reason: 'run tools/generate_languages.dart after changing the list',
    );
  });

  test('names a language after its first English name', () {
    expect(MailLanguage.french.tag, 'fr');
    expect(MailLanguage.spanish.tag, 'es');
    expect(MailLanguage.norwegianBokmal.tag, 'nb');
    expect(identifierOf('Catalan; Valencian'), 'catalan');
    expect(identifierOf('Occitan (post 1500)'), 'occitan');
  });

  test('takes a region of two uppercase letters, once', () {
    final brazilian = MailLanguage.portuguese.inRegion('BR');
    expect('$brazilian', 'pt-BR');
    expect(brazilian, MailLanguage.fromTag('pt-BR'));
    for (final region in ['br', 'BRA', '', '1A']) {
      expect(
        () => MailLanguage.french.inRegion(region),
        throwsArgumentError,
        reason: region,
      );
    }
    expect(() => brazilian.inRegion('PT'), throwsArgumentError);
  });

  test('reads back from the queue only a well formed tag', () {
    expect(MailLanguage.fromTag('fr'), MailLanguage.french);
    for (final tag in ['FR', 'fr_FR', 'fr-ca', 'french']) {
      expect(() => MailLanguage.fromTag(tag), throwsArgumentError, reason: tag);
    }
  });
}
