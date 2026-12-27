import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pro_image_editor/pro_image_editor.dart' as studio;
import 'package:pro_image_editor/core/models/styles/draggable_sheet_style.dart';
import 'photo_studio_layers.dart';
import 'photo_studio_stickers.dart';
import 'photo_studio_review.dart';

enum PhotoStudioTool {
  all,
  filters,
  drawing,
  text,
  blur,
  crop,
  stickers,
  tune,
  emoji,
}

/// Crop and perspective corrections legitimately change image dimensions.
/// The parent validates all other exports against the full-resolution input.
class PhotoStudioResult {
  const PhotoStudioResult({required this.bytes, required this.transformed});
  final Uint8List bytes;
  final bool transformed;
}

const studioImageModules = <studio.SubEditorMode>[
  studio.SubEditorMode.cropRotate,
  studio.SubEditorMode.tune,
  studio.SubEditorMode.filter,
  studio.SubEditorMode.blur,
  studio.SubEditorMode.paint,
  studio.SubEditorMode.text,
  studio.SubEditorMode.emoji,
  studio.SubEditorMode.sticker,
];

class PhotoStudioPage extends StatefulWidget {
  const PhotoStudioPage({
    super.key,
    required this.bytes,
    this.tool = PhotoStudioTool.all,
  });
  final Uint8List bytes;
  final PhotoStudioTool tool;
  @override
  State<PhotoStudioPage> createState() => _PhotoStudioPageState();
}

class _PhotoStudioPageState extends State<PhotoStudioPage> {
  Uint8List? _result;
  bool _transformed = false, _closed = false;
  final _editorKey = GlobalKey<studio.ProImageEditorState>();
  final _studioNavigator = GlobalKey<NavigatorState>();

