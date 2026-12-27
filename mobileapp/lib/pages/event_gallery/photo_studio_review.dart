import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pro_image_editor/pro_image_editor.dart' as studio;
import 'photo_edit_engine.dart';

/// Review the actual rendered edit, not a simulated color filter.
class StudioComparisonDialog extends StatefulWidget {
  const StudioComparisonDialog({
    super.key,
    required this.original,
    required this.editor,
  });
  final Uint8List original;
  final studio.ProImageEditorState editor;
  @override
  State<StudioComparisonDialog> createState() => _StudioComparisonDialogState();
}

class _StudioComparisonDialogState extends State<StudioComparisonDialog> {
  late final Future<(Uint8List, Uint8List)> _images;
  bool _before = false;
  @override
  void initState() {
    super.initState();
    _images = Future<void>.delayed(Duration.zero).then((_) => _load());
  }

  Future<(Uint8List, Uint8List)> _load() async {
    final rendered = await widget.editor.captureEditorImage();
    if (rendered.isEmpty)
      throw const FormatException('No rendered image returned.');
    final original = await compute(preparePhotoPreview, widget.original);
    final edited = await compute(preparePhotoPreview, rendered);
    return (original, edited);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Before & after'),
    content: SizedBox(
      width: 480,
      child: FutureBuilder(
        future: _images,
        builder: (context, snapshot) {
          if (snapshot.hasError)
            return const Padding(
              padding: EdgeInsets.all(18),
              child: Text(
                'Unable to render this preview. Your edits are unchanged.',
              ),
            );
          if (!snapshot.hasData)
            return const SizedBox(
              height: 180,
              child: Center(child: CircularProgressIndicator()),
            );
          final data = snapshot.data!;
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: MediaQuery.sizeOf(context).height * .4,
                child: InteractiveViewer(
                  key: ValueKey(_before),
                  minScale: 1,
                  maxScale: 4,
                  child: Center(
                    child: Image.memory(
                      _before ? data.$1 : data.$2,
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: true, label: Text('Before')),
                  ButtonSegment(value: false, label: Text('After')),
                ],
                selected: {_before},
                onSelectionChanged: (v) => setState(() => _before = v.first),
              ),
              const SizedBox(height: 8),
              const Text(
                'Before is the image when you entered Photo Studio.',
                style: TextStyle(fontSize: 11, color: Colors.white60),
              ),
            ],
          );
        },
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Done'),
      ),
    ],
  );
}

/// Native color matrices remain individually editable in the current session.
class StudioFilterStack extends StatefulWidget {
  const StudioFilterStack({super.key, required this.editor});
  final studio.ProImageEditorState editor;
  @override
  State<StudioFilterStack> createState() => _StudioFilterStackState();
}

class _StudioFilterStackState extends State<StudioFilterStack> {
  studio.ProImageEditorState get editor => widget.editor;
  @override
  Widget build(BuildContext context) {
    final filters = editor.stateManager.activeFilters;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Filter stack',
              style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            const Text(
              'Remove or combine applied filters without changing text, crop or other adjustments.',
              style: TextStyle(color: Colors.white60, fontSize: 13),
            ),
            const SizedBox(height: 10),
            if (filters.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: Text('No filters applied.')),
              )
            else ...[
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: filters.length,
                  separatorBuilder: (_, _) =>
                      const Divider(height: 1, color: Colors.white12),
                  itemBuilder: (context, i) => ListTile(
                    key: ValueKey(filters[i].id),
                    leading: CircleAvatar(child: Text('${i + 1}')),
                    title: Text(
                      filters[i].name.isEmpty
                          ? 'Filter ${i + 1}'
                          : filters[i].name,
                    ),
                    trailing: IconButton(
                      tooltip: 'Remove filter ${i + 1}',
                      icon: const Icon(Icons.close),
                      onPressed: () =>
                          setState(() => editor.removeFilter(index: i)),
                    ),
                  ),
                ),
              ),
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: () => setState(editor.clearFilters),
                    child: const Text('Clear filters'),
                  ),
                  FilledButton(
                    onPressed: editor.canMergeFilters
                        ? () => setState(() => editor.mergeFilters())
                        : null,
                    child: const Text('Combine filters'),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Done'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
