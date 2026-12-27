import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:pro_image_editor/pro_image_editor.dart' as studio;

/// Offline, first-party stickers; no external assets or photo uploads.
class StudioStickerPicker extends StatefulWidget {
  const StudioStickerPicker({
    super.key,
    required this.setLayer,
    required this.controller,
  });
  final void Function(studio.WidgetLayer) setLayer;
  final ScrollController controller;
  @override
  State<StudioStickerPicker> createState() => _StudioStickerPickerState();
}

class _StudioStickerPickerState extends State<StudioStickerPicker> {
  bool _loading = false;
  String? _error;
  static const _stickers = <(String, IconData, Color)>[
    ('Love', Icons.favorite, Color(0xffff8ba3)),
    ('Sparkle', Icons.auto_awesome, Color(0xffffd780)),
    ('Celebrate', Icons.celebration, Color(0xffc9a5ff)),
    ('Flowers', Icons.local_florist, Color(0xfff7b9d0)),
    ('Camera', Icons.photo_camera, Color(0xffc1d5ff)),
    ('Star', Icons.star_rounded, Color(0xffffd36a)),
    ('Music', Icons.music_note, Color(0xff8dd7ff)),
    ('Party', Icons.cake, Color(0xfff9b8a0)),
    ('Travel', Icons.flight_takeoff, Color(0xffb6e2df)),
    ('Sunshine', Icons.wb_sunny, Color(0xffffd780)),
    ('Cheers', Icons.wine_bar, Color(0xffeac5ff)),
    ('Gift', Icons.card_giftcard, Color(0xffedb2b9)),
  ];
  static const _labels = [
    'Just married',
    'Best day ever',
    'Thank you',
    'Made with love',
    'Memories',
    'Congratulations',
  ];
  Widget _symbol(IconData icon, Color color) => SizedBox.square(
    dimension: 96,
    child: Center(child: Icon(icon, color: color, size: 72)),
  );
  Widget _label(String text) => Container(
    width: 180,
    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
    decoration: BoxDecoration(
      color: const Color(0xfff8f1df),
      borderRadius: BorderRadius.circular(9),
      border: Border.all(color: const Color(0xffad8b56), width: 1.5),
    ),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: const TextStyle(
        fontFamily: 'serif',
        fontWeight: FontWeight.w700,
        fontSize: 19,
        color: Color(0xff574227),
      ),
    ),
  );
  void _insert(Widget child, {double width = 100}) {
    widget.setLayer(studio.WidgetLayer(widget: child, width: width));
  }

  Future<void> _import() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final file = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (file == null) return;
      if (await file.length() > 20 * 1024 * 1024) {
        throw const FormatException('Choose an image under 20 MB.');
      }
      final bytes = await compute(
        prepareStudioSticker,
        await file.readAsBytes(),
      );
      if (!mounted) return;
      final provider = MemoryImage(bytes);
      await precacheImage(provider, context);
      if (!mounted) return;
      _insert(
        Image(image: provider, fit: BoxFit.contain, width: 160),
        width: 160,
      );
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = e is FormatException
              ? e.message.toString()
              : 'Unable to open this image.',
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    controller: widget.controller,
    padding: const EdgeInsets.fromLTRB(18, 4, 18, 28),
    children: [
      const Text(
        'Stickers & overlays',
        style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 5),
      const Text(
        'Add an accent or import your own logo. Move, resize and rotate it on the photo.',
        style: TextStyle(color: Colors.white60, fontSize: 13),
      ),
      const SizedBox(height: 16),
      FilledButton.icon(
        onPressed: _loading ? null : _import,
        icon: _loading
            ? const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.add_photo_alternate_outlined),
        label: Text(_loading ? 'Preparing image...' : 'Import photo / logo'),
      ),
      if (_error != null)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(_error!, style: const TextStyle(color: Colors.redAccent)),
        ),
      const SizedBox(height: 18),
      const Text('Decorations', style: TextStyle(fontWeight: FontWeight.w600)),
      const SizedBox(height: 8),
      GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: _stickers.length,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 4,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 0.96,
        ),
        itemBuilder: (context, index) {
          final (label, icon, color) = _stickers[index];
          return Material(
            color: const Color(0xff202124),
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              key: ValueKey('studio-sticker-$label'),
              borderRadius: BorderRadius.circular(12),
              onTap: _loading ? null : () => _insert(_symbol(icon, color)),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 30, color: color),
                  const SizedBox(height: 5),
                  Text(
                    label,
                    style: const TextStyle(fontSize: 10),
                    maxLines: 1,
                  ),
                ],
              ),
            ),
          );
        },
      ),
      const SizedBox(height: 18),
      const Text('Event labels', style: TextStyle(fontWeight: FontWeight.w600)),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final label in _labels)
            ActionChip(
              label: Text(label),
              onPressed: _loading
                  ? null
                  : () => _insert(_label(label), width: 180),
            ),
        ],
      ),
    ],
  );
}

Uint8List prepareStudioSticker(Uint8List bytes) {
  final decoder = img.findDecoderForData(bytes);
  final info = decoder?.startDecode(bytes);
  if (decoder == null || info == null) {
    throw const FormatException('Unsupported image. Use PNG, JPEG or WebP.');
  }
  if (info.width * info.height > 40000000) {
    throw const FormatException('Sticker image is too large.');
  }
  final decoded = decoder.decodeFrame(0);
  if (decoded == null) {
    throw const FormatException('Unable to decode sticker image.');
  }
  var image = img.bakeOrientation(decoded);
  if (image.width > 2048 || image.height > 2048) {
    image = image.width >= image.height
        ? img.copyResize(image, width: 2048)
        : img.copyResize(image, height: 2048);
  }
  return img.encodePng(image);
}
