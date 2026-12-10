import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import '../app_state.dart';
import '../core/docx_import.dart';
import '../core/engine.dart';
import '../core/images.dart';
import '../core/page_setup.dart';
import '../core/storage.dart';
import '../core/windows_tools.dart';
import 'image_embed.dart';
import 'pad_designer.dart';
import 'page_dialog.dart';
import 'preview.dart';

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
  /// 0 fits the page to the window; other values are a multiple of actual size.
  double zoom = 0;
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
    _putImage(await file.readAsBytes());
  }

  /// Pastes the picture that is on the clipboard, for example one copied from
  /// a Word document, a web page or the Snipping Tool.
  Future<void> _pasteImage() async {
    final bytes = await clipboardImage();
    if (!mounted) return;
    if (bytes == null) {
      return _message('There is no picture on the clipboard. Copy a picture '
          'first, then press Paste image.'
          '${Platform.isLinux ? ' On Linux this needs xclip or wl-clipboard.' : ''}');
    }
    _putImage(bytes);
  }

  void _putImage(Uint8List bytes) {
    final picture = Picture.fromBytes(bytes);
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
        // Keep the pad that was already designed.
        page = result.setup.copyWith(elements: page.elements);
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

  Future<void> _designPad({int? select}) async {
    // A read-only copy of the text, drawn under the pad while it is designed.
    final copy = QuillController(
        document: Document.fromJson(jsonDecode(_content()) as List),
        selection: const TextSelection.collapsed(offset: 0));
    try {
      final result = await Navigator.of(context).push(
          MaterialPageRoute<PageSetup>(
              builder: (_) => PadDesigner(page,
                  select: select, textUnder: (s) => _textUnder(copy, s))));
      if (result != null && mounted) setState(() => page = result);
    } finally {
      copy.dispose();
    }
  }

  Widget _textUnder(QuillController controller, PageSetup s) => OverflowBox(
        alignment: Alignment.topLeft,
        minHeight: 0,
        maxHeight: double.infinity,
        child: QuillEditor.basic(
          controller: controller,
          config: QuillEditorConfig(
            scrollable: false,
            embedBuilders: [
              ImageEmbed(onFloat: (a, b, c) {}, maxWidth: s.contentWidth)
            ],
            customStyles: _styles(),
            padding: EdgeInsets.fromLTRB(
                s.left * 72, s.top * 72, s.right * 72, s.bottom * 72),
          ),
        ),
      );

  /// Turns a picture in the text into a free picture: in front of the text,
  /// behind it, or with the text flowing around it. It is then moved and
  /// resized in the pad designer.
  void _floatImage(String uri, int offset, String wrap) {
    final picture = Picture.fromUri(uri);
    if (picture == null) return;
    editor.replaceText(
        offset, 1, '', TextSelection.collapsed(offset: offset));
    final e = PageElement(
        isImage: true,
        data: uri,
        width: picture.width.clamp(30.0, page.pageWidth - 40).toDouble(),
        behind: wrap == 'behind',
        square: wrap == 'square',
        everyPage: false,
        label: 'Picture');
    e
      ..x = (page.pageWidth - e.width) / 2
      ..y = page.top * 72 + 20;
    setState(() => page = page.copyWith(elements: [...page.elements, e]));
    _designPad(select: page.elements.length - 1);
  }

  Future<void> _preview() async {
    try {
      final paras = parseDelta(editor.document.toDelta().toJson());
      await showPreview(context, paras, page);
    } on FormatException catch (e) {
      _message(e.message);
    }
  }

  /// Text styles that match the output: one screen unit is one point.
  DefaultStyles _styles() {
    const base = TextStyle(
        fontFamily: latinFont,
        fontFamilyFallback: [banglaFont, ...fallbackFonts],
        fontSize: 12,
        height: 1.2,
        color: Colors.black,
        decoration: TextDecoration.none);
    final after = VerticalSpacing(0, page.spacingAfter);
    DefaultTextBlockStyle block(TextStyle style) => DefaultTextBlockStyle(
        style, HorizontalSpacing.zero, after, VerticalSpacing.zero, null);
    return DefaultStyles(
      paragraph: block(base),
      align: block(base),
      indent: block(base),
      leading: block(base),
      placeHolder: block(base.copyWith(color: Colors.grey)),
      lists: DefaultListBlockStyle(base, HorizontalSpacing.zero, after,
          VerticalSpacing.zero, null, null),
      lineHeightNormal: block(base),
      lineHeightTight: block(base.copyWith(height: 1.38)),
      lineHeightOneAndHalf: block(base.copyWith(height: 1.8)),
      lineHeightDouble: block(base.copyWith(height: 2.4)),
    );
  }

  /// The page as paper: real width, margins and pad, with page-end guides.
  Widget _paper() => LayoutBuilder(builder: (context, box) {
        final width = page.pageWidth;
        // 1.333 screen units per point is actual size.
        final actual = width * 1.333;
        final shown =
            zoom == 0 ? (box.maxWidth < actual ? box.maxWidth : actual)
                      : actual * zoom;
        final pad = [for (final e in page.elements) page.placed(e)];
        Widget item(PageElement e) => Positioned(
            left: e.x,
            top: e.y,
            child: IgnorePointer(child: PadElementView(e)));
        final sheet = Container(
          color: Colors.white,
          child: Stack(children: [
            for (final e in pad.where((e) => e.behind)) item(e),
            CustomPaint(
              foregroundPainter: _PageGuides(page),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                    minWidth: width,
                    maxWidth: width,
                    minHeight: page.pageHeight),
                child: QuillEditor.basic(
                  controller: editor,
                  config: QuillEditorConfig(
                    scrollable: false,
                    minHeight: page.contentHeight,
                    embedBuilders: [
                      ImageEmbed(
                          onFloat: _floatImage, maxWidth: page.contentWidth)
                    ],
                    customStyles: _styles(),
                    padding: EdgeInsets.fromLTRB(page.left * 72, page.top * 72,
                        page.right * 72, page.bottom * 72),
                    placeholder: 'Type here. Use {{Name}} for variables.',
                  ),
                ),
              ),
            ),
            for (final e in pad.where((e) => !e.behind)) item(e),
          ]),
        );
        return ColoredBox(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: ConstrainedBox(
                constraints: BoxConstraints(minWidth: box.maxWidth),
                child: Center(
                  child: SizedBox(
                    width: shown,
                    child: FittedBox(
                      fit: BoxFit.fitWidth,
                      child: SizedBox(width: width, child: sheet),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      });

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
                      onPressed: _pasteImage,
                      icon: const Icon(Icons.content_paste),
                      label: const Text('Paste image')),
                  OutlinedButton.icon(
                      onPressed: _pageSetup,
                      icon: const Icon(Icons.crop_portrait),
                      label: Text('Page setup (${page.size}, '
                          '${page.landscape ? 'Landscape' : 'Portrait'})')),
                  OutlinedButton.icon(
                      onPressed: _designPad,
                      icon: const Icon(Icons.dashboard_customize_outlined),
                      label: const Text('Pad design')),
                  FilledButton.tonalIcon(
                      onPressed: _preview,
                      icon: const Icon(Icons.visibility_outlined),
                      label: const Text('Exact preview')),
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
              Expanded(child: _paper()),
              const SizedBox(height: 4),
              Row(children: [
                const Text('Zoom '),
                DropdownButton<double>(
                  value: zoom,
                  underline: const SizedBox.shrink(),
                  items: const [
                    DropdownMenuItem(value: 0.0, child: Text('Fit width')),
                    DropdownMenuItem(value: 0.75, child: Text('75%')),
                    DropdownMenuItem(value: 1.0, child: Text('100%')),
                    DropdownMenuItem(value: 1.25, child: Text('125%')),
                    DropdownMenuItem(value: 1.5, child: Text('150%')),
                  ],
                  onChanged: (v) => setState(() => zoom = v ?? 0),
                ),
                const SizedBox(width: 16),
                if (page.padOverlapsText) ...[
                  Icon(Icons.warning_amber_rounded,
                      size: 18, color: Theme.of(context).colorScheme.error),
                  const SizedBox(width: 4),
                  const Flexible(
                      child: Text('The header or footer reaches into the '
                          'text area.')),
                  TextButton(
                      onPressed: () =>
                          setState(() => page = page.fitMargins()),
                      child: const Text('Fit margins')),
                ],
              ]),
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

/// Dashed lines where the next page is expected to begin.
class _PageGuides extends CustomPainter {
  _PageGuides(this.page);
  final PageSetup page;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = Colors.redAccent
      ..strokeWidth = 1;
    final end = size.height - page.bottom * 72 - 1;
    var number = 2;
    for (var y = page.top * 72 + page.contentHeight;
        y < end;
        y += page.contentHeight) {
      for (var x = 0.0; x < size.width; x += 10) {
        canvas.drawLine(Offset(x, y), Offset(x + 5, y), line);
      }
      final label = TextPainter(
        text: TextSpan(
            text: 'Page $number (approx.)',
            style: const TextStyle(color: Colors.redAccent, fontSize: 8)),
        textDirection: TextDirection.ltr,
      )..layout();
      label.paint(canvas, Offset(4, y + 2));
      number++;
    }
  }

  @override
  bool shouldRepaint(_PageGuides old) => true;
}
