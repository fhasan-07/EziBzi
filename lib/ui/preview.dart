import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import '../core/engine.dart';
import 'image_embed.dart';

/// Approximate preview. Page breaks and exact spacing differ in the output.
Future<void> showPreview(BuildContext context, List<Para> paras) async {
  final controller = QuillController(
    document: Document.fromJson(toDelta(paras)),
    selection: const TextSelection.collapsed(offset: 0),
    readOnly: true,
  );
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Preview (approximate)'),
      content: SizedBox(
        width: 700,
        height: 500,
        child: QuillEditor.basic(
          controller: controller,
          config: QuillEditorConfig(
              showCursor: false, embedBuilders: [ImageEmbed()]),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close')),
      ],
    ),
  );
  // Disposed after the closing animation has finished using it.
  Future<void>.delayed(const Duration(seconds: 1), controller.dispose);
}
