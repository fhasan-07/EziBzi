// Page designer for letterhead pads: drag images and text anywhere on the page.
import 'dart:math';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import '../core/engine.dart';
import '../core/images.dart';
import '../core/page_setup.dart';
import 'page_dialog.dart';

/// One pad element drawn at [scale] screen pixels per point.
class PadElementView extends StatelessWidget {
  const PadElementView(this.element, {this.scale = 1, super.key});
  final PageElement element;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final e = element;
    final Widget child;
    if (e.isImage) {
      child = Image.memory(Picture.fromUri(e.data)!.bytes,
          width: e.width * scale,
          height: e.height * scale,
          fit: BoxFit.fill,
          gaplessPlayback: true);
    } else {
      child = SizedBox(
        width: e.width * scale,
        child: Text(
          e.data,
          textScaler: TextScaler.noScaling,
          textAlign: e.align == 'left'
              ? TextAlign.left
              : e.align == 'right'
                  ? TextAlign.right
                  : TextAlign.center,
          style: TextStyle(
              fontFamily: latinFont,
              fontFamilyFallback: const [banglaFont],
              fontSize: e.fontSize * scale,
              height: 1.3,
              color: Color(int.parse('FF${e.color}', radix: 16)),
              fontWeight: e.bold ? FontWeight.bold : FontWeight.normal),
        ),
      );
    }
    return Transform.rotate(
        angle: e.angle * pi / 180,
        child: Opacity(opacity: e.opacity, child: child));
  }
}

class PadDesigner extends StatefulWidget {
  const PadDesigner(this.setup, {super.key});
  final PageSetup setup;

  @override
  State<PadDesigner> createState() => _PadDesignerState();
}

class _PadDesignerState extends State<PadDesigner> {
  late final List<PageElement> elements = [
    for (final e in widget.setup.elements) widget.setup.placed(e)
  ];
  PageElement? selected;

  PageSetup get setup => widget.setup;

  void _change(VoidCallback change) => setState(() {
        change();
        final e = selected;
        if (e == null) return;
        final inside = setup.placed(e);
        e
          ..x = inside.x
          ..y = inside.y
          ..width = inside.width;
      });

  void _add(PageElement e) => _change(() {
        elements.add(e);
        selected = e;
      });

