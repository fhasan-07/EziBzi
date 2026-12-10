// Pad designer: place images and text on the page like in a word processor.
// Select an item to get corner handles (resize), a round handle (rotate),
// drag it, nudge it with the arrow keys and remove it with the Delete key.
import 'dart:async';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/engine.dart';
import '../core/images.dart';
import '../core/page_setup.dart';
import 'page_dialog.dart';

/// The picture or text of one pad item at [scale] screen pixels per point.
/// It has the exact size of the item and is not rotated.
class PadElementContent extends StatelessWidget {
  const PadElementContent(this.element, {this.scale = 1, super.key});
  final PageElement element;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final e = element;
    final w = e.width * scale, h = e.height * scale;
    final Widget child;
    if (e.isImage) {
      final picture = Picture.fromUri(e.data);
      child = picture == null
          ? SizedBox(width: w, height: h)
          : Image.memory(picture.bytes,
              width: w,
              height: h,
              fit: BoxFit.fill,
              filterQuality: FilterQuality.medium,
              gaplessPlayback: true);
    } else {
      final flat = e.angle == 0;
      child = SizedBox(
        width: w,
        height: h,
        child: Text(
          flat ? e.data : e.data.replaceAll('\n', ' '),
          softWrap: flat,
          overflow: TextOverflow.visible,
          textScaler: TextScaler.noScaling,
          textAlign: e.align == 'left'
              ? TextAlign.left
              : e.align == 'right'
                  ? TextAlign.right
                  : TextAlign.center,
          style: TextStyle(
              fontFamily: latinFont,
              fontFamilyFallback: const [banglaFont, ...fallbackFonts],
              fontSize: e.fontSize * scale,
              height: 1.3,
              color: Color(int.parse('FF${e.color}', radix: 16)),
              fontWeight: e.bold ? FontWeight.bold : FontWeight.normal),
        ),
      );
    }
    return Opacity(opacity: e.opacity, child: child);
  }
}

/// A pad item, rotated about its centre.
class PadElementView extends StatelessWidget {
  const PadElementView(this.element, {this.scale = 1, super.key});
  final PageElement element;
  final double scale;

  @override
  Widget build(BuildContext context) => Transform.rotate(
      angle: element.angle * pi / 180,
      child: PadElementContent(element, scale: scale));
}

Offset _rotate(Offset v, double radians) => Offset(
    v.dx * cos(radians) - v.dy * sin(radians),
    v.dx * sin(radians) + v.dy * cos(radians));

/// Width of the text on one line in points.
double _textWidth(PageElement e) {
  final painter = TextPainter(
    text: TextSpan(
        text: e.data.replaceAll('\n', ' '),
        style: TextStyle(
            fontFamily: latinFont,
            fontFamilyFallback: const [banglaFont, ...fallbackFonts],
            fontSize: e.fontSize,
            fontWeight: e.bold ? FontWeight.bold : FontWeight.normal)),
    textDirection: TextDirection.ltr,
    textScaler: TextScaler.noScaling,
  )..layout();
  final width = painter.width + 4;
  painter.dispose();
  return max(10.0, width);
}

/// Makes the near-white parts of a picture transparent. Returns a new image
/// address, or null when the picture cannot be read.
Future<String?> _removeWhite(String uri) async {
  final picture = Picture.fromUri(uri);
  if (picture == null) return null;
  final codec = await ui.instantiateImageCodec(picture.bytes);
  final frame = await codec.getNextFrame();
  final image = frame.image;
  final raw = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  if (raw == null) return null;
  final pixels = Uint8List.fromList(
      raw.buffer.asUint8List(raw.offsetInBytes, raw.lengthInBytes));
  for (var i = 0; i < pixels.length; i += 4) {
    final lowest = min(pixels[i], min(pixels[i + 1], pixels[i + 2]));
    // Fully transparent from 240 up, fully kept below 205.
    final keep = ((240 - lowest) / 35).clamp(0.0, 1.0);
    pixels[i + 3] = (pixels[i + 3] * keep).round();
  }
  final done = Completer<ui.Image>();
  ui.decodeImageFromPixels(
      pixels, image.width, image.height, ui.PixelFormat.rgba8888, done.complete);
  final changed = await done.future;
  final png = await changed.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  changed.dispose();
  if (png == null) return null;
  return Picture.fromBytes(
          png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
          width: picture.width)
      ?.uri;
}

/// Everything that undo has to remember.
class _Snap {
  _Snap(this.elements, this.top, this.bottom, this.left, this.right,
      this.selected);
  final List<PageElement> elements;
  final double top, bottom, left, right;
  final int selected;
}

/// Where an item was when a drag began.
class _Drag {
  _Drag(this.origin, PageElement e)
      : x = e.x,
        y = e.y,
        w = e.width,
        h = e.height,
        angle = e.angle,
        fontSize = e.fontSize;
  final Offset origin;
  final double x, y, w, h, angle, fontSize;
}

class PadDesigner extends StatefulWidget {
  const PadDesigner(this.setup, {this.textUnder, this.select, super.key});
  final PageSetup setup;

  /// Draws the template text for a page set up like the given one, so that
  /// items can be placed while the real text is visible.
  final Widget Function(PageSetup)? textUnder;

  /// Index of the item that starts out selected.
  final int? select;

  @override
  State<PadDesigner> createState() => _PadDesignerState();
}

class _PadDesignerState extends State<PadDesigner> {
  static const gutter = 40.0; // space around the page for margin tabs
  static const reach = 40.0; // room around a selected item for its handles
  static const colors = [
    '000000',
    '808080',
    'C00000',
    '1F4E9C',
    '17703A',
    'E36C0A'
  ];

