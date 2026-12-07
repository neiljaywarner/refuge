import 'dart:io';

import 'package:postgres/postgres.dart' as pg;

/// Splits a migration script into statements. Lines that start with `--` are
/// comments. Statements end at a semicolon.
List<String> sqlStatements(String script) {
  final statements = <String>[];
  final buffer = StringBuffer();
  for (final line in script.split('\n')) {
    final trimmed = line.trim();
    if (trimmed.startsWith('--')) continue;
    buffer.writeln(line);
    if (trimmed.endsWith(';')) {
      final statement = buffer.toString().trim();
      if (statement.isNotEmpty) statements.add(statement);
      buffer.clear();
    }
  }
  final rest = buffer.toString().trim();
  if (rest.isNotEmpty) statements.add(rest);
  return statements;
}

class const SqlMigration(final String filename, final String sql);

List<SqlMigration> loadMigrations(Directory directory) {
  final files =
      directory.listSync().whereType<File>().where((file) => file.path.endsWith('.sql')).toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  return [for (final file in files) SqlMigration(_basename(file.path), file.readAsStringSync())];
}

String _basename(String path) {
  final slash = path.replaceAll('\\', '/');
  final index = slash.lastIndexOf('/');
  return index < 0 ? slash : slash.substring(index + 1);
}

/// Applies each migration once. [schema_migrations] records the filename.
Future<void> applyMigrations(pg.Pool<void> pool, List<SqlMigration> migrations) async {
  await pool.execute('''
    CREATE TABLE IF NOT EXISTS schema_migrations (
      filename TEXT PRIMARY KEY,
      applied_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
    )
  ''');
  final existing = await pool.execute('SELECT filename FROM schema_migrations');
  final applied = {for (final row in existing) row[0].toString()};
  for (final migration in migrations) {
    if (applied.contains(migration.filename)) continue;
    await pool.runTx((session) async {
      for (final statement in sqlStatements(migration.sql)) {
        await session.execute(statement);
      }
      await session.execute(
        pg.Sql.named('INSERT INTO schema_migrations (filename) VALUES (@filename)'),
        parameters: {'filename': migration.filename},
      );
    });
  }
}
