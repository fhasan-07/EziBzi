// Pure Dart document engine: placeholders, DOCX, HTML (for PDF).
// Bangla must be Unicode text; legacy ANSI Bangla fonts are not supported.
import 'dart:convert';
import 'dart:math';
import 'package:archive/archive.dart';
import 'images.dart';
import 'page_setup.dart';

/// Stands for an image inside paragraph text.
const imageMark = '\uFFFC';

const latinFont = 'Calibri';
const banglaFont = 'Nirmala UI'; // ships with Windows
/// Used when a font is missing, as on Linux: Carlito looks like Calibri, and
/// the Noto and Lohit fonts have Unicode Bangla.
const fallbackFonts = [
  'Carlito',
  'Liberation Sans',
  'Noto Sans Bengali',
  'Noto Serif Bengali',
  'Lohit Bengali',
];
const _cssFallback = "'Carlito','Liberation Sans','Noto Sans Bengali',"
    "'Noto Serif Bengali','Lohit Bengali',sans-serif";
/// Unicode Bangla fonts offered in the editor. Except Nirmala UI and Vrinda,
/// they must be installed on the computer.
const banglaFonts = [
  'Nirmala UI',
  'Vrinda',
  'SolaimanLipi',
  'Kalpurush',
  'Nikosh',
  'Noto Sans Bengali',
  'Noto Serif Bengali'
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
    if (insert is Map && insert['image'] is String) {
      final uri = insert['image'] as String;
      if (Picture.fromUri(uri) == null) {
        throw const FormatException(
            'Only inserted PNG and JPEG images are supported.');
      }
      runs.add(Run(imageMark, {'_image': uri}));
      continue;
    }
    if (insert is! String) {
      throw const FormatException('This content type is not supported.');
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
          if (r.attrs['_image'] != null)
            {
              'insert': {'image': r.attrs['_image']}
            }
          else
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

/// Font size in points. Accepts 12, "12", "12pt" and "16px".
double _size(Map<String, dynamic> a) {
  final raw = '${a['size']}';
  final number = double.tryParse(raw.replaceAll(RegExp(r'(pt|px)$'), ''));
  if (number == null) return _sizes[raw] ?? 12;
  return raw.endsWith('px') ? number * 0.75 : number;
}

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
  String piece(String t) =>
      t.isEmpty ? '' : '<w:t xml:space="preserve">${_x(t)}</w:t>';
  final body = r.text
      .split('\n')
      .map((line) => line.split('\t').map(piece).join('<w:tab/>'))
      .join('<w:br/>');
  return '<w:r><w:rPr>$p</w:rPr>$body</w:r>';
}

const _aNs = 'http://schemas.openxmlformats.org/drawingml/2006/main';
const _picNs = 'http://schemas.openxmlformats.org/drawingml/2006/picture';

int _emu(double points) => (points * 12700).round();

String _graphic(String rId, int id, int cx, int cy,
        {int? alpha, int rotation = 0}) =>
    '<wp:docPr id="$id" name="Picture $id"/>'
    '<a:graphic xmlns:a="$_aNs"><a:graphicData uri="$_picNs">'
    '<pic:pic xmlns:pic="$_picNs"><pic:nvPicPr>'
    '<pic:cNvPr id="$id" name="Picture $id"/><pic:cNvPicPr/></pic:nvPicPr>'
    '<pic:blipFill><a:blip r:embed="$rId">'
    '${alpha == null ? '' : '<a:alphaModFix amt="$alpha"/>'}'
    '</a:blip><a:stretch><a:fillRect/></a:stretch></pic:blipFill>'
    '<pic:spPr><a:xfrm rot="$rotation"><a:off x="0" y="0"/>'
    '<a:ext cx="$cx" cy="$cy"/></a:xfrm>'
    '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr></pic:pic>'
    '</a:graphicData></a:graphic>';

/// One document per entry of [docs]; each starts on a new page.
List<int> buildDocx(List<List<Para>> docs,
    [PageSetup setup = const PageSetup()]) {
  const rel =
      'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
  const ns =
      'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" '
      'xmlns:r="$rel" '
      'xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" '
      'xmlns:v="urn:schemas-microsoft-com:vml" '
      'xmlns:o="urn:schemas-microsoft-com:office:office"';
  const wm = 'application/vnd.openxmlformats-officedocument.wordprocessingml';
  const pkg = 'http://schemas.openxmlformats.org/package/2006';
  final media = <String, List<int>>{};
  final imageIds = <String, String>{}; // data URI -> relationship id
  final imageRels = StringBuffer();
  var drawings = 0;

  String imageRun(String uri) {
    final picture = Picture.fromUri(uri)!
        .fitted(setup.contentWidth, setup.contentHeight);
    final rId = imageIds.putIfAbsent(uri, () {
      final n = imageIds.length + 1;
      final name = 'media/image$n.${picture.extension}';
      media['word/$name'] = picture.bytes;
      imageRels.write('<Relationship Id="img$n" Type="$rel/image" '
          'Target="$name"/>');
      return 'img$n';
    });
    final cx = _emu(picture.width), cy = _emu(picture.height);
    return '<w:r><w:drawing><wp:inline distT="0" distB="0" distL="0" distR="0">'
        '<wp:extent cx="$cx" cy="$cy"/>'
        '${_graphic(rId, ++drawings, cx, cy)}</wp:inline></w:drawing></w:r>';
  }

  // Pad items on every page live in the page header. The others are anchored
  // to the first paragraph of each document, so they show on its first page.
  final header = StringBuffer();
  final headerRels = StringBuffer();
  final bodyRels = StringBuffer();
  final floating = <int>[];

  String padRun(int i, PageElement e, {required bool inHeader}) {
    final order = e.behind ? i + 1 : 1000 + i;
    if (e.isImage) {
      final picture = Picture.fromUri(e.data)!;
      media['word/media/pad$i.${picture.extension}'] = picture.bytes;
      final cx = _emu(e.width), cy = _emu(e.height);
      final square = !inHeader && e.square;
      final dist = square
          ? 'distT="38100" distB="38100" distL="76200" distR="76200"'
          : 'distT="0" distB="0" distL="0" distR="0"';
      final id = inHeader ? 9000 + i : ++drawings;
      return '<w:r><w:drawing><wp:anchor $dist simplePos="0" '
          'relativeHeight="$order" behindDoc="${e.behind ? 1 : 0}" '
          'locked="0" layoutInCell="1" allowOverlap="1">'
          '<wp:simplePos x="0" y="0"/>'
          '<wp:positionH relativeFrom="page">'
          '<wp:posOffset>${_emu(e.x)}</wp:posOffset></wp:positionH>'
          '<wp:positionV relativeFrom="page">'
          '<wp:posOffset>${_emu(e.y)}</wp:posOffset></wp:positionV>'
          '<wp:extent cx="$cx" cy="$cy"/>'
          '${square ? '<wp:wrapSquare wrapText="bothSides"/>' : '<wp:wrapNone/>'}'
          '${_graphic(inHeader ? 'pad$i' : 'padb$i', id, cx, cy, alpha: (e.opacity * 100000).round(), rotation: (e.angle * 60000).round())}'
          '</wp:anchor></w:drawing></w:r>';
    }
    if (e.angle != 0) {
      // Word does not rotate the text of a text box, so rotated text is drawn
      // as WordArt, the same way Word makes its own watermarks.
      final text = e.data.replaceAll('\n', ' ');
      // The designer sets the width of rotated text to the width of its line.
      final width = e.width;
      final height = e.fontSize * 1.2;
      return '<w:r><w:pict>'
          '<v:shapetype id="_x0000_t136" coordsize="21600,21600" o:spt="136" '
          'path="m0,0l21600,0m0,21600l21600,21600e">'
          '<v:path textpathok="t"/><v:textpath on="t" fitshape="t"/>'
          '</v:shapetype><v:shape id="pad$i" type="#_x0000_t136" '
          'style="position:absolute;margin-left:${e.x}pt;'
          'margin-top:${e.y + (e.height - height) / 2}pt;width:${width}pt;'
          'height:${height}pt;rotation:${e.angle};'
          'z-index:${e.behind ? -251650000 + i : 251650000 + i};'
          'mso-position-horizontal-relative:page;'
          'mso-position-vertical-relative:page" fillcolor="#${e.color}" '
          'stroked="f"><v:fill opacity="${e.opacity}"/>'
          '<v:textpath style="font-family:&quot;$banglaFont&quot;;font-size:1pt'
          '${e.bold ? ';font-weight:bold' : ''}" string="${_x(text)}"/>'
          '</v:shape></w:pict></w:r>';
    }
    // Word text boxes have no simple opacity, so the colour is made lighter.
    final color = [0, 2, 4].map((at) {
      final value = int.parse(e.color.substring(at, at + 2), radix: 16);
      return (255 - (255 - value) * e.opacity)
          .round()
          .toRadixString(16)
          .padLeft(2, '0');
    }).join();
    final lines = e.data.split('\n').map((line) {
      final run = _docxRun(Run(line, {
        'size': '${e.fontSize}',
        'color': '#$color',
        if (e.bold) 'bold': true,
      }));
      return '<w:p><w:pPr><w:spacing w:after="0" w:line="240" '
          'w:lineRule="auto"/><w:jc w:val="${e.align}"/></w:pPr>$run</w:p>';
    }).join();
    return '<w:r><w:pict><v:rect id="pad$i" style="position:absolute;'
        'margin-left:${e.x}pt;margin-top:${e.y}pt;width:${e.width}pt;'
        'height:${e.height * 1.15}pt;rotation:${e.angle};'
        'z-index:${e.behind ? -251650000 + i : 251650000 + i};'
        'mso-position-horizontal-relative:page;'
        'mso-position-vertical-relative:page" filled="f" stroked="f">'
        '<v:textbox inset="0,0,0,0"><w:txbxContent>$lines</w:txbxContent>'
        '</v:textbox></v:rect></w:pict></w:r>';
  }

  for (var i = 0; i < setup.elements.length; i++) {
    final e = setup.placed(setup.elements[i]);
    if (e.isImage) {
      final picture = Picture.fromUri(e.data)!;
      final relation = '<Relationship Id="${e.everyPage ? 'pad' : 'padb'}$i" '
          'Type="$rel/image" Target="media/pad$i.${picture.extension}"/>';
      (e.everyPage ? headerRels : bodyRels).write(relation);
    }
    if (e.everyPage) {
      header.write(padRun(i, e, inHeader: true));
    } else {
      floating.add(i);
    }
  }

  final body = StringBuffer();
  var orderedLists = 0; // each separate numbered list restarts at 1
  var inOrdered = false;
  final after = (setup.spacingAfter * 20).round();
  for (var d = 0; d < docs.length; d++) {
    inOrdered = false;
    for (var i = 0; i < docs[d].length; i++) {
      final para = docs[d][i];
      final a = para.attrs;
      final p = StringBuffer();
      if (d > 0 && i == 0) p.write('<w:pageBreakBefore/>');
      final kind = _listKind(para);
      if (kind == 'ordered' && !inOrdered) orderedLists++;
      if (kind == 'ordered') inOrdered = true;
      if (kind == null) inOrdered = false;
      if (kind != null) {
        p.write('<w:numPr><w:ilvl w:val="${_indent(para)}"/>'
            '<w:numId w:val="${kind == 'bullet' ? 1 : 1 + orderedLists}"/>'
            '</w:numPr>');
      }
      final line =
          (240 * (num.tryParse('${a['line-height']}') ?? 1.0)).round();
      p.write('<w:spacing w:after="$after" w:line="$line" '
          'w:lineRule="auto"/>');
      if (kind == null && _indent(para) > 0) {
        p.write('<w:ind w:left="${720 * _indent(para)}"/>');
      }
      if (const ['center', 'right', 'justify'].contains(a['align'])) {
        final jc = a['align'] == 'justify' ? 'both' : a['align'];
        p.write('<w:jc w:val="$jc"/>');
      }
      if (para.runs.isEmpty) {
        p.write('<w:rPr><w:sz w:val="24"/><w:szCs w:val="24"/></w:rPr>');
      }
      final runs = _styled(para)
          .map((r) => r.attrs['_image'] != null
              ? imageRun(r.attrs['_image'] as String)
              : _docxRun(r))
          .join();
      final lead = i == 0
          ? floating
              .map((n) => padRun(n, setup.placed(setup.elements[n]),
                  inHeader: false))
              .join()
          : '';
      body.write('<w:p><w:pPr>$p</w:pPr>$lead$runs</w:p>');
    }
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
  final (width, height) = setup.twips;
  int margin(double inches) => (inches * 1440).round();
  final files = {
    '[Content_Types].xml': '<Types xmlns="$pkg/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Default Extension="png" ContentType="image/png"/>'
        '<Default Extension="jpeg" ContentType="image/jpeg"/>'
        '<Override PartName="/word/document.xml" ContentType="$wm.document.main+xml"/>'
        '<Override PartName="/word/numbering.xml" ContentType="$wm.numbering+xml"/>'
        '${header.isEmpty ? '' : '<Override PartName="/word/header1.xml" ContentType="$wm.header+xml"/>'}'
        '</Types>',
    '_rels/.rels': '<Relationships xmlns="$pkg/relationships">'
        '<Relationship Id="rId1" Type="$rel/officeDocument" Target="word/document.xml"/>'
        '</Relationships>',
    'word/_rels/document.xml.rels': '<Relationships xmlns="$pkg/relationships">'
        '<Relationship Id="rId1" Type="$rel/numbering" Target="numbering.xml"/>'
        '${header.isEmpty ? '' : '<Relationship Id="rId2" Type="$rel/header" Target="header1.xml"/>'}'
        '$imageRels$bodyRels</Relationships>',
    'word/numbering.xml': '<w:numbering $ns>'
        '${abstractNum(0, 'bullet')}${abstractNum(1, 'decimal')}$nums'
        '</w:numbering>',
    'word/document.xml': '<w:document $ns><w:body>$body<w:sectPr>'
        '${header.isEmpty ? '' : '<w:headerReference w:type="default" r:id="rId2"/>'}'
        '<w:pgSz w:w="$width" w:h="$height"'
        '${setup.landscape ? ' w:orient="landscape"' : ''}/>'
        '<w:pgMar w:top="${margin(setup.top)}" w:right="${margin(setup.right)}" '
        'w:bottom="${margin(setup.bottom)}" w:left="${margin(setup.left)}" '
        'w:header="360" w:footer="360" w:gutter="0"/>'
        '</w:sectPr></w:body></w:document>',
    if (header.isNotEmpty)
      'word/header1.xml': '<w:hdr $ns><w:p>$header</w:p></w:hdr>',
    if (headerRels.isNotEmpty)
      'word/_rels/header1.xml.rels':
          '<Relationships xmlns="$pkg/relationships">$headerRels</Relationships>',
  };
  final zip = Archive();
  files.forEach((name, xml) {
    final bytes = utf8.encode(
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>$xml');
    zip.addFile(ArchiveFile.bytes(name, bytes));
  });
  media.forEach(
      (name, bytes) => zip.addFile(ArchiveFile.bytes(name, bytes)));
  return ZipEncoder().encodeBytes(zip);
}

String _htmlRun(Run r, PageSetup setup) {
  final s = r.attrs;
  if (s['_image'] != null) {
    final picture = Picture.fromUri(s['_image'] as String)!
        .fitted(setup.contentWidth, setup.contentHeight);
    return '<img src="${picture.uri}" style="width:${picture.width}pt;'
        'height:${picture.height}pt;vertical-align:bottom">';
  }
  final css = StringBuffer(
      "font-family:'${_x('${s['font'] ?? latinFont}')}',"
      "'${_complexFont(s['font'])}',$_cssFallback;"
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
}

/// A picture around which the text flows. It floats at the left or the right
/// edge of the text, at the height where it was placed.
String _htmlFloat(PageElement e, PageSetup setup) {
  final onLeft = e.x + e.width / 2 < setup.pageWidth / 2;
  final top = max(0.0, e.y - setup.top * 72);
  final side = onLeft
      ? 'float:left;margin:${top}pt 8pt 4pt ${max(0.0, e.x - setup.left * 72)}pt'
      : 'float:right;margin:${top}pt '
          '${max(0.0, setup.pageWidth - setup.right * 72 - e.x - e.width)}pt '
          '4pt 8pt';
  return '<img src="${Picture.fromUri(e.data)!.uri}" style="$side;'
      'width:${e.width}pt;height:${e.height}pt;opacity:${e.opacity};'
      'transform:rotate(${e.angle}deg)">';
}

String _htmlElement(PageElement e, {bool absolute = false}) {
  final box = 'left:${e.x}pt;top:${e.y}pt;width:${e.width}pt;'
      'opacity:${e.opacity};transform:rotate(${e.angle}deg);'
      'z-index:${e.behind ? -1 : 1}${absolute ? ';position:absolute' : ''}';
  if (e.isImage) {
    return '<img class="el" src="${Picture.fromUri(e.data)!.uri}" '
        'style="$box;height:${e.height}pt">';
  }
  return '<div class="el" style="$box;font-size:${e.fontSize}pt;'
      'color:#${e.color};text-align:${e.align};'
      '${e.angle == 0 ? '' : 'white-space:nowrap;'}'
      'font-weight:${e.bold ? 'bold' : 'normal'}">'
      '${_x(e.angle == 0 ? e.data : e.data.replaceAll('\n', ' '))}</div>';
}

/// The page has no CSS margin: table header and footer rows repeat the top and
/// bottom margins on every page, so pad elements can use the whole paper.
String buildHtml(List<List<Para>> docs,
    [PageSetup setup = const PageSetup()]) {
  final body = StringBuffer();
  final placed = [for (final e in setup.elements) setup.placed(e)];
  // Fixed elements are repeated by Edge on every printed page.
  for (final e in placed.where((e) => e.everyPage)) {
    body.write(_htmlElement(e));
  }
  final first = placed.where((e) => !e.everyPage && !e.square).toList();
  final around = placed.where((e) => !e.everyPage && e.square).toList();
  for (var d = 0; d < docs.length; d++) {
    // Items for the first page of this document, measured from the paper.
    if (first.isNotEmpty) {
      body.write('<div style="position:relative;height:0'
          '${d == 0 ? '' : ';break-before:page'}">'
          '${first.map((e) => _htmlElement(e, absolute: true)).join()}</div>');
    }
    body.write('<table${d == 0 || first.isNotEmpty ? '' : ' style="break-before:page"'}>'
        '<thead><tr><td><div style="height:${setup.top}in"></div></td></tr>'
        '</thead><tfoot><tr><td><div style="height:${setup.bottom}in"></div>'
        '</td></tr></tfoot><tbody><tr><td class="body">');
    for (final e in around) {
      body.write(_htmlFloat(e, setup));
    }
    String? open;
    for (final para in docs[d]) {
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
      final inner = _styled(para).map((r) => _htmlRun(r, setup)).join();
      final tag = kind == null ? 'p' : 'li';
      final line = 1.2 * (num.tryParse('${a['line-height']}') ?? 1.0);
      body.write('<$tag style="text-align:${_x('${a['align'] ?? 'left'}')};'
          'margin-left:${36 * _indent(para)}pt;line-height:$line">'
          '${inner.isEmpty ? '<br>' : inner}</$tag>');
    }
    if (open != null) body.write('</$open>');
    body.write('</td></tr></tbody></table>');
  }
  return '<!doctype html><meta charset="utf-8"><style>'
      '@page{size:${setup.pageWidth}pt ${setup.pageHeight}pt;margin:0}'
      'body{margin:0}'
      'table{width:${setup.pageWidth}pt;table-layout:fixed;'
      'border-collapse:collapse}td{padding:0;vertical-align:top}'
      '.body{padding:0 ${setup.right}in 0 ${setup.left}in}'
      '.el{position:fixed;margin:0;white-space:pre-wrap;line-height:1.3;'
      "font-family:'$latinFont','$banglaFont',$_cssFallback}"
      'ul,ol{margin:0;padding-left:36pt}'
      'p,li{margin:0 0 ${setup.spacingAfter}pt;white-space:pre-wrap;'
      'tab-size:36pt;overflow-wrap:break-word;'
      "font-family:'$latinFont','$banglaFont',$_cssFallback;font-size:12pt}"
      '</style>$body';
}
