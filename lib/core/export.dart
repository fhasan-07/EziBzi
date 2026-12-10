// Writes DOCX and PDF. The PDF is printed by a Chromium-based browser that is
// already installed (Microsoft Edge on Windows; Chrome, Chromium or Edge on
// Linux), which shapes Unicode Bangla correctly and embeds the fonts.
import 'dart:convert';
import 'dart:io';
import 'engine.dart';
import 'names.dart';
import 'page_setup.dart';

class Exporter {
  Directory? _tmp;

  static final _sep = Platform.pathSeparator;

  File _browser() {
    if (Platform.isWindows) {
      for (final key in ['ProgramFiles(x86)', 'ProgramFiles', 'LOCALAPPDATA']) {
        final root = Platform.environment[key];
        if (root == null) continue;
        final exe = File('$root\\Microsoft\\Edge\\Application\\msedge.exe');
        if (exe.existsSync()) return exe;
      }
      throw const FileSystemException(
          'Microsoft Edge was not found, so PDF cannot be created.');
    }
    const names = [
      'google-chrome-stable',
      'google-chrome',
      'chromium',
      'chromium-browser',
      'microsoft-edge-stable',
      'microsoft-edge',
      'brave-browser',
    ];
    final dirs = [
      ...(Platform.environment['PATH'] ?? '').split(':'),
      '/usr/bin',
      '/usr/local/bin',
      '/snap/bin',
    ];
    for (final name in names) {
      for (final dir in dirs) {
        if (dir.isEmpty) continue;
        final exe = File('$dir/$name');
        if (exe.existsSync()) return exe;
      }
    }
    throw const FileSystemException('No browser was found to make the PDF. '
        'Install Chromium or Google Chrome. DOCX files do not need it.');
  }

  /// A new temporary folder. A browser installed as a snap cannot see /tmp or
  /// hidden folders, only the visible folders of the home folder.
  Future<Directory> _newTemp(File browser) async {
    var base = Directory.systemTemp;
    if (Platform.isLinux) {
      var real = browser.path;
      try {
        real = browser.resolveSymbolicLinksSync();
      } on FileSystemException {
        // Keep the plain path.
      }
      final home = Platform.environment['HOME'];
      if (home != null && (real.contains('/snap/') || browser.path.contains('/snap/'))) {
        base = Directory('$home/EziBzi-temp')..createSync(recursive: true);
      }
    }
    return base.createTemp('ezibzi');
  }

  Future<List<int>> pdfBytes(List<List<Para>> docs, PageSetup setup) async {
    final browser = _browser();
    final tmp = _tmp ??= await _newTemp(browser);
    final page = File('${tmp.path}${_sep}page.html');
    final out = File('${tmp.path}${_sep}page.pdf');
    if (await out.exists()) await out.delete();
    await page.writeAsString(buildHtml(docs, setup));
    final process = await Process.start(browser.path, [
      '--headless',
      '--disable-gpu',
      if (Platform.isLinux) '--no-first-run',
      '--no-pdf-header-footer',
      '--user-data-dir=${tmp.path}${_sep}profile',
      '--print-to-pdf=${out.path}',
      page.uri.toString(),
    ]);
    process.stdout.drain<void>();
    process.stderr.drain<void>();
    await process.exitCode.timeout(const Duration(seconds: 300), onTimeout: () {
      process.kill();
      return -1;
    });
    // The browser can finish writing shortly after its first process ends.
    for (var i = 0; i < 50; i++) {
      if (await out.exists() && await out.length() > 0) {
        return out.readAsBytes();
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    throw const FileSystemException('The browser did not create the PDF.');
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
      // The browser may still hold its profile; the system cleans up later.
    }
    _tmp = null;
  }
}

int countPdfPages(List<int> pdf) =>
    RegExp(r'/Type\s*/Page(?![A-Za-z])').allMatches(latin1.decode(pdf)).length;

/// Opens a file or folder with the program the system uses for it.
Future<void> openPath(String path) => Platform.isWindows
    ? Process.start('explorer.exe', [path])
    : Process.start('xdg-open', [path]);
