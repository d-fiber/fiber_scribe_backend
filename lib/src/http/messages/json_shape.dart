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

part of '../runtime.dart';

/// The deepest a JSON body a client sent may nest, 128 levels of arrays
/// and objects.
///
/// `jsonDecode` reads any depth without recursing, but what reads its
/// value next often does: `jsonEncode`, `toString`, a model that walks it,
/// the masking of a log line. A body of one mebibyte of `[` holds half a
/// million levels, which overflows their stack and costs some thirty
/// mebibytes of lists. A hundred and twenty-eight levels is more than any
/// payload a route was written for needs.
const _maxJsonDepth = 128;

/// The most members one object of a JSON body a client sent may hold,
/// 1000, the most parts of a multipart form.
///
/// Dart hashes a string the same way in every process, so a client can
/// compute keys that all fall in the same slot of a map: each member then
/// walks every member before it, and the cost of an object grows with the
/// square of its size. A body of one mebibyte made of objects of 4096 such
/// keys decodes fifty times slower than the same body with ordinary keys,
/// and one object of seventy thousand members would hold an isolate for
/// seconds; under this bound the worst body of a mebibyte costs about ten
/// times an ordinary one.
const _maxJsonObjectMembers = 1000;

/// Throws a [Refusal.invalid], a 400, when [text], a JSON body a client
/// sent, nests deeper than [_maxJsonDepth] or holds an object of more than
/// [_maxJsonObjectMembers] members, before `jsonDecode` builds any of it.
///
/// The text is read once, its strings skipped: a bracket, a colon or an
/// escaped quote inside a string counts for nothing. A member is counted
/// at its colon, which each member of an object has one of. A text that is
/// not JSON may pass, and `jsonDecode` then refuses it. Every character
/// that is not one of the six [_structural] ones costs one lookup, so the
/// reading costs about a third of the decoding.
///
/// ```dart
/// _checkJsonShape('{"a":[1,2]}'); // passes
/// _checkJsonShape('[' * 129 + ']' * 129); // throws a 400
/// ```
void _checkJsonShape(String text) {
  final members = Int32List(_maxJsonDepth);
  final structural = _structural;
  final length = text.length;
  var depth = 0;
  for (var index = 0; index < length; index++) {
    final unit = text.codeUnitAt(index);
    if (unit >= 0x80 || !structural[unit]) continue;
    if (unit == 0x22) {
      for (index++; index < length; index++) {
        final inner = text.codeUnitAt(index);
        if (inner == 0x5C) {
          index++;
        } else if (inner == 0x22) {
          break;
        }
      }
    } else if (unit == 0x3A) {
      if (depth > 0 && members[depth - 1] >= 0) {
        if (++members[depth - 1] > _maxJsonObjectMembers) throw _crowded;
      }
    } else if (unit == 0x5B || unit == 0x7B) {
      if (depth == _maxJsonDepth) throw _tooDeep;
      members[depth++] = unit == 0x7B ? 0 : -1;
    } else if (depth > 0) {
      depth--;
    }
  }
}

/// Whether each ASCII character, by code unit, is one [_checkJsonShape]
/// reads: a quote, a bracket, a brace or a colon.
final _structural = List<bool>.generate(
  0x80,
  '"[]{}:'.codeUnits.contains,
  growable: false,
);

/// The refusal of a JSON body that nests deeper than [_maxJsonDepth].
const _tooDeep = Refusal.invalid(
  'The JSON body nests deeper than $_maxJsonDepth levels.',
);

/// The refusal of a JSON body with an object of more than
/// [_maxJsonObjectMembers] members.
const _crowded = Refusal.invalid(
  'An object of the JSON body holds more than $_maxJsonObjectMembers '
  'members.',
);