  /// [place] is header, footer, watermark or free.
  Future<void> _addImage(String place) async {
    final file = await openFile(acceptedTypeGroups: imageTypes);
    if (file == null) return;
    final picture = Picture.fromBytes(await file.readAsBytes());
    if (!mounted) return;
    if (picture == null || picture.bytes.length > 3 * 1024 * 1024) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Choose a PNG or JPEG image up to 3 MB.')));
      return;
    }
    final e = PageElement(isImage: true, data: picture.uri, width: 120);
    final w = setup.pageWidth, h = setup.pageHeight;
    if (place == 'header' || place == 'footer') {
      e.width = w - 40;
      e.x = 20;
      e.y = place == 'header' ? 15 : h - e.height - 15;
    } else {
      if (place == 'watermark') {
        e
          ..width = w * 0.6
          ..opacity = 0.15
          ..behind = true;
      }
      e.x = (w - e.width) / 2;
      e.y = (h - e.height) / 2;
    }
    _add(setup.placed(e));
  }

  void _addText() {
    final e = PageElement(isImage: false, data: 'Text', width: 250);
    e.x = (setup.pageWidth - e.width) / 2;
    e.y = 40;
    _add(e);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Pad design (repeats on every page)'),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: FilledButton(
                  onPressed: () => Navigator.pop(context, elements),
                  child: const Text('Done')),
            ),
          ],
        ),
        body: Row(children: [
          Expanded(child: _page()),
          const VerticalDivider(width: 1),
          SizedBox(width: 320, child: _panel()),
        ]),
      );

  Widget _page() => LayoutBuilder(builder: (context, box) {
        final scale = max(
            0.2,
            min((box.maxWidth - 32) / setup.pageWidth,
                (box.maxHeight - 32) / setup.pageHeight));
        return Center(
          child: Container(
            width: setup.pageWidth * scale,
            height: setup.pageHeight * scale,
            color: Colors.white,
            child: Stack(children: [
              // Body text area between the margins.
              Positioned(
                left: setup.left * 72 * scale,
                top: setup.top * 72 * scale,
                width: setup.contentWidth * scale,
                height: setup.contentHeight * scale,
                child: Container(
                  decoration: BoxDecoration(
                      border: Border.all(color: Colors.blueGrey.shade200)),
                  alignment: Alignment.center,
                  child: const Text('Body text area',
                      style: TextStyle(color: Colors.blueGrey)),
                ),
              ),
              for (final e in [
                ...elements.where((e) => e.behind),
                ...elements.where((e) => !e.behind)
              ])
                Positioned(
                  key: ObjectKey(e),
                  left: e.x * scale,
                  top: e.y * scale,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => setState(() => selected = e),
                    onPanStart: (_) => setState(() => selected = e),
                    onPanUpdate: (d) => _change(() {
                      e.x += d.delta.dx / scale;
                      e.y += d.delta.dy / scale;
                    }),
                    child: Container(
                      foregroundDecoration: identical(e, selected)
                          ? BoxDecoration(
                              border: Border.all(color: Colors.blue, width: 2))
                          : null,
                      child: PadElementView(e, scale: scale),
                    ),
                  ),
                ),
            ]),
          ),
        );
      });

  Widget _slider(String label, double value, double low, double high,
      void Function(double) set) {
    final top = max(low + 1, high);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('$label: ${value.round()}'),
      Slider(
          min: low,
          max: top,
          value: value.clamp(low, top),
          onChanged: (v) => _change(() => set(v))),
    ]);
  }

  Widget _panel() {
    final e = selected;
    return ListView(padding: const EdgeInsets.all(16), children: [
      Wrap(spacing: 8, runSpacing: 8, children: [
        OutlinedButton(
            onPressed: () => _addImage('header'),
            child: const Text('Header image')),
        OutlinedButton(
            onPressed: () => _addImage('footer'),
            child: const Text('Footer image')),
        OutlinedButton(
            onPressed: () => _addImage('free'),
            child: const Text('Logo / signature')),
        OutlinedButton(onPressed: _addText, child: const Text('Text')),
        OutlinedButton(
            onPressed: () => _add(setup.watermark('COPY')),
            child: const Text('Text watermark')),
        OutlinedButton(
            onPressed: () => _addImage('watermark'),
            child: const Text('Image watermark')),
      ]),
      const Divider(height: 32),
      if (e == null)
        const Text('Add an item, or select one on the page and drag it.')
      else ...[
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('In front')),
            ButtonSegment(value: true, label: Text('Behind text')),
          ],
          selected: {e.behind},
          onSelectionChanged: (s) => _change(() => e.behind = s.first),
        ),
        const SizedBox(height: 12),
        if (!e.isImage) ...[
          TextFormField(
            key: ObjectKey(e),
            initialValue: e.data,
            minLines: 1,
            maxLines: 4,
            decoration: const InputDecoration(labelText: 'Text'),
            onChanged: (v) => _change(() => e.data = v),
          ),
          const SizedBox(height: 12),
          _slider('Font size', e.fontSize, 6, 150, (v) => e.fontSize = v),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final c in const [
              '000000',
              '808080',
              'C00000',
              '1F4E9C',
              '17703A',
              'E36C0A'
            ])
              ChoiceChip(
                label: Icon(Icons.circle,
                    color: Color(int.parse('FF$c', radix: 16))),
                selected: e.color == c,
                onSelected: (_) => _change(() => e.color = c),
              ),
            FilterChip(
                label: const Text('Bold'),
                selected: e.bold,
                onSelected: (v) => _change(() => e.bold = v)),
          ]),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'left', label: Text('Left')),
              ButtonSegment(value: 'center', label: Text('Center')),
              ButtonSegment(value: 'right', label: Text('Right')),
            ],
            selected: {e.align},
            onSelectionChanged: (s) => _change(() => e.align = s.first),
          ),
          const SizedBox(height: 12),
        ],
        _slider('Width', e.width, 10, setup.pageWidth, (v) => e.width = v),
        _slider('From left', e.x, 0, setup.pageWidth - e.width, (v) => e.x = v),
        _slider(
            'From top', e.y, 0, setup.pageHeight - e.height, (v) => e.y = v),
        _slider('Visibility %', e.opacity * 100, 5, 100,
            (v) => e.opacity = v / 100),
        _slider('Rotation', e.angle, 0, 359, (v) => e.angle = v),
        Wrap(spacing: 8, children: [
          TextButton(
              onPressed: () =>
                  _change(() => e.x = (setup.pageWidth - e.width) / 2),
              child: const Text('Center across')),
          TextButton(
              onPressed: () => setState(() {
                    elements.remove(e);
                    selected = null;
                  }),
              child: const Text('Delete item')),
        ]),
      ],
    ]);
  }
}
