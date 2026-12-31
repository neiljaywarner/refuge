import 'dart:convert';
import 'dart:io';

/// Runs `.maestro/parity/*.yaml` against a parameterized target URL/appId
/// and writes a JSON summary + Markdown report for Belong 1.0 vs 1.1 diffing.
///
/// Usage:
///   dart run tool/run_parity_suite.dart \
///     --target https://belongonthespectrum.web.app \
///     --mode v1_firebase \
///     --out /tmp/parity_v1
Future<void> main(List<String> args) async {
  final opts = _parseArgs(args);
  if (opts == null) {
    stderr.writeln(
      'Usage: dart run tool/run_parity_suite.dart --target <url> '
      '[--mode v1_firebase|v1_1_powersync] [--out <dir>] [--dry-run]',
    );
    exit(64);
  }

  final parityDir = Directory(opts.parityDir);
  if (!parityDir.existsSync()) {
    stderr.writeln('Parity directory not found: ${parityDir.path}');
    exit(64);
  }

  final flows = parityDir
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.yaml') || f.path.endsWith('.yml'))
      .where((f) => !f.path.endsWith('/config.yaml'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));

  final outDir = Directory(opts.outDir)..createSync(recursive: true);
  final results = <Map<String, Object>>[];
  var failed = 0;

  for (final flow in flows) {
    final name = flow.uri.pathSegments.last;
    if (opts.dryRun) {
      results.add({'flow': name, 'status': 'DRY_RUN', 'exitCode': 0});
      continue;
    }

    final shotPath = '${outDir.path}/${name.replaceAll(RegExp(r'\.ya?ml$'), '')}.png';
    final cmdArgs = <String>[
      'test',
      '-e',
      'TARGET_URL=${opts.target}',
      '-e',
      'PARITY_MODE=${opts.mode}',
      '--test-output-dir',
      outDir.path,
      flow.path,
    ];
    final res = await Process.run(opts.maestroBin, cmdArgs);
    final status = res.exitCode == 0 ? 'PASS' : 'FAIL';
    if (res.exitCode != 0) failed++;
    results.add({
      'flow': name,
      'status': status,
      'exitCode': res.exitCode,
      'screenshotDir': shotPath,
    });
  }

  final summary = {
    'target': opts.target,
    'mode': opts.mode,
    'generatedAt': DateTime.now().toUtc().toIso8601String(),
    'total': results.length,
    'failed': failed,
    'results': results,
  };

  final jsonFile = File('${outDir.path}/parity_results.json')
    ..writeAsStringSync('${const JsonEncoder.withIndent('  ').convert(summary)}\n');
  final mdFile = File('${outDir.path}/parity_report.md')
    ..writeAsStringSync(renderParityMarkdown(summary));

  stdout.writeln('Wrote ${jsonFile.path} and ${mdFile.path} (${results.length} flows, $failed failed).');
  if (failed > 0 && !opts.dryRun) exit(1);
}

/// Formats a parity run summary map as a Markdown table.
String renderParityMarkdown(Map<String, dynamic> summary) {
  final results = (summary['results'] as List<dynamic>? ?? const []);
  final buf = StringBuffer()
    ..writeln('# Belong Parity Run (${summary['mode']})')
    ..writeln()
    ..writeln('- **Target:** `${summary['target']}`')
    ..writeln('- **Generated:** `${summary['generatedAt']}`')
    ..writeln('- **Flows:** ${summary['total']} (${summary['failed']} failed)')
    ..writeln()
    ..writeln('| Flow | Status | Exit |')
    ..writeln('|---|---|---:|');
  for (final item in results) {
    if (item is Map<String, dynamic>) {
      buf.writeln('| `${item['flow']}` | **${item['status']}** | ${item['exitCode']} |');
    }
  }
  return buf.toString();
}

class _ParityOptions {
  const _ParityOptions({
    required this.target,
    required this.mode,
    required this.parityDir,
    required this.outDir,
    required this.maestroBin,
    required this.dryRun,
  });

  final String target;
  final String mode;
  final String parityDir;
  final String outDir;
  final String maestroBin;
  final bool dryRun;
}

_ParityOptions? _parseArgs(List<String> args) {
  String? target;
  var mode = 'v1_firebase';
  var parityDir = '.maestro/parity';
  var outDir = '/tmp/belong_parity_out';
  var maestroBin = 'maestro';
  var dryRun = false;

  for (var i = 0; i < args.length; i++) {
    final a = args[i];
    if (a == '--target' && i + 1 < args.length) {
      target = args[++i];
    } else if (a == '--mode' && i + 1 < args.length) {
      mode = args[++i];
    } else if (a == '--parity-dir' && i + 1 < args.length) {
      parityDir = args[++i];
    } else if (a == '--out' && i + 1 < args.length) {
      outDir = args[++i];
    } else if (a == '--maestro-bin' && i + 1 < args.length) {
      maestroBin = args[++i];
    } else if (a == '--dry-run') {
      dryRun = true;
    }
  }
  if (target == null || target.isEmpty) return null;
  return _ParityOptions(
    target: target,
    mode: mode,
    parityDir: parityDir,
    outDir: outDir,
    maestroBin: maestroBin,
    dryRun: dryRun,
  );
}
