import 'dart:convert';
import 'dart:io';
import 'package:ezibzi/core/data.dart';
import 'package:ezibzi/core/docx_import.dart';
import 'package:ezibzi/core/engine.dart';
import 'package:ezibzi/core/export.dart';
import 'package:ezibzi/core/images.dart';
import 'package:ezibzi/core/page_setup.dart';
import 'package:ezibzi/core/names.dart';
import 'package:ezibzi/core/storage.dart';
import 'package:ezibzi/core/template_file.dart';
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
    expect(buildDocx([filled]).take(2), [0x50, 0x4B]);
    expect(buildHtml([filled]), contains('Zone &lt;2&gt; &amp; 3'));
  });

  const png = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk'
      '+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';

  test('keeps image, page setup and text through a Word round trip', () {
    final uri = 'data:image/png;width=90;base64,$png';
    expect(Picture.fromUri(uri)!.width, 90);
    final paras = parseDelta([
      {'insert': 'নাম\t{{Name}} '},
      {
        'insert': {'image': uri}
      },
      {
        'insert': '\n',
        'attributes': {'align': 'center'}
      },
    ]);
    const base = PageSetup(size: 'Legal', left: 1.5, spacingAfter: 0);
    final setup = base.copyWith(elements: [base.watermark('কপি')]);
    final result = importDocx(buildDocx([paras, paras], setup));
    expect(result.setup.size, 'Legal');
    expect(result.setup.left, 1.5);
    expect(result.setup.spacingAfter, 0);
    final text = result.ops
        .map((o) => o['insert'])
        .whereType<String>()
        .join();
    expect(text, contains('নাম\t{{Name}}'));
    expect(result.ops.where((o) => o['insert'] is Map).length, 2);
    final html = buildHtml([paras, paras], setup);
    expect(html, contains('break-before:page'));
    expect(html, contains('কপি'));
  });

  test('keeps the pad and reads watermarks saved by version 1.1', () {
    final old = PageSetup.fromJson('{"size":"A4","watermarkText":"COPY"}');
    expect(old.elements.single.behind, true);
    final again = PageSetup.fromJson(old.toJson());
    expect(again.elements.single.data, 'COPY');
    final element = PageElement(
        isImage: true,
        data: 'data:image/png;width=50;base64,$png',
        x: 5000,
        width: 100);
    final setup = PageSetup(elements: [element]);
    expect(setup.placed(element).x, setup.pageWidth - 20);
    expect(buildDocx([template], setup).take(2), [0x50, 0x4B]);
    expect(buildHtml([template], setup), contains('class="el"'));
  });

  test('fits the margins to a header and a footer', () {
    final header = PageElement(
        isImage: true,
        data: 'data:image/png;width=50;base64,$png',
        x: 20,
        y: 18,
        width: 100);
    final footer = PageElement(
        isImage: true,
        data: 'data:image/png;width=50;base64,$png',
        x: 20,
        y: 800,
        width: 100,
        label: 'Footer');
    final setup = PageSetup(elements: [header, footer]);
    final heightH = header.height, heightF = footer.height;
    final fit = setup.fitMargins();
    expect(fit.top * 72, greaterThanOrEqualTo(18 + heightH + 8));
    expect(fit.top * 72, lessThan(18 + heightH + 8 + 4));
    expect(fit.bottom * 72,
        greaterThanOrEqualTo(setup.pageHeight - 800 + 8));
    expect(heightF, greaterThan(0));
    expect(const PageSetup().padOverlapsText, false);
    // A header lower than the 1 inch margin is reported.
    final low = PageSetup(elements: [header..y = 100]);
    expect(low.padOverlapsText, true);
    // Items behind the text are ignored.
    final behind = PageSetup(elements: [header.clone()..behind = true]);
    expect(behind.fitMargins().top, behind.top);
  });

  test('first page pictures and square wrapping', () {
    PageElement pic({bool square = false}) => PageElement(
        isImage: true,
        data: 'data:image/png;width=50;base64,$png',
        x: 100,
        y: 200,
        width: 100,
        everyPage: false,
        square: square);
    final html =
        buildHtml([template, template], PageSetup(elements: [pic()]));
    expect('position:absolute'.allMatches(html).length, 2);
    expect(html, isNot(contains('class="el"')));
    final flow = buildHtml([template], PageSetup(elements: [pic(square: true)]));
    expect(flow, contains('float:'));
    expect(buildDocx([template, template], PageSetup(elements: [pic()]))
        .take(2), [0x50, 0x4B]);
    final again = PageElement.fromMap(pic(square: true).toMap());
    expect(again.square, true);
    expect(again.everyPage, false);
    // Pictures on the first page only do not move the margins.
    expect(PageSetup(elements: [pic()..y = 5]).padOverlapsText, false);
  });

  test('rotated text is one line and keeps its label', () {
    final text = PageElement(
        isImage: false,
        data: 'A\nB',
        fontSize: 10,
        label: 'Text watermark',
        locked: true);
    expect(text.height, closeTo(26, 0.01));
    text.angle = 45;
    expect(text.height, closeTo(13, 0.01));
    final again = PageElement.fromMap(text.toMap());
    expect(again.label, 'Text watermark');
    expect(again.locked, true);
    final (l, t, r, b) = again.bounds;
    expect(r - l, greaterThan(again.width * 0.7));
    expect(b - t, greaterThan(again.width * 0.7));
  });

  test('backs up and restores a template', () {
    final file = encodeTemplates(
        [Template(name: 'প্যাড', content: '[{"insert":"{{Name}}\\n"}]')]);
    final restored = decodeTemplates(utf8.encode(file)).single;
    expect(restored.name, 'প্যাড');
    expect(restored.content, contains('{{Name}}'));
    expect(() => decodeTemplates(utf8.encode('{}')), throwsFormatException);
  });

  test('counts PDF pages', () {
    expect(
        countPdfPages(latin1.encode('/Type /Pages /Type /Page\n/Type/Page>>')),
        2);
  });

  test('rejects a file that is not a Word document', () {
    expect(() => importDocx([1, 2, 3]), throwsFormatException);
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
