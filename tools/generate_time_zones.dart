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

import 'package:timezone/data/latest.dart' as zones;
import 'package:timezone/timezone.dart' as tz;

/// Where the generated type is written, from the root of the package.
const String _output = 'lib/src/capabilities/cron/schedule/time_zone.g.dart';

/// Writes `lib/src/capabilities/cron/schedule/time_zone.g.dart`: the
/// `TimeZone` type, with one constant per zone of the IANA database the
/// `timezone` package carries.
///
/// A zone written as a string, `'Europe/paris'`, fails only when the server
/// starts; a constant, `TimeZone.europeParis`, fails to compile. The
/// constants are generated rather than written by hand because the database
/// has more than three hundred zones and changes with the versions of
/// `timezone`.
///
/// Run it from the package after raising `timezone`, then format and commit
/// the file. `test/cron/schedule/time_zone_test.dart` fails
/// while the file and the database disagree.
///
/// ```sh
/// dart run tools/generate_time_zones.dart && dart format lib
/// ```
void main() {
  zones.initializeTimeZones();
  final names =
      tz.timeZoneDatabase.locations.keys
          .where((name) => name.contains('/'))
          .toList()
        ..sort();
  final identifiers = <String, String>{};
  for (final name in names) {
    final identifier = identifierOf(name);
    final clash = identifiers[identifier];
    if (clash != null) {
      throw StateError('$name and $clash both make $identifier');
    }
    identifiers[identifier] = name;
  }
  final header = File(
    'tools/generate_time_zones.dart',
  ).readAsLinesSync().takeWhile((line) => line.startsWith('//')).join('\n');
  File(_output).writeAsStringSync('''
$header

// GENERATED CODE - DO NOT MODIFY BY HAND

import 'package:timezone/data/latest.dart' as zones;
import 'package:timezone/timezone.dart' as tz;

$_typeDoc
extension type const TimeZone._(String name) implements Object {
  /// UTC, the time zone a schedule reads when none is given.
  static const TimeZone utc = TimeZone._('UTC');

${[for (final MapEntry(key: identifier, value: name) in identifiers.entries) "  /// The time zone `$name`.\n  static const TimeZone $identifier = TimeZone._('$name');\n"].join('\n')}
  /// Every time zone of this type, [utc] first, then by name.
  static const List<TimeZone> values = [
    utc,
${[for (final identifier in identifiers.keys) '    $identifier,'].join('\n')}
  ];

  /// Whether the database of zones is loaded in this process.
  static bool _loaded = false;

  /// The rules of this zone, summer time included, from the IANA database.
  ///
  /// The database is loaded on the first call only, so a server whose
  /// crons all run on a period never loads it. [utc] needs no database.
  tz.Location get location {
    if (name == 'UTC') return tz.UTC;
    if (!_loaded) {
      zones.initializeTimeZones();
      _loaded = true;
    }
    return tz.getLocation(name);
  }
}
''');
  stdout.writeln('wrote ${identifiers.length + 1} time zones to $_output');
}

/// The identifier of the zone [name]: its words in lower camel case, `+`
/// and `-` before a digit read as `Plus` and `Minus`.
///
/// ```dart
/// identifierOf('Europe/Paris');                   // europeParis
/// identifierOf('America/Argentina/Buenos_Aires'); // americaArgentinaBuenosAires
/// identifierOf('Etc/GMT+5');                      // etcGmtPlus5
/// ```
String identifierOf(String name) {
  final spelled = name
      .replaceAllMapped(RegExp(r'\+(\d)'), (m) => '/Plus${m[1]}')
      .replaceAllMapped(RegExp(r'-(\d)'), (m) => '/Minus${m[1]}');
  final words = spelled
      .split(RegExp('[^A-Za-z0-9]+'))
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
/// A time zone of the IANA database, named by a constant so that a typo
/// does not compile.
///
/// A schedule read on local clocks needs the rules of its zone, summer time
/// included. Written as a string, `'Europe/paris'` or `'CET+1'` would only
/// fail when the server starts; as a constant, it fails to compile, and the
/// editor lists the zones as one types.
///
/// This type holds one constant per zone of the database the `timezone`
/// package carries, named after its IANA name in lower camel case, plus
/// [utc]. The `Etc/GMT` zones keep the POSIX sign of their name, inverted
/// from the usual one: [etcGmtPlus5] is five hours behind UTC. The type
/// exists only at compile time; at run time it is its [name].
///
/// A zone is given to a schedule read on local clocks.
///
/// ```dart
/// Schedule.daily(const [TimeOfDay(8)], zone: TimeZone.europeParis);
/// TimeZone.americaNewYork.name; // 'America/New_York'
/// ```
///
/// The file is generated by `tools/generate_time_zones.dart` from the
/// database of the `timezone` package; raising that package means running
/// the tool again.""";
