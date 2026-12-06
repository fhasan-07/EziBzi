import 'dart:convert';
import 'dart:io';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import '../app_state.dart';
import '../core/data.dart';
import '../core/engine.dart';
import '../core/export.dart';
import '../core/names.dart';
import '../core/page_setup.dart';
import '../core/storage.dart';
import 'preview.dart';

class GeneratePage extends StatefulWidget {
  const GeneratePage(this.state, {super.key});
  final AppState state;

  @override
  State<GeneratePage> createState() => _GeneratePageState();
}

class _GeneratePageState extends State<GeneratePage> {
  int? templateId;
  String? loadedContent;
  List<Para> paras = [];
  List<String> variables = [];
  /// Manual entries; each maps a placeholder to its input.
  final entries = <Map<String, TextEditingController>>[{}];
  PageSetup setup = const PageSetup();
  String? loadedPage;
  bool combined = false;
  final pattern = TextEditingController();
  bool bulk = false;
  bool docx = true;
  bool pdf = true;
  Sheet? sheet;
  String sheetName = '';
  Map<String, String?> mapping = {};
  bool busy = false;
  bool stop = false;
  int done = 0;
  int total = 0;

  AppState get state => widget.state;

  @override
  void dispose() {
    for (final c in entries.expand((e) => e.values)) {
      c.dispose();
    }
    pattern.dispose();
    super.dispose();
  }

  Template? get _template =>
      state.templates.where((t) => t.id == templateId).firstOrNull;

  /// Reloads placeholders when the selected template is changed or edited.
  void _sync() {
    final template = _template;
    if (template?.page != loadedPage) {
      loadedPage = template?.page;
      setup = PageSetup.fromJson(template?.page ?? '');
    }
    if (template?.content == loadedContent) return;
    loadedContent = template?.content;
    paras = template == null
        ? []
        : parseDelta(jsonDecode(template.content) as List<dynamic>);
    variables = findVariables(paras);
    mapping = autoMap(variables, sheet?.headers ?? []);
  }

  void _select(int? id) => setState(() {
        templateId = id;
        loadedContent = null;
        _clearEntries();
        sheet = null;
        sheetName = '';
        pattern.text = _template?.name ?? '';
      });

  TextEditingController _field(int entry, String variable) =>
      entries[entry].putIfAbsent(variable, TextEditingController.new);

