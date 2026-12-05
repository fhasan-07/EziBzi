import 'dart:convert';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import '../app_state.dart';
import '../core/docx_import.dart';
import '../core/engine.dart';
import '../core/images.dart';
import '../core/page_setup.dart';
import '../core/storage.dart';
import 'image_embed.dart';
import 'page_dialog.dart';

// Pasting from Word brings in broken links and styles, so paste is plain text.
// "Import Word file" keeps formatting and images.
final _editorConfig = QuillControllerConfig(
    clipboardConfig: QuillClipboardConfig(enableExternalRichPaste: false));

class EditorPage extends StatefulWidget {
  const EditorPage(this.state, this.template, {super.key});
  final AppState state;
  final Template template;

  @override
  State<EditorPage> createState() => _EditorPageState();
}

class _EditorPageState extends State<EditorPage> {
  late final name = TextEditingController(text: widget.template.name);
  late final category = TextEditingController(text: widget.template.category);
  late final QuillController editor = widget.template.content.isEmpty
      ? QuillController.basic(config: _editorConfig)
      : QuillController(
          document: Document.fromJson(jsonDecode(widget.template.content)),
          selection: const TextSelection.collapsed(offset: 0),
          config: _editorConfig,
        );
  late PageSetup page = PageSetup.fromJson(widget.template.page);
  late final String original = _snapshot();

  String _content() => jsonEncode(editor.document.toDelta().toJson());
  String _snapshot() =>
      jsonEncode([name.text, category.text, _content(), page.toJson()]);

  @override
  void initState() {
    super.initState();
    original; // remember the starting state before any editing
  }

  @override
  void dispose() {
    name.dispose();
    category.dispose();
    editor.dispose();
    super.dispose();
  }

  void _message(String text) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(text)));

  void _save() {
    if (name.text.trim().isEmpty) return _message('Enter a template name.');
    try {
      parseDelta(editor.document.toDelta().toJson());
      widget.state.save(Template(
        id: widget.template.id,
        name: name.text.trim(),
        category: category.text.trim(),
        content: _content(),
        page: page.toJson(),
      ));
      Navigator.pop(context);
    } on FormatException catch (e) {
      _message(e.message);
    } catch (e) {
      _message('Could not save: $e');
    }
  }

  Future<void> _back() async {
    if (_snapshot() != original) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Discard changes?'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Keep editing')),
            FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Discard')),
          ],
        ),
      );
      if (discard != true) return;
    }
    if (mounted) Navigator.pop(context);
  }

  Future<void> _pageSetup() async {
    final result = await showPageDialog(context, page);
    if (result != null && mounted) setState(() => page = result);
  }

  Future<void> _insertImage() async {
    final file = await openFile(acceptedTypeGroups: imageTypes);
    if (file == null) return;
    final picture = Picture.fromBytes(await file.readAsBytes());
    if (!mounted) return;
    if (picture == null) return _message('Choose a PNG or JPEG image.');
    if (picture.bytes.length > 3 * 1024 * 1024) {
      return _message('The image is larger than 3 MB. Please make it smaller.');
    }
    final selection = editor.selection;
    final start = selection.isValid ? selection.start : 0;
    editor.replaceText(
        start,
        selection.isValid ? selection.end - start : 0,
        BlockEmbed.image(
            picture.fitted(page.contentWidth.clamp(72, 300), 500).uri),
        TextSelection.collapsed(offset: start + 1));
  }

  Future<void> _importWord() async {
    try {
      final file = await openFile(acceptedTypeGroups: const [
        XTypeGroup(label: 'Word document', extensions: ['docx'])
      ]);
      if (file == null) return;
      final result = importDocx(await file.readAsBytes());
      if (!mounted) return;
      final replace = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Import Word file'),
          content: SizedBox(
            width: 420,
            child: Text([
              'This replaces the text in the editor.',
              ...result.warnings,
            ].join('\n\n')),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Import')),
          ],
        ),
      );
      if (replace != true || !mounted) return;
      final document = Document.fromJson(result.ops);
      setState(() {
        editor.document = document;
        page = result.setup;
        if (name.text.trim().isEmpty) {
          name.text = file.name.replaceAll(
              RegExp(r'\.docx$', caseSensitive: false), '');
        }
      });
    } on FormatException catch (e) {
      _message(e.message);
    } catch (e) {
      _message('Could not import the file: $e');
    }
  }

  List<String> _variables() {
    try {
      return findVariables(parseDelta(editor.document.toDelta().toJson()));
    } on FormatException {
      return [];
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop) _back();
        },
        child: Scaffold(
          appBar: AppBar(
            leading: BackButton(onPressed: _back),
            title: Text(
                widget.template.id == null ? 'Add Template' : 'Edit Template'),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 16),
                child:
                    FilledButton(onPressed: _save, child: const Text('Save')),
              ),
            ],
          ),
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(children: [
              Row(children: [
                Expanded(
                    flex: 2,
                    child: TextField(
                        controller: name,
                        decoration: const InputDecoration(
                            labelText: 'Template name'))),
                const SizedBox(width: 12),
                Expanded(
                    child: TextField(
                        controller: category,
                        decoration: const InputDecoration(
                            labelText: 'Category (optional)'))),
              ]),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: Wrap(spacing: 8, runSpacing: 8, children: [
                  OutlinedButton.icon(
                      onPressed: _importWord,
                      icon: const Icon(Icons.upload_file),
                      label: const Text('Import Word file')),
                  OutlinedButton.icon(
                      onPressed: _insertImage,
                      icon: const Icon(Icons.image_outlined),
                      label: const Text('Insert image')),
                  OutlinedButton.icon(
                      onPressed: _pageSetup,
                      icon: const Icon(Icons.crop_portrait),
                      label: Text('Page setup (${page.size})')),
                ]),
              ),
              const SizedBox(height: 8),
              QuillSimpleToolbar(
                controller: editor,
                config: QuillSimpleToolbarConfig(
                  showAlignmentButtons: true,
                  showLineHeightButton: true,
                  showHeaderStyle: false,
                  showListCheck: false,
                  showCodeBlock: false,
                  showInlineCode: false,
                  showQuote: false,
                  showLink: false,
                  showSearchButton: false,
                  showSubscript: false,
                  showSuperscript: false,
                  showBackgroundColorButton: false,
                  buttonOptions: QuillSimpleToolbarButtonOptions(
                    fontFamily: QuillToolbarFontFamilyButtonOptions(
                      items: {for (final f in documentFonts) f: f},
                    ),
                    fontSize: QuillToolbarFontSizeButtonOptions(
                      items: {
                        for (final s in [
                          9, 10, 11, 12, 14, 16, 18, 20, 24, 28, 36 //
                        ])
                          '$s': '$s'
                      },
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                      border: Border.all(
                          color: Theme.of(context).dividerColor)),
                  child: QuillEditor.basic(
                    controller: editor,
                    config: QuillEditorConfig(
                      embedBuilders: [ImageEmbed()],
                      padding: const EdgeInsets.all(16),
                      placeholder: 'Type here. Use {{Name}} for variables.',
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: ListenableBuilder(
                  listenable: editor,
                  builder: (context, _) {
                    final found = _variables();
                    return Text(found.isEmpty
                        ? 'No placeholders yet.'
                        : 'Placeholders: ${found.join(', ')}');
                  },
                ),
              ),
            ]),
          ),
        ),
      );
}
