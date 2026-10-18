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

import 'package:scribe/scribe.dart';
import 'package:test/test.dart';

import '../../support/serving.dart';

void main() {
  late Directory public;

  setUp(() async {
    public = await Directory.systemTemp.createTemp('scribe_public_');
    await File('${public.path}/hello.txt').writeAsString('hello');
    await Directory('${public.path}/docs').create();
    await File('${public.path}/docs/index.html').writeAsString('<p>docs</p>');
  });

  tearDown(() => public.delete(recursive: true));

  group('createStaticFileHandler', () {
    test('answers the file at the requested path', () async {
      final handler = createStaticFileHandler(path: public.path);

      final reply = await send(handler, 'GET', '/hello.txt');

      expect(reply.body, 'hello');
      expect(reply.headers['content-type'], startsWith('text/plain'));
    });

    test('answers 404 for a path with no file, so a cascade goes on', () async {
      final handler = Cascade()
          .add(createStaticFileHandler(path: public.path))
          .add((context) => Response(body: 'route'))
          .handler;

      expect((await send(handler, 'GET', '/missing')).body, 'route');
    });

    test('answers the default document for a directory', () async {
      final handler = createStaticFileHandler(
        path: public.path,
        defaultDocument: 'index.html',
      );

      expect((await send(handler, 'GET', '/docs/')).body, '<p>docs</p>');
    });

    for (final scanOnce in [false, true]) {
      test('answers 404 to a NUL in the path, scanOnce $scanOnce', () async {
        final handler = createStaticFileHandler(
          path: public.path,
          scanOnce: scanOnce,
        );

        final reply = await send(handler, 'GET', '/hello.txt%00.html');

        expect(reply.status, 404);
        expect(reply.body, isNot('hello'));
      });

      test('answers 404 to a path that leaves the folder, scanOnce '
          '$scanOnce', () async {
        await File('${public.parent.path}/secret.txt').writeAsString('secret');
        addTearDown(() => File('${public.parent.path}/secret.txt').delete());
        final handler = createStaticFileHandler(
          path: public.path,
          scanOnce: scanOnce,
        );

        for (final path in [
          '/%2e%2e/secret.txt',
          '/..%2fsecret.txt',
          '/%2e%2e%2fsecret.txt',
          '/%252e%252e/secret.txt',
          '/docs/%2e%2e/%2e%2e/secret.txt',
        ]) {
          expect((await send(handler, 'GET', path)).status, 404, reason: path);
        }
      });

      test('answers 404 to a segment that starts with a dot, scanOnce '
          '$scanOnce', () async {
        await File('${public.path}/.env').writeAsString('SECRET=1');
        await Directory('${public.path}/.git').create();
        await File('${public.path}/.git/config').writeAsString('[core]');
        await File('${public.path}/docs/.hidden').writeAsString('hidden');
        final handler = createStaticFileHandler(
          path: public.path,
          scanOnce: scanOnce,
        );

        for (final path in [
          '/.env',
          '/%2eenv',
          '/.git/config',
          '/docs/.hidden',
        ]) {
          final reply = await send(handler, 'GET', path);
          expect(reply.status, 404, reason: path);
        }
      });

      test('serves .well-known, scanOnce $scanOnce', () async {
        await Directory('${public.path}/.well-known').create();
        await File(
          '${public.path}/.well-known/security.txt',
        ).writeAsString('Contact: mailto:security@example.com');
        final handler = createStaticFileHandler(
          path: public.path,
          scanOnce: scanOnce,
        );

        final reply = await send(handler, 'GET', '/.well-known/security.txt');

        expect(reply.status, 200);
        expect(reply.body, 'Contact: mailto:security@example.com');
      });
    }

    test('with scanOnce, serves the files listed at creation only', () async {
      final handler = createStaticFileHandler(
        path: public.path,
        defaultDocument: 'index.html',
        scanOnce: true,
      );
      await File('${public.path}/later.txt').writeAsString('later');

      expect((await send(handler, 'GET', '/hello.txt')).body, 'hello');
      expect((await send(handler, 'GET', '/docs/')).body, '<p>docs</p>');
      expect((await send(handler, 'GET', '/missing')).status, 404);
      expect((await send(handler, 'GET', '/later.txt')).status, 404);
    });
  });
}
