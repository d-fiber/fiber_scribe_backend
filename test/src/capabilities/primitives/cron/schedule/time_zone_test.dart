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

import 'package:engine/kit.dart' show timeZones;
import 'package:scribe/capabilities.dart';
import 'package:test/test.dart';
import 'package:timezone/data/latest.dart' as zones;
import 'package:timezone/timezone.dart' as tz;

void main() {
  zones.initializeTimeZones();

  test('names every zone of the database, and nothing else', () {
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

  test('names only zones the kit computes with', () {
    final kit = timeZones().names.toSet();
    expect(
      {for (final zone in TimeZone.values) zone.name}.difference(kit),
      isEmpty,
      reason: 'the kit embeds another release than timezone',
    );
    for (final zone in TimeZone.values) {
      expect(() => Schedule.hourly(zone: zone), returnsNormally);
    }
  });

  test('reads the rules of each zone as timezone does, until 2037', () {
    for (final zone in TimeZone.values) {
      final location = zone == TimeZone.utc
          ? tz.UTC
          : tz.getLocation(zone.name);
      final noon = Schedule.monthly(
        const MonthDay.on(1),
        at: const TimeOfDay(12),
        zone: zone,
      );
      for (var year = 2026; year <= 2037; year++) {
        for (var month = 1; month <= 12; month++) {
          final expected = tz.TZDateTime(location, year, month, 1, 12).toUtc();
          expect(
            noon.next(expected.subtract(const Duration(minutes: 1))),
            expected.native,
            reason: '${zone.name} on $year-$month-01',
          );
        }
      }
    }
  });

  test('keeps the POSIX sign of the Etc/GMT zones', () {
    expect(TimeZone.etcGmtPlus5.name, 'Etc/GMT+5');
    expect(
      Schedule.daily(const [
        TimeOfDay(12),
      ], zone: TimeZone.etcGmtPlus5).next(DateTime.utc(2026)),
      DateTime.utc(2026, 1, 1, 17),
    );
  });
}
