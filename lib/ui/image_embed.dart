import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import '../core/images.dart';

/// Shows images in the editor. Tap an image to change its width.
class ImageEmbed extends EmbedBuilder {
  @override
  String get key => 'image';

  @override
  Widget build(BuildContext context, EmbedContext embedContext) {
    final picture =
        Picture.fromUri(embedContext.node.value.data.toString());
    if (picture == null) return const Icon(Icons.broken_image_outlined);
    final image = Image.memory(picture.bytes,
        width: picture.width, fit: BoxFit.contain, gaplessPlayback: true);
    if (embedContext.readOnly) return image;
    return GestureDetector(
      onTap: () async {
        final offset = embedContext.node.documentOffset;
        final width = await askWidth(context, picture.width);
        if (width == null) return;
        embedContext.controller.replaceText(
            offset,
            1,
            BlockEmbed.image(picture.resized(width).uri),
            TextSelection.collapsed(offset: offset + 1));
      },
      child: image,
    );
  }
}

Future<double?> askWidth(BuildContext context, double current) {
  var width = current.clamp(30, 600).toDouble();
  return showDialog<double>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) => AlertDialog(
        title: const Text('Image width'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('${(width / 72).toStringAsFixed(1)} inch'),
          Slider(
              min: 30,
              max: 600,
              value: width,
              onChanged: (v) => update(() => width = v)),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, width),
              child: const Text('Apply')),
        ],
      ),
    ),
  );
}
