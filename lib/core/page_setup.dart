// Page size, margins, spacing and watermark of a template.
import 'dart:convert';

/// Width and height in twips (1/1440 inch), portrait.
const pageSizes = {
  'A4': (11906, 16838),
  'Letter': (12240, 15840),
  'Legal': (12240, 20160),
};

class PageSetup {
  const PageSetup({
    this.size = 'A4',
    this.landscape = false,
    this.top = 1,
    this.right = 1,
    this.bottom = 1,
    this.left = 1,
    this.spacingAfter = 6,
    this.watermarkText = '',
    this.watermarkImage = '',
  });

  final String size;
  final bool landscape;

  /// Margins in inches.
  final double top, right, bottom, left;

  /// Space after each paragraph in points.
  final double spacingAfter;
  final String watermarkText;

  /// Data URI of a PNG or JPEG, or empty.
  final String watermarkImage;

  (int, int) get twips {
    final (w, h) = pageSizes[size] ?? pageSizes['A4']!;
    return landscape ? (h, w) : (w, h);
  }

  /// Width between the margins in points.
  double get contentWidth => twips.$1 / 20 - (left + right) * 72;
  double get contentHeight => twips.$2 / 20 - (top + bottom) * 72;

  String toJson() => jsonEncode({
        'size': size,
        'landscape': landscape,
        'top': top,
        'right': right,
        'bottom': bottom,
        'left': left,
        'spacingAfter': spacingAfter,
        'watermarkText': watermarkText,
        'watermarkImage': watermarkImage,
      });

  factory PageSetup.fromJson(String source) {
    if (source.isEmpty) return const PageSetup();
    final m = jsonDecode(source) as Map<String, dynamic>;
    double d(String k, double fallback) =>
        (m[k] as num?)?.toDouble() ?? fallback;
    return PageSetup(
      size: m['size'] as String? ?? 'A4',
      landscape: m['landscape'] as bool? ?? false,
      top: d('top', 1),
      right: d('right', 1),
      bottom: d('bottom', 1),
      left: d('left', 1),
      spacingAfter: d('spacingAfter', 6),
      watermarkText: m['watermarkText'] as String? ?? '',
      watermarkImage: m['watermarkImage'] as String? ?? '',
    );
  }
}
