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
import 'dart:isolate';

import 'package:fiber_scribe_backend/types.dart';
import 'package:test/test.dart';

void main() {
  test('every kind of refusal is the one the contract of the engine gives a route', () {
    final engine = Isolate.resolvePackageUriSync(Uri.parse('package:engine/engine.dart'))!;
    final ops = File.fromUri(engine.resolve('../contract/ops.json'));
    final manifest = jsonDecode(ops.readAsStringSync()) as Map<String, Object?>;
    final contract = [
      for (final refusal in (manifest['refusals']! as List<Object?>).cast<Map<String, Object?>>())
        if (refusal['forRoutes'] == true) '${refusal['kind']} ${refusal['status']}',
    ];

    final dart = [for (final kind in RefusalKind.values) '${kind.name} ${kind.statusCode}'];

    expect(dart, unorderedEquals(contract));
  });
}
