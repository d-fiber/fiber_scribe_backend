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

/// The bytes of [file], uploaded as [type], without the metadata a camera,
/// a phone, a recorder or an editor wrote in it, or null when its
/// structure cannot be read where metadata may hide.
///
/// A photo taken by a phone carries where it was taken (the GPS position
/// of its EXIF), when, on which device, and often a thumbnail of the
/// picture before it was cropped; a video carries the same in its `moov`
/// box, a song its tags, a raw photo its GPS directory. Served as it came,
/// a public file tells anyone where its owner lives. Nothing is decoded:
/// only the blocks that hold metadata are dropped or overwritten, so the
/// picture, the video or the sound stay the same, and the work stays a walk
/// over the blocks.
///
/// The kit of `scribe/core` picks the cleaner by the first bytes of the
/// file, whatever its extension, so that a photo uploaded as `binary` is
/// cleaned like any photo:
///
/// | Structure | Formats | How |
/// | --- | --- | --- |
/// | JPEG, PNG, WebP | JPEG, PNG, APNG, WebP | copied without EXIF, XMP, IPTC, text and comments, the orientation kept |
/// | GIF | GIF | copied without comments and unknown application blocks, the loop kept |
/// | HEIF | HEIC, AVIF | in place: the EXIF and XMP items overwritten with zeros |
/// | TIFF | TIFF, BigTIFF, DNG, NEF, ARW, CR2, PEF, ORF, RW2 | in place: the GPS directory emptied, names, serial numbers, dates and notes zeroed, make and model kept |
/// | ISO media | MP4, MOV, 3GP, M4A, M4V, CR3 | in place: `udta`, `meta` and XMP boxes become `free`, the times set to zero, the samples of a GPS track (`GoPro`, 360 cameras, drones, dashcams) zeroed |
/// | Matroska | WebM, MKV, MKA | in place: tags and attachments voided, date, title and programs zeroed |
/// | RIFF | WAV, AVI | in place: `INFO`, `bext`, `iXML`, XMP and ID3 chunks become `JUNK` |
/// | FLAC | FLAC | in place: comments and pictures become padding |
/// | MPEG audio | MP3, AAC | copied without its ID3, APE and Lyrics3 tags |
/// | Ogg | Vorbis, Opus, Theora, Speex | in place: comments cleared, each page sealed again |
/// | Office | DOCX, XLSX, PPTX, ODT, ODS, ODP | rewritten: properties emptied, the authors of comments and changes emptied, pictures cleaned |
/// | PDF | PDF | in place: the strings of its info blanked, its XMP emptied, the EXIF of its photos and the authors of its comments cleared |
///
/// A format that addresses its own bytes by offsets is cleaned in place,
/// each block keeping its length, so that it stays readable. A structure
/// the kit does not know, or a ZIP that is not an office document, comes back
/// as it came, and so does text, which [carriesMetadata] skips.
///
/// The walk runs in the kit ([stripMetadata]), in about 0.35 ms per MiB
/// copies included; from [offLoopStripBytes] it runs on another isolate,
/// so that a large file does not hold every other request of the process.
/// A file that arrives in parts is cleaned as it streams, by the
/// `MetadataStream` of the kit, which `BucketClient.uploadStream` uses.
///
/// ```dart
/// final clean = await withoutMetadata(FileType.jpeg, photo);
/// // the same picture, without its GPS position
/// ```
Future<Uint8List?> withoutMetadata(FileType type, Uint8List file) async {
  if (!carriesMetadata(type)) return file;
  return file.length < offLoopStripBytes
      ? stripMetadata(type, file)
      : Isolate.run(() => stripMetadata(type, file));
}

/// The size from which [withoutMetadata] strips on another isolate, 2 MiB.
///
/// The kit walks an image in about 0.35 ms per MiB, the copies in and out
/// of it included (measured on an Apple M-series Mac, 2026-10-20): 2 MiB
/// hold the event loop under a millisecond, while `Isolate.run` costs a
/// copy of the image and about a fifth of a millisecond more, which only
/// pays for itself above that.
const int offLoopStripBytes = 2 * 1024 * 1024;

/// Whether [withoutMetadata] cleans files of [type]: every type but text
/// and CSV, which hold no metadata, whatever their bytes.
bool carriesMetadata(FileType type) =>
    type != FileType.text && type != FileType.csv;

/// The work of [withoutMetadata], on the calling isolate, done by the kit
/// of `scribe/core` (`stripFileMetadata`), so that a TypeScript server keeps
/// the same bytes of the same upload.
///
/// The file is copied once into the kit and the cleaned file once out of
/// it; a type that carries no metadata comes back as it came, without a
/// copy.
Uint8List? stripMetadata(FileType type, Uint8List file) =>
    switch (kit.stripFileMetadata(type.name, file)) {
      kit.UnchangedFile() => file,
      kit.CleanedFile(:final bytes) => bytes,
      kit.RefusedFile() => null,
    };
