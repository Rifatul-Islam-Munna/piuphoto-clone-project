import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:mobileapp/pages/event_gallery/photo_edit_engine.dart';
import 'package:mobileapp/pages/event_gallery/photo_saved_looks.dart';
import 'package:mobileapp/pages/event_gallery/photo_export_review.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'saved looks round trip and preserve destination crop, overlay and mosaic',
    () async {
      SharedPreferences.setMockInitialValues({});
      final store = PhotoLookStore(await SharedPreferences.getInstance());
      final recipe = PhotoEditRecipe(
        filter: 'Bridal',
        filterStrength: 75,
        values: {'Exposure': 20, 'Orange Hue': -10, 'Curve midtones': 25},
        turns: 2,
        aspect: 1,
        cropBounds: const [.1, .1, .8, .8],
        overlay: Uint8List.fromList([1, 2]),
        effect: 'Mosaic',
      );
      await store.put(PhotoLook.fromRecipe('Wedding', recipe));
      final look = store.read().single;
      expect(look.name, 'Wedding');
      expect(look.filter, 'Bridal');
      expect(look.filterStrength, 75);
      expect(look.values['Orange Hue'], -10);
      expect(look.effect, 'None');
      final target = PhotoEditRecipe(
        turns: 1,
        cropBounds: const [.25, .25, .75, .75],
        effect: 'Mosaic',
        overlay: Uint8List.fromList([3, 4]),
      );
      final applied = look.applyTo(target);
      expect(applied.turns, 1);
      expect(applied.cropBounds, target.cropBounds);
      expect(applied.overlay, target.overlay);
      expect(applied.mosaicBounds, [0, 0, 1, 1]);
      expect(applied.values['Curve midtones'], 25);
      expect(look.toJson().keys, isNot(contains('overlay')));
      await store.saveLast(recipe);
      expect(store.last()!.filter, 'Bridal');
      await store.remove('Wedding');
      expect(store.read(), isEmpty);
    },
  );
  test(
    'duplicate names update one look and invalid stored JSON is handled',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final store = PhotoLookStore(prefs);
      await store.put(
        PhotoLook.fromRecipe('Event', const PhotoEditRecipe(filter: 'Bridal')),
      );
      await store.put(
        PhotoLook.fromRecipe(
          'event',
          const PhotoEditRecipe(filter: 'Cool Tone'),
        ),
      );
      expect(store.read().single.filter, 'Cool Tone');
      await prefs.setString(PhotoLookStore.key, 'not JSON');
      expect(store.read(), isEmpty);
      final loaded = PhotoLook.fromJson({
        'name': 'Example',
        'filter': 'unknown',
        'effect': 'Mosaic',
        'filterStrength': 200,
        'values': {'Exposure': 1000, 'Other': 4, 'Tint': 'bad'},
      });
      expect(loaded.filter, 'No Filter');
      expect(loaded.effect, 'None');
      expect(loaded.filterStrength, 100);
      expect(loaded.values, {'Exposure': 100});
    },
  );
  test('export review measures exact JPEG and cropped dimensions', () {
    final image = img.Image(width: 160, height: 100);
    img.fill(image, color: img.ColorRgb8(240, 240, 240));
    final bytes = img.encodeJpg(image);
    final request = (
      bytes: bytes,
      recipe: const PhotoEditRecipe(cropBounds: [.25, .2, .75, .8]),
      maxSide: 0,
      quality: 83,
    );
    final review = inspectPhotoExport(request);
    expect((review.width, review.height), (80, 60));
    expect(review.bytes, renderPhoto(request).length);
    expect(review.quality, 83);
    expect(review.exceedsUploadLimit, isFalse);
    expect(img.decodeJpg(review.preview), isNotNull);
  });
}
