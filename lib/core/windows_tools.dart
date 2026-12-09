// Small helpers that use what Windows already has (PowerShell, Explorer, the
// web browser), so that no extra package is needed.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

String _quote(String text) => "'${text.replaceAll("'", "''")}'";

Future<ProcessResult> _powershell(String script) => Process.run(
    'powershell', ['-NoProfile', '-Sta', '-Command', script]);

/// The picture on the clipboard (copied from Word, a browser, the Snipping
/// Tool...) or the first picture file copied in Explorer. Null if there is none.
Future<Uint8List?> clipboardImage() async {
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
  if (!Platform.isWindows || paths.isEmpty) return false;
  try {
    final result = await _powershell(
        'Set-Clipboard -LiteralPath ${paths.map(_quote).join(',')}');
    return result.exitCode == 0;
  } catch (_) {
    return false;
  }
}

/// Shows a file selected in its folder.
Future<void> showInFolder(String path) =>
    Process.start('explorer.exe', ['/select,$path']);

/// Opens a web address or a mailto: address with the default program.
Future<void> openAddress(String address) =>
    Process.start('rundll32', ['url.dll,FileProtocolHandler', address]);

/// Where the releases are published.
const releaseApi =
    'https://api.github.com/repos/fhasan-07/ezibzi/releases/latest';

class Release {
  Release(this.version, this.url);
  final String version;
  final String url;
}

/// The newest published version, or null when it cannot be reached.
Future<Release?> latestRelease() async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    final request = await client.getUrl(Uri.parse(releaseApi));
    request.headers.set('User-Agent', 'EziBzi');
    request.headers.set('Accept', 'application/vnd.github+json');
    final response = await request.close().timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) return null;
    final body = await response.transform(utf8.decoder).join();
    final json = jsonDecode(body) as Map<String, dynamic>;
    final tag = (json['tag_name'] as String? ?? '').replaceFirst(RegExp('^[vV]'), '');
    final url = json['html_url'] as String? ??
        'https://github.com/fhasan-07/ezibzi/releases';
    if (tag.isEmpty) return null;
    return Release(tag, url);
  } catch (_) {
    return null;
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
