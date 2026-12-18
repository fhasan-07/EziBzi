// Small helpers that use what the system already has, so that no extra package
// is needed. Windows: PowerShell, Explorer, the web browser. Linux: xdg-open
// and, for the clipboard, xclip (X11) or wl-clipboard (Wayland) if installed.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

String _quote(String text) => "'${text.replaceAll("'", "''")}'";

Future<ProcessResult> _powershell(String script) => Process.run(
    'powershell', ['-NoProfile', '-Sta', '-Command', script]);

/// The picture on the clipboard (copied from Word, a browser, the Snipping
/// Tool...) or the first picture file copied in Explorer. Null if there is none.
Future<Uint8List?> clipboardImage() async {
  if (Platform.isLinux) return _linuxClipboardImage();
  if (!Platform.isWindows) return null;
  final out = File('${Directory.systemTemp.path}\\ezibzi_clip_'
      '${DateTime.now().microsecondsSinceEpoch}.bin');
  try {
    final result = await _powershell(
        'Add-Type -AssemblyName System.Windows.Forms; '
        'Add-Type -AssemblyName System.Drawing; '
        r'$i = [System.Windows.Forms.Clipboard]::GetImage(); '
        r'if ($i -ne $null) { '
        '\$i.Save(${_quote(out.path)}, [System.Drawing.Imaging.ImageFormat]::Png); '
        'exit 0 }; '
        r'foreach ($p in [System.Windows.Forms.Clipboard]::GetFileDropList()) { '
        r"if ($p -match '\.(png|jpe?g)$') { "
        'Copy-Item -LiteralPath \$p -Destination ${_quote(out.path)}; exit 0 } }; '
        'exit 3');
    if (result.exitCode != 0 || !await out.exists()) return null;
    return await out.readAsBytes();
  } catch (_) {
    return null;
  } finally {
    try {
      if (await out.exists()) await out.delete();
    } catch (_) {}
  }
}

/// Puts files on the clipboard so that they can be pasted (Ctrl+V) into an
/// email, a chat or a folder.
Future<bool> copyFilesToClipboard(List<String> paths) async {
  if (paths.isEmpty) return false;
  if (Platform.isLinux) return _linuxCopyFiles(paths);
  if (!Platform.isWindows) return false;
  try {
    final result = await _powershell(
        'Set-Clipboard -LiteralPath ${paths.map(_quote).join(',')}');
    return result.exitCode == 0;
  } catch (_) {
    return false;
  }
}

/// Shows a file selected in its folder.
Future<void> showInFolder(String path) {
  if (Platform.isWindows) {
    return Process.start('explorer.exe', ['/select,$path']);
  }
  // Linux file managers have no common "select this file" command, so the
  // folder that holds the file is opened.
  return Process.start('xdg-open', [File(path).parent.path]);
}

/// Opens a web address or a mailto: address with the default program.
Future<void> openAddress(String address) => Platform.isWindows
    ? Process.start('rundll32', ['url.dll,FileProtocolHandler', address])
    : Process.start('xdg-open', [address]);

bool get _wayland => (Platform.environment['WAYLAND_DISPLAY'] ?? '').isNotEmpty;

Future<Uint8List?> _linuxClipboardImage() async {
  final tools = [
    if (_wayland) ['wl-paste', '--type', 'image/png'],
    ['xclip', '-selection', 'clipboard', '-t', 'image/png', '-o'],
    if (!_wayland) ['wl-paste', '--type', 'image/png'],
  ];
  for (final tool in tools) {
    try {
      final result =
          await Process.run(tool.first, tool.sublist(1), stdoutEncoding: null);
      final data = result.stdout;
      if (result.exitCode == 0 && data is List<int> && data.isNotEmpty) {
        return Uint8List.fromList(data);
      }
    } catch (_) {
      // That program is not installed; try the next one.
    }
  }
  return null;
}

