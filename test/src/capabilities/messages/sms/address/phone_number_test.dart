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

import 'package:fiber_scribe_backend/src/capabilities/messages/sms/address/phone_number.dart';
import 'package:test/test.dart';

void main() {
  test('writes a number in international form as E.164', () {
    expect(normalizePhone('+33 6 12 34 56 78'), '+33612345678');
    expect(normalizePhone('+1 (415) 555-2671'), '+14155552671');
    expect(normalizePhone('+44.20.7946.0958'), '+442079460958');
  });

  test('refuses a national number, a zero after the plus, or junk', () {
    for (final raw in [
      '06 12 34 56 78',
      '+0612345678',
      '+33',
      '+3361234567890123',
      'call me',
      '+33 6 12 34 56 78 ext 4',
      '1' * 40,
    ]) {
      expect(normalizePhone(raw), isNull, reason: raw);
    }
  });

  test('hides all but the start and the end of a number', () {
    expect(maskPhone('+33612345678'), '+33*******78');
  });
}
