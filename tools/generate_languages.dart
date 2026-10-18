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

/// Where the generated type is written, from the root of the package.
const String _output = 'lib/src/capabilities/smtp/message/mail_language.g.dart';

/// The list the constants are read from: ISO 639-1, two letters and the
/// English name of each language.
const String _source = 'tools/iso_639_1.csv';

/// The identifiers that read better than the one the English name gives.
const Map<String, String> _renamed = {
  'el': 'greek',
  'st': 'southernSotho',
};

/// The letters outside ASCII in the English names, and their plain form.
const Map<String, String> _plain = {'å': 'a', 'ü': 'u'};

/// Writes `lib/src/capabilities/smtp/message/mail_language.g.dart`: the `MailLanguage` type,
/// with one constant per language of ISO 639-1.
///
/// A language written as a string, `'fr'` or `'FR'` or `'french'`, can
/// be mistyped; a constant, `MailLanguage.french`, cannot. The constants are
/// generated from the list rather than written by hand, so that the two
/// cannot drift.
///
/// It reads `tools/iso_639_1.csv`, the list of the `datasets/language-
/// codes` repository, and names each language after the first of its
/// English names, in lower camel case.
///
/// It runs from the package after a change to the list, and the file it writes
/// is then formatted and committed; `test/src/capabilities/smtp/message/mail_language_test.dart`
/// fails while the two disagree.
///
/// ```sh
/// dart run tools/generate_languages.dart && dart format lib
/// ```
void main() {
  final row = RegExp(r'^"([a-z]{2})","(.*)"$');
  final languages = <String, String>{};
  for (final line in File(_source).readAsLinesSync().skip(1)) {
    final match = row.firstMatch(line.trim());
    if (match == null) continue;
    final code = match[1]!;
    final identifier = _renamed[code] ?? identifierOf(match[2]!);
    final clash = languages[identifier];
    if (clash != null) {
      throw StateError('$code and $clash both make $identifier');
    }
    languages[identifier] = code;
  }
  final header = File(
    'tools/generate_languages.dart',
  ).readAsLinesSync().takeWhile((line) => line.startsWith('//')).join('\n');
  final names = {
    for (final line in File(_source).readAsLinesSync().skip(1))
      if (row.firstMatch(line.trim()) case final match?) match[1]!: match[2]!,
  };
  File(_output).writeAsStringSync('''
$header

// GENERATED CODE - DO NOT MODIFY BY HAND

import 'package:meta/meta.dart';

$_typeDoc
@immutable
final class MailLanguage {
  /// The language [tag], one of the constants below or one of them in a
  /// region.
  const MailLanguage._(this.tag);

  /// The language written [tag] by [toString], as the queue carries it.
  ///
  /// Throws an [ArgumentError] for a tag that is not two lowercase letters
  /// with an optional region of two uppercase letters.
  @internal
  factory MailLanguage.fromTag(String tag) {
    if (!_tag.hasMatch(tag)) {
      throw ArgumentError.value(tag, 'tag', 'must be a tag such as fr or pt-BR');
    }
    return MailLanguage._(tag);
  }

${[for (final MapEntry(key: identifier, value: code) in languages.entries) "  /// ${names[code]!.replaceAll(';', ',')}, `$code`.\n  static const MailLanguage $identifier = MailLanguage._('$code');\n"].join('\n')}
  /// Every language of ISO 639-1, in the order of their codes.
  static const List<MailLanguage> values = [
${[for (final identifier in languages.keys) '    $identifier,'].join('\n')}
  ];

  /// A tag: two lowercase letters, then an optional dash and two uppercase
  /// letters.
  static final RegExp _tag = RegExp(r'^[a-z]{2}(-[A-Z]{2})?\$');

  /// A region: two uppercase letters, an ISO 3166-1 code.
  static final RegExp _region = RegExp(r'^[A-Z]{2}\$');

  /// The BCP 47 tag of this language, as the `Content-Language` header
  /// carries it: `fr`, or `pt-BR` in a region.
  final String tag;

  /// This language as spoken in [region], an ISO 3166-1 code of two
  /// uppercase letters.
  ///
  /// ```dart
  /// MailLanguage.portuguese.inRegion('BR'); // pt-BR
  /// MailLanguage.french.inRegion('CA');     // fr-CA
  /// ```
  ///
  /// Throws an [ArgumentError] for a region that is not two uppercase
  /// letters, or a language already in a region.
  MailLanguage inRegion(String region) {
    if (!_region.hasMatch(region) || tag.contains('-')) {
      throw ArgumentError.value(region, 'region', 'must be two uppercase letters, once');
    }
    return MailLanguage._('\$tag-\$region');
  }

  @override
  bool operator ==(Object other) => other is MailLanguage && other.tag == tag;

  @override
  int get hashCode => tag.hashCode;

  /// The tag of this language.
  @override
  String toString() => tag;
}
''');
  stdout.writeln('wrote ${languages.length} languages to $_output');
}

/// The identifier of the language named [englishName]: its first name, its
/// parenthesis dropped and its letters in plain ASCII, in lower camel case.
///
/// ```dart
/// identifierOf('Spanish; Castilian');       // spanish
/// identifierOf('Norwegian Bokmål');         // norwegianBokmal
/// identifierOf('Occitan (post 1500)');      // occitan
/// ```
String identifierOf(String englishName) {
  var name = englishName.split(';').first.replaceAll(RegExp(r'\([^)]*\)'), '');
  for (final MapEntry(key: letter, value: plain) in _plain.entries) {
    name = name.replaceAll(letter, plain);
  }
  final words = name
      .split(RegExp('[^A-Za-z]+'))
      .where((word) => word.isNotEmpty)
      .toList();
  return [
    words.first.toLowerCase(),
    for (final word in words.skip(1))
      word[0].toUpperCase() + word.substring(1).toLowerCase(),
  ].join();
}

/// The documentation of the generated type.
const String _typeDoc = """
/// A language an email is written in, named by a constant of ISO 639-1, such
/// as [french], so that a typo does not compile.
///
/// A template written in several languages needs to know which one an
/// email is sent in, and the email says it in its `Content-Language` header,
/// which clients and screen readers use. A constant cannot be misspelled, and
/// the editor lists the languages as one types.
///
/// It holds one constant per language of ISO 639-1, named after its
/// English name, and [inRegion] gives a regional variant such as `pt-BR`.
/// The file is generated by `tools/generate_languages.dart` from
/// `tools/iso_639_1.csv`.
///
/// ```dart
/// @smtp
/// SmtpClient<Account> welcome(SmtpClientBuilder<Account> m) => m
///   ..subject((account) => 'Welcome')
///   ..text((account) => 'Your account is ready.')
///   ..translation(MailLanguage.french, subject: ..., text: ...);
///
/// await Smtp.welcome.send(account, to: to, language: MailLanguage.french);
/// await Smtp.welcome.send(account, to: to, language: MailLanguage.portuguese.inRegion('BR'));
/// ```""";
