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
import 'dart:math';

import 'package:crypto/crypto.dart' as crypto;
import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

Future<String> _migrationsFolder(Map<String, String> files) async {
  final root = await Directory.systemTemp.createTemp('migrations_read');
  addTearDown(() => root.delete(recursive: true));
  final folder = p.join(root.path, 'migrations');
  await Directory(folder).create();
  for (final MapEntry(key: path, value: text) in files.entries) {
    final file = File(p.join(folder, path));
    await file.parent.create(recursive: true);
    await file.writeAsString(text);
  }
  return folder;
}

Matcher _refusedNaming(String text) => throwsA(
  isA<MigrationError>().having(
    (error) => error.toString(),
    'message',
    contains(text),
  ),
);

void main() {
  tearDown(Migrations.reset);

  group('Migrations', () {
    test('keeps the order owners registered in', () {
      Migrations.register('storage', const [Migration('a', 'SELECT 1')]);
      Migrations.register('app', const [Migration('b', 'SELECT 1')]);
      expect(Migrations.registered.keys, ['storage', 'app']);
    });

    test('refuses an owner registering twice', () {
      Migrations.register('app', const []);
      expect(
        () => Migrations.register('app', const []),
        throwsA(isA<MigrationError>()),
      );
    });

    test('gives a migration a checksum that follows its SQL', () {
      const a = Migration('a', 'SELECT 1');
      const b = Migration('a', 'SELECT 2');
      expect(a.checksum, hasLength(64));
      expect(a.checksum, isNot(b.checksum));
    });

    test('keeps the checksums package:crypto gave', () {
      // Arrange
      final random = Random(1214);
      const pieces = ['SELECT ', '1', ';', '\n', 'é', '€', '漢', '😀', ' ', "'x'"];
      final scripts = [
        for (var at = 0; at < 1000; at++)
          List<String>.generate(random.nextInt(400), (_) => pieces[random.nextInt(pieces.length)]).join(),
      ];

      // Act
      final mismatches = [
        for (final sql in scripts)
          if (Migration('m', sql).checksum != crypto.sha256.convert(utf8.encode(sql)).toString()) sql,
      ];

      // Assert
      expect(mismatches, isEmpty);
    });
  });
  group('Migrations.read', () {
    test('reads one migration per version, in the order of the numbers, '
        'v10 after v9', () async {
      final folder = await _migrationsFolder({
        for (var number = 1; number <= 10; number++) 'v$number/step.sql': 'SELECT $number;',
      });

      final migrations = Migrations.read(folder);

      expect(migrations.map((migration) => migration.name), [
        for (var number = 1; number <= 10; number++) 'v$number',
      ]);
      expect(migrations.last.sql, 'SELECT 10;');
    });

    test('joins the files of a version in the order of their names, in one '
        'transaction', () async {
      final folder = await _migrationsFolder({
        'v1/02_comments.sql': 'CREATE TABLE comments ()\n-- last line\n',
        'v1/01_todos.sql': 'CREATE TABLE todos ();\n\n',
      });

      final migration = Migrations.read(folder).single;

      expect(migration.transactional, isTrue);
      expect(
        migration.sql,
        'CREATE TABLE todos ();\n;\nCREATE TABLE comments ()\n-- last line',
      );
    });

    test('gives a version of one file the checksum of that file without its '
        'trailing blank lines', () async {
      const sql = "CREATE TABLE todos (title text CHECK (title <> ''))";
      final folder = await _migrationsFolder({
        'v1/create_todos.sql': '$sql\n\n',
      });

      expect(
        Migrations.read(folder).single.checksum,
        const Migration('create_todos', sql).checksum,
      );
    });

    test('runs a concurrent file outside a transaction', () async {
      final folder = await _migrationsFolder({
        'v1/todos.sql': 'CREATE TABLE todos (title text);',
        'v2/todos_title.concurrently.sql': 'CREATE INDEX CONCURRENTLY IF NOT EXISTS t ON todos (title);',
      });

      final migrations = Migrations.read(folder);

      expect(migrations.first.transactional, isTrue);
      expect(migrations.last.transactional, isFalse);
    });

    test('leaves out the names that start with a dot', () async {
      final folder = await _migrationsFolder({
        '.DS_Store': '',
        'v1/.DS_Store': '',
        'v1/todos.sql': 'SELECT 1;',
      });

      expect(Migrations.read(folder).single.sql, 'SELECT 1;');
    });

    test('refuses a folder that does not exist', () {
      expect(
        () => Migrations.read(p.join(Directory.systemTemp.path, 'nowhere')),
        _refusedNaming('nowhere/, which is not in'),
      );
    });

    test('refuses a skipped number', () async {
      final folder = await _migrationsFolder({
        'v1/a.sql': 'SELECT 1;',
        'v3/c.sql': 'SELECT 3;',
      });

      expect(() => Migrations.read(folder), _refusedNaming('v2 is missing'));
    });

    test('refuses what is not a version folder', () async {
      for (final name in ['v0/a.sql', 'v01/a.sql', 'V1/a.sql', 'notes.md']) {
        final folder = await _migrationsFolder({name: 'SELECT 1;'});

        expect(
          () => Migrations.read(folder),
          _refusedNaming('is not a version folder'),
          reason: name,
        );
      }
    });

    test('refuses a file of a version that is not .sql', () async {
      final folder = await _migrationsFolder({'v1/readme.md': 'notes'});

      expect(
        () => Migrations.read(folder),
        _refusedNaming('is not a .sql file'),
      );
    });

    test('refuses an empty version and an empty file', () async {
      final empty = await _migrationsFolder({});
      await Directory(p.join(empty, 'v1')).create();
      final blank = await _migrationsFolder({'v1/a.sql': ' \n\n'});

      expect(
        () => Migrations.read(empty),
        _refusedNaming('holds no .sql file'),
      );
      expect(() => Migrations.read(blank), _refusedNaming('a.sql is empty'));
    });

    test('refuses a concurrent file beside another file', () async {
      final folder = await _migrationsFolder({
        'v1/todos.sql': 'CREATE TABLE todos (title text);',
        'v1/todos_title.concurrently.sql': 'CREATE INDEX CONCURRENTLY IF NOT EXISTS t ON todos (title);',
      });

      expect(
        () => Migrations.read(folder),
        _refusedNaming(
          'todos_title.concurrently.sql runs outside a transaction',
        ),
      );
    });

    test('refuses a linked version folder', () async {
      final folder = await _migrationsFolder({'v1/a.sql': 'SELECT 1;'});
      await Link(p.join(folder, 'v2')).create(p.join(folder, 'v1'));

      expect(
        () => Migrations.read(folder),
        _refusedNaming('v2 is not a version folder'),
      );
    });
  });
}
