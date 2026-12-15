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

import 'package:fiber_scribe_backend/fiber_scribe_backend.dart';
import 'package:fiber_scribe_backend/src/capabilities/storage/bucket/content/file_metadata.dart';
import 'package:test/test.dart';

import '../support/images.dart';

final List<int> _jfifWithThumbnail = [
  ...ascii.encode('JFIF'),
  0,
  1,
  1,
  0,
  0,
  72,
  0,
  72,
  1,
  1,
  0xAB,
  0xCD,
  0xEF,
];

final List<int> _jfifWithoutThumbnail = [
  ...ascii.encode('JFIF'),
  0,
  1,
  1,
  0,
  0,
  72,
  0,
  72,
  0,
  0,
];

final List<int> _iccProfile = [
  ...ascii.encode('ICC_PROFILE'),
  0,
  1,
  1,
  ...List.filled(16, 7),
];

Uint8List _cameraJpeg({int orientation = 6}) => Uint8List.fromList([
  0xFF,
  0xD8,
  ...jpegBlock(0xE0, _jfifWithThumbnail),
  ...jpegBlock(0xE1, [
    ...ascii.encode('Exif'),
    0,
    0,
    ...cameraTiff(orientation: orientation),
  ]),
  ...jpegBlock(
    0xE1,
    ascii.encode('http://ns.adobe.com/xap/1.0/\x00<x:xmpmeta/>'),
  ),
  ...jpegBlock(0xE2, _iccProfile),
  ...jpegBlock(0xE2, [...ascii.encode('MPF'), 0, 1, 2, 3]),
  ...jpegBlock(0xED, ascii.encode('Photoshop 3.0\x00Paris')),
  ...jpegBlock(0xFE, ascii.encode('taken at home')),
  ...jpegFrame,
  0xFF,
  0xD8,
  ...jpegBlock(0xE1, [
    ...ascii.encode('Exif'),
    0,
    0,
    ...cameraTiff(),
  ]),
  0xFF,
  0xD9,
]);

int? _orientationIn(Uint8List jpeg) {
  var position = 2;
  while (position + 4 <= jpeg.length && jpeg[position + 1] != 0xDA) {
    final length = (jpeg[position + 2] << 8) | jpeg[position + 3];
    if (jpeg[position + 1] == 0xE1) {
      final view = ByteData.sublistView(jpeg, position + 10);
      if (view.getUint16(10) == 0x0112) return view.getUint16(18);
    }
    position += 2 + length;
  }
  return null;
}

bool _contains(List<int> bytes, List<int> part) {
  for (var start = 0; start + part.length <= bytes.length; start++) {
    var index = 0;
    while (index < part.length && bytes[start + index] == part[index]) {
      index++;
    }
    if (index == part.length) return true;
  }
  return false;
}

Uint8List _heic({required bool exifLocated}) {
  final ftyp = isoBox('ftyp', [
    ...ascii.encode('heic'),
    0,
    0,
    0,
    0,
    ...ascii.encode('mif1heic'),
  ]);
  final exif = [0, 0, 0, 6, ...ascii.encode('Exif'), 0, 0, ...cameraTiff()];
  final pixels = ascii.encode('pixels!!');
  Uint8List infe(int id, String type) => isoBox('infe', [2, 0, 0, 0, 0, id, 0, 0, ...ascii.encode(type), 0]);
  Uint8List metaWith(int base) => isoBox('meta', [
    0,
    0,
    0,
    0,
    ...isoBox('hdlr', [
      ...List.filled(8, 0),
      ...ascii.encode('pict'),
      ...List.filled(13, 0),
    ]),
    ...isoBox('iinf', [
      0,
      0,
      0,
      0,
      0,
      2,
      ...infe(1, 'hvc1'),
      ...infe(2, 'Exif'),
    ]),
    ...isoBox('iloc', [
      0,
      0,
      0,
      0,
      0x44,
      0,
      0,
      if (exifLocated) 2 else 1,
      ...[0, 1, 0, 0, 0, 1, ...uint32(base), ...uint32(pixels.length)],
      if (exifLocated) ...[
        ...[0, 2, 0, 0, 0, 1],
        ...uint32(base + pixels.length),
        ...uint32(exif.length),
      ],
    ]),
  ]);
  final base = ftyp.length + metaWith(0).length + 8;
  return Uint8List.fromList([
    ...ftyp,
    ...metaWith(base),
    ...isoBox('mdat', [...pixels, ...exif]),
  ]);
}

