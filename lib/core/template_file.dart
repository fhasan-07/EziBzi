// Backup and sharing of templates as .ezibzi files (images are included).
import 'dart:convert';
import 'engine.dart';
import 'page_setup.dart';
import 'storage.dart';

String encodeTemplates(List<Template> templates) => jsonEncode({
      'ezibzi': 1,
      'templates': [
        for (final t in templates)
          {
            'name': t.name,
            'category': t.category,
            'content': jsonDecode(t.content),
            if (t.page.isNotEmpty) 'page': jsonDecode(t.page),
          }
      ],
    });

/// Reads and checks a file. Nothing is saved if any template is damaged.
List<Template> decodeTemplates(List<int> bytes) {
  const bad = FormatException('This is not a valid EziBzi template file.');
  if (bytes.length > 60 * 1024 * 1024) {
    throw const FormatException('The file is too large.');
  }
  try {
    final root = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    if (root['ezibzi'] != 1) throw bad;
    final result = <Template>[];
    for (final item in root['templates'] as List<dynamic>) {
      final m = item as Map<String, dynamic>;
      final content = m['content'] as List<dynamic>;
      parseDelta(content); // rejects unsupported content
      final page = m['page'] == null ? '' : jsonEncode(m['page']);
      PageSetup.fromJson(page);
      result.add(Template(
        name: m['name'] as String,
        category: m['category'] as String? ?? '',
        content: jsonEncode(content),
        page: page,
      ));
    }
    return result;
  } on FormatException {
    rethrow;
  } catch (_) {
    throw bad;
  }
}
