// Pure Dart document engine: placeholders, DOCX, HTML (for PDF).
// Bangla must be Unicode text; legacy ANSI Bangla fonts are not supported.
import 'dart:convert';
import 'package:archive/archive.dart';

const latinFont = 'Calibri';
const banglaFont = 'Nirmala UI'; // ships with Windows
/// Unicode Bangla fonts offered in the editor. Except Nirmala UI and Vrinda,
/// they must be installed on the computer.
const banglaFonts = [
  'Nirmala UI',
  'Vrinda',
  'SolaimanLipi',
  'Kalpurush',
  'Nikosh'
];
const documentFonts = [
  'Calibri',
  'Arial',
  'Times New Roman',
  ...banglaFonts
];
const _headers = {1: 22.0, 2: 18.0, 3: 14.0};
const _sizes = {'small': 9.0, 'large': 18.0, 'huge': 24.0};
final _variable = RegExp(r'\{\{\s*([^{}\n]+?)\s*\}\}');

class Run {
  Run(this.text, this.attrs);
  String text;
  final Map<String, dynamic> attrs;
}

class Para {
  Para(this.runs, this.attrs);
  final List<Run> runs;
  final Map<String, dynamic> attrs;
  String get text => runs.map((r) => r.text).join();
}

/// Converts Quill Delta operations to paragraphs.
List<Para> parseDelta(List<dynamic> ops) {
  final result = <Para>[];
  var runs = <Run>[];
  for (final op in ops) {
    final insert = op['insert'];
    if (insert is! String) {
      throw const FormatException('Images and embeds are not supported yet.');
    }
    final attrs = Map<String, dynamic>.from(op['attributes'] ?? {});
    final parts = insert.split('\n');
    for (var i = 0; i < parts.length; i++) {
      if (i > 0) {
        result.add(Para(runs, attrs));
        runs = [];
      }
      if (parts[i].isNotEmpty) runs.add(Run(parts[i], attrs));
    }
  }
  if (runs.isNotEmpty) result.add(Para(runs, {}));
  return result;
}

/// Converts paragraphs back to Delta operations (used for the preview).
List<Map<String, dynamic>> toDelta(List<Para> paras) => [
      for (final p in paras) ...[
        for (final r in p.runs)
          {'insert': r.text, if (r.attrs.isNotEmpty) 'attributes': r.attrs},
        {'insert': '\n', if (p.attrs.isNotEmpty) 'attributes': p.attrs},
      ],
      if (paras.isEmpty) {'insert': '\n'},
    ];

/// Unique placeholder names in order of appearance.
List<String> findVariables(List<Para> paras) => {
      for (final p in paras)
        for (final m in _variable.allMatches(p.text)) m[1]!
    }.toList();

/// Replaces placeholders, even when split across runs. The value takes the
/// formatting of the placeholder's first character.
List<Para> fill(List<Para> paras, Map<String, String> values) {
  final missing = findVariables(paras)
      .where((n) => (values[n] ?? '').trim().isEmpty)
      .toList();
  if (missing.isNotEmpty) {
    throw FormatException('Missing values: ${missing.join(', ')}');
  }
  return paras.map((para) {
    final text = para.text;
    final owner = <Map<String, dynamic>>[
      for (final r in para.runs)
        for (var i = 0; i < r.text.length; i++) r.attrs
    ];
    final out = <Run>[];
    void add(String s, Map<String, dynamic> a) {
      if (out.isNotEmpty && identical(out.last.attrs, a)) {
        out.last.text += s;
      } else {
        out.add(Run(s, a));
      }
    }

    // Copies unchanged text in whole slices so surrogate pairs stay intact.
    void keep(int from, int to) {
      var start = from;
      for (var i = from + 1; i <= to; i++) {
        if (i == to || !identical(owner[i], owner[start])) {
          add(text.substring(start, i), owner[start]);
          start = i;
        }
      }
    }

    var pos = 0;
    for (final m in _variable.allMatches(text)) {
      keep(pos, m.start);
      add(values[m[1]]!, owner[m.start]);
      pos = m.end;
    }
    keep(pos, text.length);
    return Para(out, para.attrs);
  }).toList();
}

