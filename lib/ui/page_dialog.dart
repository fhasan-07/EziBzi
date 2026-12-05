import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import '../core/images.dart';
import '../core/page_setup.dart';

const imageTypes = [
  XTypeGroup(label: 'PNG or JPEG', extensions: ['png', 'jpg', 'jpeg'])
];

/// Page size, margins, paragraph spacing and watermark.
Future<PageSetup?> showPageDialog(BuildContext context, PageSetup current) =>
    showDialog<PageSetup>(
        context: context, builder: (_) => _PageDialog(current));

class _PageDialog extends StatefulWidget {
  const _PageDialog(this.current);
  final PageSetup current;

  @override
  State<_PageDialog> createState() => _PageDialogState();
}

class _PageDialogState extends State<_PageDialog> {
  late var size = widget.current.size;
  late var landscape = widget.current.landscape;
  late var markImage = widget.current.watermarkImage;
  late final markText =
      TextEditingController(text: widget.current.watermarkText);
  late final fields = {
    'Top': TextEditingController(text: '${widget.current.top}'),
    'Bottom': TextEditingController(text: '${widget.current.bottom}'),
    'Left': TextEditingController(text: '${widget.current.left}'),
    'Right': TextEditingController(text: '${widget.current.right}'),
    'Space after paragraph (pt)':
        TextEditingController(text: '${widget.current.spacingAfter}'),
  };
  String error = '';

  @override
  void dispose() {
    markText.dispose();
    for (final c in fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickMark() async {
    final file = await openFile(acceptedTypeGroups: imageTypes);
    if (file == null) return;
    final picture = Picture.fromBytes(await file.readAsBytes());
    if (!mounted) return;
    setState(() {
      if (picture == null) {
        error = 'Choose a PNG or JPEG image.';
      } else {
        markImage = picture.uri;
        error = '';
      }
    });
  }

  void _apply() {
    final v = {
      for (final e in fields.entries)
        e.key: double.tryParse(e.value.text.trim())
    };
    if (v.values.any((n) => n == null || n < 0)) {
      return setState(() => error = 'Enter numbers only.');
    }
    final setup = PageSetup(
      size: size,
      landscape: landscape,
      top: v['Top']!,
      bottom: v['Bottom']!,
      left: v['Left']!,
      right: v['Right']!,
      spacingAfter: v['Space after paragraph (pt)']!,
      watermarkText: markText.text.trim(),
      watermarkImage: markImage,
    );
    if (setup.contentWidth < 72 || setup.contentHeight < 72) {
      return setState(() => error = 'The margins are too large.');
    }
    Navigator.pop(context, setup);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Page setup'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                DropdownButton<String>(
                  value: size,
                  items: [
                    for (final s in pageSizes.keys)
                      DropdownMenuItem(value: s, child: Text(s))
                  ],
                  onChanged: (s) => setState(() => size = s!),
                ),
                const SizedBox(width: 16),
                FilterChip(
                    label: const Text('Landscape'),
                    selected: landscape,
                    onSelected: (v) => setState(() => landscape = v)),
              ]),
              const SizedBox(height: 12),
              const Text('Margins in inches'),
              for (final e in fields.entries)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: TextField(
                      controller: e.value,
                      decoration: InputDecoration(labelText: e.key)),
                ),
              const Divider(height: 32),
              TextField(
                  controller: markText,
                  decoration: const InputDecoration(
                      labelText: 'Watermark text (optional)')),
              const SizedBox(height: 8),
              Wrap(spacing: 8, children: [
                OutlinedButton(
                    onPressed: _pickMark,
                    child: Text(markImage.isEmpty
                        ? 'Watermark image'
                        : 'Change watermark image')),
                if (markImage.isNotEmpty)
                  TextButton(
                      onPressed: () => setState(() => markImage = ''),
                      child: const Text('Remove image')),
              ]),
              if (error.isNotEmpty)
                Text(error,
                    style: TextStyle(
                        color: Theme.of(context).colorScheme.error)),
            ]),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(onPressed: _apply, child: const Text('Apply')),
        ],
      );
}
