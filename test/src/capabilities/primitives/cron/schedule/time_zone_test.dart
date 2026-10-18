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

import 'package:scribe/capabilities.dart';
import 'package:test/test.dart';
import 'package:timezone/data/latest.dart' as zones;
import 'package:timezone/timezone.dart' as tz;

void main() {
  test('names every zone of the database, and nothing else', () {
    zones.initializeTimeZones();
    final database = tz.timeZoneDatabase.locations.keys
        .where((name) => name.contains('/'))
        .toSet();
    final constants = {for (final zone in TimeZone.values) zone.name}
      ..remove('UTC');
    expect(
      constants.difference(database),
      isEmpty,
      reason: 'a constant names a zone the database no longer has',
    );
    expect(
      database.difference(constants),
      isEmpty,
      reason: 'run tools/generate_time_zones.dart after raising timezone',
    );
  });

  test('reads the rules of each zone, summer time included', () {
    expect(TimeZone.utc.location, tz.UTC);
    expect(TimeZone.europeParis.location.name, 'Europe/Paris');
    final summer = tz.TZDateTime(TimeZone.europeParis.location, 2026, 7);
    expect(summer.timeZoneOffset, const Duration(hours: 2));
    for (final zone in TimeZone.values.skip(1)) {
      expect(zone.location.name, zone.name);
    }
  });

  test('keeps the POSIX sign of the Etc/GMT zones', () {
    expect(TimeZone.etcGmtPlus5.name, 'Etc/GMT+5');
    final noon = tz.TZDateTime(TimeZone.etcGmtPlus5.location, 2026, 1, 1, 12);
    expect(noon.timeZoneOffset, const Duration(hours: -5));
  });
}
