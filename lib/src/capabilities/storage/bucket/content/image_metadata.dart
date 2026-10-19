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

import 'dart:isolate';
import 'dart:typed_data';

import 'package:engine/kit.dart' as kit;
import 'package:scribe/src/capabilities/storage/bucket/content/file_type.dart';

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
/// The walk runs in the kit of `scribe/core` ([stripMetadata]), in about
/// 0.35 ms per MiB copies included; from [offLoopStripBytes] it runs on
/// another isolate, so that a large photo does not hold every other request
/// of the process.
///
/// ```dart
/// final clean = await withoutMetadata(FileType.jpeg, photo);
/// // the same picture, without its GPS position
/// ```
Future<Uint8List?> withoutMetadata(FileType type, Uint8List image) async {
  if (!carriesMetadata(type)) return image;
  return image.length < offLoopStripBytes
      ? stripMetadata(type, image)
      : Isolate.run(() => stripMetadata(type, image));
}

/// The size from which [withoutMetadata] strips on another isolate, 2 MiB.
///
/// The kit walks an image in about 0.35 ms per MiB, the copies in and out
/// of it included (measured on an Apple M-series Mac, 2026-10-20): 2 MiB
/// hold the event loop under a millisecond, while `Isolate.run` costs a
/// copy of the image and about a fifth of a millisecond more, which only
/// pays for itself above that.
const int offLoopStripBytes = 2 * 1024 * 1024;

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

/// The work of [withoutMetadata], on the calling isolate, done by the kit
/// of `scribe/core` (`stripFileMetadata`), so that a TypeScript server keeps
/// the same bytes of the same upload.
///
/// The file is copied once into the kit and the cleaned file once out of
/// it; a type that carries no metadata comes back as it came, without a
/// copy.
Uint8List? stripMetadata(FileType type, Uint8List image) =>
    switch (kit.stripFileMetadata(type.name, image)) {
      kit.UnchangedFile() => image,
      kit.CleanedFile(:final bytes) => bytes,
      kit.RefusedFile() => null,
    };
