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

import 'package:test/test.dart';
import '../../../support/clients.dart';

const _example = AwsCredentials(
  accessKeyId: 'AKIDEXAMPLE',
  secretAccessKey: 'wJalrXUtnFEMI/K7MDENG+bPxRfiCYEXAMPLEKEY',
);

const _s3Example = AwsCredentials(
  accessKeyId: 'AKIAIOSFODNN7EXAMPLE',
  secretAccessKey: 'wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY',
);

final _exampleTime = DateTime.utc(2015, 8, 30, 12, 36);

String _signature(Map<String, String> headers) =>
    headers['authorization']!.split('Signature=').last;

void main() {
  group('AwsSigner', () {
    test('matches the get-vanilla case of the AWS test suite', () {
      const signer = AwsSigner(region: 'us-east-1', service: 'service');
      final headers = signer.sign(
        method: 'GET',
        uri: Uri.https('example.amazonaws.com', '/'),
        headers: const {},
        payloadHash: AwsSigner.emptyHash,
        credentials: _example,
        at: _exampleTime,
      );
      expect(
        _signature(headers),
        '5fa00fa31553b73ebf1942676e86291e8372ff2a2260956d9b8aae1d763fbf31',
      );
      expect(headers['x-amz-date'], '20150830T123600Z');
      expect(
        headers['authorization'],
        startsWith(
          'AWS4-HMAC-SHA256 Credential=AKIDEXAMPLE/20150830/us-east-1/service/aws4_request, '
          'SignedHeaders=host;x-amz-date, ',
        ),
      );
    });

    test('matches the IAM example of the AWS documentation', () {
      const signer = AwsSigner(region: 'us-east-1', service: 'iam');
      final headers = signer.sign(
        method: 'GET',
        uri: Uri.parse(
          'https://iam.amazonaws.com/?Action=ListUsers&Version=2010-05-08',
        ),
        headers: const {
          'Content-Type': 'application/x-www-form-urlencoded; charset=utf-8',
        },
        payloadHash: AwsSigner.emptyHash,
        credentials: _example,
        at: _exampleTime,
      );
      expect(
        _signature(headers),
        '5d672d79c15b13162d9279b0855cfba6789a8edb4c82c400e06b5924a6f2b5d7',
      );
    });

    test('signs the session token of temporary credentials', () {
      const signer = AwsSigner(region: 'eu-west-3', service: 'sqs');
      final headers = signer.sign(
        method: 'POST',
        uri: Uri.https('sqs.eu-west-3.amazonaws.com', '/'),
        headers: const {},
        payloadHash: AwsSigner.hash(utf8.encode('{}')),
        credentials: const AwsCredentials(
          accessKeyId: 'AKID',
          secretAccessKey: 'secret',
          sessionToken: 'token',
        ),
        at: _exampleTime,
      );
      expect(headers['x-amz-security-token'], 'token');
      expect(
        headers['authorization'],
        contains('SignedHeaders=host;x-amz-date;x-amz-security-token,'),
      );
    });

    test('changes the signature when the path is encoded once', () {
      Map<String, String> sign({required bool twice}) =>
          AwsSigner(
            region: 'us-east-1',
            service: 's3',
            encodePathTwice: twice,
          ).sign(
            method: 'GET',
            uri: Uri.https('bucket.s3.amazonaws.com', '/a b/c'),
            headers: const {},
            payloadHash: AwsSigner.emptyHash,
            credentials: _example,
            at: _exampleTime,
          );
      expect(
        _signature(sign(twice: true)),
        isNot(_signature(sign(twice: false))),
      );
    });

    test('signs with the key of each secret, day and region it is given', () {
      String sign(AwsCredentials credentials, DateTime at, String region) =>
          _signature(
            AwsSigner(region: region, service: 'service').sign(
              method: 'GET',
              uri: Uri.https('example.amazonaws.com', '/'),
              headers: const {},
              payloadHash: AwsSigner.emptyHash,
              credentials: credentials,
              at: at,
            ),
          );
      final nextDay = _exampleTime.add(const Duration(days: 1));

      final first = sign(_example, _exampleTime, 'us-east-1');
      final signatures = {
        first,
        sign(_s3Example, _exampleTime, 'us-east-1'),
        sign(_example, nextDay, 'us-east-1'),
        sign(_example, _exampleTime, 'eu-west-3'),
      };

      expect(signatures, hasLength(4));
      expect(sign(_example, _exampleTime, 'us-east-1'), first);
      expect(
        first,
        '5fa00fa31553b73ebf1942676e86291e8372ff2a2260956d9b8aae1d763fbf31',
      );
    });

    test('never puts the secret in the headers', () {
      const signer = AwsSigner(region: 'us-east-1', service: 'service');
      final headers = signer.sign(
        method: 'GET',
        uri: Uri.https('example.amazonaws.com', '/'),
        headers: const {},
        payloadHash: AwsSigner.emptyHash,
        credentials: _example,
        at: _exampleTime,
      );
      expect(headers.values.join(), isNot(contains(_example.secretAccessKey)));
    });

    test('encodes everything but the unreserved characters', () {
      expect(AwsSigner.encode('a-Z_0.~'), 'a-Z_0.~');
      expect(AwsSigner.encode('a b/+é'), 'a%20b%2F%2B%C3%A9');
    });

    test('matches the presigned GET example of the S3 documentation', () {
      const signer = AwsSigner(
        region: 'us-east-1',
        service: 's3',
        encodePathTwice: false,
      );
      final uri = signer.presign(
        method: 'GET',
        uri: Uri.https('examplebucket.s3.amazonaws.com', '/test.txt'),
        credentials: _s3Example,
        at: DateTime.utc(2013, 5, 24),
        expires: const Duration(days: 1),
      );
      expect(
        uri.queryParameters['X-Amz-Signature'],
        'aeeed9bbccd4d02ee5c0109b86d86835f995330da4c265957d157751f604d404',
      );
      expect(
        uri.queryParameters['X-Amz-Credential'],
        'AKIAIOSFODNN7EXAMPLE/20130524/us-east-1/s3/aws4_request',
      );
      expect(uri.path, '/test.txt');
    });

    test('matches the ranged GET example of the S3 documentation', () {
      const signer = AwsSigner(
        region: 'us-east-1',
        service: 's3',
        encodePathTwice: false,
      );
      final headers = signer.sign(
        method: 'GET',
        uri: Uri.https('examplebucket.s3.amazonaws.com', '/test.txt'),
        headers: {
          'range': 'bytes=0-9',
          'x-amz-content-sha256': AwsSigner.emptyHash,
        },
        payloadHash: AwsSigner.emptyHash,
        credentials: _s3Example,
        at: DateTime.utc(2013, 5, 24),
      );
      expect(
        _signature(headers),
        'f0e8bdb87c964420e857bd35b5d6ed310bd44f0170aba48dd91039c6036bdb41',
      );
    });

    test('refuses a presigned address valid longer than AWS accepts', () {
      const signer = AwsSigner(region: 'us-east-1', service: 's3');
      expect(
        () => signer.presign(
          method: 'GET',
          uri: Uri.https('bucket.s3.amazonaws.com', '/key'),
          credentials: _s3Example,
          at: DateTime.utc(2026),
          expires: const Duration(days: 8),
        ),
        throwsArgumentError,
      );
    });

    test('refuses a presigned address valid under one second', () {
      const signer = AwsSigner(region: 'us-east-1', service: 's3');
      expect(
        () => signer.presign(
          method: 'GET',
          uri: Uri.https('bucket.s3.amazonaws.com', '/key'),
          credentials: _s3Example,
          at: DateTime.utc(2026),
          expires: const Duration(milliseconds: 999),
        ),
        throwsArgumentError,
      );
    });
  });
}
