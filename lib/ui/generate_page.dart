import 'dart:convert';
import 'dart:io';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import '../app_state.dart';
import '../core/data.dart';
import '../core/engine.dart';
import '../core/export.dart';
import '../core/names.dart';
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
  final fields = <String, TextEditingController>{};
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
    for (final c in fields.values) {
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
    if (template?.content == loadedContent) return;
    loadedContent = template?.content;
    paras = template == null
        ? []
        : parseDelta(jsonDecode(template.content) as List<dynamic>);
    variables = findVariables(paras);
    for (final v in variables) {
      fields.putIfAbsent(v, TextEditingController.new);
    }
    mapping = autoMap(variables, sheet?.headers ?? []);
  }

  void _select(int? id) => setState(() {
        templateId = id;
        loadedContent = null;
        for (final c in fields.values) {
          c.clear();
        }
        sheet = null;
        sheetName = '';
        pattern.text = _template?.name ?? '';
      });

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

  Map<String, String> _manualValues() =>
      {for (final v in variables) v: fields[v]!.text};

  /// Records to generate, with their label for the results screen.
  List<(String, Map<String, String>)> _records() => bulk
      ? [
          for (final (i, row) in (sheet?.rows ?? []).indexed)
            ('Record ${i + 1}', mappedValues(row, mapping))
        ]
      : [('Document', _manualValues())];

  /// File name placeholders may use template variables or spreadsheet columns.
  Map<String, String> _nameValues(int index, Map<String, String> values) =>
      {if (bulk) ...sheet!.rows[index], ...values};

  Future<bool> _confirm(int ready, int skipped) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Generate $ready document(s)?'),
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
    if (!bulk && ready == 0) {
      return _message(
          'Missing values: ${missingValues(records.first.$2).join(', ')}');
    }
    if (ready == 0) {
      return _message('No complete records. Check the column mapping.');
    }
    if (bulk && !await _confirm(ready, records.length - ready)) return;
    final folder = state.outputFolder;
    if (folder == null || !Directory(folder).existsSync()) {
      return _message('Choose an output folder.');
    }

    final template = paras;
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
            final files = await exporter.export(
              fill(template, values),
              Directory(folder),
              safeStem(namePattern, _nameValues(i, values)),
              docx: wantDocx,
              pdf: wantPdf,
            );
            results.add(
                Result(label, files: [for (final f in files) f.path]));
          } catch (e) {
            results.add(Result(label, error: '$e'));
          }
        }
        if (!mounted) return;
        setState(() => done = i + 1);
        await Future<void>.delayed(Duration.zero);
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

  List<Widget> _manualInput() => [
        if (variables.isEmpty) const Text('This template has no placeholders.'),
        for (final v in variables)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: TextField(
              controller: fields[v],
              minLines: 1,
              maxLines: 4,
              decoration: InputDecoration(labelText: v),
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton(
            onPressed: () {
              // Empty fields keep their {{Name}} in the preview.
              final values = {
                for (final e in _manualValues().entries)
                  e.key: e.value.trim().isEmpty ? '{{${e.key}}}' : e.value
              };
              showPreview(context, fill(paras, values));
            },
            child: const Text('Preview'),
          ),
        ),
      ];

  List<Widget> _bulkInput() {
    final data = sheet;
    return [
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