/// Puts files on the clipboard in the form that Nautilus, Nemo, Thunar and
/// other file managers paste.
Future<bool> _linuxCopyFiles(List<String> paths) async {
  final text =
      'copy\n${[for (final p in paths) Uri.file(p).toString()].join('\n')}';
  final tools = [
    if (_wayland) ['wl-copy', '--type', 'x-special/gnome-copied-files'],
    ['xclip', '-selection', 'clipboard', '-t', 'x-special/gnome-copied-files', '-i'],
    if (!_wayland) ['wl-copy', '--type', 'x-special/gnome-copied-files'],
  ];
  for (final tool in tools) {
    try {
      final process = await Process.start(tool.first, tool.sublist(1));
      process.stdout.drain<void>();
      process.stderr.drain<void>();
      process.stdin.write(text);
      await process.stdin.close();
      // These programs keep running in the background to hold the clipboard.
      final code = await process.exitCode
          .timeout(const Duration(seconds: 5), onTimeout: () => 0);
      if (code == 0) return true;
    } catch (_) {
      // That program is not installed; try the next one.
    }
  }
  return false;
}

/// Where the releases are published.
const releasesPage = 'https://github.com/fhasan-07/EziBzi/releases';
const releaseApi =
    'https://api.github.com/repos/fhasan-07/EziBzi/releases/latest';

class Release {
  Release(this.version, this.url);
  final String version;
  final String url;
}

/// Why the last update check failed (empty when it did not fail).
String lastCheckError = '';

/// The newest published version, or null when it cannot be reached.
///
/// It first reads where github.com/.../releases/latest points to. That is a
/// normal web page and has no request limit. If that fails, the GitHub API is
/// tried (it allows only 60 requests an hour for each internet address, which
/// shared connections can use up).
Future<Release?> latestRelease() async {
  lastCheckError = '';
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    try {
      final request = await client.getUrl(Uri.parse('$releasesPage/latest'));
      request.followRedirects = false;
      request.headers.set('User-Agent', 'EziBzi');
      final response =
          await request.close().timeout(const Duration(seconds: 15));
      await response.drain<void>();
      final location = response.headers.value('location') ?? '';
      final match = RegExp(r'/tag/([^/?#]+)').firstMatch(location);
      if (response.statusCode >= 300 &&
          response.statusCode < 400 &&
          match != null) {
        final tag = Uri.decodeComponent(match.group(1)!);
        return Release(tag.replaceFirst(RegExp('^[vV]'), ''),
            '$releasesPage/tag/${match.group(1)}');
      }
      lastCheckError = 'web page: HTTP ${response.statusCode}';
    } catch (e) {
      lastCheckError = 'web page: ${e.runtimeType}';
    }
    try {
      final request = await client.getUrl(Uri.parse(releaseApi));
      request.headers.set('User-Agent', 'EziBzi');
      request.headers.set('Accept', 'application/vnd.github+json');
      final response =
          await request.close().timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        await response.drain<void>();
        lastCheckError += '; API: HTTP ${response.statusCode}';
        return null;
      }
      final body = await response.transform(utf8.decoder).join();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final tag =
          (json['tag_name'] as String? ?? '').replaceFirst(RegExp('^[vV]'), '');
      final url = json['html_url'] as String? ?? releasesPage;
      if (tag.isEmpty) return null;
      lastCheckError = '';
      return Release(tag, url);
    } catch (e) {
      lastCheckError += '; API: ${e.runtimeType}';
      return null;
    }
  } finally {
    client.close(force: true);
  }
}

/// True when version [a] is newer than version [b] (such as 1.5.0 and 1.4.0).
bool isNewer(String a, String b) {
  List<int> parts(String v) => [
        for (final p in v.split('.')) int.tryParse(p.replaceAll(RegExp('[^0-9]'), '')) ?? 0
      ];
  final x = parts(a), y = parts(b);
  for (var i = 0; i < 3; i++) {
    final p = i < x.length ? x[i] : 0, q = i < y.length ? y[i] : 0;
    if (p != q) return p > q;
  }
  return false;
}