String _x(String s) => const HtmlEscape()
    .convert(s.replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), ''))
    .replaceAll('&#47;', '/');

double _size(Map<String, dynamic> a) =>
    _sizes[a['size']] ?? double.tryParse('${a['size']}') ?? 12;

/// Returns RRGGBB, or null for colour formats we do not understand.
String? _color(Object? c) {
  final m = RegExp(r'^#(?:[0-9a-fA-F]{2})?([0-9a-fA-F]{6})$').firstMatch('$c');
  return m?[1];
}

String _complexFont(Object? font) =>
    banglaFonts.contains(font) ? '$font' : banglaFont;

/// Applies heading style to the runs of a heading paragraph (pasted text).
List<Run> _styled(Para p) {
  final size = _headers[p.attrs['header']];
  if (size == null) return p.runs;
  return [
    for (final r in p.runs)
      Run(r.text, {'size': '$size', 'bold': true, ...r.attrs})
  ];
}

int _indent(Para p) => ((p.attrs['indent'] as num?)?.toInt() ?? 0).clamp(0, 8);

String? _listKind(Para p) {
  final list = p.attrs['list'];
  return list == 'bullet' || list == 'ordered' ? list as String : null;
}

String _docxRun(Run r) {
  final a = r.attrs;
  final half = (_size(a) * 2).round();
  final font = _x('${a['font'] ?? latinFont}');
  final p = StringBuffer(
      '<w:rFonts w:ascii="$font" w:hAnsi="$font" '
      'w:cs="${_complexFont(a['font'])}"/>');
  if (a['bold'] == true) p.write('<w:b/><w:bCs/>');
  if (a['italic'] == true) p.write('<w:i/><w:iCs/>');
  if (a['strike'] == true) p.write('<w:strike/>');
  final color = _color(a['color']);
  if (color != null) p.write('<w:color w:val="$color"/>');
  p.write('<w:sz w:val="$half"/><w:szCs w:val="$half"/>');
  if (a['underline'] == true) p.write('<w:u w:val="single"/>');
  p.write('<w:lang w:val="en-US" w:bidi="bn-BD"/>');
  final body = r.text
      .split('\n')
      .map((l) => '<w:t xml:space="preserve">${_x(l)}</w:t>')
      .join('<w:br/>');
  return '<w:r><w:rPr>$p</w:rPr>$body</w:r>';
}

