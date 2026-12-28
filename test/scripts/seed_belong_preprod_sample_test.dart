import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Static guards for the pre-prod sample seed (neiljaywarner/refuge#1215).
void main() {
  final sql = File('scripts/seed_belong_preprod_sample.sql').readAsStringSync();

  String statementFor(String table) {
    final start = sql.indexOf('INSERT INTO $table ');
    expect(start, isNot(-1), reason: 'seed inserts into $table');
    final end = sql.indexOf(';', start);
    return sql.substring(start, end);
  }

  test('feature_votes seed never overwrites existing vote rows', () {
    final statement = statementFor('feature_votes');
    expect(statement, contains('ON CONFLICT (id) DO NOTHING'));
    expect(statement, isNot(contains('DO UPDATE')));
  });

  test('saved-post seed never overwrites rows the demo account changed', () {
    final statement = statementFor('belong_saved_posts');
    expect(statement, contains('ON CONFLICT (id) DO NOTHING'));
    expect(statement, isNot(contains('DO UPDATE')));
  });

  test('seed creates the sanctuary sample tables when they are missing', () {
    for (final table in [
      'sanctuary_spaces',
      'sanctuary_reflections',
      'sanctuary_comments',
    ]) {
      expect(sql, contains('CREATE TABLE IF NOT EXISTS $table'), reason: table);
    }
  });
}
