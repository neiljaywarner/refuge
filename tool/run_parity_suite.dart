import 'dart:convert';
import 'dart:io';

/// Runs `.maestro/parity/*.yaml` against a parameterized target URL/appId
/// and writes a JSON summary + Markdown report for Belong 1.0 vs 1.1 diffing.
///
/// Usage:
///   dart run tool/run_parity_suite.dart --target <url> [--mode v1_firebase]
///   dart run tool/run_parity_suite.dart --compare <v1.json> <v1_1.json>
///
/// The flows come from `--parity-dir` (default `.maestro/parity`) in the checkout
/// where the runner executes. Run each build against that branch's own flows:
/// develop changed some flows on purpose. For example, after #1270 develop's
/// `events_bema_parity.yaml` expects the Coming Soon placeholder for Actually
/// Autistic Events, while main's copy expects the sample event cards. Running
/// main's flows against a develop build reports that design difference as a
/// failure (see #1323).
Future<void> main(List<String> args) async {
  final compareIdx = args.indexOf('--compare');
  if (compareIdx >= 0 && compareIdx + 2 < args.length) {
    final v1 = jsonDecode(File(args[compareIdx + 1]).readAsStringSync()) as Map<String, dynamic>;
    final v11 = jsonDecode(File(args[compareIdx + 2]).readAsStringSync()) as Map<String, dynamic>;
    final table = renderParityDiffMarkdown(v1, v11);
    stdout.write(table.markdown);
    if (table.regressions > 0) exit(1);
    return;
  }

  final opts = _parseArgs(args);
  if (opts == null) {
    stderr.writeln(
      'Usage: dart run tool/run_parity_suite.dart --target <url> '
      '[--mode v1_firebase|v1_1_powersync] [--flow <name>] [--out <dir>] '
      '[--dry-run]',
    );
    exit(64);
  }

  final parityDir = Directory(opts.parityDir);
  if (!parityDir.existsSync()) {
    stderr.writeln('Parity directory not found: ${parityDir.path}');
    exit(64);
  }

  final flows =
      parityDir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.yaml') || f.path.endsWith('.yml'))
          .where((f) => !f.path.endsWith('/config.yaml'))
          .where(
            (f) => opts.flowFilter == null || f.uri.pathSegments.last.contains(opts.flowFilter!),
          )
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));

  if (flows.isEmpty) {
    stderr.writeln('No parity flows matched in ${parityDir.path}.');
    exit(64);
  }

  final outDir = Directory(opts.outDir)..createSync(recursive: true);
  final results = <Map<String, Object>>[];
  var failed = 0;

  for (final flow in flows) {
    final name = flow.uri.pathSegments.last;
    if (opts.dryRun) {
      results.add({'flow': name, 'status': 'DRY_RUN', 'exitCode': 0});
      continue;
    }

    final flowOutDir = Directory('${outDir.path}/$name')..createSync(recursive: true);
    final cmdArgs = <String>[
      'test',
      '-e',
      'TARGET_URL=${opts.target}',
      '-e',
      'PARITY_MODE=${opts.mode}',
      '--test-output-dir',
      flowOutDir.path,
      flow.path,
    ];
    final res = await Process.run(opts.maestroBin, cmdArgs);
    final status = res.exitCode == 0 ? 'PASS' : 'FAIL';
    if (res.exitCode != 0) failed++;
    results.add({
      'flow': name,
      'status': status,
      'exitCode': res.exitCode,
      'outputDir': flowOutDir.path,
      if (res.exitCode != 0) 'stderr': _tail(res.stderr.toString()),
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

  stdout.writeln(
    'Wrote ${jsonFile.path} and ${mdFile.path} '
    '(${results.length} flows, $failed failed).',
  );
  if (failed > 0 && !opts.dryRun) exit(1);
}

/// Formats a parity run summary map as a Markdown table.
String renderParityMarkdown(Map<String, dynamic> summary) {
  final results = summary['results'] as List<dynamic>? ?? const [];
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

/// Diffs two parity summaries (Belong 1.0 vs 1.1) into a side-by-side table.
({String markdown, int regressions}) renderParityDiffMarkdown(
  Map<String, dynamic> v1,
  Map<String, dynamic> v11,
) {
  final aMap = _statusMap(v1);
  final bMap = _statusMap(v11);
  final flows = {...aMap.keys, ...bMap.keys}.toList()..sort();
  var regressions = 0;
  final buf = StringBuffer()
    ..writeln('| Flow | Belong 1.0 | Belong 1.1 | Verdict |')
    ..writeln('|---|---|---|---|');
  for (final flow in flows) {
    final a = aMap[flow] ?? 'MISSING';
    final b = bMap[flow] ?? 'MISSING';
    final verdict = switch ((a, b)) {
      ('PASS', 'PASS') => 'SAME (PASS)',
      ('PASS', _) => () {
        regressions++;
        return 'REGRESSION';
      }(),
      (_, 'PASS') => 'BETTER',
      _ => 'BOTH GAP',
    };
    buf.writeln('| `$flow` | $a | $b | **$verdict** |');
  }
  return (markdown: buf.toString(), regressions: regressions);
}

Map<String, String> _statusMap(Map<String, dynamic> summary) {
  final list = summary['results'] as List<dynamic>? ?? const [];
  return {
    for (final item in list)
      if (item is Map<String, dynamic>)
        item['flow'].toString(): item['status'].toString().toUpperCase(),
  };
}

String _tail(String text, {int maxChars = 400}) =>
    text.length <= maxChars ? text.trim() : text.substring(text.length - maxChars).trim();

class _ParityOptions {
  const _ParityOptions({
    required this.target,
    required this.mode,
    required this.parityDir,
    required this.outDir,
    required this.maestroBin,
    required this.dryRun,
    this.flowFilter,
  });

  final String target;
  final String mode;
  final String parityDir;
  final String outDir;
  final String maestroBin;
  final bool dryRun;
  final String? flowFilter;
}

_ParityOptions? _parseArgs(List<String> args) {
  String? target;
  String? flowFilter;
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
    } else if (a == '--flow' && i + 1 < args.length) {
      flowFilter = args[++i];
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
    flowFilter: flowFilter,
  );
}
