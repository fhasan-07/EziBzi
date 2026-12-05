import 'dart:convert';
import 'dart:io';
import 'package:ezibzi/core/data.dart';
import 'package:ezibzi/core/engine.dart';
import 'package:ezibzi/core/names.dart';
import 'package:ezibzi/core/storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  final template = parseDelta(
      jsonDecode(File('samples/template.json').readAsStringSync()));
  final sheet = readCsv(File('samples/people.csv').readAsBytesSync());
  const names = [
    'Date', 'Name', 'Position', 'Department', //
    'Zone Name', 'Reference Number', 'Officer'
  ];

  test('finds each placeholder once', () {
    expect(findVariables(template), names);
  });

  test('reads BOM CSV with Bangla and quoted commas', () {
    expect(sheet.headers.first, 'Name');
    expect(sheet.rows.length, 3);
    expect(sheet.rows[0]['Name'], 'রহিম উদ্দিন');
    expect(sheet.rows[1]['Name'], 'Karim, A.');
  });

  test('matches columns ignoring case, spaces and underscores', () {
    expect(autoMap(['Zone Name', 'X'], ['zone_name']),
        {'Zone Name': 'zone_name', 'X': null});
  });

  test('fills a split placeholder and keeps the first formatting', () {
    final runs = fill(template, sheet.rows[0])[2].runs;
    expect(runs[1].text, 'রহিম উদ্দিন');
    expect(runs[1].attrs['bold'], true);
  });

  test('rejects a record with a missing value', () {
    expect(missingValues(mappedValues(sheet.rows[2], autoMap(names,
        sheet.headers))), ['Position']);
    expect(() => fill(template, sheet.rows[2]), throwsFormatException);
  });

  test('builds DOCX and escaped HTML', () {
    final filled = fill(template, sheet.rows[1]);
    expect(buildDocx(filled).take(2), [0x50, 0x4B]);
    expect(buildHtml(filled), contains('Zone &lt;2&gt; &amp; 3'));
  });

  test('makes safe names and never overwrites', () {
    expect(safeStem('{{A}}', {'A': 'a/b:c. '}), 'a_b_c');
    expect(safeStem('CON', {}), '_CON');
    expect(safeStem('{{A}}', {}), 'document');
    final dir = Directory.systemTemp.createTempSync('ez');
    addTearDown(() => dir.deleteSync(recursive: true));
    final first = reserveFiles(dir, 'রহিম', ['docx']).single;
    final second = reserveFiles(dir, 'রহিম', ['docx']).single;
    expect(second.path, isNot(first.path));
    expect(second.path, endsWith('রহিম (2).docx'));
  });

  test('saves, updates and deletes templates', () {
    final storage = Storage(sqlite3.openInMemory());
    final id = storage.save(Template(name: 'প্রত্যয়ন', content: '[]'));
    storage.save(Template(id: id, name: 'New', content: '[]'));
    expect(storage.templates().single.name, 'New');
    storage.delete(id);
    expect(storage.templates(), isEmpty);
  });
}
