import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'photo_color_tools.dart';

/// Serializable edit recipe shared by preview and full-resolution export.
class PhotoEditRecipe {
  const PhotoEditRecipe({
    this.filter = 'No Filter',
    this.values = const {},
    this.turns = 0,
    this.flipX = false,
    this.flipY = false,
    this.aspect = 0,
    this.cropZoom = 1,
    this.cropX = 0,
    this.cropY = 0,
    this.cropBounds,
    this.mosaicBounds,
    this.mosaicSize = 35,
    this.filterStrength = 100,
    this.effectStrength = 100,
    this.effect = 'None',
    this.overlay,
    this.blend = .5,
    this.blendMode = 'Normal',
  });

  final String filter, effect, blendMode;
  final Map<String, double> values;
  final int turns;
  final bool flipX, flipY;
  final double aspect, cropZoom, cropX, cropY, blend;
  final Uint8List? overlay;
  final List<double>? cropBounds, mosaicBounds;
  final double mosaicSize, filterStrength, effectStrength;

  static final filters = ['No Filter', ...photoPresets.keys];
  static const blendModes = [
    'Normal',
    'Screen',
    'Multiply',
    'Overlay',
    'Soft Light',
    'Lighten',
    'Darken',
  ];
  static const adjustments = [
    'Temp',
    'Tint',
    'Exposure',
    'Contrast',
    'Highlights',
    'Shadows',
    'Whites',
    'Blacks',
    'Saturation',
    'Vibrance',
    'Clarity',
    'Sharpness',
    'Fade',
    'Vignette',
    'Grain',
    'Brightness',
    'Gamma',
    'Hue',
    'Texture',
    'Dehaze',
    'Noise Reduction',
    'Teal Grade',
    'Warm Grade',
  ];
  static const effects = [
    'None',
    'Soft Glow',
    'Sepia',
    'Matte',
    'Dramatic',
    'Duotone',
    'Light Leak',
    'Film Grain',
    'Radial Blur',
    'White Frame',
    'Black Frame',
    'Mosaic',
  ];

  PhotoEditRecipe copyWith({
    String? filter,
    Map<String, double>? values,
    int? turns,
    bool? flipX,
    bool? flipY,
    double? aspect,
    double? cropZoom,
    double? cropX,
    double? cropY,
    String? effect,
    Uint8List? overlay,
    bool clearOverlay = false,
    double? blend,
    String? blendMode,
    List<double>? cropBounds,
    bool clearCropBounds = false,
    List<double>? mosaicBounds,
    bool clearMosaic = false,
    double? mosaicSize,
    double? filterStrength,
    double? effectStrength,
  }) => PhotoEditRecipe(
    filter: filter ?? this.filter,
    values: values ?? this.values,
    turns: turns ?? this.turns,
    flipX: flipX ?? this.flipX,
    flipY: flipY ?? this.flipY,
    aspect: aspect ?? this.aspect,
    cropZoom: cropZoom ?? this.cropZoom,
    cropX: cropX ?? this.cropX,
    cropY: cropY ?? this.cropY,
    cropBounds: clearCropBounds ? null : cropBounds ?? this.cropBounds,
    mosaicBounds: clearMosaic ? null : mosaicBounds ?? this.mosaicBounds,
    mosaicSize: mosaicSize ?? this.mosaicSize,
    filterStrength: filterStrength ?? this.filterStrength,
    effectStrength: effectStrength ?? this.effectStrength,
    effect: effect ?? this.effect,
    overlay: clearOverlay ? null : overlay ?? this.overlay,
    blend: blend ?? this.blend,
    blendMode: blendMode ?? this.blendMode,
  );
}

typedef PhotoRenderRequest = ({
  Uint8List bytes,
  PhotoEditRecipe recipe,
  int maxSide,
  int quality,
});

