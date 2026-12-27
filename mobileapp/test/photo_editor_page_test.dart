import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:mobileapp/models/event_image_model.dart';
import 'package:mobileapp/pages/event_gallery/photo_editor_page.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mobileapp/pages/event_gallery/photo_saved_looks.dart';
import 'package:mobileapp/pages/event_gallery/photo_edit_engine.dart';

void main() {
  const photo = EventImageModel(
    id: 'photo-1',
    imageUrl: 'https://example.test/image.jpg',
  );
  Uint8List makeSource() {
    final image = img.Image(width: 120, height: 80);
    img.fill(image, color: img.ColorRgb8(90, 100, 110));
    return img.encodeJpg(image);
  }

  Future<void> mount(
    WidgetTester tester, {
    required Future<void> Function(Uint8List, bool) persist,
  }) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => PhotoEditorPage(
                    image: photo,
                    loadOriginal: () async => makeSource(),
                    persistEdit: persist,
                  ),
                ),
              ),
              child: const Text('Open editor'),
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(() async {
      await tester.tap(find.text('Open editor'));
      await tester.pump(const Duration(milliseconds: 350));
      for (var i = 0; i < 30 && find.text('Filters').evaluate().isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump(const Duration(milliseconds: 50));
      }
    });
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Filters'), findsOneWidget);
  }

  testWidgets(
    'mobile editor has adjustment, beauty, creative and quality controls',
    (tester) async {
      await mount(tester, persist: (_, _) async {});
      expect(find.text('Save as new'), findsOneWidget);
      expect(find.text('Replace'), findsOneWidget);
      expect(find.text('Adjustment'), findsOneWidget);
      expect(find.text('Beauty'), findsOneWidget);
      expect(find.text('Creative'), findsOneWidget);
      await tester.tap(find.text('Filters'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('No Filter'), findsOneWidget);
      await tester.tap(find.byTooltip('Cancel changes'));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Quality Settings'));
      await tester.pumpAndSettle();
      expect(find.text('Medium'), findsOneWidget);
      expect(find.text('High'), findsOneWidget);
      expect(find.text('Ultra High'), findsOneWidget);
      await tester.tap(find.text('Ultra High'));
      await tester.pumpAndSettle();
      expect(find.text('100'), findsOneWidget);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Creative'));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Effects'), findsOneWidget);
      expect(find.text('Multiple Exposure'), findsOneWidget);
    },
  );

  testWidgets(
    'save as new persists full-resolution bytes and closes the editor',
    (tester) async {
      Uint8List? saved;
      bool? replace;
      await mount(
        tester,
        persist: (bytes, mode) async {
          saved = bytes;
          replace = mode;
        },
      );
      await tester.runAsync(() async {
        await tester.tap(find.text('Save as new'));
        for (var i = 0; i < 30 && saved == null; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump(const Duration(milliseconds: 50));
        }
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pumpAndSettle();
      expect(replace, false);
      expect(saved, isNotNull);
      final decoded = img.decodeJpg(saved!)!;
      expect((decoded.width, decoded.height), (120, 80));
      expect(find.text('Open editor'), findsOneWidget);
    },
  );
  testWidgets(
    'color categories expose HSL, curve and preset library on mobile',
    (tester) async {
      await mount(tester, persist: (_, _) async {});
      await tester.tap(find.text('Colors'));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Light'), findsOneWidget);
      expect(find.text('Auto'), findsOneWidget);
      await tester.ensureVisible(find.text('HSL'));
      await tester.tap(find.text('HSL'));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Orange color mix'), findsOneWidget);
      expect(find.text('Luminance'), findsOneWidget);
      await tester.ensureVisible(find.text('Curve'));
      await tester.tap(find.text('Curve'));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Curve black'), findsOneWidget);
      expect(find.byTooltip('Reset curve'), findsOneWidget);
      await tester.tap(find.text('Filters'));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Pro filters'), findsOneWidget);
      expect(find.text('Portrait'), findsOneWidget);
      await tester.ensureVisible(find.text('Portrait'));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.text('Portrait'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Pure White'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'my looks saves a named preset, applies another, and supports undo',
    (tester) async {
      await mount(tester, persist: (_, _) async {});
      final store = PhotoLookStore(await SharedPreferences.getInstance());
      await store.put(
        PhotoLook.fromRecipe(
          'Warm event',
          const PhotoEditRecipe(
            filter: 'Golden Hour',
            values: {'Exposure': 20},
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('open-my-looks')));
      await tester.pumpAndSettle();
      expect(find.text('Save current look'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Neutral');
      await tester.tap(find.text('Save look'));
      await tester.pumpAndSettle();
      expect(
        store.read().map((e) => e.name),
        containsAll(['Neutral', 'Warm event']),
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey('saved-look-Warm event')),
      );
      await tester.tap(find.byKey(const ValueKey('saved-look-Warm event')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Undo'), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('export review renders and does not upload', (tester) async {
    var saves = 0;
    await mount(
      tester,
      persist: (_, _) async {
        saves++;
      },
    );
    await tester.runAsync(() async {
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('Export review'));
      for (
        var i = 0;
        i < 40 && find.text('JPEG size').evaluate().isEmpty;
        i++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('120 x 80'), findsOneWidget);
      expect(find.text('JPEG size'), findsOneWidget);
      expect(saves, 0);
      await tester.ensureVisible(find.text('Back to editing'));
      await tester.tap(find.text('Back to editing'));
      await tester.pump(const Duration(milliseconds: 400));
    });
    expect(tester.takeException(), isNull);
  });
}