  late List<PageElement> elements = [
    for (final e in widget.setup.elements) widget.setup.placed(e)
  ];
  late double top = widget.setup.top,
      bottom = widget.setup.bottom,
      left = widget.setup.left,
      right = widget.setup.right;
  late PageElement? selected = widget.select != null &&
          widget.select! >= 0 &&
          widget.select! < elements.length
      ? elements[widget.select!]
      : null;
  final focus = FocusNode();
  final undo = <_Snap>[];
  final redo = <_Snap>[];
  DateTime _lastRecord = DateTime(2000);
  _Drag? _drag;
  List<double> guideX = [], guideY = [];
  bool snap = true;
  double zoom = 1;
  double _scale = 1;

  PageSetup get setup => widget.setup.copyWith(
      top: top,
      bottom: bottom,
      left: left,
      right: right,
      elements: elements);

  @override
  void dispose() {
    focus.dispose();
    super.dispose();
  }

  // ---- undo -------------------------------------------------------------

  _Snap _snapshot() => _Snap([for (final e in elements) e.clone()], top,
      bottom, left, right, selected == null ? -1 : elements.indexOf(selected!));

  void _record() {
    undo.add(_snapshot());
    if (undo.length > 100) undo.removeAt(0);
    redo.clear();
    _lastRecord = DateTime.now();
  }

  /// One undo step for a run of quick changes, such as typing.
  void _recordSoon() {
    final now = DateTime.now();
    if (now.difference(_lastRecord) > const Duration(milliseconds: 700)) {
      _record();
    }
    _lastRecord = now;
  }

  void _restore(_Snap s) {
    elements = [for (final e in s.elements) e.clone()];
    top = s.top;
    bottom = s.bottom;
    left = s.left;
    right = s.right;
    selected = s.selected >= 0 && s.selected < elements.length
        ? elements[s.selected]
        : null;
  }

  void _undo() {
    if (undo.isEmpty) return;
    redo.add(_snapshot());
    final s = undo.removeLast();
    setState(() => _restore(s));
  }

  void _redo() {
    if (redo.isEmpty) return;
    undo.add(_snapshot());
    final s = redo.removeLast();
    setState(() => _restore(s));
  }

  // ---- items ------------------------------------------------------------

