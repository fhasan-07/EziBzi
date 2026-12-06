import 'dart:io';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import '../app_state.dart';
import '../core/names.dart';
import '../core/storage.dart';
import '../core/template_file.dart';
import 'editor_page.dart';

class TemplatesPage extends StatelessWidget {
  const TemplatesPage(this.state, {super.key});
  final AppState state;

  void _edit(BuildContext context, Template template) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => EditorPage(state, template)));

  static const _types = [
    XTypeGroup(label: 'EziBzi template', extensions: ['ezibzi'])
  ];

  void _message(ScaffoldMessengerState messenger, String text) =>
      messenger.showSnackBar(SnackBar(content: Text(text)));

  Future<void> _export(
      BuildContext context, List<Template> list, String name) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final location = await getSaveLocation(
          suggestedName: '${safeStem(name, {})}.ezibzi',
          acceptedTypeGroups: _types);
      if (location == null) return;
      var path = location.path;
      if (!path.toLowerCase().endsWith('.ezibzi')) path = '$path.ezibzi';
      await File(path).writeAsString(encodeTemplates(list));
      _message(messenger, 'Saved ${list.length} template(s).');
    } catch (e) {
      _message(messenger, 'Could not save the file: $e');
    }
  }

  /// Imported templates are added; existing ones are never replaced.
  Future<void> _import(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final file = await openFile(acceptedTypeGroups: _types);
      if (file == null) return;
      final list = decodeTemplates(await file.readAsBytes());
      for (final t in list) {
        var name = t.name;
        while (state.templates.any((old) => old.name == name)) {
          name = '$name (imported)';
        }
        state.save(Template(
            name: name,
            category: t.category,
            content: t.content,
            page: t.page));
      }
      _message(messenger, 'Imported ${list.length} template(s).');
    } on FormatException catch (e) {
      _message(messenger, e.message);
    } catch (e) {
      _message(messenger, 'Could not import the file: $e');
    }
  }

  Future<void> _delete(BuildContext context, Template t) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete template?'),
        content: Text('"${t.name}" will be removed permanently.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Delete')),
        ],
      ),
    );
    if (yes == true) state.delete(t);
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text('Templates',
                style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(width: 12),
            const Text('by S M Fuad Hasan'),
            const Spacer(),
            TextButton.icon(
              onPressed: () => _import(context),
              icon: const Icon(Icons.upload_file),
              label: const Text('Import'),
            ),
            TextButton.icon(
              onPressed: state.templates.isEmpty
                  ? null
                  : () => _export(context, state.templates, 'EziBzi backup'),
              icon: const Icon(Icons.save_alt),
              label: const Text('Back up all'),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              onPressed: () => _edit(context, Template()),
              icon: const Icon(Icons.add),
              label: const Text('Add Template'),
            ),
          ]),
          const SizedBox(height: 16),
          Expanded(
            child: state.templates.isEmpty
                ? const Center(
                    child: Text('No templates yet. Select "Add Template".'))
                : ListView(children: [
                    for (final t in state.templates)
                      Card(
                        child: ListTile(
                          title: Text(t.name),
                          subtitle:
                              t.category.isEmpty ? null : Text(t.category),
                          onTap: () => _edit(context, t),
                          trailing:
                              Row(mainAxisSize: MainAxisSize.min, children: [
                            IconButton(
                              tooltip: 'Save to file (to share)',
                              icon: const Icon(Icons.save_alt),
                              onPressed: () => _export(context, [t], t.name),
                            ),
                            IconButton(
                              tooltip: 'Delete',
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () => _delete(context, t),
                            ),
                          ]),
                        ),
                      ),
                  ]),
          ),
        ]),
      );
}
