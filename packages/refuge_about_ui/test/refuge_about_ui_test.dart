import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_about_ui/refuge_about_ui.dart';

const _sha = '0123456789abcdef0123456789abcdef01234567';
const _commitPrefix = 'https://example.com/commit/';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AppVersionLabel', () {
    test('unknown when version is empty', () {
      expect(AppVersionLabel.unknown.isKnown, isFalse);
      expect(AppVersionLabel.unknown.titleSuffix, isNull);
      expect(AppVersionLabel.unknown.versionLine, 'unknown');
    });

    test('titleSuffix includes build number when present', () {
      const withBuild = AppVersionLabel(version: '1.2.3', buildNumber: '4');
      expect(withBuild.titleSuffix, 'v1.2.3+4');
      expect(withBuild.versionLine, 'v1.2.3+4');

      const versionOnly = AppVersionLabel(version: '1.2.3');
      expect(versionOnly.titleSuffix, 'v1.2.3');
    });
  });

  group('AboutBuildIdentity', () {
    test('empty defines stay unknown and local', () {
      const identity = AboutBuildIdentity();
      expect(identity.commitLabel, 'unknown');
      expect(identity.buildTimeLine, 'unknown');
      expect(identity.sourceLabel, 'dev');
      expect(identity.commitUrl, isNull);
      expect(identity.releaseTagOrNull, isNull);
    });

    test('full SHA, UTC time, release, and tenant commit URL', () {
      final builtAt = DateTime.utc(2026, 10, 24, 22, 42, 2, 123);
      final identity = AboutBuildIdentity(
        gitCommitSha: _sha.toUpperCase(),
        buildTimeMs: '${builtAt.millisecondsSinceEpoch}',
        releaseTag: 'v1.2.3',
        commitUrlPrefix: _commitPrefix,
      );
      expect(identity.commitShaOrNull, _sha);
      expect(identity.commitLabel, _sha);
      expect(
        identity.buildTimeLine,
        '2026-10-24T22:42:02.123Z (${builtAt.millisecondsSinceEpoch} ms)',
      );
      expect(identity.releaseTagOrNull, 'v1.2.3');
      expect(identity.commitUrl, '$_commitPrefix$_sha');
      expect(identity.sourceLabel, isNull);
    });

    test('invalid defines stay unknown and are not labeled as a SHA', () {
      const identity = AboutBuildIdentity(
        gitCommitSha: 'dev',
        buildTimeMs: 'soon',
        releaseTag: 'v1.2.3',
      );
      expect(identity.commitLabel, 'unknown');
      expect(identity.buildTimeLine, 'unknown');
      expect(identity.commitUrl, isNull);
      expect(identity.releaseTagOrNull, 'v1.2.3');
      expect(identity.sourceLabel, isNull);
    });

    test('clipboard block lists version, commit, and time', () {
      const identity = AboutBuildIdentity();
      expect(
        identity.supportClipboardBlock(versionLine: 'unknown'),
        'Version: unknown\nGit commit: unknown\nBuild time: unknown\nSource: dev',
      );
    });
  });

  testWidgets('AboutBuildStamp shows version, SHA, time, and copy action', (tester) async {
    final builtAt = DateTime.utc(2026, 10, 24, 22, 42, 2, 123);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AboutBuildStamp(
            identity: AboutBuildIdentity(
              gitCommitSha: _sha,
              buildTimeMs: '${builtAt.millisecondsSinceEpoch}',
              releaseTag: 'v1.2.3',
              commitUrlPrefix: _commitPrefix,
            ),
            version: Future.value(const AppVersionLabel(version: '1.2.3', buildNumber: '4')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('This build'), findsOneWidget);
    expect(find.text('Version: v1.2.3+4'), findsOneWidget);
    expect(find.text('Git commit: $_sha'), findsOneWidget);
    expect(
      find.text('Build time: 2026-10-24T22:42:02.123Z (${builtAt.millisecondsSinceEpoch} ms)'),
      findsOneWidget,
    );
    expect(find.text('Release: v1.2.3'), findsOneWidget);
    expect(find.text('$_commitPrefix$_sha'), findsOneWidget);
    expect(find.byKey(const Key('about_copy_build_info_button')), findsOneWidget);
  });

  testWidgets('Copy build info puts the stamp on the clipboard', (tester) async {
    const identity = AboutBuildIdentity(commitUrlPrefix: _commitPrefix);
    String? clipboardText;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (methodCall) async {
        if (methodCall.method == 'Clipboard.setData') {
          clipboardText = methodCall.arguments['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AboutBuildStamp(identity: identity, version: Future.value(AppVersionLabel.unknown)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('about_copy_build_info_button')));
    await tester.pumpAndSettle();

    expect(clipboardText, identity.supportClipboardBlock(versionLine: 'unknown'));
    expect(find.text('Build info copied to clipboard'), findsOneWidget);
  });

  testWidgets('Belong 1.0 About dialog keeps default copy and stamp', (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showAboutRefugeDialog(
                context,
                primaryColor: Colors.teal,
                isContrast: false,
                buildIdentity: const AboutBuildIdentity(),
                loadVersion: () async => AppVersionLabel.unknown,
              ),
              child: const Text('Open About'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open About'));
    await tester.pumpAndSettle();

    expect(find.text('Belong on the Spectrum'), findsOneWidget);
    expect(find.text('belongonthespectrum.com • Partnered with DFW Church'), findsOneWidget);
    expect(find.textContaining('fearfully and wonderfully made'), findsOneWidget);
    expect(find.text('This build'), findsOneWidget);
    expect(find.text('Version: unknown'), findsOneWidget);
    expect(find.text('Git commit: unknown'), findsOneWidget);
    expect(find.text('Source: dev'), findsOneWidget);
    expect(find.text('High Contrast Mode'), findsOneWidget);
    expect(find.text('Sensory Theme Palettes:'), findsOneWidget);
    expect(find.text('Standard (100%)'), findsOneWidget);
    expect(find.text('About Belong on the Spectrum:'), findsOneWidget);
    expect(find.byKey(const Key('about_giphy_line')), findsOneWidget);
    expect(find.byKey(const Key('about_support_copy')), findsOneWidget);
    expect(find.text('Close'), findsOneWidget);
  });

  testWidgets('parameterized copy replaces tenant strings', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showAboutRefugeDialog(
                context,
                primaryColor: Colors.teal,
                isContrast: false,
                copy: const AboutDialogCopy(
                  communityName: 'Example Community',
                  actionLabel: 'About Example',
                  subtitle: 'example.com',
                  aboutHeading: 'About Example Community:',
                  aboutBody: '• A quiet sample community.',
                  giphyLine: 'GIF features are gratefully powered by GIPHY.',
                ),
                buildIdentity: const AboutBuildIdentity(commitUrlPrefix: _commitPrefix),
                loadVersion: () async => const AppVersionLabel(version: '2.0.0', buildNumber: '8'),
              ),
              child: const Text('Open About'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open About'));
    await tester.pumpAndSettle();

    expect(find.text('Example Community (v2.0.0+8)'), findsOneWidget);
    expect(find.text('example.com'), findsOneWidget);
    expect(find.text('About Example Community:'), findsOneWidget);
    expect(find.text('• A quiet sample community.'), findsOneWidget);
    expect(find.text('Belong on the Spectrum'), findsNothing);
  });

  testWidgets('compact copy hides stamp, palettes, and diagnostics', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showAboutRefugeDialog(
                context,
                primaryColor: Colors.teal,
                isContrast: false,
                copy: const AboutDialogCopy.compact(
                  communityName: 'Sample Discussion Group',
                  actionLabel: 'About Sample Discussion Group',
                  demoLabel: 'A small group that meets to talk together.',
                ),
                loadVersion: () async => const AppVersionLabel(version: '2.0.0', buildNumber: '8'),
                onOpenDiagnostics: () {},
              ),
              child: const Text('Open About'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open About'));
    await tester.pumpAndSettle();

    expect(find.text('About Sample Discussion Group'), findsWidgets);
    expect(find.text('A small group that meets to talk together.'), findsOneWidget);
    expect(find.text('This build'), findsNothing);
    expect(find.text('Sensory Theme Palettes:'), findsNothing);
    expect(find.text('Diagnostics & Logs'), findsNothing);
    expect(find.text('High Contrast Mode'), findsOneWidget);
    expect(find.textContaining('v2.0.0'), findsNothing);
  });

  testWidgets('selecting a palette chip reports the mode and closes', (tester) async {
    AboutSensoryMode? selected;
    await tester.binding.setSurfaceSize(const Size(900, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showAboutRefugeDialog(
                context,
                primaryColor: Colors.teal,
                isContrast: false,
                onSelectMode: (mode) => selected = mode,
                loadVersion: () async => AppVersionLabel.unknown,
              ),
              child: const Text('Open About'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open About'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('🌙 Dark'));
    await tester.tap(find.text('🌙 Dark'));
    await tester.pumpAndSettle();

    expect(selected, AboutSensoryMode.charcoal);
    expect(find.text('Close'), findsNothing);
  });
}
