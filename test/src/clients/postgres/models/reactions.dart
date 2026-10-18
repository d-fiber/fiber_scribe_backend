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

import 'package:scribe/scribe.dart';
import 'package:scribe/src/capabilities/capability.dart';

@database
DatabaseClient parcels(DatabaseClientBuilder t) => t
  ..columns(
    (c) => c
      ..uuid('id', primary: true)
      ..text('status')
      ..text('notes', nullable: true)
      ..json<Object>('extra', nullable: true)
      ..numeric('price', precision: 12, scale: 2, nullable: true)
      ..timestamptz('placedAt', defaultsTo: Default.now),
  );

@database
DatabaseClient items(DatabaseClientBuilder t) => t
  ..columns(
    (c) => c
      ..integer('region', primary: true)
      ..integer('number', primary: true)
      ..text('label', nullable: true),
  );

@database
DatabaseClient ghosts(DatabaseClientBuilder t) => t
  ..tableName('nowhere')
  ..columns((c) => c..uuid('id', primary: true));

@database
DatabaseClient vaults(DatabaseClientBuilder t) => t
  ..tableName('__vault__')
  ..columns((c) => c..uuid('id', primary: true));

@database
DatabaseClient longs(DatabaseClientBuilder t) => t
  ..tableName('a_table_whose_name_is_too_long_for_a_trigger_function')
  ..columns((c) => c..uuid('id', primary: true));