img.Image _decode(Uint8List bytes) {
  img.Image? decoded;
  try {
    final decoder = img.findDecoderForData(bytes);
    final info = decoder?.startDecode(bytes);
    if (decoder == null || info == null)
      throw const FormatException(
        'Unsupported photo format. Use JPEG, PNG or WebP.',
      );
    if (info.width * info.height > 80000000)
      throw const FormatException(
        'Photo exceeds the 80 megapixel editing limit.',
      );
    decoded = decoder.decodeFrame(0);
  } on FormatException {
    rethrow;
  } catch (_) {
    throw const FormatException('Invalid or unsupported photo format.');
  }
  if (decoded == null) throw const FormatException('Unable to decode photo.');
  if (decoded.width * decoded.height > 80000000)
    throw const FormatException(
      'Photo exceeds the 80 megapixel editing limit.',
    );
  return img.bakeOrientation(decoded).convert(numChannels: 3);
}

img.Image _resize(img.Image image, int maxSide) {
  if (maxSide <= 0 || math.max(image.width, image.height) <= maxSide) {
    return image;
  }
  return image.width >= image.height
      ? img.copyResize(
          image,
          width: maxSide,
          interpolation: img.Interpolation.average,
        )
      : img.copyResize(
          image,
          height: maxSide,
          interpolation: img.Interpolation.average,
        );
}

Uint8List preparePhotoPreview(Uint8List bytes) =>
    img.encodeJpg(_resize(_decode(bytes), 1200), quality: 94);

Uint8List preparePhotoOverlay(Uint8List bytes) =>
    img.encodeJpg(_resize(_decode(bytes), 4096), quality: 96);

Map<String, Uint8List> photoFilterThumbnails(Uint8List bytes) {
  final tiny = img.encodeJpg(_resize(_decode(bytes), 160), quality: 94);
  return {
    for (final filter in PhotoEditRecipe.filters)
      filter: renderPhoto((
        bytes: tiny,
        recipe: PhotoEditRecipe(filter: filter),
        maxSide: 160,
        quality: 82,
      )),
    for (final effect in PhotoEditRecipe.effects.where((e) => e != 'Mosaic'))
      'effect:$effect': renderPhoto((
        bytes: tiny,
        recipe: PhotoEditRecipe(effect: effect),
        maxSide: 160,
        quality: 82,
      )),
  };
}

(int, int) photoDimensions(Uint8List bytes) {
  final image = _decode(bytes);
  return (image.width, image.height);
}

double _clamp(num value) => value.clamp(0, 255).toDouble();

Map<String, double> _preset(String filter) => photoPresets[filter] ?? const {};

