import 'dart:math' as math;
import 'dart:typed_data';
import 'package:image/image.dart' as img;

/// Original, locally authored presets for wedding and event photography.
const photoPresetGroups = <String, List<String>>{
  'Portrait': [
    'Pure White',
    'Rosy Glow',
    'Natural Film',
    'Soft Portrait',
    'Bridal',
    'Fine Art',
  ],
  'Film': [
    'Classic Film',
    'Warm Vintage',
    'Cinema Teal',
    'Muted Film',
    'Analog Gold',
    'Faded Film',
  ],
  'Travel': [
    'Texture Travel',
    'Golden Hour',
    'Cool Tone',
    'Ocean',
    'Forest',
    'Desert',
  ],
  'Event': [
    'Cinematic',
    'Stage Lights',
    'Night Event',
    'Clean Flash',
    'Indoor Warm',
    'Editorial',
  ],
  'B&W': ['Black & White', 'Silver', 'Noir', 'Soft Mono'],
};
const photoPresets = <String, Map<String, double>>{
  'Classic Film': {'Contrast': 18, 'Saturation': -9, 'Fade': 12, 'Temp': 8},
  'Texture Travel': {'Contrast': 15, 'Texture': 22, 'Temp': 12, 'Vibrance': 13},
  'Pure White': {
    'Exposure': 12,
    'Highlights': -14,
    'Shadows': 20,
    'Saturation': -12,
  },
  'Rosy Glow': {'Tint': 14, 'Temp': 6, 'Exposure': 6, 'Contrast': -7},
  'Natural Film': {'Contrast': 8, 'Vibrance': 15, 'Highlights': -12},
  'Warm Vintage': {'Temp': 23, 'Fade': 20, 'Saturation': -15, 'Vignette': 17},
  'Cool Tone': {'Temp': -21, 'Tint': 5, 'Contrast': 12},
  'Black & White': {'Saturation': -100, 'Contrast': 18},
  'Golden Hour': {'Temp': 28, 'Tint': 7, 'Highlights': -16, 'Vibrance': 18},
  'Cinematic': {'Temp': -12, 'Contrast': 23, 'Shadows': -10, 'Vignette': 25},
  'Soft Portrait': {
    'Texture': -18,
    'Clarity': -10,
    'Shadows': 12,
    'Highlights': -12,
    'Temp': 6,
  },
  'Bridal': {
    'Exposure': 10,
    'Highlights': -22,
    'Shadows': 18,
    'Whites': 10,
    'Saturation': -8,
    'Temp': 4,
  },
  'Fine Art': {
    'Contrast': -8,
    'Saturation': -20,
    'Fade': 12,
    'Tint': 5,
    'Highlights': -15,
  },
  'Cinema Teal': {
    'Contrast': 18,
    'Shadows': -8,
    'Teal Grade': 28,
    'Warm Grade': 18,
  },
  'Muted Film': {'Saturation': -27, 'Fade': 17, 'Temp': -5, 'Grain': 12},
  'Analog Gold': {'Temp': 19, 'Warm Grade': 12, 'Grain': 16, 'Contrast': 9},
  'Faded Film': {'Fade': 32, 'Contrast': -12, 'Saturation': -12, 'Grain': 15},
  'Ocean': {'Temp': -15, 'Vibrance': 22, 'Blue Saturation': 18, 'Dehaze': 9},
  'Forest': {
    'Green Saturation': 15,
    'Green Luminance': -12,
    'Temp': 6,
    'Dehaze': 12,
  },
  'Desert': {
    'Temp': 23,
    'Yellow Saturation': -17,
    'Fade': 9,
    'Orange Luminance': 14,
  },
  'Stage Lights': {
    'Highlights': -24,
    'Blacks': -15,
    'Vibrance': 18,
    'Contrast': 10,
  },
  'Night Event': {
    'Exposure': 8,
    'Shadows': 24,
    'Noise Reduction': 22,
    'Highlights': -17,
  },
  'Clean Flash': {
    'Temp': -4,
    'Tint': 3,
    'Highlights': -18,
    'Whites': 8,
    'Texture': 8,
  },
  'Indoor Warm': {'Temp': -18, 'Tint': 5, 'Shadows': 15, 'Exposure': 5},
  'Editorial': {
    'Contrast': 18,
    'Saturation': -18,
    'Blacks': -12,
    'Texture': 12,
  },
  'Silver': {'Saturation': -100, 'Shadows': 16, 'Whites': 15, 'Contrast': 12},
  'Noir': {'Saturation': -100, 'Contrast': 38, 'Blacks': -20, 'Vignette': 30},
  'Soft Mono': {
    'Saturation': -100,
    'Contrast': -14,
    'Fade': 20,
    'Highlights': -10,
  },
};
const mixColors = [
  'Red',
  'Orange',
  'Yellow',
  'Green',
  'Aqua',
  'Blue',
  'Purple',
  'Magenta',
];
const mixCenters = [0.0, 30.0, 60.0, 120.0, 180.0, 225.0, 275.0, 320.0];
const mixWidths = [38.0, 35.0, 45.0, 65.0, 55.0, 48.0, 45.0, 42.0];
const curveNames = [
  'Curve black',
  'Curve shadows',
  'Curve midtones',
  'Curve highlights',
  'Curve white',
];

