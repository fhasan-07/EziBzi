import 'package:flutter/material.dart';
import '../app_state.dart';
import '../core/storage.dart';
import 'editor_page.dart';

class TemplatesPage extends StatelessWidget {
  const TemplatesPage(this.state, {super.key});
  final AppState state;

  void _edit(BuildContext context, Template template) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => EditorPage(state, template)));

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
            const Spacer(),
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
                          trailing: IconButton(
                            tooltip: 'Delete',
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () => _delete(context, t),
                          ),
                        ),
                      ),
                  ]),
          ),
        ]),
      );
}
