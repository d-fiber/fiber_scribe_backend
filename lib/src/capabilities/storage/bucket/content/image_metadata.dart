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
import 'dart:isolate';
import 'dart:typed_data';

import 'package:scribe/src/capabilities/storage/bucket/content/file_type.dart';
import 'package:scribe/src/clients/cloud/signing/payload_hash.dart';

/// The bytes of [image], a file of [type], without the metadata a camera
/// or an editor wrote in it, or null when [type] is HEIC or AVIF and its
/// metadata cannot be found for sure.
///
/// A photo taken by a phone carries where it was taken (the GPS position
/// of its EXIF), when, on which device, and often a thumbnail of the
/// picture before it was cropped. Served as it came, a public avatar tells
/// anyone where its owner lives. The pixels are never decoded nor encoded
/// again: only the blocks that hold metadata are dropped, so the picture
/// is the same, byte for byte, and the work stays a walk over its blocks.
///
/// What is kept is what a viewer needs to show the picture as it was
/// meant, and nothing else is copied:
///
/// | Type | Kept | Dropped |
/// | --- | --- | --- |
/// | JPEG | the frame, its tables and scans, JFIF without its thumbnail, the ICC profile, the Adobe colour marker, the orientation | EXIF, XMP, IPTC, comments, every other application block, what follows the end of the image |
/// | PNG | the critical chunks, transparency, colour, gamma, ICC, physical size, animation | text, EXIF, time, every other chunk |
/// | WebP | the image, alpha, animation, ICC, the orientation | EXIF, XMP, every other chunk, with the flags and the size of the RIFF set again |
/// | HEIC, AVIF | everything, in place | the EXIF and XMP items, overwritten with zeros |
///
/// The orientation of a JPEG or a WebP lives in its EXIF: it is written
/// back in an EXIF block of its own, which holds that one value, since a
/// viewer that lost it would show the photo on its side. A PNG loses its
/// EXIF whole, orientation included: a PNG is rarely a photo, and few
/// viewers turn one. HEIC and AVIF turn a picture
/// with boxes of their own, not with EXIF. Their items are addressed by
/// offsets into the file, which removing bytes would move: their content
/// is overwritten instead, and a file whose items cannot be read is
/// refused rather than kept with what they may hold. A JPEG, PNG or WebP
/// cut in the middle of a block keeps the whole blocks before it, so that
/// nothing goes through that was not read. Every other type is returned
/// as it came.
///
/// Above [offLoopHashBytes], the walk runs on another isolate, as the hash
/// of an upload does, so that a large photo does not hold every other
/// request of the process.
///
/// ```dart
/// final clean = await withoutMetadata(FileType.jpeg, photo);
/// // the same picture, without its GPS position
/// ```
Future<Uint8List?> withoutMetadata(FileType type, Uint8List image) async {
  if (!carriesMetadata(type)) return image;
  return image.length < offLoopHashBytes
      ? stripMetadata(type, image)
      : Isolate.run(() => stripMetadata(type, image));
}

/// Whether [withoutMetadata] cleans files of [type], which are then read
/// whole before they are kept.
bool carriesMetadata(FileType type) => switch (type) {
  FileType.jpeg ||
  FileType.png ||
  FileType.webp ||
  FileType.heic ||
  FileType.avif => true,
  _ => false,
};

/// The work of [withoutMetadata], on the calling isolate.
Uint8List? stripMetadata(FileType type, Uint8List image) => switch (type) {
  FileType.jpeg => _Jpeg(image).strip(),
  FileType.png => _stripPng(image),
  FileType.webp => _stripWebp(image),
  FileType.heic || FileType.avif => _HeifItems(image).strip(),
  _ => image,
};

/// The ancillary PNG chunks a viewer needs, kept along with every critical
/// chunk: transparency, colour, gamma, ICC, physical size and animation.
const Set<String> _pngKept = {
  'tRNS',
  'gAMA',
  'cHRM',
  'sRGB',
  'iCCP',
  'cICP',
  'mDCV',
  'cLLI',
  'sBIT',
  'bKGD',
  'pHYs',
  'hIST',
  'sPLT',
  'acTL',
  'fcTL',
  'fdAT',
};

/// The WebP chunks a viewer needs: the header of the extended format, the
/// image, its alpha, its animation and its ICC profile.
const Set<String> _webpKept = {
  'VP8X',
  'VP8 ',
  'VP8L',
  'ALPH',
  'ANIM',
  'ANMF',
  'ICCP',
};

