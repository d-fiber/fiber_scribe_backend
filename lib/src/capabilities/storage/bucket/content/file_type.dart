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

import 'dart:typed_data';

import 'package:engine/kit.dart' as kit;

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
///
/// The checks run in the kit of `scribe/core`, which names each kind as
/// this enum names its values, `png`, `jpeg`, `heic`: a value renamed here
/// must be renamed there.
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

  /// A raw photo, which a camera writes before any processing: a TIFF
  /// (DNG, CR2, NEF, ARW, PEF, SRW), the TIFF of Olympus or Panasonic (ORF,
  /// RW2), or an ISO media file of brand `crx` (CR3). A browser cannot show
  /// it, so it is downloaded.
  raw(
    'application/octet-stream',
    ['dng', 'cr2', 'cr3', 'nef', 'arw', 'orf', 'rw2', 'pef', 'srw'],
    FileFamily.image,
  ),

  /// MP4, an ISO media file of any other brand, M4V and 3GP among them.
  mp4('video/mp4', ['mp4', 'm4v', '3gp', '3g2'], FileFamily.video),

  /// QuickTime, an ISO media file of brand `qt`, or one of its first atoms.
  mov('video/quicktime', ['mov'], FileFamily.video),

  /// WebM, an EBML file.
  webm('video/webm', ['webm'], FileFamily.video),

  /// Matroska, an EBML file, as WebM.
  mkv('video/x-matroska', ['mkv'], FileFamily.video),

  /// AVI, a RIFF container of type `AVI `, which a browser does not play,
  /// so it is downloaded.
  avi('video/x-msvideo', ['avi'], FileFamily.video),

  /// MP3, an ID3 tag or an MPEG frame.
  mp3('audio/mpeg', ['mp3'], FileFamily.audio),

  /// M4A, an ISO media file of an audio brand.
  m4a('audio/mp4', ['m4a'], FileFamily.audio),

  /// WAV, a RIFF container of type `WAVE`.
  wav('audio/wav', ['wav'], FileFamily.audio),

  /// Ogg, signature `OggS`.
  ogg('audio/ogg', ['ogg', 'oga', 'opus'], FileFamily.audio),

  /// FLAC, signature `fLaC`, or the ID3 tag some encoders put first.
  flac('audio/flac', ['flac'], FileFamily.audio),

  /// PDF, signature `%PDF-`.
  pdf('application/pdf', ['pdf'], FileFamily.document),

  /// A Word document, a ZIP of the Office Open XML format.
  docx(
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    ['docx'],
    FileFamily.document,
  ),

  /// An Excel workbook, a ZIP of the Office Open XML format.
  xlsx(
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    ['xlsx'],
    FileFamily.document,
  ),

  /// A PowerPoint presentation, a ZIP of the Office Open XML format.
  pptx(
    'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    ['pptx'],
    FileFamily.document,
  ),

  /// An OpenDocument text, a ZIP whose first entry names it.
  odt('application/vnd.oasis.opendocument.text', ['odt'], FileFamily.document),

  /// An OpenDocument spreadsheet, a ZIP whose first entry names it.
  ods(
    'application/vnd.oasis.opendocument.spreadsheet',
    ['ods'],
    FileFamily.document,
  ),

  /// An OpenDocument presentation, a ZIP whose first entry names it.
  odp(
    'application/vnd.oasis.opendocument.presentation',
    ['odp'],
    FileFamily.document,
  ),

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
  /// is HTML, and an object store cannot add `X-Content-Type-Options`. So
  /// are a [raw] photo and an [avi], which a browser cannot show, and an
  /// office document, which it cannot open.
  bool get isShownInline => switch (family) {
    FileFamily.image ||
    FileFamily.video ||
    FileFamily.audio => this != raw && this != avi,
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
  ///
  /// The check is the one of the kit of `scribe/core` (`fileMatches`), so a
  /// TypeScript server accepts the same files: only the first 12 bytes are
  /// read, except for [text] and [csv], whose every byte must be UTF-8
  /// without a NUL byte. An [mp4] is any ISO media file whose brand no
  /// other type claims, an office document any ZIP, [mkv] the EBML file it
  /// shares with [webm], [raw] a TIFF or a CR3, and [binary] matches
  /// anything.
  ///
  /// ```dart
  /// FileType.png.matches(Uint8List.fromList([0xFF, 0xD8, 0xFF])); // false
  /// ```
  bool matches(Uint8List bytes) => kit.fileMatches(name, bytes);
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
