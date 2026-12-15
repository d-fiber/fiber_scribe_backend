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
  group('Schedule.every', () {
    test('names the same instants whenever an instance started', () {
      final schedule = Schedule.every(const Duration(minutes: 30));
      expect(
        schedule.next(DateTime.utc(2026, 10, 1, 9, 1)),
        DateTime.utc(2026, 10, 1, 9, 30),
      );
      expect(
        schedule.next(DateTime.utc(2026, 10, 1, 9, 29, 59)),
        DateTime.utc(2026, 10, 1, 9, 30),
      );
      expect(
        schedule.next(DateTime.utc(2026, 10, 1, 9, 30)),
        DateTime.utc(2026, 10, 1, 10),
      );
    });

    test('refuses a period that is not a whole number of minutes', () {
      for (final period in [
        Duration.zero,
        const Duration(seconds: 30),
        const Duration(seconds: 90),
      ]) {
        expect(
          () => Schedule.every(period),
          throwsArgumentError,
          reason: '$period',
        );
      }
    });
  });

  group('Schedule.hourly', () {
    test('fires at its minute of every hour', () {
      final schedule = Schedule.hourly(minute: 15);
      expect(
        schedule.next(DateTime.utc(2026, 10, 1, 9, 20)),
        DateTime.utc(2026, 10, 1, 10, 15),
      );
      expect(
        Schedule.hourly().next(DateTime.utc(2026, 10, 1, 9, 20)),
        DateTime.utc(2026, 10, 1, 10),
      );
    });

    test('reads the minute on the clocks of its zone', () {
      expect(
        Schedule.hourly(
          zone: TimeZone.asiaKolkata,
        ).next(DateTime.utc(2026, 10, 1, 9)),
        DateTime.utc(2026, 10, 1, 9, 30),
      );
    });

    test('refuses a minute outside 0 to 59', () {
      expect(() => Schedule.hourly(minute: 60), throwsArgumentError);
      expect(() => Schedule.hourly(minute: -1), throwsArgumentError);
    });
  });

  group('Schedule.daily', () {
    test('fires at each time on the clocks of its zone', () {
      final schedule = Schedule.daily(const [
        TimeOfDay(8),
        TimeOfDay(20, 30),
      ], zone: TimeZone.europeParis);
      final morning = schedule.next(DateTime.utc(2026, 10));
      expect(morning, DateTime.utc(2026, 10, 1, 6));
      expect(schedule.next(morning), DateTime.utc(2026, 10, 1, 18, 30));
    });

    test('fires at times sharing a minute, each once', () {
      final schedule = Schedule.daily(const [
        TimeOfDay(8),
        TimeOfDay(20),
        TimeOfDay(8),
      ]);
      final morning = schedule.next(DateTime.utc(2026, 10));
      expect(morning, DateTime.utc(2026, 10, 1, 8));
      expect(schedule.next(morning), DateTime.utc(2026, 10, 1, 20));
    });

    test('refuses an empty list', () {
      expect(() => Schedule.daily(const []), throwsArgumentError);
    });
  });

  group('Schedule.weekdays and Schedule.weekly', () {
    test('fires Monday to Friday, never on a weekend', () {
      final schedule = Schedule.weekdays(const TimeOfDay(9));
      final friday = DateTime.utc(2026, 10, 2, 9);
      expect(schedule.next(DateTime.utc(2026, 10, 2)), friday);
      expect(schedule.next(friday), DateTime.utc(2026, 10, 5, 9));
    });

    test('fires on the weekdays given', () {
      final schedule = Schedule.weekly(const [
        Weekday.tuesday,
        Weekday.sunday,
      ], at: const TimeOfDay(7, 30));
      final sunday = schedule.next(DateTime.utc(2026, 10));
      expect(sunday, DateTime.utc(2026, 10, 4, 7, 30));
      expect(schedule.next(sunday), DateTime.utc(2026, 10, 6, 7, 30));
    });

    test('refuses an empty list of days', () {
      expect(
        () => Schedule.weekly(const [], at: const TimeOfDay(9)),
        throwsArgumentError,
      );
    });
  });

  group('Schedule.monthly', () {
    test('fires on its day of each month', () {
      expect(
        Schedule.monthly(
          MonthDay.last,
          at: const TimeOfDay(18),
        ).next(DateTime.utc(2026, 2, 3)),
        DateTime.utc(2026, 2, 28, 18),
      );
      expect(
        Schedule.monthly(
          const MonthDay.nth(2, Weekday.friday),
          at: const TimeOfDay(9),
        ).next(DateTime.utc(2026, 10)),
        DateTime.utc(2026, 10, 9, 9),
      );
    });

    test('reads its time on the clocks of its zone', () {
      expect(
        Schedule.monthly(
          const MonthDay.on(1),
          at: TimeOfDay.midnight,
          zone: TimeZone.europeParis,
        ).next(DateTime.utc(2026, 10, 5)),
        DateTime.utc(2026, 10, 31, 23),
      );
    });
  });

  group('the walk of the clocks', () {
    test('fires at the next matching minute, strictly after the instant', () {
      final at3 = DateTime.utc(2026, 10, 1, 3);
      final schedule = Schedule.daily(const [TimeOfDay(3)]);
      expect(schedule.next(DateTime.utc(2026, 10, 1, 2, 59, 59)), at3);
      expect(schedule.next(at3), DateTime.utc(2026, 10, 2, 3));
    });

    test('reads several hours and minutes', () {
      final quarters = Schedule.daily([
        for (var hour = 9; hour <= 18; hour++)
          for (var minute = 0; minute < 60; minute += 15) TimeOfDay(hour, minute),
      ]);
      expect(
        quarters.next(DateTime.utc(2026, 10, 1, 18, 46)),
        DateTime.utc(2026, 10, 2, 9),
      );
      expect(
        quarters.next(DateTime.utc(2026, 10, 1, 10, 31)),
        DateTime.utc(2026, 10, 1, 10, 45),
      );
    });

    test(
      'fires only on the days selected, skipping the months without one',
      () {
        expect(
          Schedule.monthly(
            const MonthDay.on(31),
            at: TimeOfDay.midnight,
          ).next(DateTime.utc(2026, 4)),
          DateTime.utc(2026, 5, 31),
        );
        expect(
          Schedule.monthly(
            const MonthDay.nth(5, Weekday.monday),
            at: TimeOfDay.midnight,
          ).next(DateTime.utc(2026, 10)),
          DateTime.utc(2026, 11, 30),
        );
        expect(
          Schedule.weekly(const [
            Weekday.saturday,
            Weekday.sunday,
          ], at: const TimeOfDay(10)).next(DateTime.utc(2026, 10, 5)),
          DateTime.utc(2026, 10, 10, 10),
        );
      },
    );

    test('reads the clocks of its zone, summer time included', () {
      final eight = Schedule.daily(const [
        TimeOfDay(8),
      ], zone: TimeZone.europeParis);
      expect(eight.next(DateTime.utc(2026, 7)), DateTime.utc(2026, 7, 1, 6));
      expect(eight.next(DateTime.utc(2026, 12)), DateTime.utc(2026, 12, 1, 7));
    });

    test('skips a local time the change to summer time removes', () {
      expect(
        Schedule.daily(const [
          TimeOfDay(2, 30),
        ], zone: TimeZone.europeParis).next(DateTime.utc(2026, 3, 28, 12)),
        DateTime.utc(2026, 3, 30, 0, 30),
      );
    });

    test('fires once at a local time the change back repeats', () {
      final schedule = Schedule.daily(const [
        TimeOfDay(2, 30),
      ], zone: TimeZone.europeParis);
      final first = schedule.next(DateTime.utc(2026, 10, 24, 12));
      expect(first, DateTime.utc(2026, 10, 25, 1, 30));
      expect(schedule.next(first), DateTime.utc(2026, 10, 26, 1, 30));
    });

    test('names the instants scribe computed in Dart across both changes', () {
      final schedule = Schedule.daily(const [
        TimeOfDay(1, 30),
      ], zone: TimeZone.americaNewYork);
      final instants = <DateTime>[];
      var at = DateTime.utc(2026, 10, 30);
      for (var index = 0; index < 5; index++) {
        instants.add(at = schedule.next(at));
      }
      expect(instants, [
        DateTime.utc(2026, 10, 30, 5, 30),
        DateTime.utc(2026, 10, 31, 5, 30),
        DateTime.utc(2026, 11, 1, 5, 30),
        DateTime.utc(2026, 11, 2, 6, 30),
        DateTime.utc(2026, 11, 3, 6, 30),
      ]);
    });
  });
}