/// [png] without the chunks outside [_pngKept] that are not critical,
/// ending at its `IEND` chunk or at its last whole chunk.
///
/// A critical chunk, whose name starts with an upper-case letter, is one a
/// decoder cannot skip, so it is always kept.
Uint8List _stripPng(Uint8List png) {
  final out = BytesBuilder(copy: false)..add(Uint8List.sublistView(png, 0, 8));
  final view = ByteData.sublistView(png);
  var position = 8;
  while (position + 12 <= png.length) {
    final length = view.getUint32(position);
    if (length > png.length - position - 12) break;
    final end = position + 12 + length;
    final name = latin1.decode(
      Uint8List.sublistView(png, position + 4, position + 8),
    );
    final critical = png[position + 4] & 0x20 == 0;
    if (critical || _pngKept.contains(name)) {
      out.add(Uint8List.sublistView(png, position, end));
    }
    if (name == 'IEND') break;
    position = end;
  }
  return out.takeBytes();
}

/// [webp] with only the chunks of [_webpKept], its EXIF reduced to the
/// orientation when the picture is turned, the flags of its `VP8X` header
/// set to match, and the size of its RIFF container written again;
/// whatever follows the container is dropped.
Uint8List _stripWebp(Uint8List webp) {
  final chunks = _webpChunks(webp);
  int? orientation;
  for (final (name, payload) in chunks) {
    if (name == 'EXIF') orientation ??= _turnOf(payload);
  }
  final out = BytesBuilder(copy: false)
    ..add(Uint8List.sublistView(webp, 0, 4))
    ..add(Uint8List(4))
    ..add(Uint8List.sublistView(webp, 8, 12));
  void add(String name, List<int> payload) {
    final size = ByteData(4)..setUint32(0, payload.length, Endian.little);
    out
      ..add(ascii.encode(name))
      ..add(size.buffer.asUint8List())
      ..add(payload);
    if (payload.length.isOdd) out.addByte(0);
  }

  var turned = false;
  for (final (name, payload) in chunks) {
    if (name == 'VP8X' && payload.isNotEmpty) {
      final header = Uint8List.fromList(payload);
      header[0] &= orientation == null ? ~0x0C : ~0x04;
      add(name, header);
    } else if (name == 'EXIF' && orientation != null && !turned) {
      turned = true;
      add(name, _orientationTiff(orientation));
    } else if (_webpKept.contains(name)) {
      add(name, payload);
    }
  }
  final stripped = out.takeBytes();
  ByteData.sublistView(
    stripped,
  ).setUint32(4, stripped.length - 8, Endian.little);
  return stripped;
}

/// The name and payload of each whole chunk of the RIFF container [webp],
/// in order, up to the size the container announces.
List<(String, Uint8List)> _webpChunks(Uint8List webp) {
  final view = ByteData.sublistView(webp);
  final end = (8 + view.getUint32(4, Endian.little)).clamp(12, webp.length);
  final chunks = <(String, Uint8List)>[];
  var position = 12;
  while (position + 8 <= end) {
    final size = view.getUint32(position + 4, Endian.little);
    if (size > end - position - 8) break;
    chunks.add((
      latin1.decode(Uint8List.sublistView(webp, position, position + 4)),
      Uint8List.sublistView(webp, position + 8, position + 8 + size),
    ));
    position += 8 + size + (size & 1);
  }
  return chunks;
}

/// A JPEG being walked block by block, from its start-of-image marker to
/// its end-of-image marker, into a copy without its metadata.
final class _Jpeg {
  /// A walk over [_bytes], which start with `FF D8`.
  _Jpeg(this._bytes) : _view = ByteData.sublistView(_bytes);

  /// The JPEG as it came.
  final Uint8List _bytes;

  /// [_bytes], read as big-endian numbers.
  final ByteData _view;

  /// The copy being written.
  final BytesBuilder _out = BytesBuilder(copy: false);