Uint8List _heicLocatedBy(List<int> locations) {
  final infe = isoBox('infe', [
    2,
    0,
    0,
    0,
    0,
    1,
    0,
    0,
    ...ascii.encode('Exif'),
    0,
  ]);
  return Uint8List.fromList([
    ...isoBox('ftyp', [...ascii.encode('heic'), 0, 0, 0, 0]),
    ...isoBox('meta', [
      0,
      0,
      0,
      0,
      ...isoBox('iinf', [0, 0, 0, 0, 0, 1, ...infe]),
      ...isoBox('iloc', locations),
    ]),
  ]);
}

void main() {
  test('a JPEG loses its EXIF, XMP, IPTC, comments and trailing picture, '
      'and keeps its frame, its ICC profile and its orientation', () {
    final cleaned = stripMetadata(FileType.jpeg, _cameraJpeg())!;

    expect(
      cleaned,
      Uint8List.fromList([
        0xFF,
        0xD8,
        ...jpegBlock(0xE0, _jfifWithoutThumbnail),
        ...jpegBlock(0xE1, [
          ...ascii.encode('Exif'),
          0,
          0,
          ...ascii.encode('MM'),
          ...[0, 42, 0, 0, 0, 8, 0, 1, 0x01, 0x12, 0, 3, 0, 0, 0, 1, 0, 6],
          ...[0, 0, 0, 0, 0, 0],
        ]),
        ...jpegBlock(0xE2, _iccProfile),
        ...jpegFrame,
      ]),
    );
    expect(_contains(cleaned, gpsLatitude), isFalse, reason: 'GPS position');
    expect(_contains(cleaned, ascii.encode('xmpmeta')), isFalse);
    expect(_contains(cleaned, ascii.encode('Paris')), isFalse);
    expect(_contains(cleaned, ascii.encode('taken at home')), isFalse);
    expect(_orientationIn(cleaned), 6);
  });

  test('a JPEG upright from the start keeps no EXIF block at all', () {
    final cleaned = stripMetadata(FileType.jpeg, _cameraJpeg(orientation: 1))!;

    expect(_contains(cleaned, ascii.encode('Exif')), isFalse);
    expect(cleaned.sublist(cleaned.length - jpegFrame.length), jpegFrame);
  });

  test('a JPEG cut inside a block keeps only the blocks before it', () {
    final whole = _cameraJpeg();
    final cut = Uint8List.sublistView(whole, 0, 40);

    final cleaned = stripMetadata(FileType.jpeg, cut)!;

    expect(cleaned, [
      0xFF,
      0xD8,
      ...jpegBlock(0xE0, _jfifWithoutThumbnail),
      0xFF,
      0xD9,
    ]);
  });

  test('a PNG loses its text, EXIF and time chunks and keeps what a viewer '
      'reads', () {
    final ihdr = Uint8List.sublistView(plainPng, 8, 33);
    final idat = Uint8List.sublistView(plainPng, 33, plainPng.length - 12);
    final iend = Uint8List.sublistView(plainPng, plainPng.length - 12);
    final physical = pngChunk('pHYs', [0, 0, 11, 19, 0, 0, 11, 19, 1]);
    final png = Uint8List.fromList([
      ...plainPng.sublist(0, 8),
      ...ihdr,
      ...pngChunk('tEXt', ascii.encode('Location\x0048.8566,2.3522')),
      ...physical,
      ...pngChunk('eXIf', cameraTiff()),
      ...pngChunk('zTXt', [...ascii.encode('Author'), 0, 0, 1, 2]),
      ...pngChunk('iTXt', [
        ...ascii.encode('XML:com.adobe.xmp'),
        0,
        0,
        0,
        0,
        0,
      ]),
      ...pngChunk('tIME', [7, 234, 10, 11, 12, 0, 0]),
      ...pngChunk('prVt', ascii.encode('private note')),
      ...idat,
      ...iend,
      ...ascii.encode('after the end'),
    ]);

    final cleaned = stripMetadata(FileType.png, png)!;

    expect(
      cleaned,
      Uint8List.fromList([
        ...plainPng.sublist(0, 8),
        ...ihdr,
        ...physical,
        ...idat,
        ...iend,
      ]),
    );
    expect(_contains(cleaned, gpsLatitude), isFalse);
    expect(_contains(cleaned, ascii.encode('48.8566')), isFalse);
  });

  test('a PNG without metadata comes out byte for byte', () {
    expect(stripMetadata(FileType.png, plainPng), plainPng);
  });

  test('a WebP loses its XMP and keeps only the orientation of its EXIF, '
      'with the size of its container written again', () {
    final canvas = [0, 0, 0, 1, 0, 0, 1, 0, 0];
    final webp = webpOf([
      webpChunk('VP8X', [0x0C, ...canvas]),
      webpImageChunk,
      webpChunk('EXIF', cameraTiff()),
      webpChunk('XMP ', ascii.encode('<x:xmpmeta>Paris</x:xmpmeta>')),
    ]);

    final cleaned = stripMetadata(FileType.webp, webp)!;

    expect(
      cleaned,
      webpOf([
        webpChunk('VP8X', [0x08, ...canvas]),
        webpImageChunk,
        webpChunk('EXIF', [
          ...ascii.encode('MM'),
          ...[0, 42, 0, 0, 0, 8, 0, 1, 0x01, 0x12, 0, 3, 0, 0, 0, 1, 0, 6],
          ...[0, 0, 0, 0, 0, 0],
        ]),
      ]),
    );
    expect(
      ByteData.sublistView(cleaned).getUint32(4, Endian.little),
      cleaned.length - 8,
    );
    expect(_contains(cleaned, gpsLatitude), isFalse);
    expect(_contains(cleaned, ascii.encode('Paris')), isFalse);
  });

  test('an upright WebP loses its EXIF chunk and both flags', () {
    final canvas = [0, 0, 0, 1, 0, 0, 1, 0, 0];
    final webp = webpOf([
      webpChunk('VP8X', [0x0C, ...canvas]),
      webpImageChunk,
      webpChunk('EXIF', cameraTiff(orientation: 1)),
      ...[
        for (var i = 0; i < 3; i++) webpChunk('XMP ', [1]),
      ],
    ]);

    expect(
      stripMetadata(FileType.webp, webp),
      webpOf([
        webpChunk('VP8X', [0, ...canvas]),
        webpImageChunk,
      ]),
    );
  });

  test('an HEIC keeps its layout and loses the content of its EXIF item', () {
    final heic = _heic(exifLocated: true);

    final cleaned = stripMetadata(FileType.heic, heic)!;

    expect(cleaned.length, heic.length);
    expect(_contains(cleaned, gpsLatitude), isFalse);
    expect(_contains(cleaned, ascii.encode('pixels!!')), isTrue);
    final exifStart = heic.length - 10 - cameraTiff().length;
    expect(cleaned.sublist(0, exifStart), heic.sublist(0, exifStart));
    expect(cleaned.sublist(exifStart), everyElement(0));
    expect(FileType.heic.matches(cleaned), isTrue);
  });

  test('an HEIC whose EXIF item has no place is refused', () {
    expect(stripMetadata(FileType.heic, _heic(exifLocated: false)), isNull);
  });

  test('an HEIC without a meta box is refused', () {
    final bare = isoBox('ftyp', [...ascii.encode('heic'), 0, 0, 0, 0]);
    expect(stripMetadata(FileType.heic, bare), isNull);
  });

  test('an HEIC whose iloc announces more items than it holds is refused '
      'without walking them', () {
    final heic = _heicLocatedBy([2, 0, 0, 0, 0x44, 0, 0xFF, 0xFF, 0xFF, 0xFF]);
    final clock = Stopwatch()..start();

    final cleaned = stripMetadata(FileType.heic, heic);

    expect(cleaned, isNull);
    expect(
      clock.elapsed,
      lessThan(const Duration(milliseconds: 100)),
      reason: '${heic.length} bytes must not hold the processor',
    );
  });

  test('an HEIC whose items repeat extents of no bytes is refused without '
      'walking them', () {
    final item = [0, 2, 0, 0, 0, 0, 0xFF, 0xFF];
    final heic = _heicLocatedBy([
      1,
      0,
      0,
      0,
      0,
      0,
      0x0F,
      0xA0,
      for (var index = 0; index < 4000; index++) ...item,
    ]);
    final clock = Stopwatch()..start();

    final cleaned = stripMetadata(FileType.heic, heic);

    expect(cleaned, isNull);
    expect(
      clock.elapsed,
      lessThan(const Duration(milliseconds: 100)),
      reason: '${heic.length} bytes must not hold the processor',
    );
  });

  test('an HEIC whose EXIF item starts before the file is refused', () {
    final heic = _heicLocatedBy([
      0,
      0,
      0,
      0,
      0x88,
      0,
      0,
      1,
      ...[0, 1, 0, 0, 0, 1],
      ...List.filled(8, 0xFF),
      ...[0, 0, 0, 0, 0, 0, 0, 4],
    ]);

    expect(stripMetadata(FileType.heic, heic), isNull);
  });

  test('an HEIC whose iloc gives a field a size outside 0, 4 and 8 is '
      'refused', () {
    final heic = _heicLocatedBy([
      0,
      0,
      0,
      0,
      0x22,
      0,
      0,
      1,
      ...[0, 1, 0, 0, 0, 1, 0, 0, 0, 4],
    ]);

    expect(stripMetadata(FileType.heic, heic), isNull);
  });

  test(
    'a large JPEG is cleaned on another isolate to the same bytes',
    () async {
      final padding = jpegBlock(0xFE, List.filled(60000, 0x41));
      final large = Uint8List.fromList([
        ..._cameraJpeg().sublist(0, 2),
        for (var block = 0; block <= offLoopStripBytes ~/ 60000; block++) ...padding,
        ..._cameraJpeg().sublist(2),
      ]);

      final cleaned = await withoutMetadata(FileType.jpeg, large);

      expect(large.length, greaterThan(offLoopStripBytes));
      expect(cleaned, stripMetadata(FileType.jpeg, _cameraJpeg()));
    },
  );

  test('a structure the kit does not read comes back as it came', () async {
    final pdf = Uint8List.fromList(ascii.encode('%PDF-1.7 GPS'));
    expect(identical(await withoutMetadata(FileType.pdf, pdf), pdf), isTrue);
    final text = Uint8List.fromList(ascii.encode('ID3 is not a tag here'));
    expect(identical(await withoutMetadata(FileType.text, text), text), isTrue);
  });

  test('a phone video loses its place in place', () async {
    List<int> box(List<int> type, List<int> body) {
      final size = 8 + body.length;
      return [0, 0, size >> 8 & 0xFF, size & 0xFF, ...type, ...body];
    }

    final place = ascii.encode('+48.8566+002.3522/');
    final video = Uint8List.fromList([
      ...box(ascii.encode('ftyp'), ascii.encode('isom\x00\x00\x02\x00')),
      ...box(ascii.encode('mdat'), List.filled(64, 7)),
      ...box(
        ascii.encode('moov'),
        box(ascii.encode('udta'), box([0xA9, ...ascii.encode('xyz')], place)),
      ),
    ]);

    final cleaned = (await withoutMetadata(FileType.mp4, video))!;

    expect(cleaned.length, video.length);
    expect(
      String.fromCharCodes(cleaned).contains('+48.8566'),
      isFalse,
      reason: 'the place of the video is gone',
    );
    expect(
      cleaned.sublist(0, 8 + 8 + 8 + 64),
      video.sublist(0, 8 + 8 + 8 + 64),
    );
  });

  test('a photo uploaded as binary is cleaned like a photo', () async {
    expect(
      await withoutMetadata(FileType.binary, _cameraJpeg()),
      stripMetadata(FileType.jpeg, _cameraJpeg()),
    );
  });
}
