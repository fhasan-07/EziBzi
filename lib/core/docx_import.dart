// Reads a Word .docx into editor content. This is far more faithful than
// copy and paste: images, fonts, sizes, spacing and page setup are kept.
import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:xml/xml.dart';
import 'images.dart';
import 'page_setup.dart';

class ImportedDocument {
  ImportedDocument(this.ops, this.setup, this.warnings);
  final List<Map<String, dynamic>> ops;
  final PageSetup setup;
  final List<String> warnings;
}

typedef _Props = Map<String, String>;

final _bangla = RegExp(r'[\u0980-\u09FF]');

XmlElement? _child(XmlElement? e, String name) =>
    e?.childElements.where((c) => c.name.local == name).firstOrNull;

String? _val(XmlElement? e, [String name = 'w:val']) => e?.getAttribute(name);

class _Importer {
  _Importer(this.zip);
  final Archive zip;
  final ops = <Map<String, dynamic>>[];
  final warnings = <String>{};
  final styles = <String, XmlElement>{};
  final spacing = <double, int>{};
  final themeFonts = <String, String>{};
  _Props defaultRun = {};
  _Props defaultPara = {};
  String? defaultStyle;
  XmlElement? numbering;
  Map<String, String> links = {};
  double maxWidth = 450;

  List<int>? bytes(String name) =>
      zip.findFile(name)?.content as List<int>?;

  XmlElement? part(String name) {
    final data = bytes(name);
    return data == null
        ? null
        : XmlDocument.parse(utf8.decode(data)).rootElement;
  }

  Map<String, String> relations(String name) => {
        for (final r in part(name)?.childElements ?? <XmlElement>[])
          r.getAttribute('Id') ?? '': r.getAttribute('Target') ?? ''
      };

  /// Flattens run properties into simple key/value pairs.
  _Props runProps(XmlElement? rPr) {
    final p = <String, String>{};
    for (final e in rPr?.childElements ?? <XmlElement>[]) {
      final name = e.name.local;
      if (const ['b', 'bCs', 'i', 'iCs', 'strike', 'vanish'].contains(name)) {
        p[name] = const ['0', 'false', 'off'].contains(_val(e)) ? '' : '1';
      } else if (name == 'u') {
        p['u'] = _val(e) == 'none' ? '' : '1';
      } else if (const ['sz', 'szCs', 'color', 'rStyle'].contains(name)) {
        p[name] = _val(e) ?? '';
      } else if (name == 'rFonts') {
        final ascii = _val(e, 'w:ascii') ??
            themeFonts[(_val(e, 'w:asciiTheme') ?? '').startsWith('major')
                ? 'major'
                : _val(e, 'w:asciiTheme') == null
                    ? ''
                    : 'minor'];
        if (ascii != null) p['font'] = ascii;
        final cs = _val(e, 'w:cs');
        if (cs != null) p['csFont'] = cs;
      }
    }
    return p;
  }

  _Props paraProps(XmlElement? pPr) {
    final p = <String, String>{};
    final jc = _val(_child(pPr, 'jc'));
    if (jc != null) p['jc'] = jc;
    final space = _child(pPr, 'spacing');
    for (final key in ['after', 'line', 'lineRule']) {
      final v = _val(space, 'w:$key');
      if (v != null) p[key] = v;
    }
    final ind = _child(pPr, 'ind');
    final left = _val(ind, 'w:left') ?? _val(ind, 'w:start');
    if (left != null) p['left'] = left;
    final num = _child(pPr, 'numPr');
    final id = _val(_child(num, 'numId'));
    if (id != null) p['numId'] = id;
    final level = _val(_child(num, 'ilvl'));
    if (level != null) p['ilvl'] = level;
    return p;
  }

  /// Style and its parents, the most basic first.
  List<XmlElement> chain(String? id) {
    final result = <XmlElement>[];
    var style = styles[id];
    while (style != null && result.length < 12) {
      result.insert(0, style);
      style = styles[_val(_child(style, 'basedOn'))];
    }
    return result;
  }

  void load() {
    final theme = part('word/theme/theme1.xml');
    for (final kind in ['major', 'minor']) {
      final font = theme?.descendantElements
          .where((e) => e.name.local == '${kind}Font')
          .firstOrNull;
      final latin = _val(_child(font, 'latin'), 'typeface');
      if (latin != null) themeFonts[kind] = latin;
    }
    final root = part('word/styles.xml');
    final defaults = _child(root, 'docDefaults');
    defaultRun = runProps(_child(_child(defaults, 'rPrDefault'), 'rPr'));
    defaultPara = paraProps(_child(_child(defaults, 'pPrDefault'), 'pPr'));
    for (final s in root?.childElements ?? <XmlElement>[]) {
      final id = s.getAttribute('w:styleId');
      if (id == null) continue;
      styles[id] = s;
      if (s.getAttribute('w:type') == 'paragraph' &&
          s.getAttribute('w:default') == '1') {
        defaultStyle = id;
      }
    }
    numbering = part('word/numbering.xml');
  }