  @override
  Widget build(BuildContext context) {
    final theme = ThemeData.dark(useMaterial3: true).copyWith(
      colorScheme: const ColorScheme.dark(
        primary: Color(0xff4e89ff),
        surface: Color(0xff18191c),
      ),
      scaffoldBackgroundColor: Colors.black,
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xff101114),
        foregroundColor: Colors.white,
      ),
    );
    return NavigatorPopHandler<Object?>(
      onPopWithResult: (result) =>
          _studioNavigator.currentState?.maybePop(result),
      child: MaterialApp(
        navigatorKey: _studioNavigator,
        debugShowCheckedModeBanner: false,
        theme: theme,
        home: studio.ProImageEditor.memory(
          widget.bytes,
          key: _editorKey,
          configs: studio.ProImageEditorConfigs(
            theme: theme,
            mainEditor: studio.MainEditorConfigs(
              enableZoom: true,
              canZoomWhenLayerSelected: true,
              tools: studioImageModules,
              enablePaintLayerRasterCache: true,
              style: const studio.MainEditorStyle(
                background: Colors.black,
                appBarBackground: Color(0xff101114),
                bottomBarBackground: Color(0xff101114),
                bottomBarColor: Colors.white,
                appBarColor: Colors.white,
              ),
              widgets: studio.MainEditorWidgets(
                bottomBar: (editor, stream, key) => studio.ReactiveWidget(
                  stream: stream,
                  builder: (context) => _StudioToolbar(
                    key: key,
                    editor: editor,
                    preferred: widget.tool,
                    original: widget.bytes,
                  ),
                ),
              ),
            ),
            paintEditor: const studio.PaintEditorConfigs(
              enableZoom: true,
              enableEdit: true,
              showLayers: true,
              showLineWidthAdjustmentButton: true,
              showOpacityAdjustmentButton: true,
              showToggleFillButton: true,
            ),
            textEditor: const studio.TextEditorConfigs(
              showSelectFontStyleBottomBar: true,
              showTextAlignButton: true,
              showFontScaleButton: true,
              showBackgroundModeButton: true,
              enableImageBoundaryTextWrap: true,
              enableEdit: true,
              enableTapOutsideToSave: false,
            ),
            cropRotateEditor: const studio.CropRotateEditorConfigs(
              tiltConfigs: studio.TiltConfigs(),
              aspectRatios: [
                studio.AspectRatioItem(text: 'Free', value: -1),
                studio.AspectRatioItem(text: 'Original', value: 0),
                studio.AspectRatioItem(text: '1:1', value: 1),
                studio.AspectRatioItem(text: '3:2', value: 3 / 2),
                studio.AspectRatioItem(text: '2:3', value: 2 / 3),
                studio.AspectRatioItem(text: '4:3', value: 4 / 3),
                studio.AspectRatioItem(text: '3:4', value: 3 / 4),
                studio.AspectRatioItem(text: '4:5', value: 4 / 5),
                studio.AspectRatioItem(text: '5:4', value: 5 / 4),
                studio.AspectRatioItem(text: '16:9', value: 16 / 9),
                studio.AspectRatioItem(text: '9:16', value: 9 / 16),
              ],
            ),
            filterEditor: const studio.FilterEditorConfigs(
              enableMultiSelection: true,
              showLayers: true,
            ),
            tuneEditor: const studio.TuneEditorConfigs(showLayers: true),
            stickerEditor: studio.StickerEditorConfigs(
              style: const studio.StickerEditorStyle(
                bottomSheetBackgroundColor: Color(0xff18191c),
                draggableSheetStyle: DraggableSheetStyle(
                  initialChildSize: .85,
                  minChildSize: .35,
                  maxChildSize: .95,
                ),
              ),
              builder: (setLayer, controller) => StudioStickerPicker(
                setLayer: setLayer,
                controller: controller,
              ),
            ),
            layerInteraction: const studio.LayerInteractionConfigs(
              selectable: studio.LayerInteractionSelectable.enabled,
              initialSelected: true,
              enableTextBoxResize: true,
              enableLayerDragSelection: true,
              enableLongPressMultiSelection: true,
              enableMobilePinchRotate: true,
              enableMobilePinchScale: true,
            ),
            helperLines: const studio.HelperLineConfigs(
              enableSmartAlignment: true,
            ),
            stateHistory: const studio.StateHistoryConfigs(
              stateHistoryLimit: 100,
            ),
            imageGeneration: const studio.ImageGenerationConfigs(
              maxOutputSize: Size.infinite,
              jpegQuality: 100,
              enableBackgroundGeneration: false,
              enableIsolateGeneration: true,
              cropToImageBounds: true,
              allowEmptyEditingCompletion: false,
              enableUseOriginalBytes: true,
              outputFormat: studio.OutputFormat.jpg,
            ),
          ),
          callbacks: studio.ProImageEditorCallbacks(
            onImageEditingComplete: (bytes) async {
              _result = bytes;
            },
            onCompleteWithParameters: (params) async {
              _transformed = params.isTransformed;
            },
            onCloseEditor: (mode) {
              if (mode == studio.EditorMode.main && mounted && !_closed) {
                _closed = true;
                final bytes = _result;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) {
                    Navigator.of(context).pop(
                      bytes == null
                          ? null
                          : PhotoStudioResult(
                              bytes: bytes,
                              transformed: _transformed,
                            ),
                    );
                  }
                });
              }
            },
          ),
        ),
      ),
    );
  }
}

class _StudioToolbar extends StatelessWidget {
  const _StudioToolbar({
    super.key,
    required this.editor,
    required this.preferred,
    required this.original,
  });
  final studio.ProImageEditorState editor;
  final PhotoStudioTool preferred;
  final Uint8List original;
  static const _accent = Color(0xff4e89ff);

