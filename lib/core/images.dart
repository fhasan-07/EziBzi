// Images are stored inside the template as data URIs, so a template never
// depends on a file that may be moved. Display width (points) is kept in the URI.
import 'dart:convert';
import 'dart:typed_data';

class Picture {
  Picture(this.bytes, this.extension, this.pixelWidth, this.pixelHeight,
      this.width);
  final Uint8List bytes;
  final String extension; // png or jpeg
  final int pixelWidth, pixelHeight;

  /// Requested width in points.
  final double width;
  double get height => width * pixelHeight / pixelWidth;

  String get uri => 'data:image/$extension;width=${width.round()};'
      'base64,${base64Encode(bytes)}';

  Picture resized(double newWidth) =>
      Picture(bytes, extension, pixelWidth, pixelHeight, newWidth);

  /// Scaled down, keeping proportions, to fit the given area.
  Picture fitted(double maxWidth, double maxHeight) {
    var w = width > maxWidth ? maxWidth : width;
    if (w * pixelHeight / pixelWidth > maxHeight) {
      w = maxHeight * pixelWidth / pixelHeight;
    }
    return resized(w);
  }

  /// Returns null unless the bytes are a readable PNG or JPEG.
  static Picture? fromBytes(List<int> data, {double? width}) {
    final b = Uint8List.fromList(data);
    int be16(int i) => (b[i] << 8) | b[i + 1];
    String? type;
    var w = 0, h = 0;
    if (b.length > 24 && b[0] == 0x89 && b[1] == 0x50) {
      type = 'png';
      w = (be16(16) << 16) | be16(18);
      h = (be16(20) << 16) | be16(22);
    } else if (b.length > 4 && b[0] == 0xFF && b[1] == 0xD8) {
      var i = 2;
      while (i + 9 < b.length && b[i] == 0xFF) {
        final marker = b[i + 1];
        if (marker == 0xFF) {
          i++;
          continue;
        }
        if (marker >= 0xC0 &&
            marker <= 0xCF &&
            marker != 0xC4 &&
            marker != 0xC8 &&
            marker != 0xCC) {
          type = 'jpeg';
          h = be16(i + 5);
          w = be16(i + 7);
          break;
        }
        i += 2 + be16(i + 2);
      }
    }
    if (type == null || w <= 0 || h <= 0) return null;
    // Screen pixels are 0.75 points.
    return Picture(b, type, w, h, width ?? w * 0.75);
  }

  static final _cache = <String, Picture?>{};

  /// Remembered, so that dragging a large image does not decode it each time.
  static Picture? fromUri(String uri) {
    if (_cache.length > 40) _cache.clear();
    return _cache.putIfAbsent(uri, () => _parseUri(uri));
  }

  static Picture? _parseUri(String uri) {
    final comma = uri.indexOf(',');
    if (!uri.startsWith('data:image/') || comma < 0) return null;
    final width = RegExp(r';width=(\d+)').firstMatch(uri.substring(0, comma));
    try {
      return fromBytes(base64Decode(uri.substring(comma + 1)),
          width: width == null ? null : double.parse(width[1]!));
    } on FormatException {
      return null;
    }
  }
}