  /// The copy of the JPEG without its metadata.
  ///
  /// The entropy-coded data of a scan is copied as it is, up to the next
  /// marker, which is how a progressive JPEG carries its tables between
  /// two scans. The walk stops at the end-of-image marker, so that the
  /// second picture a phone appends after it, with an EXIF of its own, is
  /// dropped too, and at the first block cut short.
  Uint8List strip() {
    _out.add(const [0xFF, 0xD8]);
    var position = 2;
    while (position + 2 <= _bytes.length && _bytes[position] == 0xFF) {
      final marker = _bytes[position + 1];
      if (marker == 0xFF) {
        position++;
        continue;
      }
      if (marker == 0xD9) break;
      if (marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7)) {
        _out.add([0xFF, marker]);
        position += 2;
        continue;
      }
      if (position + 4 > _bytes.length) break;
      final length = _view.getUint16(position + 2);
      final end = position + 2 + length;
      if (length < 2 || end > _bytes.length) break;
      _keep(marker, Uint8List.sublistView(_bytes, position + 4, end));
      position = marker == 0xDA ? _copyScan(end) : end;
    }
    _out.add(const [0xFF, 0xD9]);
    return _out.takeBytes();
  }

  /// Writes the block [marker] with [payload] to the copy when a viewer
  /// needs it, or what stands for it.
  ///
  /// JFIF is kept without its thumbnail, which may show the picture before
  /// it was cropped; the EXIF block gives way to one holding only the
  /// orientation, when it is not the default; the ICC profile and the
  /// Adobe marker, which says how the colours of a CMYK JPEG are stored,
  /// are kept. Every other application block and every comment is dropped;
  /// every block that is not an application block or a comment is kept.
  void _keep(int marker, Uint8List payload) {
    switch (marker) {
      case 0xE0 when _startsWith(payload, 'JFIF\x00') && payload.length >= 14:
        _block(marker, [...payload.sublist(0, 12), 0, 0]);
      case 0xE1 when _startsWith(payload, 'Exif\x00\x00'):
        if (_turnOf(payload) case final orientation?) {
          _block(marker, [
            ...ascii.encode('Exif'),
            0,
            0,
            ..._orientationTiff(orientation),
          ]);
        }
      case 0xE2 when _startsWith(payload, 'ICC_PROFILE\x00'):
      case 0xEE when _startsWith(payload, 'Adobe'):
        _block(marker, payload);
      case >= 0xE0 && <= 0xEF || 0xFE:
        break;
      default:
        _block(marker, payload);
    }
  }

  /// Copies the entropy-coded data that starts at [start] to the next
  /// marker, or to the end of the file, and answers where it stopped.
  ///
  /// A `FF` in the data is followed by `00`, a restart marker or another
  /// `FF`; anything else is the marker that ends the scan.
  int _copyScan(int start) {
    var position = start;
    while (true) {
      position = _bytes.indexOf(0xFF, position);
      if (position < 0 || position + 1 >= _bytes.length) {
        _out.add(Uint8List.sublistView(_bytes, start));
        return _bytes.length;
      }
      final next = _bytes[position + 1];
      if (next == 0x00 || (next >= 0xD0 && next <= 0xD7)) {
        position += 2;
      } else if (next == 0xFF) {
        position++;
      } else {
        _out.add(Uint8List.sublistView(_bytes, start, position));
        return position;
      }
    }
  }

  /// Writes the block [marker] with [payload] and its length.
  void _block(int marker, List<int> payload) {
    final length = payload.length + 2;
    _out
      ..add([0xFF, marker, length >> 8, length & 0xFF])
      ..add(payload);
  }
}

/// The orientation the TIFF structure [tiff] of an EXIF block holds in its
/// first directory, from 1 to 8, or null when it holds none or cannot be
/// read.
int? _orientationOf(Uint8List tiff) {
  if (tiff.length < 8) return null;
  final Endian order;
  if (tiff[0] == 0x49 && tiff[1] == 0x49) {
    order = Endian.little;
  } else if (tiff[0] == 0x4D && tiff[1] == 0x4D) {
    order = Endian.big;
  } else {
    return null;
  }
  final view = ByteData.sublistView(tiff);
  final directory = view.getUint32(4, order);
  if (directory + 2 > tiff.length) return null;
  final count = view.getUint16(directory, order);
  for (var index = 0; index < count; index++) {
    final entry = directory + 2 + index * 12;
    if (entry + 12 > tiff.length) return null;
    if (view.getUint16(entry, order) == 0x0112 &&
        view.getUint16(entry + 2, order) == 3) {
      final value = view.getUint16(entry + 8, order);
      return value >= 1 && value <= 8 ? value : null;
    }
  }
  return null;
}

/// A TIFF structure that holds [orientation] and nothing else, as an EXIF
/// block carries it: a big-endian header and one directory of one entry.
Uint8List _orientationTiff(int orientation) => Uint8List.fromList([
  ...ascii.encode('MM'),
  ...[0, 42, 0, 0, 0, 8],
  ...[0, 1],
  ...[0x01, 0x12, 0, 3, 0, 0, 0, 1, 0, orientation, 0, 0],
  ...[0, 0, 0, 0],
]);

