import 'dart:io';

import 'package:belong_preprod_server/src/firebase_token.dart';
import 'package:test/test.dart';

// Signed by test/fixtures/firebase_test_cert.pem. That key is not a credential.
const _good =
    'eyJhbGciOiJSUzI1NiIsImtpZCI6InRlc3Qta2V5IiwidHlwIjoiSldUIn0.'
    'eyJzdWIiOiJ1aWQtMTIzIiwiYXVkIjoiZGVtby1wcm9qZWN0IiwiaXNzIjoiaHR0cHM6'
    'Ly9zZWN1cmV0b2tlbi5nb29nbGUuY29tL2RlbW8tcHJvamVjdCIsImV4cCI6MTc5NjU2'
    'MjAwMH0.e9kDKung559f-F4YWXlY5e9LsxPICbGyIiMqB1O6GUo4Dn7wcDFGw-2TcCjb'
    'jOj9MKJVWykyTCQBdkkdvNzkypmpIa0EjGB59fMEvFjvBulMNOXrPAqLWH2NxbV51AZw'
    'oIITrt1qSfSylWhu5YYXpxnGS_dKvXGTYU5iZsJJAzMoje8txqnBsleGwABW6QKyjzjr'
    'EF5CfD9SdTpQ4Wu_7K0b7DxRjNPZQEyN5kfafj6URZgkGiYLohqIoALPHdGyl3FKBuNA'
    'iyKR5bVViwwQlNdol0VN6q3BkiWhu7jv3iq4oDeGxR4ooqabquXA_x2c-4WngiDi4EHW'
    'KqFs5vLDPQ';

const _wrongAud =
    'eyJhbGciOiJSUzI1NiIsImtpZCI6InRlc3Qta2V5IiwidHlwIjoiSldUIn0.'
    'eyJzdWIiOiJ1aWQtMTIzIiwiYXVkIjoib3RoZXItcHJvamVjdCIsImlzcyI6Imh0dHBz'
    'Oi8vc2VjdXJldG9rZW4uZ29vZ2xlLmNvbS9kZW1vLXByb2plY3QiLCJleHAiOjE3OTY1'
    'NjIwMDB9.aFSHOfHuEOvoSs8ZyeVytzn60-iXEJTuZNh6qhZBmr8GDXEB3vqMel0tLxO'
    'b_WLw9FbjSLVtilyo5JBfWGcQMjYnVs6UCk4ZhkwvCW13ENSKh5k5sopmg7v6NAFXwFo'
    '8sPq3EmDn1RW9bGoQKN66XLoojuGrfLy6gVd-oJ--V5WABpNPIVBTJYnYm4xKIcbBhL7'
    'tTZG3MekgtRxmZmIRpXp9YrWoXmc1YUohaOse7iubUQMiLFwsumuud9UIehKRlO2JuCg'
    '2ObwOW4GrpNoZmKv4nRph_j7OExs8im-mQK_JyoSMzCSqW6DW5Nn_Fzi9MGnL3Mekf6n'
    'HJi69ve4-9Q';

void main() {
  final cert = File('test/fixtures/firebase_test_cert.pem').readAsStringSync();
  final verifier = FirebaseIdTokenVerifier(
    projectId: 'demo-project',
    certificates: {'test-key': cert},
    clock: () => DateTime.utc(2026, 12, 6, 12),
  );

  test('a valid firebase token yields its sub', () {
    expect(verifier.verify(_good).uid, 'uid-123');
  });

  test('a bad signature is rejected', () {
    final parts = _good.split('.');
    final tampered = '${parts[0]}.${parts[1]}.aaaa';
    expect(() => verifier.verify(tampered), throwsA(isA<FirebaseTokenException>()));
  });

  test('the wrong audience is rejected', () {
    expect(() => verifier.verify(_wrongAud), throwsA(isA<FirebaseTokenException>()));
  });

  test('the same token is refused for another tenant project', () async {
    final uid = await verifyFirebaseIdToken(
      _good,
      projectId: 'bema-preprod-placeholder',
      certificates: {'test-key': cert},
      clock: () => DateTime.utc(2026, 12, 6, 12),
    );
    expect(uid, isNull);
  });

  test('the certificate cache is reused until it expires', () async {
    var loads = 0;
    final cache = SecureTokenCertificateCache(
      ttl: const Duration(hours: 1),
      load: () async {
        loads += 1;
        return {'test-key': cert};
      },
    );
    expect(await cache.current(), contains('test-key'));
    expect(await cache.current(), contains('test-key'));
    expect(loads, 1);
  });
}
