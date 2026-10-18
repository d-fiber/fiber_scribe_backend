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

/// The kinds of file a `BucketClient` accepts, with what each is served as and how
/// its first bytes are checked.
///
/// The type comes from the extension of the name sent, and the bytes must
/// then carry the signature of that type: a `payload.png` that is not a
/// PNG is refused before it reaches the bucket, instead of being served
/// under a type the browser trusts. Every type here has a check; the list
/// is short on purpose. SVG, HTML and JSON are not in it, because a browser
/// runs or renders them: sent to a client that accepts [binary], they are
/// served as `application/octet-stream`, to be downloaded.
enum FileType {
  /// PNG, signature `89 50 4E 47 0D 0A 1A 0A`.
  png('image/png', ['png'], FileFamily.image),

  /// JPEG, signature `FF D8 FF`.
  jpeg('image/jpeg', ['jpg', 'jpeg'], FileFamily.image),

  /// GIF, signature `GIF87a` or `GIF89a`.
  gif('image/gif', ['gif'], FileFamily.image),

  /// WebP, a RIFF container of type `WEBP`.
  webp('image/webp', ['webp'], FileFamily.image),

  /// BMP, signature `BM`.
  bmp('image/bmp', ['bmp'], FileFamily.image),

  /// ICO, signature `00 00 01 00`.
  ico('image/x-icon', ['ico'], FileFamily.image),

  /// TIFF, signature `II*` or `MM*`.
  tiff('image/tiff', ['tif', 'tiff'], FileFamily.image),

  /// AVIF, an ISO media file of brand `avif` or `avis`.
  avif('image/avif', ['avif'], FileFamily.image),

  /// HEIC and HEIF, an ISO media file of an HEIF brand.
  heic('image/heic', ['heic', 'heif'], FileFamily.image),

  /// MP4, an ISO media file of any other brand.
  mp4('video/mp4', ['mp4', 'm4v'], FileFamily.video),

  /// QuickTime, an ISO media file of brand `qt`, or one of its first atoms.
  mov('video/quicktime', ['mov'], FileFamily.video),

  /// WebM, an EBML file.
  webm('video/webm', ['webm'], FileFamily.video),

  /// MP3, an ID3 tag or an MPEG frame.
  mp3('audio/mpeg', ['mp3'], FileFamily.audio),

  /// M4A, an ISO media file of an audio brand.
  m4a('audio/mp4', ['m4a'], FileFamily.audio),

  /// WAV, a RIFF container of type `WAVE`.
  wav('audio/wav', ['wav'], FileFamily.audio),

  /// Ogg, signature `OggS`.
  ogg('audio/ogg', ['ogg', 'oga', 'opus'], FileFamily.audio),

  /// PDF, signature `%PDF-`.
  pdf('application/pdf', ['pdf'], FileFamily.document),

  /// Plain text, UTF-8 without a NUL byte.
  text('text/plain; charset=utf-8', ['txt'], FileFamily.document),

  /// CSV, UTF-8 without a NUL byte.
  csv('text/csv; charset=utf-8', ['csv'], FileFamily.document),

  /// ZIP, signature `PK` followed by a local, empty or spanned header.
  zip('application/zip', ['zip'], FileFamily.archive),

  /// Anything else, unchecked, always downloaded rather than shown.
  binary('application/octet-stream', [], FileFamily.other);

  /// A type served as [contentType], named by [extensions], of [family].
  const FileType(this.contentType, this.extensions, this.family);

  /// The `Content-Type` the object is served with.
  final String contentType;

  /// The extensions that name this type, in lower case, without the dot.
  final List<String> extensions;

  /// The family of this type; only an image upload carries a preview.
  final FileFamily family;

  /// Whether a browser shows this type in the page, rather than download
  /// it.
  ///
  /// Text is downloaded too: served inline, an old browser could guess it
  /// is HTML, and an object store cannot add `X-Content-Type-Options`.
  bool get isShownInline => switch (family) {
    FileFamily.image || FileFamily.video || FileFamily.audio => true,
    FileFamily.document => this == pdf,
    FileFamily.archive || FileFamily.other => false,
  };

  /// The type the extension of [filename] names among [accepted], or null.
  ///
  /// A name whose extension no type claims is [binary] when [accepted]
  /// holds it.
  static FileType? forName(String filename, Iterable<FileType> accepted) {
    final dot = filename.lastIndexOf('.');
    final extension = dot < 0 ? '' : filename.substring(dot + 1).toLowerCase();
    for (final type in accepted) {
      if (type.extensions.contains(extension)) return type;
    }
    final claimed = values.any((type) => type.extensions.contains(extension));
    return !claimed && accepted.contains(binary) ? binary : null;
  }