  String listKind(String numId, String level) {
    final nums = numbering?.childElements ?? <XmlElement>[];
    final abstractId = _val(_child(
        nums
            .where((e) =>
                e.name.local == 'num' && e.getAttribute('w:numId') == numId)
            .firstOrNull,
        'abstractNumId'));
    final abstract = nums
        .where((e) =>
            e.name.local == 'abstractNum' &&
            e.getAttribute('w:abstractNumId') == abstractId)
        .firstOrNull;
    final lvl = abstract?.childElements
        .where((e) =>
            e.name.local == 'lvl' && e.getAttribute('w:ilvl') == level)
        .firstOrNull;
    return _val(_child(lvl, 'numFmt')) == 'bullet' ? 'bullet' : 'ordered';
  }

  void text(String value, _Props p) {
    if (value.isEmpty || p['vanish'] == '1') return;
    final complex = _bangla.hasMatch(value);
    final font = complex ? p['csFont'] ?? p['font'] : p['font'];
    final half = double.tryParse((complex ? p['szCs'] : null) ?? p['sz'] ?? '');
    final size = (half ?? 20) / 2;
    if (font != null && (font.endsWith('MJ') || font.contains('Sutonny'))) {
      warnings.add('This file uses a non-Unicode Bangla font ($font). '
          'That text will not appear correctly.');
    }
    final color = p['color'] ?? '';
    ops.add({
      'insert': value,
      'attributes': <String, dynamic>{
        'size': size == size.roundToDouble() ? '${size.round()}' : '$size',
        if (font != null) 'font': font,
        if (p[complex ? 'bCs' : 'b'] == '1' || p['b'] == '1') 'bold': true,
        if (p['i'] == '1' || (complex && p['iCs'] == '1')) 'italic': true,
        if (p['u'] == '1') 'underline': true,
        if (p['strike'] == '1') 'strike': true,
        if (RegExp(r'^[0-9A-Fa-f]{6}$').hasMatch(color) && color != '000000')
          'color': '#$color',
      }
    });
  }

  void image(String? relId, double? width) {
    final target = links[relId];
    if (target == null) return;
    final path =
        target.startsWith('/') ? target.substring(1) : 'word/$target';
    final data = bytes(path);
    final picture =
        data == null ? null : Picture.fromBytes(data, width: width);
    if (picture == null) {
      warnings.add('An image was skipped. Only PNG and JPEG can be imported; '
          'insert it again as PNG.');
      return;
    }
    ops.add({
      'insert': {'image': picture.fitted(maxWidth, 700).uri}
    });
  }

  void drawing(XmlElement e) {
    double? width;
    for (final d in e.descendantElements) {
      final name = d.name.local;
      if (name == 'extent') {
        final cx = double.tryParse(d.getAttribute('cx') ?? '');
        if (cx != null) width = cx / 12700;
      } else if (name == 'shape') {
        final m = RegExp(r'width:([0-9.]+)pt')
            .firstMatch(d.getAttribute('style') ?? '');
        if (m != null) width = double.tryParse(m[1]!);
      } else if (name == 'blip') {
        image(d.getAttribute('r:embed'), width);
      } else if (name == 'imagedata') {
        image(d.getAttribute('r:id'), width);
      } else if (name == 'txbxContent') {
        warnings.add('Text boxes were not imported.');
      }
    }
  }

  void run(XmlElement r, _Props base) {
    final direct = runProps(_child(r, 'rPr'));
    final p = <String, String>{
      ...base,
      for (final s in chain(direct['rStyle'])) ...runProps(_child(s, 'rPr')),
      ...direct,
    };
    for (final e in r.childElements) {
      switch (e.name.local) {
        case 't':
          text(e.innerText, p);
        case 'tab':
          text('\t', p);
        case 'noBreakHyphen':
          text('-', p);
        case 'br' || 'cr':
          if (e.getAttribute('w:type') == 'page') {
            warnings.add('Manual page breaks were not imported.');
          }
          ops.add({'insert': '\n'});
        case 'drawing' || 'pict' || 'object':
          drawing(e);
        case 'AlternateContent':
          final choice = _child(e, 'Choice');
          drawing(choice != null &&
                  choice.descendantElements.any((d) => d.name.local == 'blip')
              ? choice
              : _child(e, 'Fallback') ?? e);
      }
    }
  }

  /// Runs may be nested in hyperlinks, content controls and similar.
  void inline(XmlElement parent, _Props base) {
    for (final e in parent.childElements) {
      final name = e.name.local;
      if (name == 'r') {
        run(e, base);
      } else if (!const ['pPr', 'del', 'moveFrom'].contains(name)) {
        inline(e, base);
      }
    }
  }