  void _message(String text) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(text)));

  void _select(PageElement e) {
    focus.requestFocus();
    if (!identical(selected, e)) setState(() => selected = e);
  }

  void _add(PageElement e) {
    _record();
    final placed = setup.placed(e);
    setState(() {
      elements.add(placed);
      selected = placed;
    });
    focus.requestFocus();
  }

  void _delete([PageElement? item]) {
    final e = item ?? selected;
    if (e == null) return;
    _record();
    setState(() {
      elements.remove(e);
      if (identical(selected, e)) selected = null;
    });
    focus.requestFocus();
  }

  void _duplicate() {
    final e = selected;
    if (e == null) return;
    _record();
    final c = e.clone()
      ..x = e.x + 12
      ..y = e.y + 12;
    setState(() {
      elements.insert(elements.indexOf(e) + 1, c);
      selected = c;
    });
  }

  void _nudge(double dx, double dy) {
    final e = selected;
    if (e == null || e.locked) return;
    _recordSoon();
    setState(() {
      e.x += dx;
      e.y += dy;
      final p = setup.placed(e);
      e
        ..x = p.x
        ..y = p.y;
    });
  }

  /// Moves [e] one step towards the front (+1) or the back (-1).
  void _order(PageElement e, int step) {
    final i = elements.indexOf(e);
    var j = i + step;
    while (j >= 0 && j < elements.length && elements[j].behind != e.behind) {
      j += step;
    }
    if (j < 0 || j >= elements.length) return;
    _record();
    setState(() {
      elements[i] = elements[j];
      elements[j] = e;
    });
  }

  /// Change to a text item. Rotated text is a single line that is as wide as
  /// its text, and it turns about its centre.
  void _applyText(PageElement e, void Function() change) {
    final cx = e.x + e.width / 2, cy = e.y + e.height / 2;
    change();
    if (e.angle != 0) {
      e.width = _textWidth(e);
      e.x = cx - e.width / 2;
      e.y = cy - e.height / 2;
    }
  }

  void _setAngle(PageElement e, double degrees) {
    final a = (degrees % 360 + 360) % 360;
    if (e.isImage) {
      e.angle = a;
    } else {
      _applyText(e, () => e.angle = a);
    }
  }

  /// [place] is header, footer, watermark or free.
  Future<void> _addImage(String place) async {
    final file = await openFile(acceptedTypeGroups: imageTypes);
    if (file == null) return;
    final picture = Picture.fromBytes(await file.readAsBytes());
    if (!mounted) return;
    if (picture == null || picture.bytes.length > 3 * 1024 * 1024) {
      _message('Choose a PNG or JPEG image up to 3 MB.');
      return;
    }
    final w = setup.pageWidth, h = setup.pageHeight;
    final aspect = picture.pixelHeight / picture.pixelWidth;
    final e = PageElement(
        isImage: true,
        data: picture.uri,
        width: 120,
        label: switch (place) {
          'header' => 'Header',
          'footer' => 'Footer',
          'watermark' => 'Image watermark',
          _ => 'Logo / signature',
        });
    if (place == 'header' || place == 'footer') {
      // Flush with the top or bottom edge and as wide as the paper, but never
      // taller than a fifth of the page.
      var width = w;
      if (width * aspect > h * 0.2) width = h * 0.2 / aspect;
      e.width = width;
      e.x = (w - width) / 2;
      e.y = place == 'header' ? 0 : h - width * aspect;
    } else if (place == 'watermark') {
      var width = w * 0.6;
      if (width * aspect > h * 0.6) width = h * 0.6 / aspect;
      e
        ..width = width
        ..opacity = 0.15
        ..behind = true
        ..x = (w - width) / 2
        ..y = (h - width * aspect) / 2;
    } else {
      e
        ..x = (w - e.width) / 2
        ..y = top * 72 + 20
        ..everyPage = false;
    }
    _add(e);
    if (place == 'header' || place == 'footer') {
      final fit = setup.fitMargins();
      setState(() {
        if (place == 'header') top = fit.top;
        if (place == 'footer') bottom = fit.bottom;
      });
      _message(place == 'header'
          ? 'Text now starts ${top.toStringAsFixed(2)} in from the top, '
              'below the header.'
          : 'Text now ends ${bottom.toStringAsFixed(2)} in from the bottom, '
              'above the footer.');
    }
  }

  void _addText({bool watermark = false}) {
    final e = watermark
        ? (setup.watermark('COPY')..label = 'Text watermark')
        : PageElement(isImage: false, data: 'Text', width: 250, label: 'Text');
    if (watermark) {
      e.width = _textWidth(e);
      e.x = (setup.pageWidth - e.width) / 2;
      e.y = (setup.pageHeight - e.height) / 2;
    } else {
      e.x = (setup.pageWidth - e.width) / 2;
      e.y = 40;
    }
    _add(e);
  }

  Future<void> _knockOutWhite(PageElement e) async {
    try {
      final uri = await _removeWhite(e.data);
      if (!mounted) return;
      if (uri == null) return _message('This image could not be changed.');
      _record();
      setState(() => e.data = uri);
    } catch (error) {
      if (mounted) _message('This image could not be changed: $error');
    }
  }

  void _fitMargins() {
    final fit = setup.fitMargins();
    _record();
    setState(() {
      top = fit.top;
      bottom = fit.bottom;
    });
    _message('Text area set to ${top.toStringAsFixed(2)} in from the top and '
        '${bottom.toStringAsFixed(2)} in from the bottom.');
  }

  // ---- dragging ---------------------------------------------------------

  void _startDrag(Offset global, PageElement e) {
    _record();
    _drag = _Drag(global, e);
  }

  void _endDrag() => setState(() {
        _drag = null;
        guideX = [];
        guideY = [];
      });

  void _move(PageElement e, Offset global) {
    final g = _drag;
    if (g == null || e.locked) return;
    final d = (global - g.origin) / _scale;
    setState(() {
      e.x = g.x + d.dx;
      e.y = g.y + d.dy;
      _snapMove(e);
      final p = setup.placed(e);
      e
        ..x = p.x
        ..y = p.y;
    });
  }

  /// Pulls an item to the middle and edges of the page and to the margins.
  void _snapMove(PageElement e) {
    guideX = [];
    guideY = [];
    if (!snap || HardwareKeyboard.instance.isAltPressed) return;
    final s = setup;
    final near = 6 / _scale;
    final xs = [0.0, s.pageWidth / 2, s.pageWidth, left * 72,
        s.pageWidth - right * 72];
    final ys = [0.0, s.pageHeight / 2, s.pageHeight, top * 72,
        s.pageHeight - bottom * 72];
    xloop:
    for (final mine in [e.x, e.x + e.width / 2, e.x + e.width]) {
      for (final t in xs) {
        if ((mine - t).abs() < near) {
          e.x += t - mine;
          guideX.add(t);
          break xloop;
        }
      }
    }
    yloop:
    for (final mine in [e.y, e.y + e.height / 2, e.y + e.height]) {
      for (final t in ys) {
        if ((mine - t).abs() < near) {
          e.y += t - mine;
          guideY.add(t);
          break yloop;
        }
      }
    }
  }

  /// Corner handles keep the proportions and the opposite corner in place.
  /// Side handles (text only) change the width of the text box.
  void _resize(PageElement e, int sx, int sy, Offset global) {
    final g = _drag;
    if (g == null) return;
    final th = g.angle * pi / 180;
    final c0 = Offset(g.x + g.w / 2, g.y + g.h / 2);
    final anchor = c0 + _rotate(Offset(-sx * g.w / 2, -sy * g.h / 2), th);
    final start = c0 + _rotate(Offset(sx * g.w / 2, sy * g.h / 2), th);
    final pointer = start + (global - g.origin) / _scale;
    final v = _rotate(pointer - anchor, -th);
    setState(() {
      if (sy == 0) {
        final nw = max(20.0, sx * v.dx);
        final c = anchor + _rotate(Offset(sx * nw / 2, 0), th);
        e
          ..width = nw
          ..x = c.dx - nw / 2
          ..y = c.dy - g.h / 2;
      } else {
        var k = (sx * v.dx * g.w + sy * v.dy * g.h) / (g.w * g.w + g.h * g.h);
        final low = e.isImage ? 10 / g.w : 6 / g.fontSize;
        final high = e.isImage ? setup.pageWidth * 2 / g.w : 200 / g.fontSize;
        k = k.clamp(low, high);
        final nw = g.w * k, nh = g.h * k;
        final c = anchor + _rotate(Offset(sx * nw / 2, sy * nh / 2), th);
        e
          ..width = nw
          ..x = c.dx - nw / 2
          ..y = c.dy - nh / 2;
        if (!e.isImage) e.fontSize = g.fontSize * k;
      }
    });
  }

  void _turn(PageElement e, Offset global) {
    final g = _drag;
    if (g == null) return;
    final c = Offset(g.x + g.w / 2, g.y + g.h / 2);
    final handle =
        c + _rotate(Offset(0, -g.h / 2 - 26 / _scale), g.angle * pi / 180);
    final p = handle + (global - g.origin) / _scale;
    var a = atan2(p.dy - c.dy, p.dx - c.dx) * 180 / pi + 90;
    a = (a % 360 + 360) % 360;
    final snapped = (a / 15).round() * 15.0;
    if (snap &&
        !HardwareKeyboard.instance.isAltPressed &&
        (a - snapped).abs() < 4) {
      a = snapped % 360;
    }
    setState(() => _setAngle(e, a));
  }

  // ---- finishing --------------------------------------------------------

  Future<void> _done() async {
    var result = setup.copyWith(elements: [for (final e in elements) e.clone()]);
    if (result.padOverlapsText) {
      final fit = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Header or footer overlaps the text'),
          content: const Text(
              'Part of the pad reaches into the area where the text goes. '
              'Move the text below the header and above the footer?'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Keep as it is')),
            FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Fit margins')),
          ],
        ),
      );
      if (fit == null || !mounted) return;
      if (fit) result = result.fitMargins();
    }
    if (mounted) Navigator.pop(context, result);
  }

  Future<void> _leave() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Discard pad changes?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Keep designing')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Discard')),
        ],
      ),
    );
    if (discard == true && mounted) Navigator.pop(context);
  }

  // ---- screen -----------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final bindings = <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.delete): _delete,
      const SingleActivator(LogicalKeyboardKey.backspace): _delete,
      const SingleActivator(LogicalKeyboardKey.escape): () =>
          setState(() => selected = null),
      const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
          _nudge(-1, 0),
      const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
          _nudge(1, 0),
      const SingleActivator(LogicalKeyboardKey.arrowUp): () => _nudge(0, -1),
      const SingleActivator(LogicalKeyboardKey.arrowDown): () => _nudge(0, 1),
      const SingleActivator(LogicalKeyboardKey.arrowLeft, shift: true): () =>
          _nudge(-10, 0),
      const SingleActivator(LogicalKeyboardKey.arrowRight, shift: true): () =>
          _nudge(10, 0),
      const SingleActivator(LogicalKeyboardKey.arrowUp, shift: true): () =>
          _nudge(0, -10),
      const SingleActivator(LogicalKeyboardKey.arrowDown, shift: true): () =>
          _nudge(0, 10),
      const SingleActivator(LogicalKeyboardKey.keyD, control: true):
          _duplicate,
      const SingleActivator(LogicalKeyboardKey.keyZ, control: true): _undo,
      const SingleActivator(LogicalKeyboardKey.keyY, control: true): _redo,
      const SingleActivator(LogicalKeyboardKey.keyZ,
          control: true, shift: true): _redo,
    };
    return PopScope(
      canPop: undo.isEmpty,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _leave();
      },
      child: CallbackShortcuts(
        bindings: bindings,
        child: Focus(
          focusNode: focus,
          autofocus: true,
          child: Scaffold(
            appBar: AppBar(
              title: const Text('Pad design (repeats on every page)'),
              actions: [
                IconButton(
                    tooltip: 'Undo (Ctrl+Z)',
                    onPressed: undo.isEmpty ? null : _undo,
                    icon: const Icon(Icons.undo)),
                IconButton(
                    tooltip: 'Redo (Ctrl+Y)',
                    onPressed: redo.isEmpty ? null : _redo,
                    icon: const Icon(Icons.redo)),
                IconButton(
                    tooltip: snap
                        ? 'Snapping to the page and margins is on '
                            '(hold Alt to ignore it)'
                        : 'Snapping is off',
                    isSelected: snap,
                    onPressed: () => setState(() => snap = !snap),
                    icon: const Icon(Icons.grid_off),
                    selectedIcon: const Icon(Icons.grid_on)),
                PopupMenuButton<double>(
                  tooltip: 'Zoom',
                  icon: const Icon(Icons.zoom_in),
                  onSelected: (v) => setState(() => zoom = v),
                  itemBuilder: (context) => [
                    for (final z in const [1.0, 1.5, 2.0])
                      CheckedPopupMenuItem(
                          value: z,
                          checked: zoom == z,
                          child: Text(z == 1 ? 'Fit page' : '${z * 100}%')),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 8, right: 16),
                  child: FilledButton(
                      onPressed: _done, child: const Text('Done')),
                ),
              ],
            ),
            body: Row(children: [
              Expanded(child: _canvas()),
              const VerticalDivider(width: 1),
              SizedBox(width: 340, child: _panel()),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _canvas() => LayoutBuilder(builder: (context, box) {
        final s = setup;
        final fit = max(
            0.1,
            min((box.maxWidth - 2 * gutter) / s.pageWidth,
                (box.maxHeight - 2 * gutter) / s.pageHeight));
        final scale = fit * zoom;
        _scale = scale;
        final pageW = s.pageWidth * scale, pageH = s.pageHeight * scale;
        final ordered = [
          ...elements.where((e) => e.behind),
          ...elements.where((e) => !e.behind)
        ];

        Widget item(PageElement e) => Positioned(
              key: ObjectKey(e),
              left: e.x * scale,
              top: e.y * scale,
              width: e.width * scale,
              height: e.height * scale,
              child: e.locked
                  ? IgnorePointer(child: PadElementView(e, scale: scale))
                  : Transform.rotate(
                      angle: e.angle * pi / 180,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapDown: (_) => _select(e),
                        onPanStart: (d) {
                          _select(e);
                          _startDrag(d.globalPosition, e);
                        },
                        onPanUpdate: (d) => _move(e, d.globalPosition),
                        onPanEnd: (_) => _endDrag(),
                        onPanCancel: _endDrag,
                        child: MouseRegion(
                            cursor: SystemMouseCursors.move,
                            child: PadElementContent(e, scale: scale)),
                      ),
                    ),
            );

        final page = Positioned(
          left: gutter,
          top: gutter,
          width: pageW,
          height: pageH,
          child: DecoratedBox(
            decoration: const BoxDecoration(color: Colors.white, boxShadow: [
              BoxShadow(color: Colors.black38, blurRadius: 8)
            ]),
            child: ClipRect(
              child: Stack(children: [
                Positioned.fill(
                    child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapDown: (_) {
                          focus.requestFocus();
                          setState(() => selected = null);
                        })),
                for (final e in ordered.where((e) => e.behind)) item(e),
                if (widget.textUnder != null)
                  Positioned.fill(
                      child: IgnorePointer(
                          child: FittedBox(
                              fit: BoxFit.fill,
                              child: SizedBox(
                                  width: s.pageWidth,
                                  height: s.pageHeight,
                                  child: ClipRect(
                                      child: widget.textUnder!(s)))))),
                Positioned.fill(
                    child: IgnorePointer(
                        child: CustomPaint(
                            painter: _BodyPainter(scale, s,
                                bars: widget.textUnder == null)))),
                for (final e in ordered.where((e) => !e.behind)) item(e),
              ]),
            ),
          ),
        );

        double clampMargin(double v, double high) =>
            ((v.clamp(0.0, max(0.0, high))) * 100).round() / 100;

        Widget tab(String text, Rect where, MouseCursor cursor, Widget icon,
                {void Function(DragUpdateDetails)? vertical,
                void Function(DragUpdateDetails)? horizontal}) =>
            Positioned.fromRect(
              rect: where,
              child: Tooltip(
                message: text,
                child: MouseRegion(
                  cursor: cursor,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onVerticalDragStart:
                        vertical == null ? null : (_) => _record(),
                    onVerticalDragUpdate: vertical,
                    onHorizontalDragStart:
                        horizontal == null ? null : (_) => _record(),
                    onHorizontalDragUpdate: horizontal,
                    child: icon,
                  ),
                ),
              ),
            );

        const tabIcon = Icon(Icons.arrow_right, size: 30, color: Colors.blue);
        const downIcon = Icon(Icons.arrow_drop_down, size: 30, color: Colors.blue);
        final tabs = [
          tab(
              'Top margin ${top.toStringAsFixed(2)} in (drag)',
              Rect.fromLTWH(0, gutter + top * 72 * scale - 15, gutter, 30),
              SystemMouseCursors.resizeUpDown,
              const Align(alignment: Alignment.centerRight, child: tabIcon),
              vertical: (d) => setState(() => top = clampMargin(
                  top + d.delta.dy / scale / 72,
                  (s.pageHeight - bottom * 72 - 72) / 72))),
          tab(
              'Bottom margin ${bottom.toStringAsFixed(2)} in (drag)',
              Rect.fromLTWH(
                  0,
                  gutter + (s.pageHeight - bottom * 72) * scale - 15,
                  gutter,
                  30),
              SystemMouseCursors.resizeUpDown,
              const Align(alignment: Alignment.centerRight, child: tabIcon),
              vertical: (d) => setState(() => bottom = clampMargin(
                  bottom - d.delta.dy / scale / 72,
                  (s.pageHeight - top * 72 - 72) / 72))),
          tab(
              'Left margin ${left.toStringAsFixed(2)} in (drag)',
              Rect.fromLTWH(gutter + left * 72 * scale - 15, 0, 30, gutter),
              SystemMouseCursors.resizeLeftRight,
              const Align(alignment: Alignment.bottomCenter, child: downIcon),
              horizontal: (d) => setState(() => left = clampMargin(
                  left + d.delta.dx / scale / 72,
                  (s.pageWidth - right * 72 - 72) / 72))),
          tab(
              'Right margin ${right.toStringAsFixed(2)} in (drag)',
              Rect.fromLTWH(
                  gutter + (s.pageWidth - right * 72) * scale - 15,
                  0,
                  30,
                  gutter),
              SystemMouseCursors.resizeLeftRight,
              const Align(alignment: Alignment.bottomCenter, child: downIcon),
              horizontal: (d) => setState(() => right = clampMargin(
                  right - d.delta.dx / scale / 72,
                  (s.pageWidth - left * 72 - 72) / 72))),
        ];

        final guides = [
          for (final x in guideX)
            Positioned(
                left: gutter + x * scale,
                top: gutter,
                width: 1,
                height: pageH,
                child: const IgnorePointer(
                    child: ColoredBox(color: Colors.pinkAccent))),
          for (final y in guideY)
            Positioned(
                left: gutter,
                top: gutter + y * scale,
                width: pageW,
                height: 1,
                child: const IgnorePointer(
                    child: ColoredBox(color: Colors.pinkAccent))),
        ];

        final chosen = selected;
        final canvas = SizedBox(
          width: pageW + 2 * gutter,
          height: pageH + 2 * gutter,
          child: Stack(clipBehavior: Clip.none, children: [
            Positioned.fill(
                child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (_) {
                      focus.requestFocus();
                      setState(() => selected = null);
                    })),
            page,
            ...tabs,
            ...guides,
            if (chosen != null && !chosen.locked) _frame(chosen, scale),
          ]),
        );
        return ColoredBox(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          child: SingleChildScrollView(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                    minWidth: box.maxWidth, minHeight: box.maxHeight),
                child: Center(child: canvas),
              ),
            ),
          ),
        );
      });

  /// Frame, resize handles and rotation handle of the selected item. It lies
  /// above everything else so that it can always be reached.
  Widget _frame(PageElement e, double scale) {
    final w = max(2.0, e.width * scale), h = max(2.0, e.height * scale);
    Widget handle(int sx, int sy) {
      final cursor = sy == 0
          ? SystemMouseCursors.resizeLeftRight
          : sx == sy
              ? SystemMouseCursors.resizeUpLeftDownRight
              : SystemMouseCursors.resizeUpRightDownLeft;
      return Positioned(
        left: reach + (sx + 1) * w / 2 - 14,
        top: reach + (sy + 1) * h / 2 - 14,
        width: 28,
        height: 28,
        child: MouseRegion(
          cursor: cursor,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanStart: (d) => _startDrag(d.globalPosition, e),
            onPanUpdate: (d) => _resize(e, sx, sy, d.globalPosition),
            onPanEnd: (_) => _endDrag(),
            onPanCancel: _endDrag,
            child: Center(
              child: Container(
                width: 14,
                height: 14,
                decoration: BoxDecoration(
                    color: Colors.blue,
                    border: Border.all(color: Colors.white, width: 2),
                    boxShadow: const [
                      BoxShadow(color: Colors.black45, blurRadius: 3)
                    ]),
              ),
            ),
          ),
        ),
      );
    }

    return Positioned(
      left: gutter + e.x * scale - reach,
      top: gutter + e.y * scale - reach,
      width: w + 2 * reach,
      height: h + 2 * reach,
      child: Transform.rotate(
        angle: e.angle * pi / 180,
        child: Stack(clipBehavior: Clip.none, children: [
          Positioned(
            left: reach,
            top: reach,
            width: w,
            height: h,
            child: MouseRegion(
              cursor: SystemMouseCursors.move,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanStart: (d) => _startDrag(d.globalPosition, e),
                onPanUpdate: (d) => _move(e, d.globalPosition),
                onPanEnd: (_) => _endDrag(),
                onPanCancel: _endDrag,
                child: DecoratedBox(
                    decoration: BoxDecoration(
                        border: Border.all(color: Colors.blue, width: 1.5))),
              ),
            ),
          ),
          Positioned(
              left: reach + w / 2 - 0.5,
              top: reach - 26,
              width: 1,
              height: 26,
              child: const IgnorePointer(
                  child: ColoredBox(color: Colors.blue))),
          Positioned(
            left: reach + w / 2 - 11,
            top: reach - 26 - 11,
            width: 22,
            height: 22,
            child: Tooltip(
              message: 'Turn (hold Alt to turn freely)',
              child: MouseRegion(
                cursor: SystemMouseCursors.grab,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanStart: (d) => _startDrag(d.globalPosition, e),
                  onPanUpdate: (d) => _turn(e, d.globalPosition),
                  onPanEnd: (_) => _endDrag(),
                  onPanCancel: _endDrag,
                  child: Center(
                    child: Container(
                      width: 16,
                      height: 16,
                      decoration: BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.blue, width: 1.5)),
                      child:
                          const Icon(Icons.refresh, size: 12, color: Colors.blue),
                    ),
                  ),
                ),
              ),
            ),
          ),
          handle(-1, -1),
          handle(1, -1),
          handle(1, 1),
          handle(-1, 1),
          if (!e.isImage) ...[handle(-1, 0), handle(1, 0)],
        ]),
      ),
    );
  }

  // ---- side panel -------------------------------------------------------

  Widget _title(String text) => Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 8),
        child: Text(text, style: Theme.of(context).textTheme.titleSmall),
      );

  Widget _slider(String label, double value, double low, double high,
      void Function(double) set,
      {int decimals = 0, String unit = ''}) {
    final hi = max(low + 1, high);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('$label: ${value.toStringAsFixed(decimals)}$unit'),
      Slider(
          min: low,
          max: hi,
          value: value.clamp(low, hi),
          onChangeStart: (_) => _record(),
          onChanged: (v) => setState(() => set(v))),
    ]);
  }

  Widget _panel() {
    final s = setup;
    final order = [
      ...elements.where((e) => !e.behind).toList().reversed,
      ...elements.where((e) => e.behind).toList().reversed,
    ];
    return ListView(padding: const EdgeInsets.all(16), children: [
      _title('Add'),
      Wrap(spacing: 8, runSpacing: 8, children: [
        OutlinedButton.icon(
            onPressed: () => _addImage('header'),
            icon: const Icon(Icons.vertical_align_top, size: 18),
            label: const Text('Header image')),
        OutlinedButton.icon(
            onPressed: () => _addImage('footer'),
            icon: const Icon(Icons.vertical_align_bottom, size: 18),
            label: const Text('Footer image')),
        OutlinedButton.icon(
            onPressed: () => _addImage('free'),
            icon: const Icon(Icons.image_outlined, size: 18),
            label: const Text('Logo / signature')),
        OutlinedButton.icon(
            onPressed: _addText,
            icon: const Icon(Icons.text_fields, size: 18),
            label: const Text('Text')),
        OutlinedButton.icon(
            onPressed: () => _addText(watermark: true),
            icon: const Icon(Icons.branding_watermark_outlined, size: 18),
            label: const Text('Text watermark')),
        OutlinedButton.icon(
            onPressed: () => _addImage('watermark'),
            icon: const Icon(Icons.filter_hdr_outlined, size: 18),
            label: const Text('Image watermark')),
      ]),
      const Divider(height: 32),
      _title('On this page (front first)'),
      if (order.isEmpty)
        const Text('Nothing yet. Add an image or text above.')
      else
        for (final e in order)
          ListTile(
            dense: true,
            contentPadding: const EdgeInsets.only(left: 4),
            selected: identical(e, selected),
            selectedTileColor:
                Theme.of(context).colorScheme.primaryContainer.withAlpha(90),
            onTap: () => _select(e),
            leading: SizedBox(
              width: 40,
              height: 36,
              child: e.isImage
                  ? Image.memory(Picture.fromUri(e.data)!.bytes,
                      fit: BoxFit.contain, gaplessPlayback: true)
                  : const Icon(Icons.text_fields),
            ),
            title: Text(
                e.label.isNotEmpty
                    ? (e.isImage ? e.label : '${e.label}: ${e.data}')
                    : e.isImage
                        ? 'Image'
                        : e.data,
                maxLines: 1,
                overflow: TextOverflow.ellipsis),
            subtitle: Text('${e.square ? 'Text wraps around' : e.behind ? 'Behind text' : 'In front of text'}'
                ' · ${e.everyPage ? 'every page' : 'first page only'}'),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                  tooltip: e.locked ? 'Unlock' : 'Lock in place',
                  visualDensity: VisualDensity.compact,
                  onPressed: () {
                    _record();
                    setState(() => e.locked = !e.locked);
                  },
                  icon: Icon(e.locked ? Icons.lock : Icons.lock_open,
                      size: 18)),
              IconButton(
                  tooltip: 'Delete',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _delete(e),
                  icon: const Icon(Icons.delete_outline, size: 20)),
            ]),
          ),
      const Divider(height: 32),
      ..._properties(s),
      const Divider(height: 32),
      _title('Page margins (inches)'),
      _slider('Top', top, 0, 3, (v) => top = _round2(v, s, top: true),
          decimals: 2),
      _slider('Bottom', bottom, 0, 3,
          (v) => bottom = _round2(v, s, bottom: true),
          decimals: 2),
      _slider('Left', left, 0, 3, (v) => left = _round2(v, s, left: true),
          decimals: 2),
      _slider('Right', right, 0, 3, (v) => right = _round2(v, s, right: true),
          decimals: 2),
      Text(
          s.padOverlapsText
              ? 'The pad reaches into the text area.'
              : 'The text stays clear of the header and footer.',
          style: TextStyle(
              color: s.padOverlapsText
                  ? Theme.of(context).colorScheme.error
                  : Colors.green.shade700)),
      const SizedBox(height: 8),
      OutlinedButton.icon(
          onPressed: _fitMargins,
          icon: const Icon(Icons.format_line_spacing, size: 18),
          label: const Text('Fit margins to header and footer')),
      const SizedBox(height: 16),
      Text(
          'Keys: Delete removes the item, arrows move it (Shift = 10 points), '
          'Ctrl+D copies it, Ctrl+Z undoes. Drag the blue arrows in the grey '
          'border to change the margins.',
          style: Theme.of(context).textTheme.bodySmall),
    ]);
  }

  /// A margin that still leaves 1 inch for text.
  double _round2(double v, PageSetup s,
      {bool top = false,
      bool bottom = false,
      bool left = false,
      bool right = false}) {
    final other = top
        ? this.bottom * 72
        : bottom
            ? this.top * 72
            : left
                ? this.right * 72
                : this.left * 72;
    final total = (top || bottom) ? s.pageHeight : s.pageWidth;
    final high = max(0.0, (total - other - 72) / 72);
    return (v.clamp(0.0, high) * 100).round() / 100;
  }

  List<Widget> _properties(PageSetup s) {
    final e = selected;
    if (e == null) {
      return [
        _title('Selected item'),
        const Text('Select an item on the page or in the list. Drag the '
            'corner squares to resize it and the round handle to turn it.'),
      ];
    }
    return [
      Row(children: [
        Expanded(
            child: Text(
                e.label.isNotEmpty ? e.label : (e.isImage ? 'Image' : 'Text'),
                style: Theme.of(context).textTheme.titleSmall)),
        IconButton(
            tooltip: 'Bring forward',
            onPressed: () => _order(e, 1),
            icon: const Icon(Icons.flip_to_front)),
        IconButton(
            tooltip: 'Send backward',
            onPressed: () => _order(e, -1),
            icon: const Icon(Icons.flip_to_back)),
        IconButton(
            tooltip: 'Duplicate (Ctrl+D)',
            onPressed: _duplicate,
            icon: const Icon(Icons.copy_outlined)),
      ]),
      FilledButton.tonalIcon(
          onPressed: _delete,
          icon: const Icon(Icons.delete_outline),
          label: const Text('Delete this item')),
      const SizedBox(height: 12),
      SegmentedButton<String>(
        segments: [
          const ButtonSegment(value: 'front', label: Text('In front')),
          const ButtonSegment(value: 'behind', label: Text('Behind text')),
          if (e.isImage)
            const ButtonSegment(value: 'square', label: Text('Square')),
        ],
        selected: {e.square ? 'square' : (e.behind ? 'behind' : 'front')},
        onSelectionChanged: (v) {
          _record();
          setState(() {
            e.behind = v.first == 'behind';
            e.square = v.first == 'square';
            if (e.square) e.everyPage = false;
          });
        },
      ),
      if (e.square)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
              'Square: the text flows around the picture in the output '
              '(Exact preview shows it).',
              style: Theme.of(context).textTheme.bodySmall),
        ),
      if (!e.square) ...[
        const SizedBox(height: 8),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: true, label: Text('Every page')),
            ButtonSegment(value: false, label: Text('First page only')),
          ],
          selected: {e.everyPage},
          onSelectionChanged: (v) {
            _record();
            setState(() => e.everyPage = v.first);
          },
        ),
      ],
      const SizedBox(height: 12),
      if (!e.isImage) ...[
        TextFormField(
          key: ObjectKey(e),
          initialValue: e.data,
          minLines: 1,
          maxLines: 4,
          decoration: const InputDecoration(labelText: 'Text'),
          onChanged: (v) {
            _recordSoon();
            setState(() => _applyText(e, () => e.data = v));
          },
        ),
        const SizedBox(height: 12),
        _slider('Text size', e.fontSize, 6, 200,
            (v) => _applyText(e, () => e.fontSize = v.roundToDouble()),
            unit: ' pt'),
        if (e.angle == 0)
          _slider('Box width', e.width, 20, s.pageWidth * 1.5,
              (v) => e.width = v,
              unit: ' pt'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final c in colors)
            ChoiceChip(
              label: Icon(Icons.circle,
                  color: Color(int.parse('FF$c', radix: 16))),
              selected: e.color == c,
              onSelected: (_) {
                _record();
                setState(() => e.color = c);
              },
            ),
          FilterChip(
              label: const Text('Bold'),
              selected: e.bold,
              onSelected: (v) {
                _record();
                setState(() => _applyText(e, () => e.bold = v));
              }),
        ]),
        const SizedBox(height: 8),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'left', label: Text('Left')),
            ButtonSegment(value: 'center', label: Text('Center')),
            ButtonSegment(value: 'right', label: Text('Right')),
          ],
          selected: {e.align},
          onSelectionChanged: (v) {
            _record();
            setState(() => e.align = v.first);
          },
        ),
        const SizedBox(height: 12),
      ] else
        _slider('Width', e.width, 10, s.pageWidth * 1.5, (v) => e.width = v,
            unit: ' pt'),
      Text('Height: ${e.height.toStringAsFixed(0)} pt'
          '${e.isImage ? ' (follows the width)' : ''}'),
      _slider('From left', e.x, -e.width + 20, s.pageWidth - 20,
          (v) => e.x = v,
          unit: ' pt'),
      _slider('From top', e.y, -e.height + 20, s.pageHeight - 20,
          (v) => e.y = v,
          unit: ' pt'),
      _slider('Visibility', e.opacity * 100, 5, 100, (v) => e.opacity = v / 100,
          unit: ' %'),
      _slider('Rotation', e.angle, 0, 359, (v) => _setAngle(e, v.roundToDouble()),
          unit: '°'),
      Wrap(spacing: 8, runSpacing: 4, children: [
        OutlinedButton(
            onPressed: () {
              _record();
              setState(() => _setAngle(e, e.angle - 90));
            },
            child: const Text('Turn left 90°')),
        OutlinedButton(
            onPressed: () {
              _record();
              setState(() => _setAngle(e, e.angle + 90));
            },
            child: const Text('Turn right 90°')),
        OutlinedButton(
            onPressed: () {
              _record();
              setState(() => _setAngle(e, 0));
            },
            child: const Text('Straight')),
      ]),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 4, children: [
        TextButton(
            onPressed: () {
              _record();
              setState(() => e.x = (s.pageWidth - e.width) / 2);
            },
            child: const Text('Center across')),
        TextButton(
            onPressed: () {
              _record();
              setState(() => e.y = (s.pageHeight - e.height) / 2);
            },
            child: const Text('Center down')),
        if (e.isImage) ...[
          TextButton(
              onPressed: () {
                _record();
                setState(() {
                  e.width = s.pageWidth;
                  e.x = 0;
                });
              },
              child: const Text('Fit page width')),
          TextButton(
              onPressed: () {
                _record();
                setState(() {
                  e.width = s.contentWidth;
                  e.x = left * 72;
                });
              },
              child: const Text('Fit between margins')),
          TextButton(
              onPressed: () => _knockOutWhite(e),
              child: const Text('Remove white background')),
        ],
      ]),
      SwitchListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        title: const Text('Lock in place'),
        subtitle: const Text('Cannot be picked on the page by accident'),
        value: e.locked,
        onChanged: (v) {
          _record();
          setState(() => e.locked = v);
        },
      ),
    ];
  }
}