/// All operations are deterministic; no screenshot capture or thumbnail export.
Uint8List renderPhoto(PhotoRenderRequest request) {
  final recipe = request.recipe;
  var image = _resize(_decode(request.bytes), request.maxSide);
  final turns = recipe.turns % 4;
  if (turns != 0) image = img.copyRotate(image, angle: turns * 90);
  if (recipe.flipX) image = img.flipHorizontal(image);
  if (recipe.flipY) image = img.flipVertical(image);
  final target = recipe.aspect > 0 ? recipe.aspect : image.width / image.height;
  var w = math.min(image.width.toDouble(), image.height * target);
  var h = w / target;
  w /= recipe.cropZoom.clamp(1, 4);
  h /= recipe.cropZoom.clamp(1, 4);
  final bounds = recipe.cropBounds;
  if (bounds != null && bounds.length == 4) {
    final x = (bounds[0] * image.width).round().clamp(0, image.width - 1);
    final y = (bounds[1] * image.height).round().clamp(0, image.height - 1);
    final right = (bounds[2] * image.width).round().clamp(x + 1, image.width);
    final bottom = (bounds[3] * image.height).round().clamp(
      y + 1,
      image.height,
    );
    image = img.copyCrop(
      image,
      x: x,
      y: y,
      width: right - x,
      height: bottom - y,
    );
  } else {
    final width = w.round().clamp(1, image.width);
    final height = h.round().clamp(1, image.height);
    if (width != image.width || height != image.height) {
      image = img.copyCrop(
        image,
        x: ((image.width - width) * (recipe.cropX + 1) / 2).round().clamp(
          0,
          image.width - width,
        ),
        y: ((image.height - height) * (recipe.cropY + 1) / 2).round().clamp(
          0,
          image.height - height,
        ),
        width: width,
        height: height,
      );
    }
  }

  final preset = _preset(recipe.filter);
  double v(String name) =>
      ((preset[name] ?? 0) * recipe.filterStrength / 100 +
              (recipe.values[name] ?? 0))
          .clamp(-100, 100) /
      100;
  final temp = v('Temp') * 35, tint = v('Tint') * 25;
  final exposure = math.pow(2, v('Exposure') * 2).toDouble();
  final contrast = 1 + v('Contrast') * .75 + v('Dehaze') * .20;
  final brightness = v('Brightness') * 35;
  final gamma = math.pow(2, -v('Gamma')).toDouble();
  final mix = [
    for (final color in mixColors)
      (v('$color Hue'), v('$color Saturation'), v('$color Luminance')),
  ];
  final hasMix = mix.any((m) => m.$1 != 0 || m.$2 != 0 || m.$3 != 0);
  final hasCurve = curveNames.any((name) => v(name) != 0);
  final curve = hasCurve ? makeToneCurve(v) : null;
  final teal = v('Teal Grade') * 24, warm = v('Warm Grade') * 24;
  final exposureLut = List<double>.generate(256, (i) {
    final srgb = i / 255;
    final linear = srgb <= .04045
        ? srgb / 12.92
        : math.pow((srgb + .055) / 1.055, 2.4).toDouble();
    final ev = unit(linear * exposure);
    final out = ev <= .0031308
        ? ev * 12.92
        : 1.055 * math.pow(ev, 1 / 2.4) - .055;
    return math.pow(unit(out), gamma).toDouble() * 255;
  });
  final highlights = v('Highlights') * 85, shadows = v('Shadows') * 85;
  final whites = v('Whites') * 55, blacks = v('Blacks') * 55;
  final saturation = 1 + v('Saturation'), vibrance = v('Vibrance');
  final fade = v('Fade') * 35, vignette = v('Vignette') * .65;
  final grain = v('Grain') * 35;
  final effect = recipe.effect;
  final random = math.Random(42);
  final hasColor =
      preset.isNotEmpty ||
      recipe.values.values.any((n) => n != 0) ||
      (effect != 'None' && effect != 'Mosaic');
  if (hasColor) {
    for (final p in image) {
      double r = p.r.toDouble(), g = p.g.toDouble(), b = p.b.toDouble();
      final lum = (r * .2126 + g * .7152 + b * .0722) / 255;
      final tonal =
          highlights * lum * lum +
          shadows * (1 - lum) * (1 - lum) +
          whites * math.pow(lum, 5) +
          blacks * math.pow(1 - lum, 5);
      final shade = (1 - lum) * (1 - lum), light = lum * lum;
      r =
          (exposureLut[r.round().clamp(0, 255)] - 128) * contrast +
          128 +
          tonal +
          temp +
          tint * .4 +
          brightness -
          teal * shade +
          warm * light;
      g =
          (exposureLut[g.round().clamp(0, 255)] - 128) * contrast +
          128 +
          tonal -
          tint +
          brightness +
          teal * shade * .55 +
          warm * light * .2;
      b =
          (exposureLut[b.round().clamp(0, 255)] - 128) * contrast +
          128 +
          tonal -
          temp +
          tint * .4 +
          brightness +
          teal * shade -
          warm * light;
      final grey = r * .2126 + g * .7152 + b * .0722;
      final spread =
          (math.max(r, math.max(g, b)) - math.min(r, math.min(g, b))).clamp(
            0,
            255,
          ) /
          255;
      final sat = saturation * (1 + vibrance * (1 - spread));
      r = grey + (r - grey) * sat;
      g = grey + (g - grey) * sat;
      b = grey + (b - grey) * sat;
      if (hasMix) {
        final mixed = mixRgb(unit(r / 255), unit(g / 255), unit(b / 255), mix);
        r = mixed.$1 * 255;
        g = mixed.$2 * 255;
        b = mixed.$3 * 255;
      }
      if (curve != null) {
        r = curve[r.round().clamp(0, 255)] * 255;
        g = curve[g.round().clamp(0, 255)] * 255;
        b = curve[b.round().clamp(0, 255)] * 255;
      }
      final beforeR = r, beforeG = g, beforeB = b;
      if (effect == 'Sepia') {
        final rr = r * .393 + g * .769 + b * .189,
            gg = r * .349 + g * .686 + b * .168,
            bb = r * .272 + g * .534 + b * .131;
        r = rr;
        g = gg;
        b = bb;
      } else if (effect == 'Matte') {
        r = r * .82 + 24;
        g = g * .82 + 24;
        b = b * .82 + 24;
      } else if (effect == 'Dramatic') {
        r = (r - 128) * 1.35 + 128;
        g = (g - 128) * 1.35 + 128;
        b = (b - 128) * 1.35 + 128;
      } else if (effect == 'Duotone') {
        final y = unit((r * .2126 + g * .7152 + b * .0722) / 255);
        r = 18 + 229 * y;
        g = 35 + 145 * y;
        b = 75 + 76 * y;
      } else if (effect == 'Light Leak') {
        final dx = p.x / image.width, dy = p.y / image.height;
        final leak =
            math.exp(-((dx - .10) * (dx - .10) + (dy - .12) * (dy - .12)) * 9) *
            .58;
        r = r + (255 - r) * leak;
        g = g + (160 - g) * leak * .7;
        b = b + (80 - b) * leak * .45;
      } else if (effect == 'Film Grain') {
        final n = (random.nextDouble() - .5) * 48;
        r += n;
        g += n;
        b += n;
      } else if (effect == 'White Frame' || effect == 'Black Frame') {
        final border = math.max(
          1,
          (math.min(image.width, image.height) * .045).round(),
        );
        if (p.x < border ||
            p.y < border ||
            p.x >= image.width - border ||
            p.y >= image.height - border) {
          r = g = b = effect == 'White Frame' ? 255.0 : 0.0;
        }
      }
      final effectAmount = recipe.effectStrength.clamp(0, 100) / 100;
      r = beforeR + (r - beforeR) * effectAmount;
      g = beforeG + (g - beforeG) * effectAmount;
      b = beforeB + (b - beforeB) * effectAmount;
      final dx = (p.x - image.width / 2) / math.max(1, image.width / 2);
      final dy = (p.y - image.height / 2) / math.max(1, image.height / 2);
      final edge = 1 - vignette * (dx * dx + dy * dy) / 2;
      final noise = grain == 0 ? 0.0 : (random.nextDouble() - .5) * grain;
      p.setRgb(
        _clamp((r * (1 - fade / 255) + fade) * edge + noise),
        _clamp((g * (1 - fade / 255) + fade) * edge + noise),
        _clamp((b * (1 - fade / 255) + fade) * edge + noise),
      );
    }
  }
  if (v('Hue') != 0) image = img.adjustColor(image, hue: v('Hue') * 180);
  image = applyDetail(
    image,
    clarity: v('Clarity'),
    texture: v('Texture'),
    noise: math.max(0, v('Noise Reduction')),
    sharpness: v('Sharpness'),
  );
  if ((effect == 'Soft Glow' || effect == 'Radial Blur') &&
      recipe.effectStrength > 0) {
    final scale = math.min(1.0, 700 / math.max(image.width, image.height));
    final proxy = img.copyResize(
      image,
      width: math.max(1, (image.width * scale).round()),
      height: math.max(1, (image.height * scale).round()),
    );
    final blur = img.gaussianBlur(
      proxy,
      radius: effect == 'Soft Glow' ? 6 : 14,
    );
    final strength = unit(recipe.effectStrength / 100);
    for (final p in image) {
      final q = blur.getPixel(
        (p.x * scale).floor().clamp(0, blur.width - 1),
        (p.y * scale).floor().clamp(0, blur.height - 1),
      );
      final distance = math.sqrt(
        math.pow((p.x - image.width / 2) / (image.width / 2), 2) +
            math.pow((p.y - image.height / 2) / (image.height / 2), 2),
      );
      final a = effect == 'Soft Glow'
          ? strength * .32 * smooth(q.luminance / 255)
          : strength * smooth((distance - .35) / .7);
      p.setRgb(
        _clamp(p.r + (q.r - p.r) * a),
        _clamp(p.g + (q.g - p.g) * a),
        _clamp(p.b + (q.b - p.b) * a),
      );
    }
  }
  if (recipe.overlay != null) {
    final overlay = _decode(recipe.overlay!);
    final targetRatio = image.width / image.height;
    final cropWidth = math
        .min(overlay.width, (overlay.height * targetRatio).round())
        .clamp(1, overlay.width);
    final cropHeight = math
        .min(overlay.height, (cropWidth / targetRatio).round())
        .clamp(1, overlay.height);
    final second = img.copyResize(
      img.copyCrop(
        overlay,
        x: (overlay.width - cropWidth) ~/ 2,
        y: (overlay.height - cropHeight) ~/ 2,
        width: cropWidth,
        height: cropHeight,
      ),
      width: image.width,
      height: image.height,
      interpolation: img.Interpolation.linear,
    );
    final alpha = recipe.blend.clamp(0, 1);
    for (final p in image) {
      final q = second.getPixel(p.x, p.y);
      double blendChannel(num first, num second) {
        final a = first / 255, b = second / 255;
        final mixed = switch (recipe.blendMode) {
          'Screen' => 1 - (1 - a) * (1 - b),
          'Multiply' => a * b,
          'Overlay' => a < .5 ? 2 * a * b : 1 - 2 * (1 - a) * (1 - b),
          'Soft Light' => (1 - 2 * b) * a * a + 2 * b * a,
          'Lighten' => math.max(a, b),
          'Darken' => math.min(a, b),
          _ => b,
        };
        return _clamp((a + (mixed - a) * alpha) * 255);
      }

      p.setRgb(
        blendChannel(p.r, q.r),
        blendChannel(p.g, q.g),
        blendChannel(p.b, q.b),
      );
    }
  }
  // Mosaic is applied last so an overlay never exposes previously pixelated content.
  final region =
      recipe.mosaicBounds ??
      (effect == 'Mosaic' ? const [0.0, 0.0, 1.0, 1.0] : null);
  if (region != null && region.length == 4) {
    final left = (region[0] * image.width).round().clamp(0, image.width - 1);
    final top = (region[1] * image.height).round().clamp(0, image.height - 1);
    final right = (region[2] * image.width).round().clamp(
      left + 1,
      image.width,
    );
    final bottom = (region[3] * image.height).round().clamp(
      top + 1,
      image.height,
    );
    final block = math.max(
      4,
      (math.min(image.width, image.height) *
              recipe.mosaicSize.clamp(5, 100) /
              1200)
          .round(),
    );
    for (var y = top; y < bottom; y += block) {
      for (var x = left; x < right; x += block) {
        final c = image.getPixel(x, y);
        final r = c.r, g = c.g, b = c.b;
        for (var j = y; j < math.min(y + block, bottom); j++) {
          for (var i = x; i < math.min(x + block, right); i++) {
            image.setPixelRgb(i, j, r, g, b);
          }
        }
      }
    }
  }
  return img.encodeJpg(image, quality: request.quality.clamp(1, 100));
}
