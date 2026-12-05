import 'package:flutter/material.dart';
import 'core/storage.dart';

class Result {
  Result(this.label, {this.files = const [], this.error});
  final String label;
  final List<String> files;
  final String? error;
}

class AppState extends ChangeNotifier {
  AppState(this.storage)
      : templates = storage.templates(),
        dark = storage.setting('theme') == 'dark',
        outputFolder = storage.setting('folder');

  final Storage storage;
  List<Template> templates;
  bool dark;
  String? outputFolder;
  int page = 0;
  List<Result> results = [];
  String resultFolder = '';
  bool stopped = false;

  void show(int index) {
    page = index;
    notifyListeners();
  }

  void toggleTheme() {
    dark = !dark;
    storage.setSetting('theme', dark ? 'dark' : 'light');
    notifyListeners();
  }

  void setFolder(String path) {
    outputFolder = path;
    storage.setSetting('folder', path);
    notifyListeners();
  }

  void save(Template t) {
    storage.save(t);
    templates = storage.templates();
    notifyListeners();
  }

  void delete(Template t) {
    storage.delete(t.id!);
    templates = storage.templates();
    notifyListeners();
  }

  void finish(List<Result> list, String folder, {bool wasStopped = false}) {
    results = list;
    resultFolder = folder;
    stopped = wasStopped;
    show(2);
  }
}
