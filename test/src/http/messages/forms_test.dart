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

import 'package:scribe/scribe.dart';
import 'package:test/test.dart';

final _uri = Uri.parse('http://localhost/upload');

const _boundary = 'scribeboundary';

Request _multipart(String body, {String? contentType}) {
  return Request.post(
    _uri,
    headers: {
      'content-type': contentType ?? 'multipart/form-data; boundary=$_boundary',
    },
    body: body.replaceAll('\n', '\r\n'),
  );
}

const _fieldAndFile =
    '''
--$_boundary
Content-Disposition: form-data; name="title"

A pen
--$_boundary
Content-Disposition: form-data; name="photo"; filename="pen.png"
Content-Type: image/png

PNG
--$_boundary--
''';

void main() {
  group('formData', () {
    test('parses the fields and files of a multipart body', () async {
      final form = await _multipart(_fieldAndFile).formData();

      expect(form.fields, {'title': 'A pen'});
      final photo = form.files['photo']!;
      expect(photo.name, 'pen.png');
      expect(photo.contentType.mimeType, 'image/png');
      expect(utf8.decode(await photo.readAsBytes()), 'PNG');
    });

    test('streams an uploaded file with openRead', () async {
      final form = await _multipart(_fieldAndFile).formData();

      final bytes = await form.files['photo']!
          .openRead()
          .expand((b) => b)
          .toList();

      expect(utf8.decode(bytes), 'PNG');
    });

    test('gives a file without content type the type text/plain', () async {
      final form = await _multipart('''
--$_boundary
Content-Disposition: form-data; name="notes"; filename="a.txt"

text
--$_boundary--
''').formData();

      expect(form.files['notes']!.contentType.mimeType, 'text/plain');
      expect(form.files['notes'].toString(), contains('name: a.txt'));
    });

    test('refuses a part without a name', () async {
      final request = _multipart('''
--$_boundary
Content-Disposition: form-data; filename="a.txt"

text
--$_boundary--
''');

      await expectLater(request.formData(), throwsFormatException);
    });

    test('refuses a body that ends before its closing boundary', () async {
      final request = _multipart('''
--$_boundary
Content-Disposition: form-data; name="title"

A pen
''');

      await expectLater(request.formData(), throwsFormatException);
    });

    test('refuses a text field over the bound of the kit with a 413', () async {
      final request = _multipart('''
--$_boundary
Content-Disposition: form-data; name="notes"

${'x' * (1024 * 1024 + 1)}
--$_boundary--
''');

      await expectLater(
        request.formData(),
        throwsA(
          isA<Refusal>().having(
            (refusal) => refusal.kind,
            'kind',
            RefusalKind.tooLarge,
          ),
        ),
      );
    });

    test('refuses a multipart content type without a boundary', () async {
      final request = _multipart(
        _fieldAndFile,
        contentType: 'multipart/form-data',
      );

      await expectLater(request.formData(), throwsFormatException);
    });

    test('refuses a body that is not a form, naming its type', () async {
      for (final headers in [
        <String, String>{},
        {'content-type': 'application/json'},
      ]) {
        await expectLater(
          Request.post(_uri, headers: headers, body: '{}').formData(),
          throwsA(
            isA<StateError>().having(
              (error) => error.message,
              'message',
              contains('Actual MIME type: "${headers['content-type'] ?? ''}"'),
            ),
          ),
        );
      }
    });

    test('refuses a URL-encoded form of more than 1000 names with a 413, and '
        'reads one of 1000', () async {
      Request form(int names) => Request.post(
        _uri,
        headers: {'content-type': 'application/x-www-form-urlencoded'},
        body: [for (var index = 0; index < names; index++) 'k$index=0'].join(
          '&',
        ),
      );

      await expectLater(
        form(1001).formData(),
        throwsA(
          isA<Refusal>()
              .having((refusal) => refusal.kind, 'kind', RefusalKind.tooLarge)
              .having(
                (refusal) => refusal.message,
                'message',
                'The form holds more than 1000 names.',
              ),
        ),
      );
      expect((await form(1000).formData()).fields, hasLength(1000));
    });

    test('an empty URL-encoded body is an empty form', () async {
      final form = await Request.post(
        _uri,
        headers: {'content-type': 'application/x-www-form-urlencoded'},
      ).formData();

      expect(form.fields, isEmpty);
      expect(form.files, isEmpty);
    });

    test('still reads as a map of its fields', () async {
      final form = FormData(
        fields: {'a': '1'},
        files: {
          'f': UploadedFile('f.txt', ContentType.text, const Stream.empty()),
        },
      );

      // ignore: deprecated_member_use_from_same_package
      expect(form['a'], '1');
      expect(form.length, 1);
      expect(Map<String, String>.from(form), {'a': '1'});
    });
  });
}
