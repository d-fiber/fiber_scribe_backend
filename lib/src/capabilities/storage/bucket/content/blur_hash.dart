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

/// The base 83 alphabet of a blurhash, in the order of its digits.
const String _alphabet =
    r'0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz#$%*+,-.:;=?@[]^_{|}~';

/// Whether [hash] is a well-formed blurhash, the preview a client sends
/// with an image.
///
/// Its first character gives the number of components, from 1 to 9 on each
/// axis, which fixes its length at `4 + 2 × x × y` characters, every one
/// from the base 83 alphabet.
///
/// The server does not compute it: decoding a 12-megapixel JPEG in Dart
/// takes about 0.8 s of processor and 50 MB of memory per upload, where the
/// phone that took the picture already has it decoded. The server only
/// checks the text, so that what it stores is a preview and nothing else.
bool isValidBlurHash(String hash) {
  if (hash.length < 6) return false;
  for (final character in hash.split('')) {
    if (!_alphabet.contains(character)) return false;
  }
  final size = _alphabet.indexOf(hash[0]);
  final x = size % 9 + 1;
  final y = size ~/ 9 + 1;
  return size < 81 && hash.length == 4 + 2 * x * y;
}
