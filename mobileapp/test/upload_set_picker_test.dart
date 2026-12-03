import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobileapp/models/album_model.dart';
import 'package:mobileapp/pages/upload/upload_set_picker.dart';

void main() {
  testWidgets('selects a set and exposes management actions', (tester) async {
    String? selected;
    var created = 0;
    String? renamed;
    String? deleted;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, update) => UploadSetPicker(
              albums: const [
                AlbumModel(id: 'ceremony', title: 'Ceremony', imagesCount: 4),
                AlbumModel(id: 'portraits', title: 'Portraits'),
              ],
              selectedAlbumId: selected,
              enabled: true,
              onChanged: (id) => update(() => selected = id),
              onCreate: () => created++,
              onRename: (album) => renamed = album.id,
              onDelete: (album) => deleted = album.id,
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Ceremony'));
    await tester.pump();
    expect(selected, 'ceremony');
    await tester.tap(find.byTooltip('Rename set'));
    await tester.tap(find.byTooltip('Delete set'));
    await tester.tap(find.text('New set'));
    expect(renamed, 'ceremony');
    expect(deleted, 'ceremony');
    expect(created, 1);
  });

  testWidgets('does not permit destination changes during a transfer', (
    tester,
  ) async {
    var changes = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: UploadSetPicker(
            albums: const [AlbumModel(id: 'one', title: 'Ceremony')],
            selectedAlbumId: null,
            enabled: false,
            onChanged: (_) => changes++,
          ),
        ),
      ),
    );
    await tester.tap(find.text('Ceremony'));
    await tester.pump();
    expect(changes, 0);
  });
}
