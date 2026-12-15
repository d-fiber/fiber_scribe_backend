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

import 'package:fiber_scribe_backend/src/clients/cloud/aws/aws_api.dart';
import 'package:test/test.dart';

import '../../../support/clients.dart';
import '../support/fake_endpoint.dart';

const String _helloHash = '2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824';

void main() {
  late FakeEndpoint endpoint;
  late AwsApi api;

  setUp(() async {
    endpoint = await FakeEndpoint.start((_) async => (200, null));
    api = AwsApi.s3(
      region: 'us-east-1',
      credentials: AwsCredentialChain(
        environment: const {
          'AWS_ACCESS_KEY_ID': 'AKID',
          'AWS_SECRET_ACCESS_KEY': 'secret',
        },
      ),
    );
  });

  tearDown(() async {
    api.close();
    await endpoint.close();
  });

  test('signs the hash of the body it computes', () async {
    await api.send('PUT', endpoint.uri('/b/k'), body: utf8.encode('hello'));

    expect(
      endpoint.requests.single.headers.value('x-amz-content-sha256'),
      _helloHash,
    );
  });

  test('signs the hash its caller passes, without hashing again', () async {
    const given = '0000000000000000000000000000000000000000000000000000000000000000';

    await api.send(
      'PUT',
      endpoint.uri('/b/k'),
      body: utf8.encode('hello'),
      payloadHash: given,
    );

    final headers = endpoint.requests.single.headers;
    expect(headers.value('x-amz-content-sha256'), given);
    expect(headers.value('authorization'), contains('x-amz-content-sha256'));
  });
}