List<int> buildDocx(List<Para> paras) {
  const ns =
      'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"';
  const wm = 'application/vnd.openxmlformats-officedocument.wordprocessingml';
  const rel =
      'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
  const pkg = 'http://schemas.openxmlformats.org/package/2006';
  final body = StringBuffer();
  var orderedLists = 0; // each separate numbered list restarts at 1
  var inOrdered = false;
  for (final para in paras) {
    final a = para.attrs;
    final p = StringBuffer();
    final kind = _listKind(para);
    if (kind == 'ordered' && !inOrdered) orderedLists++;
    if (kind == 'ordered') inOrdered = true;
    if (kind == null) inOrdered = false;
    if (kind != null) {
      p.write('<w:numPr><w:ilvl w:val="${_indent(para)}"/>'
          '<w:numId w:val="${kind == 'bullet' ? 1 : 1 + orderedLists}"/>'
          '</w:numPr>');
    }
    final line = (240 * (num.tryParse('${a['line-height']}') ?? 1.15)).round();
    p.write('<w:spacing w:after="120" w:line="$line" w:lineRule="auto"/>');
    if (kind == null && _indent(para) > 0) {
      p.write('<w:ind w:left="${720 * _indent(para)}"/>');
    }
    if (const ['center', 'right', 'justify'].contains(a['align'])) {
      final jc = a['align'] == 'justify' ? 'both' : a['align'];
      p.write('<w:jc w:val="$jc"/>');
    }
    body.write(
        '<w:p><w:pPr>$p</w:pPr>${_styled(para).map(_docxRun).join()}</w:p>');
  }
  String level(String format, int i) {
    final text = format == 'bullet' ? '•' : '%${i + 1}.';
    return '<w:lvl w:ilvl="$i"><w:start w:val="1"/>'
        '<w:numFmt w:val="$format"/><w:lvlText w:val="$text"/>'
        '<w:pPr><w:ind w:left="${720 * (i + 1)}" w:hanging="360"/></w:pPr>'
        '</w:lvl>';
  }

  String abstractNum(int n, String format) =>
      '<w:abstractNum w:abstractNumId="$n">'
      '${List.generate(9, (i) => level(format, i)).join()}</w:abstractNum>';
  final nums = [
    '<w:num w:numId="1"><w:abstractNumId w:val="0"/></w:num>',
    for (var i = 1; i <= orderedLists; i++)
      '<w:num w:numId="${i + 1}"><w:abstractNumId w:val="1"/>'
          '<w:lvlOverride w:ilvl="0"><w:startOverride w:val="1"/>'
          '</w:lvlOverride></w:num>',
  ].join();
  final files = {
    '[Content_Types].xml': '<Types xmlns="$pkg/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/word/document.xml" ContentType="$wm.document.main+xml"/>'
        '<Override PartName="/word/numbering.xml" ContentType="$wm.numbering+xml"/>'
        '</Types>',
    '_rels/.rels': '<Relationships xmlns="$pkg/relationships">'
        '<Relationship Id="rId1" Type="$rel/officeDocument" Target="word/document.xml"/>'
        '</Relationships>',
    'word/_rels/document.xml.rels': '<Relationships xmlns="$pkg/relationships">'
        '<Relationship Id="rId1" Type="$rel/numbering" Target="numbering.xml"/>'
        '</Relationships>',
    'word/numbering.xml': '<w:numbering $ns>'
        '${abstractNum(0, 'bullet')}${abstractNum(1, 'decimal')}$nums'
        '</w:numbering>',
    'word/document.xml': '<w:document $ns><w:body>$body<w:sectPr>'
        '<w:pgSz w:w="11906" w:h="16838"/>'
        '<w:pgMar w:top="1440" w:right="1440" w:bottom="1440" w:left="1440" '
        'w:header="708" w:footer="708" w:gutter="0"/>'
        '</w:sectPr></w:body></w:document>',
  };
  final zip = Archive();
  files.forEach((name, xml) {
    final bytes = utf8.encode(
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>$xml');
    zip.addFile(ArchiveFile.bytes(name, bytes));
  });
  return ZipEncoder().encodeBytes(zip);
}

String buildHtml(List<Para> paras) {
  final body = StringBuffer();
  String? open;
  for (final para in paras) {
    final a = para.attrs;
    final kind = switch (_listKind(para)) {
      'bullet' => 'ul',
      'ordered' => 'ol',
      _ => null
    };
    if (kind != open) {
      if (open != null) body.write('</$open>');
      if (kind != null) body.write('<$kind>');
      open = kind;
    }
    final inner = _styled(para).map((r) {
      final s = r.attrs;
      final css = StringBuffer(
          "font-family:'${_x('${s['font'] ?? latinFont}')}',"
          "'${_complexFont(s['font'])}';"
          'font-size:${_size(s)}pt;');
      if (s['bold'] == true) css.write('font-weight:bold;');
      if (s['italic'] == true) css.write('font-style:italic;');
      final lines = [
        if (s['underline'] == true) 'underline',
        if (s['strike'] == true) 'line-through',
      ];
      if (lines.isNotEmpty) css.write('text-decoration:${lines.join(' ')};');
      final color = _color(s['color']);
      if (color != null) css.write('color:#$color;');
      return '<span style="$css">${_x(r.text)}</span>';
    }).join();
    final tag = kind == null ? 'p' : 'li';
    final line = 1.2 * (num.tryParse('${a['line-height']}') ?? 1.15);
    body.write('<$tag style="text-align:${_x('${a['align'] ?? 'left'}')};'
        'margin-left:${36 * _indent(para)}pt;line-height:$line">'
        '${inner.isEmpty ? '<br>' : inner}</$tag>');
  }
  if (open != null) body.write('</$open>');
  return '<!doctype html><meta charset="utf-8"><style>'
      '@page{size:A4;margin:25.4mm}body{margin:0}'
      'p,li{margin:0 0 6pt;white-space:pre-wrap;'
      "font-family:'$latinFont','$banglaFont';font-size:12pt}"
      '</style>$body';
}
