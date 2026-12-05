import 'dart:io';
import 'package:flutter/material.dart';
import '../app_state.dart';
import '../core/export.dart';

class OutputPage extends StatelessWidget {
  const OutputPage(this.state, {super.key});
  final AppState state;

  String _name(String path) => path.split(Platform.pathSeparator).last;

  Future<void> _open(BuildContext context, String path) async {
    if (File(path).existsSync() || Directory(path).existsSync()) {
      await openInWindows(path);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('It was moved or deleted.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final results = state.results;
    final files = results.fold(0, (n, r) => n + r.files.length);
    final ok = results.where((r) => r.error == null).length;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Output', style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 16),
        if (results.isEmpty)
          const Text('Nothing has been generated yet.')
        else ...[
          Text('$ok succeeded, ${results.length - ok} failed or skipped, '
              '$files file(s) created.'
              '${state.stopped ? ' Stopped before the end.' : ''}'),
          const SizedBox(height: 8),
          SelectableText(state.resultFolder),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => _open(context, state.resultFolder),
            icon: const Icon(Icons.folder_open),
            label: const Text('Open folder'),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ListView(children: [
              for (final r in results)
                if (r.error != null)
                  ListTile(
                    leading: const Icon(Icons.error_outline),
                    title: Text(r.label),
                    subtitle: Text(r.error!),
                  )
                else
                  for (final path in r.files)
                    ListTile(
                      leading: const Icon(Icons.check_circle_outline),
                      title: Text(_name(path)),
                      subtitle: Text(r.label),
                      trailing: TextButton(
                        onPressed: () => _open(context, path),
                        child: const Text('Open'),
                      ),
                    ),
            ]),
          ),
        ],
      ]),
    );
  }
}
