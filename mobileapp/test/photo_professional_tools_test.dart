import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:material_ui/material_ui.dart' as ui;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:mobileapp/pages/event_gallery/photo_color_tools.dart';
import 'package:mobileapp/pages/event_gallery/photo_edit_engine.dart';
import 'package:mobileapp/pages/event_gallery/photo_studio_page.dart';
import 'package:mobileapp/pages/event_gallery/photo_studio_stickers.dart';
import 'package:pro_image_editor/pro_image_editor.dart' as studio;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pro_image_editor/features/filter_editor/types/filter_state.dart';

Uint8List scene({int width = 240, int height = 160}) {
  final image = img.Image(width: width, height: height);
  for (final p in image) {
    if (p.x < width / 2) {
      p.setRgb(200, 110, 45);
    } else {
      p.setRgb(35, 90, 210);
    }
    if (p.y < height / 5) p.setRgb(p.r ~/ 2, p.g ~/ 2, p.b ~/ 2);
  }
  return img.encodeJpg(image, quality: 100);
}

img.Image edited(PhotoEditRecipe recipe, {Uint8List? source}) => img.decodeJpg(
  renderPhoto((
    bytes: source ?? scene(),
    recipe: recipe,
    maxSide: 0,
    quality: 100,
  )),
)!;

