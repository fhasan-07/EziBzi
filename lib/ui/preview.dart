// Exact preview: makes the real PDF, reports its page count and opens it.
import 'dart:io';
import 'package:flutter/material.dart';
import '../core/engine.dart';
import '../core/export.dart';
import '../core/page_setup.dart';

Future<void> showPreview(
    BuildContext context, List<Para> paras, PageSetup setup) async {
  final messenger = ScaffoldMessenger.of(context);
  void message(String text) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  message('Preparing the preview...');
  final exporter = Exporter();
  try {
    final dir = Directory(
        '${Directory.systemTemp.path}${Platform.pathSeparator}EziBziPreview');
    await dir.create(recursive: true);
    // Earlier previews may contain personal data, so remove them.
    await for (final old in dir.list()) {
      try {
        await old.delete();
      } on FileSystemException {
        // Still open in a viewer.
      }
    }
    final bytes = await exporter.pdfBytes([paras], setup);
    final file = File('${dir.path}${Platform.pathSeparator}'
        'preview-${DateTime.now().millisecondsSinceEpoch}.pdf');
    await file.writeAsBytes(bytes);
    await openInWindows(file.path);
    message('Preview opened: ${countPdfPages(bytes)} page(s).');
  } catch (e) {
    message('Preview failed: $e');
  } finally {
    await exporter.dispose();
  }
}
