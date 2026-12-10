// Local SQLite storage: templates and preferences only.
import 'dart:io';
import 'package:sqlite3/sqlite3.dart';

class Template {
  Template(
      {this.id,
      this.name = '',
      this.category = '',
      this.content = '',
      this.page = ''});
  final int? id;
  final String name;
  final String category;

  /// Quill Delta as JSON text.
  final String content;

  /// Page setup as JSON text.
  final String page;
}

class Storage {
  Storage(this._db) {
    _db.execute('CREATE TABLE IF NOT EXISTS templates('
        'id INTEGER PRIMARY KEY, name TEXT NOT NULL, '
        'category TEXT NOT NULL, content TEXT NOT NULL)');
    // Added in 1.1: keeps templates saved by version 1.0.
    final columns = _db.select('PRAGMA table_info(templates)');
    if (!columns.any((c) => c['name'] == 'page')) {
      _db.execute(
          "ALTER TABLE templates ADD COLUMN page TEXT NOT NULL DEFAULT ''");
    }
    _db.execute('CREATE TABLE IF NOT EXISTS settings('
        'key TEXT PRIMARY KEY, value TEXT NOT NULL)');
  }

  factory Storage.open() {
    // Windows: %APPDATA%\\EziBzi. Linux: ~/.local/share/EziBzi.
    final env = Platform.environment;
    final home = env['HOME'];
    final base = Platform.isWindows
        ? env['APPDATA']
        : env['XDG_DATA_HOME'] ?? (home == null ? null : '$home/.local/share');
    final dir = Directory('${base ?? Directory.current.path}${Platform.pathSeparator}EziBzi')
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
            page: r['page'] as String,
          )
      ];

  /// Inserts or updates, and returns the template id.
  int save(Template t) {
    final values = [t.name, t.category, t.content, t.page];
    if (t.id == null) {
      _db.execute(
          'INSERT INTO templates(name, category, content, page) '
          'VALUES(?, ?, ?, ?)',
          values);
      return _db.lastInsertRowId;
    }
    _db.execute(
        'UPDATE templates SET name = ?, category = ?, content = ?, page = ? '
        'WHERE id = ?',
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
