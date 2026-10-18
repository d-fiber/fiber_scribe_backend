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

/// A JPEG of two by two pixels from its start-of-frame block to its
/// end-of-image marker, with no metadata, written by an image editor.
final Uint8List jpegFrame = base64.decode(
  '/8AAEQgAAgACAwEiAAIRAQMRAf/EAB8AAAEFAQEBAQEBAAAAAAAAAAABAgMEBQYHCAkKC//E'
  'ALUQAAIBAwMCBAMFBQQEAAABfQECAwAEEQUSITFBBhNRYQcicRQygZGhCCNCscEVUtHwJDNi'
  'coIJChYXGBkaJSYnKCkqNDU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6'
  'g4SFhoeIiYqSk5SVlpeYmZqio6Slpqeoqaqys7S1tre4ubrCw8TFxsfIycrS09TV1tfY2drh'
  '4uPk5ebn6Onq8fLz9PX29/j5+v/EAB8BAAMBAQEBAQEBAQEAAAAAAAABAgMEBQYHCAkKC//E'
  'ALURAAIBAgQEAwQHBQQEAAECdwABAgMRBAUhMQYSQVEHYXETIjKBCBRCkaGxwQkjM1LwFWJy'
  '0QoWJDThJfEXGBkaJicoKSo1Njc4OTpDREVGR0hJSlNUVVZXWFlaY2RlZmdoaWpzdHV2d3h5'
  'eoKDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ'
  '2uLj5OXm5+jp6vLz9PX29/j5+v/bAEMABgYGBgYGCgYGCg4KCgoOEg4ODg4SFxISEhISFxwX'
  'FxcXFxccHBwcHBwcHCIiIiIiIicnJycnLCwsLCwsLCwsLP/bAEMBBwcHCwoLEwoKEy4fGh8u'
  'Li4uLi4uLi4uLi4uLi4uLi4uLi4uLi4uLi4uLi4uLi4uLi4uLi4uLi4uLi4uLi4uLv/dAAQA'
  'Af/aAAwDAQACEQMRAD8A0dO/5B9t/wBck/8AQRVyqenf8g+2/wCuSf8AoIq5X5udZ//Z',
);

/// A PNG of two by two pixels, with its header, its data and its end, and
/// nothing else.
final Uint8List plainPng = base64.decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAAEUlEQVR4nGP4z8DA8B+MgBgA'
  'HfAD/dPQfSYAAAAASUVORK5CYII=',
);

/// The lossless image chunk of a WebP of two by two pixels.
final Uint8List webpImageChunk = base64.decode(
  'VlA4TBEAAAAvAUAAAA+w//Mf8x8VMqL/AQA=',
);

/// The latitude of the place a test photo was taken, 48 degrees 51
/// minutes 24 seconds, as the three rationals of an EXIF GPS directory.
const List<int> gpsLatitude = [
  0,
  0,
  0,
  48,
  0,
  0,
  0,
  1,
  0,
  0,
  0,
  51,
  0,
  0,
  0,
  1,
  0,
  0,
  0,
  24,
  0,
  0,
  0,
  1,
];

/// A big-endian TIFF structure as a camera writes it in EXIF: an
/// [orientation], and a GPS directory that holds [gpsLatitude].
Uint8List cameraTiff({int orientation = 6}) => Uint8List.fromList([
  ...ascii.encode('MM'),
  ...[0, 42, 0, 0, 0, 8],
  ...[0, 2],
  ...[0x01, 0x12, 0, 3, 0, 0, 0, 1, 0, orientation, 0, 0],
  ...[0x88, 0x25, 0, 4, 0, 0, 0, 1, 0, 0, 0, 38],
  ...[0, 0, 0, 0],
  ...[0, 2],
  ...[0, 1, 0, 2, 0, 0, 0, 2, 0x4E, 0, 0, 0],
  ...[0, 2, 0, 5, 0, 0, 0, 3, 0, 0, 0, 68],
  ...[0, 0, 0, 0],
  ...gpsLatitude,
]);

/// The JPEG block [marker] holding [payload].
Uint8List jpegBlock(int marker, List<int> payload) => Uint8List.fromList([
  0xFF,
  marker,
  (payload.length + 2) >> 8,
  (payload.length + 2) & 0xFF,
  ...payload,
]);

/// The PNG chunk [name] holding [data], with its CRC.
Uint8List pngChunk(String name, List<int> data) {
  final body = [...ascii.encode(name), ...data];
  return Uint8List.fromList([
    ...uint32(data.length),
    ...body,
    ...uint32(_crc(body)),
  ]);
}

/// The WebP chunk [name] holding [data], padded to an even size.
Uint8List webpChunk(String name, List<int> data) => Uint8List.fromList([
  ...ascii.encode(name),
  ...uint32(data.length).reversed,
  ...data,
  if (data.length.isOdd) 0,
]);

/// The RIFF container of a WebP holding [chunks].
Uint8List webpOf(List<Uint8List> chunks) {
  final body = [...ascii.encode('WEBP'), for (final c in chunks) ...c];
  return Uint8List.fromList([
    ...ascii.encode('RIFF'),
    ...uint32(body.length).reversed,
    ...body,
  ]);
}

/// The ISO media box [name] holding [payload].
Uint8List isoBox(String name, List<int> payload) => Uint8List.fromList([
  ...uint32(payload.length + 8),
  ...ascii.encode(name),
  ...payload,
]);

/// [value] as four big-endian bytes.
List<int> uint32(int value) => [
  (value >> 24) & 0xFF,
  (value >> 16) & 0xFF,
  (value >> 8) & 0xFF,
  value & 0xFF,
];

/// The CRC-32 of [bytes], as PNG computes it.
int _crc(List<int> bytes) {
  var crc = 0xFFFFFFFF;
  for (final byte in bytes) {
    crc ^= byte;
    for (var bit = 0; bit < 8; bit++) {
      crc = crc & 1 == 1 ? (crc >> 1) ^ 0xEDB88320 : crc >> 1;
    }
  }
  return crc ^ 0xFFFFFFFF;
}