/// The orientation an EXIF payload holds when it turns the picture, from
/// 2 to 8, or null; the payload starts with its TIFF structure, or with
/// `Exif` and two zeros before it.
int? _turnOf(Uint8List exif) {
  final tiff = _startsWith(exif, 'Exif\x00\x00')
      ? Uint8List.sublistView(exif, 6)
      : exif;
  final orientation = _orientationOf(tiff);
  return orientation == 1 ? null : orientation;
}

/// Whether [bytes] start with the Latin-1 [text].
bool _startsWith(Uint8List bytes, String text) {
  if (bytes.length < text.length) return false;
  for (var index = 0; index < text.length; index++) {
    if (bytes[index] != text.codeUnitAt(index)) return false;
  }
  return true;
}

/// The EXIF and XMP items of an HEIF file, HEIC or AVIF, found through its
/// `meta` box and overwritten with zeros in a copy.
///
/// The `iinf` box names each item and its type, `Exif`, or `mime` with the
/// content type of XMP; the `iloc` box says where the bytes of each item
/// are, in the file or in the `idat` box of `meta`. Nothing moves, so
/// every offset of the file stays true.
final class _HeifItems {
  /// The items of [_bytes].
  _HeifItems(this._bytes);

  /// The file as it came.
  final Uint8List _bytes;

  /// The copy without its EXIF and XMP, or null when its `meta` box, its
  /// item list or the place of one of those items cannot be read.
  Uint8List? strip() {
    final copy = Uint8List.fromList(_bytes);
    final meta = _child(copy, 0, copy.length, 'meta');
    if (meta == null) return null;
    final children = meta.$1 + 4;
    final info = _child(copy, children, meta.$2, 'iinf');
    final locations = _child(copy, children, meta.$2, 'iloc');
    if (info == null) return copy;
    final targets = _metadataItems(copy, info.$1, info.$2);
    if (targets == null) return null;
    if (targets.isEmpty) return copy;
    if (locations == null) return null;
    final data = _child(copy, children, meta.$2, 'idat');
    final cleared = _clear(copy, locations.$1, locations.$2, targets, data);
    return cleared ? copy : null;
  }

  /// The start and end of the payload of the first box named [name]
  /// between [from] and [to] of [bytes], or null.
  static (int, int)? _child(Uint8List bytes, int from, int to, String name) {
    final view = ByteData.sublistView(bytes);
    var position = from;
    while (position + 8 <= to) {
      var size = view.getUint32(position);
      var header = 8;
      if (size == 1) {
        if (position + 16 > to) return null;
        size = view.getUint64(position + 8);
        header = 16;
      } else if (size == 0) {
        size = to - position;
      }
      if (size < header || size > to - position) return null;
      if (_startsWith(Uint8List.sublistView(bytes, position + 4), name)) {
        return (position + header, position + size);
      }
      position += size;
    }
    return null;
  }

  /// The identifiers of the EXIF and XMP items the `iinf` payload between
  /// [start] and [end] lists, or null when it cannot be read.
  ///
  /// The name and the content type of an entry are read up to the end of
  /// its box, never in the boxes after it, so that each byte of the file
  /// is read once whatever the entries hold.
  static Set<int>? _metadataItems(Uint8List bytes, int start, int end) {
    final view = ByteData.sublistView(bytes);
    if (start + 4 > end) return null;
    final version = bytes[start];
    var position = start + 4 + (version == 0 ? 2 : 4);
    final targets = <int>{};
    while (position + 8 <= end) {
      final size = view.getUint32(position);
      if (size < 8 || size > end - position) return null;
      final boxEnd = position + size;
      if (_startsWith(Uint8List.sublistView(bytes, position + 4), 'infe')) {
        final entryVersion = bytes[position + 8];
        if (entryVersion >= 2) {
          var cursor = position + 12;
          final idBytes = entryVersion == 2 ? 2 : 4;
          if (cursor + idBytes + 6 > boxEnd) return null;
          final id = idBytes == 2
              ? view.getUint16(cursor)
              : view.getUint32(cursor);
          cursor += idBytes + 2;
          final type = latin1.decode(bytes.sublist(cursor, cursor + 4));
          cursor += 4;
          final entry = Uint8List.sublistView(bytes, 0, boxEnd);
          final nameEnd = entry.indexOf(0, cursor);
          final contentStart = nameEnd < 0 ? boxEnd : nameEnd + 1;
          final contentEnd = entry.indexOf(0, contentStart);
          final contentType = latin1.decode(
            entry.sublist(contentStart, contentEnd < 0 ? boxEnd : contentEnd),
          );
          if (type == 'Exif' ||
              (type == 'mime' && contentType == 'application/rdf+xml')) {
            targets.add(id);
          }
        }
      }
      position = boxEnd;
    }
    return targets;
  }

