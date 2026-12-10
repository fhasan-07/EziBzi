import 'dart:io';
import 'package:flutter/material.dart';
import '../app_state.dart';
import '../core/export.dart';
import '../core/windows_tools.dart';

class OutputPage extends StatelessWidget {
  const OutputPage(this.state, {super.key});
  final AppState state;

  String _name(String path) => path.split(Platform.pathSeparator).last;

  Future<void> _open(BuildContext context, String path) async {
    if (File(path).existsSync() || Directory(path).existsSync()) {
      await openPath(path);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('It was moved or deleted.')));
    }
  }

  /// Ways to send the files on: copy them to the clipboard to paste into an
  /// email or a chat, or show them in their folder.
  Future<void> _share(BuildContext context, List<String> paths) async {
    final existing = [for (final p in paths) if (File(p).existsSync()) p];
    if (existing.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('The file was moved or deleted.')));
      return;
    }
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(existing.length == 1
            ? 'Share ${_name(existing.first)}'
            : 'Share ${existing.length} files'),
        children: [
          SimpleDialogOption(
              onPressed: () => Navigator.pop(context, 'copy'),
              child: const ListTile(
                  leading: Icon(Icons.copy_all),
                  title: Text('Copy to clipboard'),
                  subtitle: Text('Then paste (Ctrl+V) into an email, a chat '
                      'or a folder'))),
          SimpleDialogOption(
              onPressed: () => Navigator.pop(context, 'mail'),
              child: const ListTile(
                  leading: Icon(Icons.email_outlined),
                  title: Text('Copy and open the email program'),
                  subtitle: Text('Paste into the new message to attach'))),
          SimpleDialogOption(
              onPressed: () => Navigator.pop(context, 'folder'),
              child: const ListTile(
                  leading: Icon(Icons.folder_open),
                  title: Text('Show in folder'))),
        ],
      ),
    );
    if (choice == null || !context.mounted) return;
    if (choice == 'folder') {
      await showInFolder(existing.first);
      return;
    }
    final copied = await copyFilesToClipboard(existing);
    if (!context.mounted) return;
    if (!copied) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(Platform.isLinux
              ? 'Could not copy. Install xclip (or wl-clipboard on Wayland), '
                  'or use Show in folder.'
              : 'Could not copy. Use Show in folder instead.')));
      return;
    }
    if (choice == 'mail') {
      await openAddress('mailto:?subject=${Uri.encodeComponent('Documents')}');
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Copied. Press Ctrl+V where you want the file(s).')));
  }

  @override
  Widget build(BuildContext context) {
    final allFiles = [
      for (final r in state.results)
        if (r.error == null) ...r.files
    ];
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
          Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton.icon(
              onPressed: () => _open(context, state.resultFolder),
              icon: const Icon(Icons.folder_open),
              label: const Text('Open folder'),
            ),
            OutlinedButton.icon(
              onPressed:
                  allFiles.isEmpty ? null : () => _share(context, allFiles),
              icon: const Icon(Icons.ios_share),
              label: Text('Share all (${allFiles.length})'),
            ),
          ]),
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
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        TextButton(
                          onPressed: () => _open(context, path),
                          child: const Text('Open'),
                        ),
                        IconButton(
                          tooltip: 'Share',
                          onPressed: () => _share(context, [path]),
                          icon: const Icon(Icons.ios_share),
                        ),
                      ]),
                    ),
            ]),
          ),
        ],
      ]),
    );
  }
}