double unit(num n) => n.clamp(0.0, 1.0).toDouble();
double smooth(double x) {
  x = unit(x);
  return x * x * (3 - 2 * x);
}

double _lerp(double a, double b, double t) => a + (b - a) * t;
double _hueDistance(double a, double b) => ((a - b + 540) % 360 - 180).abs();

/// A monotonic, piecewise linear tone curve. Points cannot cross each other.
List<double> makeToneCurve(double Function(String) value) {
  final points = <double>[
    for (var i = 0; i < 5; i++) unit(i / 4 + value(curveNames[i]) * .25),
  ];
  for (var i = 1; i < 5; i++) {
    points[i] = math.max(points[i], points[i - 1]);
  }
  return List.generate(256, (i) {
    final pos = i / 255 * 4;
    final j = pos.floor().clamp(0, 3);
    return _lerp(points[j], points[j + 1], pos - j);
  });
}

/// HSL adjustments use overlapping smooth hue weights to avoid hard boundaries.
(double, double, double) mixRgb(
  double r,
  double g,
  double b,
  List<(double, double, double)> mix,
) {
  final hi = math.max(r, math.max(g, b)), lo = math.min(r, math.min(g, b));
  final d = hi - lo, l = (hi + lo) / 2;
  if (d < .00001) return (r, g, b);
  var h = hi == r
      ? 60 * ((g - b) / d % 6)
      : hi == g
      ? 60 * ((b - r) / d + 2)
      : 60 * ((r - g) / d + 4);
  h = (h + 360) % 360;
  var s = d / (1 - (2 * l - 1).abs());
  var dh = 0.0, ds = 0.0, dl = 0.0;
  for (var i = 0; i < mix.length; i++) {
    final weight = smooth(1 - _hueDistance(h, mixCenters[i]) / mixWidths[i]);
    dh += mix[i].$1 * weight * 65;
    ds += mix[i].$2 * weight;
    dl += mix[i].$3 * weight;
  }
  h = (h + dh + 360) % 360;
  s = unit(s * (1 + ds));
  final nl = unit(l + dl * .28 * smooth(s * 3));
  final c = (1 - (2 * nl - 1).abs()) * s,
      x = c * (1 - ((h / 60) % 2 - 1).abs()),
      m = nl - c / 2;
  final rgb = switch ((h / 60).floor()) {
    0 => (c, x, 0.0),
    1 => (x, c, 0.0),
    2 => (0.0, c, x),
    3 => (0.0, x, c),
    4 => (x, 0.0, c),
    _ => (c, 0.0, x),
  };
  return (unit(rgb.$1 + m), unit(rgb.$2 + m), unit(rgb.$3 + m));
}