  void paragraph(XmlElement p, {bool lineEnd = true}) {
    final pPr = _child(p, 'pPr');
    final style = chain(_val(_child(pPr, 'pStyle')) ?? defaultStyle);
    final props = <String, String>{
      ...defaultPara,
      for (final s in style) ...paraProps(_child(s, 'pPr')),
      ...paraProps(pPr),
    };
    inline(p, {
      ...defaultRun,
      for (final s in style) ...runProps(_child(s, 'rPr')),
    });
    if (!lineEnd) return;
    final attrs = <String, dynamic>{};
    final align = const {
      'center': 'center',
      'right': 'right',
      'end': 'right',
      'both': 'justify',
      'distribute': 'justify'
    }[props['jc']];
    if (align != null) attrs['align'] = align;
    final line = double.tryParse(props['line'] ?? '');
    if (line != null && (props['lineRule'] ?? 'auto') == 'auto') {
      final height = (line / 240 * 100).round() / 100;
      if (height != 1.0) attrs['line-height'] = height;
    }
    final numId = props['numId'];
    var indent = 0;
    if (numId != null && numId != '0') {
      final level = props['ilvl'] ?? '0';
      attrs['list'] = listKind(numId, level);
      indent = int.tryParse(level) ?? 0;
    } else {
      indent = ((double.tryParse(props['left'] ?? '') ?? 0) / 720).round();
    }
    if (indent > 0) attrs['indent'] = indent.clamp(0, 8);
    final after = (double.tryParse(props['after'] ?? '') ?? 0) / 20;
    spacing[after] = (spacing[after] ?? 0) + 1;
    ops.add({'insert': '\n', if (attrs.isNotEmpty) 'attributes': attrs});
  }

  void blocks(XmlElement parent) {
    for (final e in parent.childElements) {
      final name = e.name.local;
      if (name == 'p') {
        paragraph(e);
      } else if (name == 'tbl') {
        table(e);
      } else if (name == 'sdt' || name == 'sdtContent') {
        blocks(e);
      }
    }
  }

  /// Tables are not supported: each row becomes a line separated by tabs.
  void table(XmlElement t) {
    warnings.add('Tables were changed to plain lines. Please check them.');
    for (final row in t.childElements.where((e) => e.name.local == 'tr')) {
      var first = true;
      for (final cell in row.childElements.where((e) => e.name.local == 'tc')) {
        if (!first) ops.add({'insert': '\t'});
        first = false;
        for (final p in cell.descendantElements
            .where((e) => e.name.local == 'p')) {
          paragraph(p, lineEnd: false);
        }
      }
      ops.add({'insert': '\n'});
    }
  }
}

ImportedDocument importDocx(List<int> data) {
  final Archive zip;
  try {
    zip = ZipDecoder().decodeBytes(data);
  } catch (_) {
    throw const FormatException('This is not a valid .docx file.');
  }
  final w = _Importer(zip);
  final body = _child(w.part('word/document.xml'), 'body');
  if (body == null) {
    throw const FormatException('This is not a valid .docx file.');
  }
  w.load();

  final section = _child(body, 'sectPr');
  final pgSz = _child(section, 'pgSz');
  final pgMar = _child(section, 'pgMar');
  var width = int.tryParse(_val(pgSz, 'w:w') ?? '') ?? 11906;
  var height = int.tryParse(_val(pgSz, 'w:h') ?? '') ?? 16838;
  final landscape = width > height;
  if (landscape) (width, height) = (height, width);
  var size = 'A4';
  var best = 1 << 30;
  for (final e in pageSizes.entries) {
    final difference =
        (e.value.$1 - width).abs() + (e.value.$2 - height).abs();
    if (difference < best) {
      best = difference;
      size = e.key;
    }
  }
  double margin(String side) {
    final twips = double.tryParse(_val(pgMar, 'w:$side') ?? '') ?? 1440;
    return (twips.abs() / 1440 * 100).round() / 100;
  }

  var setup = PageSetup(
      size: size,
      landscape: landscape,
      top: margin('top'),
      right: margin('right'),
      bottom: margin('bottom'),
      left: margin('left'));
  w.maxWidth = setup.contentWidth;

  // A letterhead in the header is placed at the top of the first page.
  final documentLinks = w.relations('word/_rels/document.xml.rels');
  final references = section?.childElements ?? <XmlElement>[];
  final headerRef = references
      .where((e) =>
          e.name.local == 'headerReference' &&
          e.getAttribute('w:type') == 'default')
      .firstOrNull;
  final headerName = documentLinks[headerRef?.getAttribute('r:id')];
  if (headerName != null) {
    final header = w.part('word/$headerName');
    if (header != null &&
        header.descendantElements.any((e) => const ['t', 'blip', 'imagedata']
            .contains(e.name.local))) {
      w.links = w.relations('word/_rels/$headerName.rels');
      w.blocks(header);
      w.warnings.add('The page header was placed at the top of page 1.');
    }
  }
  if (references.any((e) => e.name.local == 'footerReference')) {
    w.warnings.add('Page footers are not imported.');
  }

  w.links = documentLinks;
  w.blocks(body);

  if (w.spacing.isNotEmpty) {
    final common =
        w.spacing.entries.reduce((a, b) => b.value > a.value ? b : a).key;
    setup = PageSetup.fromJson(jsonEncode({
      ...jsonDecode(setup.toJson()) as Map<String, dynamic>,
      'spacingAfter': common,
    }));
  }
  if (w.ops.isEmpty || !'${w.ops.last['insert']}'.endsWith('\n')) {
    w.ops.add({'insert': '\n'});
  }
  return ImportedDocument(w.ops, setup, w.warnings.toList());
}
