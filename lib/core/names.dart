// Safe Windows filenames that never overwrite existing files.
import 'dart:io';

final _variable = RegExp(r'\{\{\s*([^{}\n]+?)\s*\}\}');
final _reserved = RegExp(r'^(con|prn|aux|nul|com\d|lpt\d)(\..*)?$',
    caseSensitive: false);

String safeStem(String pattern, Map<String, String> values) {
  var name = pattern
      .replaceAllMapped(_variable, (m) => values[m[1]] ?? '')
      .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_');
  // Cut by code points so that a character is never split in half.
  name = String.fromCharCodes(name.trim().runes.take(100))
      .replaceAll(RegExp(r'[. ]+$'), '');
  if (name.isEmpty) return 'document';
  return _reserved.hasMatch(name) ? '_$name' : name;
}

/// Creates empty files "stem.ext" for every extension, adding " (2)", " (3)"
/// and so on until none of them exists. Existing files are never touched.
List<File> reserveFiles(Directory dir, String stem, List<String> extensions) {
  for (var n = 1; n < 10000; n++) {
    final name = n == 1 ? stem : '$stem ($n)';
    final files = [
      for (final e in extensions)
        File('${dir.path}${Platform.pathSeparator}$name.$e')
    ];
    if (files.any((f) => f.existsSync())) continue;
    for (final f in files) {
      f.createSync(exclusive: true);
    }
    return files;
  }
  throw FileSystemException('Too many files with the same name', dir.path);
}
