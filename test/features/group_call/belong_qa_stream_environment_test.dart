import 'package:flutter_test/flutter_test.dart';
import 'package:refuge4serverpod/src/core/config/app_flavor.dart';
import 'package:refuge4serverpod/src/features/group_call/data/belong_qa_stream_environment.dart';
import 'package:refuge4serverpod/src/features/group_call/data/stream_video_preview_config.dart';

void main() {
  test('qa flavor maps to belong-beta refugesite mint and share origin', () {
    final mint = belongQaStreamTokenMintUri();
    expect(mint.scheme, 'https');
    expect(mint.host, belongQaRefugesiteHost);
    expect(mint.path, '/functions/v1/mint-stream-call-token');

    final share = belongStreamGroupCallShareOrigin(
      flavor: AppFlavor.qa,
      pageLocation: Uri.parse('https://belong-qa.refugesite.com/hall'),
    );
    expect(share.toString(), 'https://belong-qa.refugesite.com/');

    final firebaseShare = belongStreamGroupCallShareOrigin(
      flavor: AppFlavor.qa,
      pageLocation: Uri.parse('https://qa-belongonthespectrum.web.app/'),
    );
    expect(firebaseShare.toString(), 'https://qa-belongonthespectrum.web.app/');
  });

  test('effective endpoint without compile-time define is qa-only', () {
    expect(
      effectiveStreamTokenEndpoint(flavor: AppFlavor.qa)?.host,
      belongQaRefugesiteHost,
    );
    expect(effectiveStreamTokenEndpoint(flavor: AppFlavor.dev), isNull);
    expect(effectiveStreamTokenEndpoint(flavor: AppFlavor.prod), isNull);
  });

  test('belongStreamVideoReadyForFlavor mirrors preview gate', () {
    final previewOn = streamVideoPreviewEnabled;
    expect(
      belongStreamVideoReadyForFlavor(
        flavor: AppFlavor.qa,
        compileTimePreview: previewOn,
      ),
      previewOn,
    );
    expect(
      belongStreamVideoReadyForFlavor(
        flavor: AppFlavor.dev,
        compileTimePreview: previewOn,
      ),
      false,
    );
  });

  test('log line never echoes token endpoint host', () {
    final line = streamVideoPreviewDartDefinesLogLine({
      'STREAM_VIDEO_PREVIEW': 'true',
      'STREAM_TOKEN_ENDPOINT': 'https://secret.example/mint',
    });
    expect(line, isNot(contains('secret.example')));
    expect(line, contains('Token endpoint set'));
  });
}