  Widget _tool(
    String label,
    IconData icon,
    VoidCallback action,
    PhotoStudioTool type,
  ) {
    final selected = preferred == type;
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: Material(
          color: selected ? const Color(0xff1b2c49) : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            key: ValueKey('studio-tool-$label'),
            borderRadius: BorderRadius.circular(10),
            onTap: editor.isSubEditorOpen ? null : action,
            child: SizedBox(
              height: 52,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    icon,
                    color: selected ? _accent : Colors.white,
                    size: 23,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    label,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 11,
                      color: selected ? _accent : Colors.white70,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Material(
    color: const Color(0xff101114),
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(9, 4, 9, 5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(left: 8),
                    child: Text(
                      'Studio',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                TextButton.icon(
                  key: const ValueKey('studio-layers'),
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    backgroundColor: const Color(0xff18191c),
                    showDragHandle: true,
                    constraints: BoxConstraints(
                      maxHeight: MediaQuery.sizeOf(context).height * .8,
                    ),
                    builder: (_) => StudioLayersSheet(editor: editor),
                  ),
                  icon: const Icon(Icons.layers_outlined, size: 19),
                  label: Text('Layers (${editor.activeLayers.length})'),
                ),
                IconButton(
                  tooltip: 'Before & after',
                  onPressed: () => showDialog<void>(
                    useRootNavigator: false,
                    context: context,
                    barrierDismissible: false,
                    builder: (_) => StudioComparisonDialog(
                      original: original,
                      editor: editor,
                    ),
                  ),
                  icon: const Icon(Icons.compare_outlined, size: 20),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Studio options',
                  onSelected: (action) {
                    if (action == 'filters') {
                      showModalBottomSheet<void>(
                        context: context,
                        isScrollControlled: true,
                        showDragHandle: true,
                        backgroundColor: const Color(0xff18191c),
                        constraints: BoxConstraints(
                          maxHeight: MediaQuery.sizeOf(context).height * .8,
                        ),
                        builder: (_) => StudioFilterStack(editor: editor),
                      );
                    } else if (action == 'zoom') {
                      editor.resetZoom();
                    }
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'filters',
                      child: Text(
                        'Filter stack (${editor.stateManager.activeFilters.length})',
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'zoom',
                      child: Text('Reset zoom'),
                    ),
                  ],
                ),
                IconButton(
                  tooltip: 'Studio help',
                  onPressed: () => showDialog<void>(
                    useRootNavigator: false,
                    context: context,
                    builder: (context) => AlertDialog(
                      title: const Text('Photo Studio'),
                      content: const Text(
                        'Choose any of the eight tools below. Tap a layer to move it; pinch to resize or rotate. Use Layers to reorder, group, mask or blend items. Tap the checkmark at the top to apply your edits to the gallery draft.',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('OK'),
                        ),
                      ],
                    ),
                  ),
                  icon: const Icon(Icons.help_outline, size: 20),
                ),
              ],
            ),
            const Divider(height: 1, color: Colors.white12),
            Row(
              children: [
                _tool(
                  'Crop',
                  Icons.crop_rotate,
                  () => editor.openCropRotateEditor(),
                  PhotoStudioTool.crop,
                ),
                _tool(
                  'Adjust',
                  Icons.tune,
                  () => editor.openTuneEditor(),
                  PhotoStudioTool.tune,
                ),
                _tool(
                  'Filters',
                  Icons.filter_vintage_outlined,
                  editor.openFilterEditor,
                  PhotoStudioTool.filters,
                ),
                _tool(
                  'Blur',
                  Icons.blur_on,
                  editor.openBlurEditor,
                  PhotoStudioTool.blur,
                ),
              ],
            ),
            Row(
              children: [
                _tool(
                  'Draw',
                  Icons.brush_outlined,
                  editor.openPaintEditor,
                  PhotoStudioTool.drawing,
                ),
                _tool(
                  'Text',
                  Icons.text_fields,
                  () => editor.openTextEditor(),
                  PhotoStudioTool.text,
                ),
                _tool(
                  'Emoji',
                  Icons.emoji_emotions_outlined,
                  editor.openEmojiEditor,
                  PhotoStudioTool.emoji,
                ),
                _tool(
                  'Stickers',
                  Icons.sticky_note_2_outlined,
                  editor.openStickerEditor,
                  PhotoStudioTool.stickers,
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
