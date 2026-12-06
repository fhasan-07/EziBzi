// Writes DOCX and PDF. PDF uses the Microsoft Edge installed with Windows,
// which shapes Unicode Bangla correctly and embeds the fonts.
import 'dart:convert';
import 'dart:io';
import 'engine.dart';
import 'names.dart';
import 'page_setup.dart';

class Exporter {
  Directory? _tmp;

  File _edge() {
    for (final key in ['ProgramFiles(x86)', 'ProgramFiles', 'LOCALAPPDATA']) {
      final root = Platform.environment[key];
      final exe = File('$root\\Microsoft\\Edge\\Application\\msedge.exe');
      if (root != null && exe.existsSync()) return exe;
    }
    throw const FileSystemException(
        'Microsoft Edge was not found, so PDF cannot be created.');
  }

  Future<List<int>> pdfBytes(List<List<Para>> docs, PageSetup setup) async {
    final edge = _edge();
    final tmp = _tmp ??= await Directory.systemTemp.createTemp('ezibzi');
    final page = File('${tmp.path}\\page.html');
    final out = File('${tmp.path}\\page.pdf');
    if (await out.exists()) await out.delete();
    await page.writeAsString(buildHtml(docs, setup));
    final process = await Process.start(edge.path, [
      '--headless',
      '--disable-gpu',
      '--no-pdf-header-footer',
      '--user-data-dir=${tmp.path}\\profile',
      '--print-to-pdf=${out.path}',
      page.uri.toString(),
    ]);
    process.stdout.drain<void>();
    process.stderr.drain<void>();
    await process.exitCode.timeout(const Duration(seconds: 300), onTimeout: () {
      process.kill();
      return -1;
    });
    // Edge can finish writing shortly after its first process ends.
    for (var i = 0; i < 50; i++) {
      if (await out.exists() && await out.length() > 0) {
        return out.readAsBytes();
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    throw const FileSystemException('Microsoft Edge did not create the PDF.');
  }

  /// Writes one file per chosen format, containing every document in [docs].
  /// On failure, nothing is left.
  Future<List<File>> export(
      List<List<Para>> docs, PageSetup setup, Directory dir, String stem,
      {required bool docx, required bool pdf}) async {
    final files =
        reserveFiles(dir, stem, [if (docx) 'docx', if (pdf) 'pdf']);
    try {
      for (final file in files) {
        await file.writeAsBytes(file.path.endsWith('.pdf')
            ? await pdfBytes(docs, setup)
            : buildDocx(docs, setup));
      }
      return files;
    } catch (_) {
      for (final file in files) {
        if (file.existsSync()) file.deleteSync();
      }
      rethrow;
    }
  }

  Future<void> dispose() async {
    try {
      await _tmp?.delete(recursive: true);
    } on FileSystemException {
      // Edge may still hold its profile; Windows cleans the temp folder later.
    }
    _tmp = null;
  }
}

int countPdfPages(List<int> pdf) =>
    RegExp(r'/Type\s*/Page(?![A-Za-z])').allMatches(latin1.decode(pdf)).length;

/// Opens a file or folder with Windows Explorer.
Future<void> openInWindows(String path) => Process.start('explorer.exe', [path]);