  /// Controllers are disposed after the fields using them are gone.
  void _discard(Iterable<TextEditingController> old) {
    final list = old.toList();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final c in list) {
        c.dispose();
      }
    });
  }

  void _clearEntries() {
    _discard(entries.expand((e) => e.values));
    entries
      ..clear()
      ..add({});
  }

  Future<void> _saveSample() async {
    try {
      final location = await getSaveLocation(
          suggestedName: 'sample.csv',
          acceptedTypeGroups: const [
            XTypeGroup(label: 'CSV', extensions: ['csv'])
          ]);
      if (location == null) return;
      var path = location.path;
      if (!path.toLowerCase().endsWith('.csv')) path = '$path.csv';
      String cell(String s) => '"${s.replaceAll('"', '""')}"';
      // The BOM makes Excel read Bangla correctly.
      await File(path)
          .writeAsString('\uFEFF${variables.map(cell).join(',')}\r\n');
      _message('Sample saved. Fill one row for each document.');
    } catch (e) {
      _message('Could not save the sample: $e');
    }
  }

  void _message(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> _import() async {
    try {
      final file = await openFile(acceptedTypeGroups: const [
        XTypeGroup(label: 'Spreadsheet', extensions: ['xlsx', 'csv'])
      ]);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      final read = file.name.toLowerCase().endsWith('.csv')
          ? readCsv(bytes)
          : readXlsx(bytes);
      setState(() {
        sheet = read;
        sheetName = file.name;
        mapping = autoMap(variables, read.headers);
      });
    } on FormatException catch (e) {
      _message(e.message);
    } catch (e) {
      _message('Could not read the file: $e');
    }
  }

  Future<void> _chooseFolder() async {
    final path = await getDirectoryPath();
    if (path != null) state.setFolder(path);
  }

  Map<String, String> _manualValues(int entry) =>
      {for (final v in variables) v: _field(entry, v).text};

  /// Records to generate, with their label for the results screen.
  List<(String, Map<String, String>)> _records() => bulk
      ? [
          for (final (i, row) in (sheet?.rows ?? []).indexed)
            ('Record ${i + 1}', mappedValues(row, mapping))
        ]
      : [
          for (var i = 0; i < entries.length; i++)
            ('Entry ${i + 1}', _manualValues(i))
        ];

  /// File name placeholders may use template variables or spreadsheet columns.
  Map<String, String> _nameValues(int index, Map<String, String> values) =>
      {if (bulk) ...sheet!.rows[index], ...values};

  Future<bool> _confirm(int ready, int skipped) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Generate $ready document(s)'
              '${combined ? ' in one combined file' : ''}?'),
          content: Text(skipped == 0
              ? 'All records are complete.'
              : '$skipped record(s) have missing values and will be skipped.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Generate')),
          ],
        ),
      ) ??
      false;

  Future<void> _generate() async {
    if (!docx && !pdf) return _message('Choose DOCX, PDF, or both.');
    if (bulk && sheet == null) return _message('Choose a spreadsheet first.');
    final records = _records();
    final ready =
        records.where((r) => missingValues(r.$2).isEmpty).length;
    if (!bulk && records.length == 1 && ready == 0) {
      return _message(
          'Missing values: ${missingValues(records.first.$2).join(', ')}');
    }
    if (ready == 0) {
      return _message(bulk
          ? 'No complete records. Check the column mapping.'
          : 'No entry is complete.');
    }
    if (records.length > 1 &&
        !await _confirm(ready, records.length - ready)) {
      return;
    }
    final folder = state.outputFolder;
    if (folder == null || !Directory(folder).existsSync()) {
      return _message('Choose an output folder.');
    }

    final template = paras;
    final pageSetup = setup;
    final oneFile = combined && records.length > 1;
    final collected = <List<Para>>[];
    var firstName = '';
    final namePattern = pattern.text;
    final wantDocx = docx;
    final wantPdf = pdf;
    final results = <Result>[];
    final exporter = Exporter();
    setState(() {
      busy = true;
      stop = false;
      done = 0;
      total = records.length;
    });
    try {
      for (final (i, (label, values)) in records.indexed) {
        if (stop) break;
        final missing = missingValues(values);
        if (missing.isNotEmpty) {
          results.add(Result(label,
              error: 'Skipped. Missing: ${missing.join(', ')}'));
        } else {
          try {
            final document = fill(template, values);
            final stem = safeStem(namePattern, _nameValues(i, values));
            if (oneFile) {
              if (collected.isEmpty) firstName = stem;
              collected.add(document);
            } else {
              final files = await exporter.export(
                  [document], pageSetup, Directory(folder), stem,
                  docx: wantDocx, pdf: wantPdf);
              results.add(
                  Result(label, files: [for (final f in files) f.path]));
            }
          } catch (e) {
            results.add(Result(label, error: '$e'));
          }
        }
        if (!mounted) return;
        setState(() => done = i + 1);
        await Future<void>.delayed(Duration.zero);
      }
      if (collected.isNotEmpty && !stop) {
        final label = '${collected.length} entries combined';
        try {
          final files = await exporter.export(
              collected, pageSetup, Directory(folder), firstName,
              docx: wantDocx, pdf: wantPdf);
          results.insert(
              0, Result(label, files: [for (final f in files) f.path]));
        } catch (e) {
          results.insert(0, Result(label, error: '$e'));
        }
      }
    } finally {
      await exporter.dispose();
    }
    if (!mounted) return;
    setState(() => busy = false);
    state.finish(results, folder, wasStopped: stop);
  }

  @override
  Widget build(BuildContext context) {
    try {
      _sync();
    } on FormatException catch (e) {
      paras = [];
      variables = [];
      return Center(child: Text(e.message));
    }
    return Padding(
      padding: const EdgeInsets.all(24),
      child: busy ? _progress() : _form(context),
    );
  }

  Widget _progress() => Center(
        child: SizedBox(
          width: 400,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            LinearProgressIndicator(value: total == 0 ? null : done / total),
            const SizedBox(height: 12),
            Text('$done of $total'),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: stop ? null : () => setState(() => stop = true),
              child: const Text('Stop'),
            ),
          ]),
        ),
      );

  Widget _form(BuildContext context) => ListView(children: [
        Text('Generate', style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 16),
        InputDecorator(
          decoration: const InputDecoration(labelText: 'Template'),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<int>(
              isExpanded: true,
              isDense: true,
              value: _template?.id,
              hint: const Text('Select a template'),
              items: [
                for (final t in state.templates)
                  DropdownMenuItem(value: t.id, child: Text(t.name))
              ],
              onChanged: _select,
            ),
          ),
        ),
        if (_template != null) ...[
          const SizedBox(height: 16),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('Manual entry')),
              ButtonSegment(value: true, label: Text('Excel / CSV')),
            ],
            selected: {bulk},
            onSelectionChanged: (s) => setState(() => bulk = s.first),
          ),
          const SizedBox(height: 16),
          ...(bulk ? _bulkInput() : _manualInput()),
          const Divider(height: 32),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('One file per entry')),
              ButtonSegment(value: true, label: Text('One combined file')),
            ],
            selected: {combined},
            onSelectionChanged: (s) => setState(() => combined = s.first),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: pattern,
            decoration: const InputDecoration(
                labelText: 'File name',
                helperText: 'You can use variables, for example {{Name}}'),
          ),
          const SizedBox(height: 12),
          Wrap(spacing: 12, runSpacing: 8, children: [
            FilterChip(
                label: const Text('DOCX'),
                selected: docx,
                onSelected: (v) => setState(() => docx = v)),
            FilterChip(
                label: const Text('PDF'),
                selected: pdf,
                onSelected: (v) => setState(() => pdf = v)),
            OutlinedButton.icon(
              onPressed: _chooseFolder,
              icon: const Icon(Icons.folder_open),
              label: const Text('Output folder'),
            ),
          ]),
          const SizedBox(height: 8),
          Text(state.outputFolder ?? 'No output folder selected.'),
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton(
                onPressed: _generate, child: const Text('Generate')),
          ),
        ],
      ]);

  void _preview(int entry) {
    // Empty fields keep their {{Name}} in the preview.
    final values = {
      for (final e in _manualValues(entry).entries)
        e.key: e.value.trim().isEmpty ? '{{${e.key}}}' : e.value
    };
    showPreview(context, fill(paras, values), setup);
  }

  List<Widget> _manualInput() => [
        if (variables.isEmpty) const Text('This template has no placeholders.'),
        for (var i = 0; i < entries.length; i++)
          Card(
            key: ObjectKey(entries[i]),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(children: [
                Row(children: [
                  Text('Entry ${i + 1}'),
                  const Spacer(),
                  TextButton(
                      onPressed: () => _preview(i),
                      child: const Text('Exact preview')),
                  if (entries.length > 1)
                    IconButton(
                      tooltip: 'Remove entry',
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(
                          () => _discard(entries.removeAt(i).values)),
                    ),
                ]),
                for (final v in variables)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: TextField(
                      controller: _field(i, v),
                      minLines: 1,
                      maxLines: 4,
                      decoration: InputDecoration(labelText: v),
                    ),
                  ),
              ]),
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: variables.isEmpty
                ? null
                : () => setState(() => entries.add({})),
            icon: const Icon(Icons.add),
            label: const Text('Add another entry'),
          ),
        ),
      ];

  Widget _spreadsheetHelp() => Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('How to prepare the spreadsheet'),
            const SizedBox(height: 4),
            Text('• Row 1: column names, ideally: ${variables.join(', ')}\n'
                '• From row 2: one row for each document\n'
                '• .xlsx (first sheet only) or .csv saved as "CSV UTF-8"\n'
                '• No merged cells, title rows or formulas\n'
                '• Format phone and ID numbers as Text to keep leading zeros'),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: variables.isEmpty ? null : _saveSample,
              icon: const Icon(Icons.download),
              label: const Text('Save sample spreadsheet'),
            ),
          ]),
        ),
      );

  List<Widget> _bulkInput() {
    final data = sheet;
    return [
      _spreadsheetHelp(),
      const SizedBox(height: 12),
      Row(children: [
        OutlinedButton.icon(
          onPressed: _import,
          icon: const Icon(Icons.upload_file),
          label: const Text('Choose spreadsheet'),
        ),
        const SizedBox(width: 12),
        Expanded(child: Text(sheetName)),
      ]),
      if (data != null) ...[
        const SizedBox(height: 16),
        const Text('Column for each placeholder'),
        const SizedBox(height: 8),
        for (final v in variables)
          Row(children: [
            SizedBox(width: 220, child: Text(v)),
            Expanded(
              child: DropdownButton<String>(
                isExpanded: true,
                value: mapping[v],
                hint: const Text('Not matched'),
                items: [
                  for (final h in data.headers)
                    DropdownMenuItem(value: h, child: Text(h))
                ],
                onChanged: (h) => setState(() => mapping[v] = h),
              ),
            ),
          ]),
        const SizedBox(height: 16),
        Text('${data.rows.length} record(s), '
            '${_records().where((r) => missingValues(r.$2).isNotEmpty).length}'
            ' incomplete'),
        _table(data),
      ],
    ];
  }

  /// Shows the first 50 records; incomplete ones are marked.
  Widget _table(Sheet data) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          columns: [
            const DataColumn(label: Text('#')),
            const DataColumn(label: Text('Status')),
            for (final h in data.headers) DataColumn(label: Text(h)),
          ],
          rows: [
            for (final (i, row) in data.rows.take(50).indexed)
              DataRow(cells: [
                DataCell(Text('${i + 1}')),
                DataCell(Text(
                    missingValues(mappedValues(row, mapping)).isEmpty
                        ? 'Ready'
                        : 'Missing: '
                            '${missingValues(mappedValues(row, mapping)).join(', ')}')),
                for (final h in data.headers) DataCell(Text(row[h] ?? '')),
              ]),
          ],
        ),
      );
}
