// Page size, margins, spacing and the "pad": header, footer, logo, signature
// and watermark elements placed freely on every page.
import 'dart:convert';
import 'dart:math';
import 'images.dart';

/// Width and height in twips (1/1440 inch), portrait.
const pageSizes = {
  'A4': (11906, 16838),
  'Letter': (12240, 15840),
  'Legal': (12240, 20160),
};

/// An image or text box. Positions are in points from the top-left of the page.
class PageElement {
  PageElement({
    required this.isImage,
    required this.data,
    this.x = 0,
    this.y = 0,
    this.width = 150,
    this.opacity = 1,
    this.angle = 0,
    this.behind = false,
    this.fontSize = 12,
    this.color = '000000',
    this.bold = false,
    this.align = 'center',
  });

  final bool isImage;

  /// Image data URI, or the text.
  String data;
  double x, y, width, opacity;

  /// Clockwise degrees, 0 to 359.
  double angle;
  bool behind;
  double fontSize;
  String color;
  bool bold;
  String align;

  double get height {
    if (!isImage) return data.split('\n').length * fontSize * 1.3;
    final picture = Picture.fromUri(data);
    return picture == null
        ? width
        : width * picture.pixelHeight / picture.pixelWidth;
  }

  PageElement copy() => PageElement.fromMap(toMap());

  Map<String, dynamic> toMap() => {
        'isImage': isImage,
        'data': data,
        'x': x,
        'y': y,
        'width': width,
        'opacity': opacity,
        'angle': angle,
        'behind': behind,
        'fontSize': fontSize,
        'color': color,
        'bold': bold,
        'align': align,
      };

  factory PageElement.fromMap(Map<String, dynamic> m) {
    double d(String k, double fallback) =>
        (m[k] as num?)?.toDouble() ?? fallback;
    final isImage = m['isImage'] as bool;
    final data = m['data'] as String;
    if (isImage && Picture.fromUri(data) == null) {
      throw const FormatException('A page image is damaged.');
    }
    final color = m['color'] as String? ?? '000000';
    final align = m['align'] as String? ?? 'center';
    return PageElement(
      isImage: isImage,
      data: data,
      x: d('x', 0),
      y: d('y', 0),
      width: max(10.0, d('width', 150)),
      opacity: d('opacity', 1).clamp(0.0, 1.0),
      angle: d('angle', 0) % 360,
      behind: m['behind'] as bool? ?? false,
      fontSize: d('fontSize', 12).clamp(6.0, 200.0),
      color: RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(color) ? color : '000000',
      bold: m['bold'] as bool? ?? false,
      align: const ['left', 'center', 'right'].contains(align)
          ? align
          : 'center',
    );
  }
}

class PageSetup {
  const PageSetup({
    this.size = 'A4',
    this.landscape = false,
    this.top = 1,
    this.right = 1,
    this.bottom = 1,
    this.left = 1,
    this.spacingAfter = 6,
    this.elements = const [],
  });

  final String size;
  final bool landscape;

  /// Margins in inches.
  final double top, right, bottom, left;

  /// Space after each paragraph in points.
  final double spacingAfter;
  final List<PageElement> elements;

  (int, int) get twips {
    final (w, h) = pageSizes[size] ?? pageSizes['A4']!;
    return landscape ? (h, w) : (w, h);
  }

  double get pageWidth => twips.$1 / 20;
  double get pageHeight => twips.$2 / 20;

  /// Width and height between the margins in points.
  double get contentWidth => pageWidth - (left + right) * 72;
  double get contentHeight => pageHeight - (top + bottom) * 72;

  /// A copy of [e] that is kept inside the page.
  PageElement placed(PageElement e) {
    final c = e.copy();
    c.width = min(c.width, pageWidth);
    if (c.isImage && c.height > pageHeight) {
      c.width = c.width * pageHeight / c.height;
    }
    c.x = c.x.clamp(0.0, max(0.0, pageWidth - c.width));
    c.y = c.y.clamp(0.0, max(0.0, pageHeight - c.height));
    return c;
  }

  PageSetup copyWith({
    String? size,
    bool? landscape,
    double? top,
    double? right,
    double? bottom,
    double? left,
    double? spacingAfter,
    List<PageElement>? elements,
  }) =>
      PageSetup(
        size: size ?? this.size,
        landscape: landscape ?? this.landscape,
        top: top ?? this.top,
        right: right ?? this.right,
        bottom: bottom ?? this.bottom,
        left: left ?? this.left,
        spacingAfter: spacingAfter ?? this.spacingAfter,
        elements: elements ?? this.elements,
      );

  String toJson() => jsonEncode({
        'size': size,
        'landscape': landscape,
        'top': top,
        'right': right,
        'bottom': bottom,
        'left': left,
        'spacingAfter': spacingAfter,
        'elements': [for (final e in elements) e.toMap()],
      });

  factory PageSetup.fromJson(String source) {
    if (source.isEmpty) return const PageSetup();
    final m = jsonDecode(source) as Map<String, dynamic>;
    double d(String k, double fallback) =>
        (m[k] as num?)?.toDouble() ?? fallback;
    final setup = PageSetup(
      size: m['size'] as String? ?? 'A4',
      landscape: m['landscape'] as bool? ?? false,
      top: d('top', 1),
      right: d('right', 1),
      bottom: d('bottom', 1),
      left: d('left', 1),
      spacingAfter: d('spacingAfter', 6),
      elements: [
        for (final e in m['elements'] as List<dynamic>? ?? const [])
          PageElement.fromMap(e as Map<String, dynamic>)
      ],
    );

    // Watermarks saved by version 1.1 become pad elements.
    final old = <PageElement>[];
    final image = m['watermarkImage'] as String? ?? '';
    if (Picture.fromUri(image) != null) {
      final e = PageElement(
          isImage: true,
          data: image,
          width: setup.contentWidth * 0.6,
          opacity: 0.15,
          behind: true);
      e.x = (setup.pageWidth - e.width) / 2;
      e.y = (setup.pageHeight - e.height) / 2;
      old.add(e);
    }
    final text = m['watermarkText'] as String? ?? '';
    if (text.isNotEmpty) {
      old.add(setup.watermark(text));
    }
    return old.isEmpty
        ? setup
        : setup.copyWith(elements: [...setup.elements, ...old]);
  }

  /// A new diagonal text watermark in the middle of the page.
  PageElement watermark(String text) {
    final e = PageElement(
      isImage: false,
      data: text,
      width: pageWidth * 0.8,
      fontSize: 60,
      opacity: 0.2,
      angle: 315,
      behind: true,
      color: '808080',
    );
    e.x = (pageWidth - e.width) / 2;
    e.y = (pageHeight - e.height) / 2;
    return e;
  }
}