/// Small proxy for local contrast, detail and noise reduction; the original
/// pixels are blended with a scale-relative blurred proxy, not replaced by it.
img.Image applyDetail(
  img.Image image, {
  required double clarity,
  required double texture,
  required double noise,
  required double sharpness,
}) {
  if (clarity == 0 && texture == 0 && noise == 0 && sharpness == 0) {
    return image;
  }
  if (noise > 0) {
    final blurred = img.gaussianBlur(img.Image.from(image), radius: 1);
    for (final p in image) {
      final q = blurred.getPixel(p.x, p.y);
      final diff = (p.luminance - q.luminance).abs() / 255;
      final amount = noise * .8 * (1 - smooth(diff * 7));
      p.setRgb(
        _lerp(p.r.toDouble(), q.r.toDouble(), amount),
        _lerp(p.g.toDouble(), q.g.toDouble(), amount),
        _lerp(p.b.toDouble(), q.b.toDouble(), amount),
      );
    }
  }
  if (clarity != 0 || texture != 0) {
    final factor = math.min(1.0, 500 / math.max(image.width, image.height));
    final small = img.copyResize(
      image,
      width: math.max(1, (image.width * factor).round()),
      height: math.max(1, (image.height * factor).round()),
    );
    final fine = img.gaussianBlur(img.Image.from(small), radius: 2);
    final broad = img.gaussianBlur(img.Image.from(small), radius: 8);
    for (final p in image) {
      final x = (p.x * factor).floor().clamp(0, small.width - 1),
          y = (p.y * factor).floor().clamp(0, small.height - 1);
      final f = fine.getPixel(x, y).luminance.toDouble(),
          b = broad.getPixel(x, y).luminance.toDouble(),
          s = small.getPixel(x, y).luminance.toDouble();
      final amount = (s - b) * clarity * .65 + (s - f) * texture * .85;
      p.setRgb(
        (p.r + amount).clamp(0, 255),
        (p.g + amount).clamp(0, 255),
        (p.b + amount).clamp(0, 255),
      );
    }
  }
  if (sharpness > 0) {
    final s = sharpness * .45;
    return img.convolution(
      image,
      filter: [0, -s, 0, -s, 1 + 4 * s, -s, 0, -s, 0],
    );
  }
  if (sharpness < 0) {
    return img.gaussianBlur(
      image,
      radius: math.max(1, (-sharpness * 3).round()),
    );
  }
  return image;
}

List<List<int>> photoHistogram(Uint8List bytes) {
  final image = img.decodeImage(bytes);
  final bins = List.generate(3, (_) => List.filled(64, 0));
  if (image == null) return bins;
  final step = math.max(
    1,
    (math.sqrt(image.width * image.height / 65000)).ceil(),
  );
  for (var y = 0; y < image.height; y += step) {
    for (var x = 0; x < image.width; x += step) {
      final p = image.getPixel(x, y);
      bins[0][(p.rNormalized * 63).round()]++;
      bins[1][(p.gNormalized * 63).round()]++;
      bins[2][(p.bNormalized * 63).round()]++;
    }
  }
  return bins;
}

/// Conservative scene-dependent auto tone, not a fixed filter.
Map<String, double> autoPhotoTone(Uint8List bytes) {
  final image = img.decodeImage(bytes);
  if (image == null) return {};
  final bins = List.filled(256, 0);
  var n = 0;
  var sum = 0.0;
  final step = math.max(
    1,
    (math.sqrt(image.width * image.height / 60000)).ceil(),
  );
  for (var y = 0; y < image.height; y += step) {
    for (var x = 0; x < image.width; x += step) {
      final p = image.getPixel(x, y);
      final lum = (p.r * .2126 + p.g * .7152 + p.b * .0722).round().clamp(
        0,
        255,
      );
      bins[lum]++;
      n++;
      sum += lum;
    }
  }
  int percentile(double p) {
    var count = 0;
    for (var i = 0; i < 256; i++) {
      count += bins[i];
      if (count >= n * p) return i;
    }
    return 255;
  }

  final low = percentile(.05),
      high = percentile(.95),
      mean = sum / math.max(1, n);
  return {
    'Exposure': ((118 - mean) * .28).clamp(-24, 24).toDouble(),
    'Highlights': (high > 225 ? -(high - 225) * .65 : 0).toDouble(),
    'Shadows': (low < 48 ? (48 - low) * .45 : 0).toDouble(),
    'Contrast': ((155 - (high - low)) * .12).clamp(-10, 18).toDouble(),
    'Vibrance': 6,
  };
}
