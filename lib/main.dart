import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'app_state.dart';
import 'core/storage.dart';
import 'core/windows_tools.dart';
import 'ui/generate_page.dart';
import 'ui/output_page.dart';
import 'ui/templates_page.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  Widget app;
  try {
    app = EziBziApp(AppState(Storage.open()));
  } catch (e) {
    app = MaterialApp(
        home: Scaffold(
            body: Center(child: Text('EziBzi could not start:\n$e'))));
  }
  runApp(app);
}

class EziBziApp extends StatelessWidget {
  const EziBziApp(this.state, {super.key});
  final AppState state;

  ThemeData _theme(Brightness brightness) => ThemeData(
        colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF176B5B), brightness: brightness),
        fontFamilyFallback: const ['Nirmala UI', 'Noto Sans Bengali', 'Lohit Bengali'],
        inputDecorationTheme:
            const InputDecorationTheme(border: OutlineInputBorder()),
      );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: state,
        builder: (context, _) => MaterialApp(
          title: 'EziBzi',
          debugShowCheckedModeBanner: false,
          theme: _theme(Brightness.light),
          darkTheme: _theme(Brightness.dark),
          themeMode: state.dark ? ThemeMode.dark : ThemeMode.light,
          localizationsDelegates:
              FlutterQuillLocalizations.localizationsDelegates,
          supportedLocales: FlutterQuillLocalizations.supportedLocales,
          home: Home(state),
        ),
      );
}

class Home extends StatelessWidget {
  const Home(this.state, {super.key});
  final AppState state;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: state,
        builder: (context, _) => Scaffold(
          body: Row(children: [
            NavigationRail(
              selectedIndex: state.page,
              onDestinationSelected: state.show,
              labelType: NavigationRailLabelType.all,
              leading: Padding(
                padding: const EdgeInsets.only(top: 12, bottom: 8),
                child: Image.asset('assets/app_logo.png',
                    width: 56,
                    height: 56,
                    semanticLabel: 'EziBzi',
                    errorBuilder: (context, error, stack) =>
                        const SizedBox(width: 56, height: 56)),
              ),
              trailing: Column(mainAxisSize: MainAxisSize.min, children: [
                IconButton(
                  tooltip: 'Light / dark theme',
                  icon: Icon(state.dark ? Icons.light_mode : Icons.dark_mode),
                  onPressed: state.toggleTheme,
                ),
                IconButton(
                  tooltip: 'About',
                  icon: const Icon(Icons.info_outline),
                  onPressed: () => showAboutDialog(
                    context: context,
                    applicationName: 'EziBzi',
                    applicationVersion: appVersion,
                    applicationIcon: Image.asset('assets/app_logo.png',
                        width: 56,
                        height: 56,
                        errorBuilder: (context, error, stack) =>
                            const SizedBox(width: 56, height: 56)),
                    applicationLegalese: 'Created by S M Fuad Hasan\n'
                        '© 2026 S M Fuad Hasan. MIT License.',
                    children: const [
                      SizedBox(height: 16),
                      UpdateCheck(),
                    ],
                  ),
                ),
              ]),
              destinations: const [
                NavigationRailDestination(
                    icon: Icon(Icons.description_outlined),
                    label: Text('Templates')),
                NavigationRailDestination(
                    icon: Icon(Icons.play_arrow_outlined),
                    label: Text('Generate')),
                NavigationRailDestination(
                    icon: Icon(Icons.folder_outlined), label: Text('Output')),
              ],
            ),
            const VerticalDivider(width: 1),
            Expanded(
              child: IndexedStack(index: state.page, children: [
                TemplatesPage(state),
                GeneratePage(state),
                OutputPage(state),
              ]),
            ),
          ]),
        ),
      );
}


/// The version of this program. Keep it the same as in pubspec.yaml.
const appVersion = '1.6.1';

/// "Check for updates" in the About window. It asks GitHub for the newest
/// release and offers the download page; nothing is installed by itself.
class UpdateCheck extends StatefulWidget {
  const UpdateCheck({super.key});

  @override
  State<UpdateCheck> createState() => _UpdateCheckState();
}

class _UpdateCheckState extends State<UpdateCheck> {
  bool busy = false;
  String? message;
  String? url;

  Future<void> _check() async {
    setState(() {
      busy = true;
      message = null;
      url = null;
    });
    final release = await latestRelease();
    if (!mounted) return;
    setState(() {
      busy = false;
      if (release == null) {
        message =
            'Could not check. Connect to the internet and try again.'
            '${lastCheckError.isEmpty ? '' : ' ($lastCheckError)'}';
      } else if (isNewer(release.version, appVersion)) {
        message = 'Version ${release.version} is available.';
        url = release.url;
      } else {
        message = 'You have the latest version ($appVersion).';
      }
    });
  }

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        OutlinedButton.icon(
            onPressed: busy ? null : _check,
            icon: const Icon(Icons.system_update_alt, size: 18),
            label: const Text('Check for updates')),
        if (busy)
          const Padding(
              padding: EdgeInsets.only(top: 8),
              child: LinearProgressIndicator()),
        if (message != null)
          Padding(padding: const EdgeInsets.only(top: 8), child: Text(message!)),
        if (url != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: FilledButton(
                onPressed: () => openAddress(url!),
                child: const Text('Open the download page')),
          ),
      ]);
}