/// Dashed outline of the text area with faint lines of sample text.
class _BodyPainter extends CustomPainter {
  _BodyPainter(this.scale, this.setup, {this.bars = true});
  final double scale;
  final PageSetup setup;
  final bool bars;

  void _dashed(Canvas canvas, Offset a, Offset b, Paint paint) {
    final length = (b - a).distance;
    if (length == 0) return;
    final direction = (b - a) / length;
    for (var d = 0.0; d < length; d += 8) {
      canvas.drawLine(a + direction * d, a + direction * min(d + 4, length),
          paint);
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final l = setup.left * 72 * scale, t = setup.top * 72 * scale;
    final w = setup.contentWidth * scale, h = setup.contentHeight * scale;
    final bar = Paint()..color = const Color(0x1A607D8B);
    var y = t + 4 * scale;
    var i = 0;
    while (bars && y + 8 * scale < t + h) {
      final lineWidth = i % 7 == 6 ? w * 0.55 : w;
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(l, y, lineWidth, 7 * scale), const Radius.circular(2)),
          bar);
      y += 17 * scale;
      i++;
      if (i % 7 == 0) y += 12 * scale;
    }
    final line = Paint()
      ..color = const Color(0x99607D8B)
      ..strokeWidth = 1;
    final r = Rect.fromLTWH(l, t, w, h);
    _dashed(canvas, r.topLeft, r.topRight, line);
    _dashed(canvas, r.topRight, r.bottomRight, line);
    _dashed(canvas, r.bottomRight, r.bottomLeft, line);
    _dashed(canvas, r.bottomLeft, r.topLeft, line);
  }

  @override
  bool shouldRepaint(_BodyPainter old) => true;
}