  /// Whether [bytes] start the way this type does.
  bool matches(Uint8List bytes) => switch (this) {
    png => _starts(bytes, const [
      0x89,
      0x50,
      0x4E,
      0x47,
      0x0D,
      0x0A,
      0x1A,
      0x0A,
    ]),
    jpeg => _starts(bytes, const [0xFF, 0xD8, 0xFF]),
    gif => _ascii(bytes, 0, 'GIF87a') || _ascii(bytes, 0, 'GIF89a'),
    webp => _ascii(bytes, 0, 'RIFF') && _ascii(bytes, 8, 'WEBP'),
    bmp => _ascii(bytes, 0, 'BM'),
    ico => _starts(bytes, const [0x00, 0x00, 0x01, 0x00]),
    tiff =>
      _starts(bytes, const [0x49, 0x49, 0x2A, 0x00]) ||
          _starts(bytes, const [0x4D, 0x4D, 0x00, 0x2A]),
    avif => _brand(bytes, _avifBrands),
    heic => _brand(bytes, _heifBrands),
    mp4 =>
      _ascii(bytes, 4, 'ftyp') &&
          !_brand(bytes, {
            ..._avifBrands,
            ..._heifBrands,
            ..._audioBrands,
            'qt  ',
          }),
    mov => _brand(bytes, const {'qt  '}) || _quickTimeAtom(bytes),
    webm => _starts(bytes, const [0x1A, 0x45, 0xDF, 0xA3]),
    mp3 =>
      _ascii(bytes, 0, 'ID3') ||
          (bytes.length > 1 && bytes[0] == 0xFF && bytes[1] & 0xE0 == 0xE0),
    m4a => _brand(bytes, _audioBrands),
    wav => _ascii(bytes, 0, 'RIFF') && _ascii(bytes, 8, 'WAVE'),
    ogg => _ascii(bytes, 0, 'OggS'),
    pdf => _ascii(bytes, 0, '%PDF-'),
    text || csv => _isText(bytes),
    zip =>
      _starts(bytes, const [0x50, 0x4B, 0x03, 0x04]) ||
          _starts(bytes, const [0x50, 0x4B, 0x05, 0x06]) ||
          _starts(bytes, const [0x50, 0x4B, 0x07, 0x08]),
    binary => true,
  };

  /// The `ftyp` brands of an AVIF image.
  static const Set<String> _avifBrands = {'avif', 'avis'};

  /// The `ftyp` brands of an HEIC or HEIF image.
  static const Set<String> _heifBrands = {
    'heic',
    'heix',
    'hevc',
    'hevx',
    'heim',
    'heis',
    'mif1',
    'msf1',
  };

  /// The `ftyp` brands of an M4A sound.
  static const Set<String> _audioBrands = {'M4A ', 'M4B ', 'M4P '};

  /// Whether [bytes] start with [signature].
  static bool _starts(Uint8List bytes, List<int> signature) {
    if (bytes.length < signature.length) return false;
    for (var index = 0; index < signature.length; index++) {
      if (bytes[index] != signature[index]) return false;
    }
    return true;
  }

  /// Whether [bytes] hold the ASCII [text] at [offset].
  static bool _ascii(Uint8List bytes, int offset, String text) =>
      bytes.length >= offset + text.length &&
      _starts(Uint8List.sublistView(bytes, offset), ascii.encode(text));

  /// Whether [bytes] open an ISO media file whose major brand is one of
  /// [brands].
  static bool _brand(Uint8List bytes, Set<String> brands) =>
      _ascii(bytes, 4, 'ftyp') &&
      bytes.length >= 12 &&
      brands.contains(latin1.decode(Uint8List.sublistView(bytes, 8, 12)));

  /// Whether [bytes] open with one of the atoms an old QuickTime file
  /// starts with, which has no `ftyp`.
  static bool _quickTimeAtom(Uint8List bytes) =>
      bytes.length >= 8 &&
      const {'moov', 'mdat', 'wide', 'free', 'skip'}.contains(
        latin1.decode(Uint8List.sublistView(bytes, 4, 8)),
      );

  /// Whether [bytes] are valid UTF-8 without a NUL byte.
  static bool _isText(Uint8List bytes) {
    if (bytes.contains(0)) return false;
    try {
      utf8.decode(bytes);
      return true;
    } on FormatException {
      return false;
    }
  }
}

/// The family of a [FileType].
enum FileFamily {
  /// Pictures, the only family whose upload may carry a blurhash.
  image,

  /// Moving pictures.
  video,

  /// Sound.
  audio,

  /// Documents to read.
  document,

  /// Archives.
  archive,

  /// Anything else.
  other,
}
