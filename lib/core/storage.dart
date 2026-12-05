// Local SQLite storage: templates and preferences only.
import 'dart:io';
import 'package:sqlite3/sqlite3.dart';

class Template {
  Template({this.id, this.name = '', this.category = '', this.content = ''});
  final int? id;
  final String name;
  final String category;

  /// Quill Delta as JSON text.
  final String content;
}

class Storage {
  Storage(this._db) {
    _db.execute('CREATE TABLE IF NOT EXISTS templates('
        'id INTEGER PRIMARY KEY, name TEXT NOT NULL, '
        'category TEXT NOT NULL, content TEXT NOT NULL)');
    _db.execute('CREATE TABLE IF NOT EXISTS settings('
        'key TEXT PRIMARY KEY, value TEXT NOT NULL)');
  }

  factory Storage.open() {
    final base = Platform.environment['APPDATA'] ?? Directory.current.path;
    final dir = Directory('$base${Platform.pathSeparator}EziBzi')
      ..createSync(recursive: true);
    return Storage(
        sqlite3.open('${dir.path}${Platform.pathSeparator}ezibzi.db'));
  }

  final Database _db;

  List<Template> templates() => [
        for (final r in _db.select(
            'SELECT * FROM templates ORDER BY name COLLATE NOCASE, id'))
          Template(
            id: r['id'] as int,
            name: r['name'] as String,
            category: r['category'] as String,
            content: r['content'] as String,
          )
      ];

  /// Inserts or updates, and returns the template id.
  int save(Template t) {
    final values = [t.name, t.category, t.content];
    if (t.id == null) {
      _db.execute(
          'INSERT INTO templates(name, category, content) VALUES(?, ?, ?)',
          values);
      return _db.lastInsertRowId;
    }
    _db.execute(
        'UPDATE templates SET name = ?, category = ?, content = ? WHERE id = ?',
        [...values, t.id]);
    return t.id!;
  }

  void delete(int id) =>
      _db.execute('DELETE FROM templates WHERE id = ?', [id]);

  String? setting(String key) {
    final rows =
        _db.select('SELECT value FROM settings WHERE key = ?', [key]);
    return rows.isEmpty ? null : rows.first['value'] as String;
  }

  void setSetting(String key, String value) => _db.execute(
      'INSERT OR REPLACE INTO settings(key, value) VALUES(?, ?)',
      [key, value]);
}
