import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:mobileapp/pages/event_gallery/photo_edit_engine.dart';

Uint8List sample() {
  final image = img.Image(width: 160, height: 100);
  for (final p in image) {
    p.setRgb(30 + p.x, 40 + p.y, 70);
  }
  return img.encodeJpg(image, quality: 100);
}

img.Image render(PhotoEditRecipe recipe, {int maxSide = 0, int quality = 98}) =>
    img.decodeJpg(
      renderPhoto((
        bytes: sample(),
        recipe: recipe,
        maxSide: maxSide,
        quality: quality,
      )),
    )!;

void main() {
  test('full resolution save is not limited to preview resolution', () {
    final full = render(const PhotoEditRecipe());
    final preview = render(const PhotoEditRecipe(), maxSide: 80);
    expect((full.width, full.height), (160, 100));
    expect((preview.width, preview.height), (80, 50));
  });
  test('real filter and exposure modify output pixels', () {
    final original = render(const PhotoEditRecipe()).getPixel(80, 50);
    final edited = render(
      const PhotoEditRecipe(values: {'Exposure': 35}),
    ).getPixel(80, 50);
    expect(edited.r, greaterThan(original.r));
    final mono = render(
      const PhotoEditRecipe(filter: 'Black & White'),
    ).getPixel(80, 50);
    expect((mono.r - mono.g).abs(), lessThan(5));
    expect((mono.r - mono.b).abs(), lessThan(5));
  });
  test(
    'crop coordinates are relative to original pixels, not preview pixels',
    () {
      const recipe = PhotoEditRecipe(cropBounds: [.25, .2, .75, .8]);
      expect((render(recipe).width, render(recipe).height), (80, 60));
      expect(
        (render(recipe, maxSide: 80).width, render(recipe, maxSide: 80).height),
        (40, 30),
      );
      expect(
        (
          render(const PhotoEditRecipe(turns: 1)).width,
          render(const PhotoEditRecipe(turns: 1)).height,
        ),
        (100, 160),
      );
    },
  );
  test('mosaic and multiple exposure actually change image pixels', () {
    final original = render(const PhotoEditRecipe()).getPixel(78, 50);
    final overlay = img.Image(width: 30, height: 30);
    img.fill(overlay, color: img.ColorRgb8(220, 40, 120));
    final result = render(
      PhotoEditRecipe(overlay: img.encodePng(overlay), blend: 1),
    );
    expect(result.getPixel(78, 50).r, greaterThan(original.r));
    final mosaic = render(const PhotoEditRecipe(effect: 'Mosaic'));
    expect(mosaic.width, 160);
    expect(
      (mosaic.getPixel(40, 40).r - mosaic.getPixel(41, 40).r).abs(),
      lessThan(5),
    );
  });
  test('all visible filter choices generate real preview images', () {
    final result = photoFilterThumbnails(sample());
    expect(result.keys, containsAll(PhotoEditRecipe.filters));
    for (final value in result.values) {
      expect(img.decodeJpg(value), isNotNull);
    }
  });
  test('unsupported input throws instead of generating a fake preview', () {
    expect(
      () => preparePhotoPreview(Uint8List.fromList([1, 2, 3])),
      throwsA(isA<FormatException>()),
    );
  });
}
