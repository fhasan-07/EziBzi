import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'app_state.dart';
import 'core/storage.dart';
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
        fontFamilyFallback: const ['Nirmala UI'],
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
                    applicationVersion: '1.3.0',
                    applicationLegalese: 'Created by S M Fuad Hasan\n'
                        '© 2026 S M Fuad Hasan. MIT License.',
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
