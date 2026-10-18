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
import 'dart:typed_data';

import 'package:scribe/capabilities.dart';
import 'package:test/test.dart';

Uint8List _bytes(List<int> head) =>
    Uint8List.fromList([...head, ...List.filled(16, 0x20)]);

Uint8List _iso(String brand) =>
    _bytes([0, 0, 0, 24, ...ascii.encode('ftyp'), ...ascii.encode(brand)]);

void main() {
  final samples = <FileType, Uint8List>{
    FileType.png: _bytes([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]),
    FileType.jpeg: _bytes([0xFF, 0xD8, 0xFF, 0xE0]),
    FileType.gif: _bytes(ascii.encode('GIF89a')),
    FileType.webp: _bytes([
      ...ascii.encode('RIFF'),
      0,
      0,
      0,
      0,
      ...ascii.encode('WEBP'),
    ]),
    FileType.bmp: _bytes(ascii.encode('BM')),
    FileType.ico: _bytes([0, 0, 1, 0]),
    FileType.tiff: _bytes([0x49, 0x49, 0x2A, 0x00]),
    FileType.avif: _iso('avif'),
    FileType.heic: _iso('heic'),
    FileType.mp4: _iso('isom'),
    FileType.mov: _iso('qt  '),
    FileType.webm: _bytes([0x1A, 0x45, 0xDF, 0xA3]),
    FileType.mp3: _bytes(ascii.encode('ID3')),
    FileType.m4a: _iso('M4A '),
    FileType.wav: _bytes([
      ...ascii.encode('RIFF'),
      0,
      0,
      0,
      0,
      ...ascii.encode('WAVE'),
    ]),
    FileType.ogg: _bytes(ascii.encode('OggS')),
    FileType.pdf: _bytes(ascii.encode('%PDF-1.7')),
    FileType.text: Uint8List.fromList(utf8.encode('héllo')),
    FileType.csv: Uint8List.fromList(utf8.encode('a,b\n1,2\n')),
    FileType.zip: _bytes([0x50, 0x4B, 0x03, 0x04]),
  };

  test('recognizes the first bytes of each type it names', () {
    for (final MapEntry(key: type, value: bytes) in samples.entries) {
      expect(type.matches(bytes), isTrue, reason: type.name);
    }
  });

  test('refuses the bytes of every other type', () {
    for (final MapEntry(key: type, value: _) in samples.entries) {
      for (final MapEntry(key: other, value: bytes) in samples.entries) {
        if (other == type ||
            const {FileType.text, FileType.csv}.contains(type)) {
          continue;
        }
        expect(
          type.matches(bytes),
          isFalse,
          reason: '${type.name} read as ${other.name}',
        );
      }
    }
  });

  test('refuses text holding a NUL byte or broken UTF-8', () {
    expect(FileType.text.matches(Uint8List.fromList([0x61, 0x00])), isFalse);
    expect(FileType.text.matches(Uint8List.fromList([0xC3, 0x28])), isFalse);
  });

  test('takes the type from the extension among those accepted', () {
    const accepted = [FileType.png, FileType.jpeg, FileType.binary];
    expect(FileType.forName('Me.JPG', accepted), FileType.jpeg);
    expect(FileType.forName('notes.md', accepted), FileType.binary);
    expect(FileType.forName('scan.pdf', accepted), isNull);
    expect(FileType.forName('scan.pdf', const [FileType.png]), isNull);
    expect(FileType.forName('page.svg', const [FileType.png]), isNull);
  });

  test('downloads text and unknown files instead of showing them', () {
    expect(FileType.png.isShownInline, isTrue);
    expect(FileType.pdf.isShownInline, isTrue);
    expect(FileType.text.isShownInline, isFalse);
    expect(FileType.binary.isShownInline, isFalse);
    expect(FileType.binary.contentType, 'application/octet-stream');
  });
}
