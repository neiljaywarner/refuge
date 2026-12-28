import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:refuge4serverpod/src/core/config/app_flavor.dart';
import 'package:refuge4serverpod/src/features/auth/data/preprod_demo_firestore_isolation.dart';
import 'package:refuge4serverpod/src/features/auth/domain/preprod_demo_account.dart';

const _config = PreProdDemoAccountConfig(
  optIn: true,
  email: 'demo@example.invalid',
  password: 'demo-only',
);

void main() {
  group('isPreProdDemoIdentity', () {
    test(
      'matches the demo email outside production, ignoring case and spaces',
      () {
        expect(
          isPreProdDemoIdentity(
            flavor: AppFlavor.dev,
            optIn: true,
            demoEmail: 'demo@example.invalid',
            signedInEmail: ' Demo@Example.invalid ',
          ),
          isTrue,
        );
      },
    );

    test('never matches in production', () {
      expect(
        isPreProdDemoIdentity(
          flavor: AppFlavor.prod,
          optIn: true,
          demoEmail: 'demo@example.invalid',
          signedInEmail: 'demo@example.invalid',
        ),
        isFalse,
      );
    });

    test('does not match other members, signed-out state, or a build without opt-in', () {
      expect(
        isPreProdDemoIdentity(
          flavor: AppFlavor.dev,
          optIn: true,
          demoEmail: 'demo@example.invalid',
          signedInEmail: 'member@example.invalid',
        ),
        isFalse,
      );
      expect(
        isPreProdDemoIdentity(
          flavor: AppFlavor.dev,
          optIn: true,
          demoEmail: 'demo@example.invalid',
          signedInEmail: null,
        ),
        isFalse,
      );
      expect(
        isPreProdDemoIdentity(
          flavor: AppFlavor.dev,
          optIn: false,
          demoEmail: 'demo@example.invalid',
          signedInEmail: 'demo@example.invalid',
        ),
        isFalse,
      );
    });
  });

  group('PreProdDemoFirestoreIsolation', () {
    test(
      'holds Firestore offline only while the demo account is signed in',
      () async {
        final emails = StreamController<String?>();
        final calls = <String>[];
        final isolation = PreProdDemoFirestoreIsolation(
          flavor: AppFlavor.dev,
          config: _config,
          signedInEmails: emails.stream,
          disableNetwork: () async => calls.add('disable'),
          enableNetwork: () async => calls.add('enable'),
        )..start();

        emails.add('member@example.invalid');
        await pumpEventQueue();
        expect(calls, isEmpty);

        emails.add('demo@example.invalid');
        await pumpEventQueue();
        expect(calls, ['disable']);
        expect(isolation.isOfflineForDemo, isTrue);

        emails.add(null);
        await pumpEventQueue();
        expect(calls, ['disable', 'enable']);
        expect(isolation.isOfflineForDemo, isFalse);
        await isolation.dispose();
        await emails.close();
      },
    );

    test('production never disables Firestore for the demo email', () async {
      final emails = StreamController<String?>();
      final calls = <String>[];
      final isolation = PreProdDemoFirestoreIsolation(
        flavor: AppFlavor.prod,
        config: _config,
        signedInEmails: emails.stream,
        disableNetwork: () async => calls.add('disable'),
        enableNetwork: () async => calls.add('enable'),
      )..start();
      emails.add('demo@example.invalid');
      await pumpEventQueue();
      expect(calls, isEmpty);
      await isolation.dispose();
      await emails.close();
    });
  });
}
