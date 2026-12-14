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

import 'package:meta/meta.dart';

import 'content/blur_hash.dart';
import 'content/file_type.dart';
import 'upload_result.dart';

/// The refusals of an upload a declaration answers, whole or streamed, with
/// the same words.
@internal
abstract final class UploadRefusals {
  /// The refusal of a file whose extension no accepted type claims.
  static const UploadRejected notAccepted = UploadRejected(
    'This type of file is not accepted here.',
  );

  /// The refusal of a stream that ends shorter or longer than announced.
  static const UploadRejected notAsAnnounced = UploadRejected(
    'The content is not as long as announced.',
  );

  /// The refusal of a file whose metadata cannot be found for sure, such as
  /// an HEIC whose items do not read, or a video whose GPS track lies before
  /// the `moov` that places it, already sent on when it streams; the file is
  /// refused rather than kept with what it may hold.
  static const UploadRejected metadataUnreadable = UploadRejected(
    'The metadata of this file cannot be removed, so it is not kept.',
  );

  /// The refusal of a file whose bytes are not of the [type] its name says.
  static UploadRejected notOfType(FileType type) => UploadRejected('The content is not a ${type.name} file.');

  /// Refuses a [blurHash] on a [type] that is not an image, or one that is
  /// not a blurhash; null when there is none or it is valid.
  static UploadRejected? ofPreview(FileType type, String? blurHash) {
    if (blurHash == null) return null;
    if (type.family != FileFamily.image) {
      return const UploadRejected('Only an image carries a preview.');
    }
    if (!isValidBlurHash(blurHash)) {
      return const UploadRejected('The preview is not a blurhash.');
    }
    return null;
  }
}
