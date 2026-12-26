import 'dart:io';

/// Fails when a `test/**/*_test.dart` file is missing from both the CI
/// widget-test manifest and the documented quarantine list.
///
/// ```bash
/// dart run tool/check_ci_test_manifest.dart
/// ```
///
/// Manifest lines are uncommented paths in `tool/ci_widget_test_manifest.txt`.
/// Quarantine lines in `tool/ci_widget_test_quarantine.txt` use:
///
///     path | #issue | reason
///
/// A file may appear in only one of those lists. Quarantine entries need an
/// issue link and a reason so a skip is never silent.
void main(List<String> args) {
  var root = Directory.current.path;
  var manifestPath = 'tool/ci_widget_test_manifest.txt';
  var quarantinePath = 'tool/ci_widget_test_quarantine.txt';
  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (arg == '--root' && i + 1 < args.length) {
      root = args[++i];
    } else if (arg == '--manifest' && i + 1 < args.length) {
      manifestPath = args[++i];
    } else if (arg == '--quarantine' && i + 1 < args.length) {
      quarantinePath = args[++i];
    } else if (arg == '--help' || arg == '-h') {
      stdout.writeln(
        'dart run tool/check_ci_test_manifest.dart '
        '[--root .] [--manifest tool/ci_widget_test_manifest.txt] '
        '[--quarantine tool/ci_widget_test_quarantine.txt]',
      );
      return;
    } else {
      stderr.writeln('Unknown argument: $arg');
      exit(64);
    }
  }

  final result = checkCiTestManifest(
    root: Directory(root),
    manifestPath: manifestPath,
    quarantinePath: quarantinePath,
  );
  for (final line in result.messages) {
    if (result.ok) {
      stdout.writeln(line);
    } else {
      stderr.writeln(line);
    }
  }
  if (!result.ok) exit(1);
}

class ManifestCheckResult {
  const ManifestCheckResult({required this.ok, required this.messages});

  final bool ok;
  final List<String> messages;
}

class QuarantineEntry {
  const QuarantineEntry({
    required this.path,
    required this.issue,
    required this.reason,
    required this.lineNumber,
  });

  final String path;
  final String issue;
  final String reason;
  final int lineNumber;
}

final _issuePattern = RegExp(r'^#\d+$');

ManifestCheckResult checkCiTestManifest({
  required Directory root,
  String manifestPath = 'tool/ci_widget_test_manifest.txt',
  String quarantinePath = 'tool/ci_widget_test_quarantine.txt',
}) {
  final errors = <String>[];
  final testRoot = Directory('${root.path}/test');
  if (!testRoot.existsSync()) {
    return const ManifestCheckResult(ok: false, messages: ['Missing test/ directory.']);
  }

  final discovered = <String>{};
  for (final entity in testRoot.listSync(recursive: true, followLinks: false)) {
    if (entity is! File) continue;
    if (!entity.path.endsWith('_test.dart')) continue;
    discovered.add(_relativePosix(root.path, entity.path));
  }

  final manifestFile = File(_resolve(root.path, manifestPath));
  if (!manifestFile.existsSync()) {
    return ManifestCheckResult(ok: false, messages: ['Missing manifest at $manifestPath']);
  }
  final quarantineFile = File(_resolve(root.path, quarantinePath));
  if (!quarantineFile.existsSync()) {
    return ManifestCheckResult(ok: false, messages: ['Missing quarantine list at $quarantinePath']);
  }

  final manifest = <String>[];
  final manifestSeen = <String>{};
  var manifestLine = 0;
  for (final raw in manifestFile.readAsLinesSync()) {
    manifestLine++;
    final line = raw.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    if (!line.startsWith('test/') || !line.endsWith('_test.dart')) {
      errors.add('$manifestPath:$manifestLine: expected a test/**/*_test.dart path, got "$line"');
      continue;
    }
    if (!manifestSeen.add(line)) {
      errors.add('$manifestPath:$manifestLine: duplicate manifest entry $line');
    }
    manifest.add(line);
  }

  final quarantine = <QuarantineEntry>[];
  final quarantineSeen = <String>{};
  var quarantineLine = 0;
  for (final raw in quarantineFile.readAsLinesSync()) {
    quarantineLine++;
    final line = raw.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    final parts = line.split('|').map((part) => part.trim()).toList();
    if (parts.length < 3 || parts[0].isEmpty || parts[1].isEmpty || parts[2].isEmpty) {
      errors.add('$quarantinePath:$quarantineLine: expected "path | #issue | reason"');
      continue;
    }
    final path = parts[0];
    final issue = parts[1];
    final reason = parts.sublist(2).join(' | ');
    if (!path.startsWith('test/') || !path.endsWith('_test.dart')) {
      errors.add(
        '$quarantinePath:$quarantineLine: expected a test/**/*_test.dart path, got "$path"',
      );
    }
    if (!_issuePattern.hasMatch(issue)) {
      errors.add('$quarantinePath:$quarantineLine: issue must look like #123, got "$issue"');
    }
    if (!quarantineSeen.add(path)) {
      errors.add('$quarantinePath:$quarantineLine: duplicate quarantine entry $path');
    }
    quarantine.add(
      QuarantineEntry(path: path, issue: issue, reason: reason, lineNumber: quarantineLine),
    );
  }

  final manifestSet = manifestSeen;
  final quarantineSet = quarantineSeen;

  for (final path in [...manifestSet, ...quarantineSet]) {
    if (!discovered.contains(path)) {
      errors.add('Listed test file does not exist: $path');
    }
  }

  final overlap = manifestSet.intersection(quarantineSet).toList()..sort();
  for (final path in overlap) {
    errors.add('Listed in both the manifest and quarantine: $path');
  }

  final covered = {...manifestSet, ...quarantineSet};
  final missing = discovered.difference(covered).toList()..sort();
  for (final path in missing) {
    errors.add('Test file is neither in the CI manifest nor quarantined: $path');
  }

  if (errors.isNotEmpty) {
    return ManifestCheckResult(ok: false, messages: errors);
  }

  return ManifestCheckResult(
    ok: true,
    messages: [
      'CI test manifest is complete: ${discovered.length} test files, '
          '${manifestSet.length} in the manifest, '
          '${quarantineSet.length} quarantined.',
    ],
  );
}

String _resolve(String root, String path) => path.startsWith('/') ? path : '$root/$path';

String _relativePosix(String root, String path) {
  var relative = path;
  final prefix = root.endsWith('/') ? root : '$root/';
  if (relative.startsWith(prefix)) {
    relative = relative.substring(prefix.length);
  }
  return relative.replaceAll('\\', '/');
}