void main() {
  test(
    '28 categorized original presets and every effect have real previews',
    () {
      expect(photoPresets.length, 28);
      expect(
        photoPresetGroups.values.expand((a) => a).toSet(),
        photoPresets.keys.toSet(),
      );
      final thumbs = photoFilterThumbnails(scene());
      expect(
        thumbs.length,
        PhotoEditRecipe.filters.length + PhotoEditRecipe.effects.length - 1,
      );
      final noFilter = thumbs['No Filter']!;
      for (final name in photoPresets.keys) {
        expect(thumbs[name], isNot(orderedEquals(noFilter)), reason: name);
      }
      for (final effect in PhotoEditRecipe.effects.where(
        (e) => e != 'None' && e != 'Mosaic',
      )) {
        expect(
          thumbs['effect:$effect'],
          isNot(orderedEquals(thumbs['effect:None']!)),
          reason: effect,
        );
      }
    },
  );
  test('HSL affects only the selected color family', () {
    final original = edited(const PhotoEditRecipe());
    final output = edited(
      const PhotoEditRecipe(values: {'Orange Saturation': -100}),
    );
    final a = original.getPixel(50, 100), b = output.getPixel(50, 100);
    expect((b.r - b.b).abs(), lessThan((a.r - a.b).abs()));
    final c = original.getPixel(190, 100), d = output.getPixel(190, 100);
    expect(
      (c.r - d.r).abs() + (c.g - d.g).abs() + (c.b - d.b).abs(),
      lessThan(8),
    );
  });
  test('tone curve remains monotonic and modifies midtones', () {
    final curve = makeToneCurve((key) => key == 'Curve midtones' ? .6 : 0.0);
    expect(curve.first, 0);
    expect(curve.last, 1);
    expect(curve[128], greaterThan(.5));
    for (var i = 1; i < curve.length; i++) {
      expect(curve[i], greaterThanOrEqualTo(curve[i - 1]));
    }
    expect(
      edited(
        const PhotoEditRecipe(values: {'Curve midtones': 60}),
      ).getPixel(180, 100).g,
      greaterThan(edited(const PhotoEditRecipe()).getPixel(180, 100).g),
    );
  });
  test('scene auto tone and RGB histogram use actual pixels', () {
    final dark = img.Image(width: 30, height: 20);
    img.fill(dark, color: img.ColorRgb8(35, 40, 45));
    final light = img.Image(width: 30, height: 20);
    img.fill(light, color: img.ColorRgb8(230, 230, 230));
    expect(autoPhotoTone(img.encodePng(dark))['Exposure'], greaterThan(0));
    expect(autoPhotoTone(img.encodePng(light))['Exposure'], lessThan(0));
    final bins = photoHistogram(img.encodePng(dark));
    expect(bins.length, 3);
    for (final channel in bins) {
      expect(channel.fold<int>(0, (a, b) => a + b), 600);
    }
  });
  test(
    'blend modes operate on original photo pixels and preserve dimensions',
    () {
      final original = edited(const PhotoEditRecipe()).getPixel(50, 100);
      final second = img.Image(width: 50, height: 50);
      img.fill(second, color: img.ColorRgb8(100, 130, 180));
      final overlay = img.encodePng(second);
      final screen = edited(
        PhotoEditRecipe(overlay: overlay, blendMode: 'Screen', blend: 1),
      );
      final multiply = edited(
        PhotoEditRecipe(overlay: overlay, blendMode: 'Multiply', blend: 1),
      );
      expect(screen.getPixel(50, 100).r, greaterThan(original.r));
      expect(multiply.getPixel(50, 100).r, lessThan(original.r));
      expect((screen.width, screen.height), (240, 160));
    },
  );
  testWidgets(
    'real package creative studio mounts and exposes text, paint, filter and blur tools',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.runAsync(() async {
        await tester.pumpWidget(
          MaterialApp(home: PhotoStudioPage(bytes: scene())),
        );
        for (var i = 0; i < 12; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump(const Duration(milliseconds: 100));
        }
      });
      final editor = find.byType(studio.ProImageEditor);
      expect(editor, findsOneWidget);
      final widget = tester.widget<studio.ProImageEditor>(editor);
      expect(
        widget.configs.mainEditor.tools,
        containsAll([
          studio.SubEditorMode.paint,
          studio.SubEditorMode.text,
          studio.SubEditorMode.filter,
          studio.SubEditorMode.blur,
        ]),
      );
      expect(
        widget.configs.mainEditor.tools,
        orderedEquals(studioImageModules),
      );
      for (final label in [
        'Crop',
        'Adjust',
        'Filters',
        'Blur',
        'Draw',
        'Text',
        'Emoji',
        'Stickers',
      ]) {
        expect(
          find.byKey(ValueKey('studio-tool-$label')).hitTestable(),
          findsOneWidget,
          reason: label,
        );
      }
      expect(
        find.byKey(const ValueKey('studio-layers')).hitTestable(),
        findsOneWidget,
      );
      expect(widget.configs.stickerEditor.builder, isNotNull);
      expect(widget.configs.imageGeneration.maxOutputSize, Size.infinite);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets('studio returns actual text-layer export to parent route', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    PhotoStudioResult? output;
    final source = scene(width: 480, height: 320);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                output = await Navigator.of(context).push<PhotoStudioResult>(
                  MaterialPageRoute(
                    builder: (_) => PhotoStudioPage(
                      bytes: source,
                      tool: PhotoStudioTool.text,
                    ),
                  ),
                );
              },
              child: const Text('Launch studio'),
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(() async {
      await tester.tap(find.text('Launch studio'));
      for (var i = 0; i < 15; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump(const Duration(milliseconds: 100));
      }
      final state = tester.state<studio.ProImageEditorState>(
        find.byType(studio.ProImageEditor),
      );
      state.addLayer(
        studio.TextLayer(
          text: 'Event photo',
          color: Colors.white,
          background: Colors.black,
        ),
        blockSelectLayer: true,
      );
      await tester.pump(const Duration(milliseconds: 400));
      state.doneEditing();
      for (var i = 0; i < 80 && output == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump(const Duration(milliseconds: 100));
      }
    });
    await tester.pump(const Duration(milliseconds: 400));
    expect(output, isNotNull);
    final dimensions = photoDimensions(output!.bytes);
    expect(dimensions.$1, closeTo(480, 1));
    expect(dimensions.$2, closeTo(320, 1));
    expect(output!.bytes, isNot(orderedEquals(source)));
    expect(find.text('Launch studio'), findsOneWidget);
  });
  test('imported transparent logo stays transparent', () {
    final logo = img.Image(width: 2400, height: 1200, numChannels: 4);
    logo.setPixelRgba(30, 30, 255, 0, 0, 255);
    final result = img.decodePng(prepareStudioSticker(img.encodePng(logo)))!;
    expect(result.width, 2048);
    expect(result.height, 1024);
    expect(result.getPixel(100, 100).a, 0);
  });

  testWidgets(
    'sticker library adds a real layer and layer menu duplicates it',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.runAsync(() async {
        await tester.pumpWidget(
          MaterialApp(home: PhotoStudioPage(bytes: scene())),
        );
        for (var i = 0; i < 15; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump(const Duration(milliseconds: 100));
        }
        await tester.tap(find.byKey(const ValueKey('studio-tool-Stickers')));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('Stickers & overlays'), findsOneWidget);
        expect(find.text('Import photo / logo'), findsOneWidget);
        await tester.ensureVisible(
          find.byKey(const ValueKey('studio-sticker-Love')),
        );
        await tester.pump(const Duration(milliseconds: 250));
        await tester.tap(find.byKey(const ValueKey('studio-sticker-Love')));
        for (var i = 0; i < 8; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 40));
          await tester.pump(const Duration(milliseconds: 100));
        }
        final editor = tester.state<studio.ProImageEditorState>(
          find.byType(studio.ProImageEditor),
        );
        expect(editor.activeLayers.whereType<studio.WidgetLayer>().length, 1);
        await tester.tap(find.byKey(const ValueKey('studio-layers')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('Sticker / photo'), findsOneWidget);
        await tester.ensureVisible(find.byTooltip('Layer actions'));
        await tester.pump(const Duration(milliseconds: 200));
        await tester.tap(find.byTooltip('Layer actions'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(find.text('Duplicate'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(editor.activeLayers.length, 2);
        await tester.tap(find.byTooltip('Close layers'));
        await tester.pump(const Duration(milliseconds: 400));
        expect(tester.takeException(), isNull);
      });
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'package rotation exports rotated full-resolution pixels with transform flag',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      PhotoStudioResult? output;
      final source = scene(width: 480, height: 320);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  output = await Navigator.of(context).push<PhotoStudioResult>(
                    MaterialPageRoute(
                      builder: (_) => PhotoStudioPage(
                        bytes: source,
                        tool: PhotoStudioTool.crop,
                      ),
                    ),
                  );
                },
                child: const Text('Launch crop studio'),
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(() async {
        await tester.tap(find.text('Launch crop studio'));
        for (var i = 0; i < 15; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump(const Duration(milliseconds: 100));
        }
        await tester.tap(find.byKey(const ValueKey('studio-tool-Crop')));
        for (var i = 0; i < 12; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump(const Duration(milliseconds: 100));
        }
        final crop = tester.state<studio.CropRotateEditorState>(
          find.byType(studio.CropRotateEditor),
        );
        crop.rotate();
        for (var i = 0; i < 10; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 30));
          await tester.pump(const Duration(milliseconds: 100));
        }
        // done() performs animation/route work asynchronously, so pump while it completes.
        final done = crop.done();
        for (var i = 0; i < 15; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 30));
          await tester.pump(const Duration(milliseconds: 100));
        }
        await done;
        final editor = tester.state<studio.ProImageEditorState>(
          find.byType(studio.ProImageEditor),
        );
        editor.doneEditing();
        for (var i = 0; i < 80 && output == null; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump(const Duration(milliseconds: 100));
        }
      });
      await tester.pump(const Duration(milliseconds: 400));
      expect(output, isNotNull);
      expect(output!.transformed, isTrue);
      final dimensions = photoDimensions(output!.bytes);
      expect(dimensions.$1, closeTo(320, 2));
      expect(dimensions.$2, closeTo(480, 2));
    },
  );
  testWidgets(
    'advanced text styling commits native gradient and typography and exports them',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.runAsync(() async {
        await tester.pumpWidget(
          MaterialApp(
            home: PhotoStudioPage(bytes: scene(width: 480, height: 320)),
          ),
        );
        for (var i = 0; i < 15; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump(const Duration(milliseconds: 100));
        }
        final editor = tester.state<studio.ProImageEditorState>(
          find.byType(studio.ProImageEditor),
        );
        editor.addLayer(
          studio.TextLayer(
            text: 'Wedding day',
            color: Colors.white,
            background: Colors.transparent,
          ),
          blockSelectLayer: true,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.byKey(const ValueKey('studio-layers')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        await tester.ensureVisible(find.byTooltip('Layer actions'));
        await tester.tap(find.byTooltip('Layer actions'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(find.text('Advanced text style'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Text styling'), findsOneWidget);
        final dialog = find.byType(ui.AlertDialog);
        final bold = find.descendant(of: dialog, matching: find.text('Bold'));
        await tester.tap(bold);
        await tester.pump();
        final gold = find.descendant(of: dialog, matching: find.text('Gold'));
        await tester.ensureVisible(gold);
        await tester.pump();
        await tester.tap(gold);
        await tester.pump();
        await tester.tap(
          find.descendant(of: dialog, matching: find.text('Apply')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        final text = editor.activeLayers.whereType<studio.TextLayer>().single;
        expect(text.gradient!.colors.length, 3);
        expect(text.textStyle?.fontWeight, FontWeight.bold);
        await tester.tap(find.byTooltip('Close layers'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        final capture = editor.captureEditorImage();
        for (var i = 0; i < 25; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump(const Duration(milliseconds: 100));
        }
        final bytes = await capture;
        expect(photoDimensions(bytes), (480, 320));
        expect(bytes, isNot(orderedEquals(scene(width: 480, height: 320))));
        expect(tester.takeException(), isNull);
      });
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('filter stack removes one filter without removing other layers', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(home: PhotoStudioPage(bytes: scene())),
      );
      for (var i = 0; i < 15; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump(const Duration(milliseconds: 100));
      }
      final editor = tester.state<studio.ProImageEditorState>(
        find.byType(studio.ProImageEditor),
      );
      editor.addLayer(
        studio.TextLayer(text: 'Keep me'),
        blockSelectLayer: true,
      );
      const matrix = <double>[
        1,
        0,
        0,
        0,
        8,
        0,
        1,
        0,
        0,
        0,
        0,
        0,
        1,
        0,
        0,
        0,
        0,
        0,
        1,
        0,
      ];
      editor.addHistory(
        filters: [
          FilterState(name: 'Warm', matrices: [matrix]),
          FilterState(name: 'Bright', matrices: [matrix]),
        ],
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byTooltip('Studio options'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('Filter stack (2)'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('Warm'), findsOneWidget);
      await tester.tap(find.byTooltip('Remove filter 1'));
      await tester.pump();
      expect(editor.stateManager.activeFilters.single.name, 'Bright');
      expect(editor.activeLayers.length, 1);
      expect(find.text('Warm'), findsNothing);
      await tester.tap(find.text('Done'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
    });
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('precise mask and layer lock commit to native state and undo', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(home: PhotoStudioPage(bytes: scene())),
      );
      for (var i = 0; i < 15; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump(const Duration(milliseconds: 100));
      }
      final editor = tester.state<studio.ProImageEditorState>(
        find.byType(studio.ProImageEditor),
      );
      editor.addLayer(
        studio.WidgetLayer(
          widget: const SizedBox.square(
            dimension: 100,
            child: ColoredBox(color: Colors.red),
          ),
        ),
        blockSelectLayer: true,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byKey(const ValueKey('studio-layers')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      Future<void> menu(String text) async {
        await tester.ensureVisible(find.byTooltip('Layer actions'));
        await tester.tap(find.byTooltip('Layer actions'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(find.text(text));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
      }

      await menu('Opacity, blend & mask');
      expect(find.text('Layer properties'), findsOneWidget);
      await tester.tap(find.text('None'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('ellipse').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final widthLabel = find.text('Mask width');
      await tester.ensureVisible(widthLabel);
      await tester.pump();
      expect(widthLabel, findsOneWidget);
      expect(find.text('Horizontal position'), findsOneWidget);
      await tester.tap(find.text('Apply'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        editor.activeLayers.single.mask?.shape,
        studio.LayerMaskShape.ellipse,
      );
      await menu('Lock position');
      expect(editor.activeLayers.single.interaction.enableMove, isFalse);
      expect(editor.activeLayers.single.interaction.enableScale, isFalse);
      await tester.tap(find.byTooltip('Close layers'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      editor.undoAction();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(editor.activeLayers.single.interaction.enableMove, isTrue);
      expect(tester.takeException(), isNull);
    });
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets(
    'before and after review renders the edited pixels without changing history',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.runAsync(() async {
        await tester.pumpWidget(
          MaterialApp(home: PhotoStudioPage(bytes: scene())),
        );
        for (var i = 0; i < 15; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump(const Duration(milliseconds: 100));
        }
        final editor = tester.state<studio.ProImageEditorState>(
          find.byType(studio.ProImageEditor),
        );
        editor.addLayer(
          studio.TextLayer(
            text: 'Compare',
            color: Colors.white,
            background: Colors.black,
          ),
          blockSelectLayer: true,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        final history = editor.stateHistory.length;
        await tester.tap(find.byTooltip('Before & after'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        for (var i = 0; i < 40 && find.text('Before').evaluate().isEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(find.text('Before'), findsOneWidget);
        expect(find.text('After'), findsOneWidget);
        final dialog = find.byType(ui.AlertDialog);
        final imageFinder = find.descendant(
          of: dialog,
          matching: find.byType(Image),
        );
        final after =
            (tester.widget<Image>(imageFinder).image as MemoryImage).bytes;
        await tester.tap(find.text('Before'));
        await tester.pump();
        final before =
            (tester.widget<Image>(imageFinder).image as MemoryImage).bytes;
        expect(after, isNot(orderedEquals(before)));
        await tester.tap(
          find.descendant(of: dialog, matching: find.text('Done')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(editor.stateHistory.length, history);
        expect(editor.activeLayers.length, 1);
        expect(tester.takeException(), isNull);
      });
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
