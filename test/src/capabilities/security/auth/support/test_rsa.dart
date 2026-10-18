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

import 'package:crypto/crypto.dart';
import 'package:scribe/src/capabilities/security/auth/crypto/encoding/base64_url.dart';

/// The modulus of a 2048-bit RSA key made with OpenSSL 3.6.1 for these
/// tests only.
final BigInt testModulus = BigInt.parse(
  'adeabbdf0d5b96bdcd8540406b8e4e4af45a00f04e2376f6d60dce990921ea008d1aa354395ade5d474f53fdcb168bd78cddc1249d31626c9f03b7e29ee181bb0410e98d6426521658ba739e3bb6ea055978cdc0638c05f306be8c01653b0a15d53b86b9493575f0957cdc0d9f7449b1e042b8f17c0e7e37cae65826e188dcb281e9c1368d135b1ac1179e0c0f12ebe984cb256c17e7bd6d93819a2385c6d5db09469f83ef2671fbe6dc2b3eab83ab1fe1be4a2d654780e2855636bd9e5ca9f1c3374aae3da4843b4d32022c79c7e6dbaae3effcd823a7066e49a973f02039773f5bae2c674e67b1792545e04f90e8c55473dd5942dcc009fa04e82b8473fed3',
  radix: 16,
);

/// The public exponent of [testModulus].
final BigInt testExponent = BigInt.from(65537);

/// The private exponent of the test key, which [signTestToken] signs
/// with.
final BigInt _privateExponent = BigInt.parse(
  '24ff14e2be2a0847181135e47e52276adfd01af858fc47b24fec0aa6ee15137cf5320021f53c29fc1879fceeb58fcb9a6ee792ceac771f98e6656ec35149121a8122ed369c0cb57ef621090caabc9e766f87633d7f44ff7efdfaf58d811b58bf36e7bd766ce7127a65fd1efd46e3ab49a0e090b7237771ccd73cbe43dc7660d1690a33add0bc61b22930e2be4b34c138bc4374f18fd4bacccab16e77512e3f30d864f846de93cef37fd673b974ca1f4382a5e00e2402ce3cb0e60094baee3d72c5c0940ff38ec95e6d31d396e43cf683947c02c01a32bb9c33f2cc17a661d1f00ccd18e3fb6d4a4b59b545fdcf068ced48605b5e311e919ec0427daa82dd3c1',
  radix: 16,
);

/// The signature `openssl dgst -sha256 -sign` gave [opensslMessage] with
/// the test key.
const String opensslSignature =
    '41a482ed8c2f8a8a4825a7f95a4681cbb7c7429e9ff1a8ba47cf2d42e84dded7873a4c8a06288499249de78d6cc28cbc31f33e4354a292a82e44f08023b0d1c341b3e0bfc4a8d874747f05790f227622ca1936698e6f1aa766f0a69e9668a1f4d016bf260bb4d97f3b1fc5247dacad971a6faff66ce2fc840cd5357e0de89bb1191429bb10f9f531b7da73b7b98478ca4afc1de9c07e6eec144819127085c5278ee343751bdbb812285b7e01c773d83be7f59a5f1a90572c5acde0411ee3c46c920b9a67fa78ec9bdd8308c0a25a1d3a44675caa816eb1ec6cc3f2c530e2c76e99534d6efd47c713aad986be6a59e990ca85580331545ffa2ddaa936646ad16c';

/// The message OpenSSL signed.
const String opensslMessage = 'fiber identity token';

/// The bytes a hexadecimal text stands for.
List<int> hexBytes(String hex) => [
  for (var index = 0; index < hex.length; index += 2)
    int.parse(hex.substring(index, index + 2), radix: 16),
];

/// The JSON Web Key of the test key, under [keyId].
Map<String, Object?> testJwk(String keyId) => {
  'kty': 'RSA',
  'kid': keyId,
  'alg': 'RS256',
  'n': encodeBase64Url(
    hexBytes(testModulus.toRadixString(16).padLeft(512, '0')),
  ),
  'e': encodeBase64Url(const [1, 0, 1]),
};

/// An identity token with [claims], signed RS256 with the test key under
/// [keyId].
String signTestToken(Map<String, Object?> claims, {String keyId = 'test-key'}) {
  final header = encodeBase64Url(
    utf8.encode(jsonEncode({'alg': 'RS256', 'kid': keyId, 'typ': 'JWT'})),
  );
  final payload = encodeBase64Url(utf8.encode(jsonEncode(claims)));
  final input = '$header.$payload';
  const info = [
    0x30,
    0x31,
    0x30,
    0x0d,
    0x06,
    0x09,
    0x60,
    0x86,
    0x48,
    0x01,
    0x65,
    0x03,
    0x04,
    0x02,
    0x01,
    0x05,
    0x00,
    0x04,
    0x20,
  ];
  final digest = sha256.convert(utf8.encode(input)).bytes;
  final encoded = [
    0x00,
    0x01,
    ...List.filled(256 - 3 - info.length - digest.length, 0xff),
    0x00,
    ...info,
    ...digest,
  ];
  var message = BigInt.zero;
  for (final byte in encoded) {
    message = (message << 8) | BigInt.from(byte);
  }
  final signature = message
      .modPow(_privateExponent, testModulus)
      .toRadixString(16)
      .padLeft(512, '0');
  return '$input.${encodeBase64Url(hexBytes(signature))}';
}