  /// Overwrites with zeros the extents of [targets] the `iloc` payload
  /// between [start] and [end] places, in the file or in the `idat`
  /// payload [data], and answers whether every one of them was found.
  ///
  /// The counts of items and extents are read from the file, up to four
  /// billion items of 65535 extents each: every count is checked against
  /// the bytes left in the box before it is walked, so a file of a few
  /// bytes that announces more cannot hold the processor, and an `iloc`
  /// whose field sizes are not 0, 4 or 8 bytes, as the format allows, or
  /// whose extent starts outside its file, is refused.
  static bool _clear(
    Uint8List bytes,
    int start,
    int end,
    Set<int> targets,
    (int, int)? data,
  ) {
    final reader = _Reader(bytes, start, end);
    final version = reader.byte();
    reader.skip(3);
    final sizes = reader.byte();
    final offsetSize = sizes >> 4;
    final lengthSize = sizes & 0x0F;
    final bases = reader.byte();
    final baseSize = bases >> 4;
    final indexSize = version == 0 ? 0 : bases & 0x0F;
    final fieldSizes = [offsetSize, lengthSize, baseSize, indexSize];
    if (!fieldSizes.every(_heifFieldSizes.contains)) return false;
    final idSize = version < 2 ? 2 : 4;
    final count = reader.number(idSize);
    final itemSize = idSize + (version == 0 ? 0 : 2) + 2 + baseSize + 2;
    final extentSize = indexSize + offsetSize + lengthSize;
    if (!reader.isValid || count * itemSize > reader.remaining) return false;
    final found = <int>{};
    for (var item = 0; item < count; item++) {
      final id = reader.number(idSize);
      final method = version == 0 ? 0 : reader.number(2) & 0x0F;
      reader.skip(2);
      final base = reader.number(baseSize);
      final extents = reader.number(2);
      if (!reader.isValid ||
          extents * extentSize > reader.remaining ||
          (extentSize == 0 && extents > 1)) {
        return false;
      }
      for (var extent = 0; extent < extents; extent++) {
        reader.skip(indexSize);
        final offset = base + reader.number(offsetSize);
        final length = reader.number(lengthSize);
        if (!reader.isValid) return false;
        if (!targets.contains(id)) continue;
        final origin = switch (method) {
          0 => 0,
          1 when data != null => data.$1,
          _ => -1,
        };
        final limit = method == 0 ? bytes.length : data?.$2 ?? 0;
        if (origin < 0 || offset < 0 || length <= 0) return false;
        if (offset > limit - origin || length > limit - origin - offset) {
          return false;
        }
        bytes.fillRange(origin + offset, origin + offset + length, 0);
      }
      if (targets.contains(id)) found.add(id);
    }
    return reader.isValid && found.length == targets.length;
  }
}

/// The sizes in bytes an `iloc` box may give its offsets, lengths, bases
/// and indexes.
const Set<int> _heifFieldSizes = {0, 4, 8};

/// A reader of big-endian numbers of 0 to 8 bytes between two positions of
/// a file, which turns invalid instead of reading past its end.
final class _Reader {
  /// A reader of [_bytes] from [_position] to [_end].
  _Reader(this._bytes, this._position, this._end);

  /// The file being read.
  final Uint8List _bytes;

  /// The next byte to read.
  int _position;

  /// Where reading stops.
  final int _end;

  /// Whether every read so far stayed before [_end].
  bool get isValid => _position <= _end;

  /// The number of bytes left to read, zero once the reader is invalid.
  int get remaining => isValid ? _end - _position : 0;

  /// The next byte, or zero past the end.
  int byte() => number(1);

  /// Moves past [count] bytes.
  void skip(int count) => _position += count;

  /// The next number of [size] bytes, big-endian, or zero past the end.
  int number(int size) {
    if (_position + size > _end) {
      _position = _end + 1;
      return 0;
    }
    var value = 0;
    for (var index = 0; index < size; index++) {
      value = (value << 8) | _bytes[_position + index];
    }
    _position += size;
    return value;
  }
}
