import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import '../core/images.dart';

/// Shows images in the editor. Click an image to get corner handles that
/// change its size, and options to put it in front of the text, behind the
/// text or with the text flowing around it.
class ImageEmbed extends EmbedBuilder {
  ImageEmbed({required this.onFloat, required this.maxWidth});

  /// Called with the image, its place in the text and "front", "behind" or
  /// "square" when the image is turned into a free picture.
  final void Function(String uri, int offset, String wrap) onFloat;

  /// The width of the text area in points.
  final double maxWidth;

  @override
  String get key => 'image';

  @override
  Widget build(BuildContext context, EmbedContext embedContext) {
    final uri = embedContext.node.value.data.toString();
    final picture = Picture.fromUri(uri);
    if (picture == null) return const Icon(Icons.broken_image_outlined);
    if (embedContext.readOnly) {
      return Image.memory(picture.bytes,
          width: picture.width, fit: BoxFit.contain, gaplessPlayback: true);
    }
    return _InlineImage(
        picture: picture,
        embed: embedContext,
        maxWidth: maxWidth,
        onFloat: onFloat);
  }
}

class _InlineImage extends StatefulWidget {
  const _InlineImage(
      {required this.picture,
      required this.embed,
      required this.maxWidth,
      required this.onFloat});
  final Picture picture;
  final EmbedContext embed;
  final double maxWidth;
  final void Function(String uri, int offset, String wrap) onFloat;

  @override
  State<_InlineImage> createState() => _InlineImageState();
}

class _InlineImageState extends State<_InlineImage> {
  bool selected = false;
  late double width = widget.picture.width;

  int get offset => widget.embed.node.documentOffset;

  /// Writes the new width into the text.
  void _apply() {
    if (width == widget.picture.width) return;
    widget.embed.controller.replaceText(
        offset,
        1,
        BlockEmbed.image(widget.picture.resized(width).uri),
        TextSelection.collapsed(offset: offset + 1));
  }

  void _delete() => widget.embed.controller.replaceText(
      offset, 1, '', TextSelection.collapsed(offset: offset));

  /// A square handle in a corner; [sign] is 1 on the right, -1 on the left.
  Widget _handle(int sign, Alignment where) => Align(
        alignment: where,
        child: MouseRegion(
          cursor: sign == 1 && where.y == 1 || sign == -1 && where.y == -1
              ? SystemMouseCursors.resizeUpLeftDownRight
              : SystemMouseCursors.resizeUpRightDownLeft,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanUpdate: (d) => setState(() => width =
                (width + sign * d.delta.dx).clamp(30.0, widget.maxWidth)),
            onPanEnd: (_) => _apply(),
            onPanCancel: _apply,
            child: Container(
              width: 16,
              height: 16,
              decoration: BoxDecoration(
                  color: Colors.blue,
                  border: Border.all(color: Colors.white, width: 2),
                  boxShadow: const [
                    BoxShadow(color: Colors.black45, blurRadius: 3)
                  ]),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final uri = widget.picture.uri;
    final image = Image.memory(widget.picture.bytes,
        width: width, fit: BoxFit.contain, gaplessPlayback: true);
    final picture = GestureDetector(
      onTap: () => setState(() => selected = true),
      child: selected
          ? Stack(children: [
              image,
              Positioned.fill(
                  child: IgnorePointer(
                      child: DecoratedBox(
                          decoration: BoxDecoration(
                              border:
                                  Border.all(color: Colors.blue, width: 1.5))))),
              Positioned.fill(child: _handle(1, Alignment.bottomRight)),
              Positioned.fill(child: _handle(-1, Alignment.bottomLeft)),
              Positioned.fill(child: _handle(1, Alignment.topRight)),
              Positioned.fill(child: _handle(-1, Alignment.topLeft)),
            ])
          : image,
    );
    return TapRegion(
      onTapOutside: (_) {
        if (selected) setState(() => selected = false);
      },
      child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            picture,
            if (selected)
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Wrap(spacing: 6, runSpacing: 4, children: [
                    ActionChip(
                        avatar: const Icon(Icons.format_align_left, size: 16),
                        label: const Text('Square (text wraps)'),
                        onPressed: () => widget.onFloat(uri, offset, 'square')),
                    ActionChip(
                        avatar: const Icon(Icons.flip_to_front, size: 16),
                        label: const Text('In front of text'),
                        onPressed: () => widget.onFloat(uri, offset, 'front')),
                    ActionChip(
                        avatar: const Icon(Icons.flip_to_back, size: 16),
                        label: const Text('Behind text'),
                        onPressed: () => widget.onFloat(uri, offset, 'behind')),
                    ActionChip(
                        avatar: const Icon(Icons.fit_screen, size: 16),
                        label: const Text('Fit text width'),
                        onPressed: () => setState(() {
                              width = widget.maxWidth;
                              _apply();
                            })),
                    ActionChip(
                        avatar: const Icon(Icons.delete_outline, size: 16),
                        label: const Text('Delete'),
                        onPressed: _delete),
                  ]),
                ),
              ),
          ]),
    );
  }
}
