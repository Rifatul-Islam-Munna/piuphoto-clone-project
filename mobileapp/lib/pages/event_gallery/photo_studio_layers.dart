import 'package:material_ui/material_ui.dart';
import 'package:pro_image_editor/pro_image_editor.dart' as studio;
import 'package:pro_image_editor/features/main_editor/services/layer_copy_manager.dart';
import 'photo_studio_text_style.dart';

/// The controls delegate to the package's actual layer/history APIs.
class StudioLayersSheet extends StatefulWidget {
  const StudioLayersSheet({super.key, required this.editor});
  final studio.ProImageEditorState editor;
  @override
  State<StudioLayersSheet> createState() => _StudioLayersSheetState();
}

class _StudioLayersSheetState extends State<StudioLayersSheet> {
  final _copy = LayerCopyManager();
  studio.ProImageEditorState get editor => widget.editor;
  final _selected = <String>{};
  void _refresh(VoidCallback action) {
    action();
    if (mounted) {
      setState(
        () => _selected.removeWhere(
          (id) => !editor.activeLayers.any((l) => l.id == id),
        ),
      );
    }
  }

  String _title(studio.Layer layer) {
    if (layer is studio.TextLayer) return layer.text;
    if (layer is studio.PaintLayer) return 'Drawing';
    if (layer is studio.EmojiLayer) return 'Emoji';
    return 'Sticker / photo';
  }

  void _select() {
    editor.unselectAllLayers();
    for (final id in _selected) {
      editor.selectLayerById(id, enableMultiSelect: true);
    }
  }

  void _group() {
    _select();
    editor.layerInteractionManager.groupSelectedLayers(
      editor.activeLayers,
      (layers) => editor.addHistory(layers: layers),
    );
    setState(() {});
  }

  void _ungroup(studio.Layer layer) => _refresh(
    () => editor.layerInteractionManager.ungroupLayer(
      layer,
      editor.activeLayers,
      (layers) => editor.addHistory(layers: layers),
    ),
  );
  Future<void> _properties(studio.Layer layer) async {
    final edited = await showDialog<studio.Layer>(
      useRootNavigator: false,
      context: context,
      builder: (_) => _LayerProperties(layer: _copy.copyLayer(layer)),
    );
    if (edited == null || !mounted) return;
    final i = editor.activeLayers.indexWhere((l) => l.id == layer.id);
    if (i >= 0) _refresh(() => editor.replaceLayer(index: i, layer: edited));
  }

  Future<void> _textStyle(studio.TextLayer layer) async {
    final edited = await showDialog<studio.TextLayer>(
      useRootNavigator: false,
      context: context,
      builder: (_) => StudioTextStyleDialog(
        layer: _copy.copyLayer(layer) as studio.TextLayer,
      ),
    );
    if (!mounted || edited == null) return;
    final index = editor.activeLayers.indexWhere((l) => l.id == layer.id);
    if (index >= 0)
      _refresh(() => editor.replaceLayer(index: index, layer: edited));
  }

  void _toggleLock(studio.Layer layer) {
    final copy = _copy.copyLayer(layer);
    final locked =
        !layer.interaction.enableMove &&
        !layer.interaction.enableScale &&
        !layer.interaction.enableRotate;
    copy.interaction = copy.interaction.copyWith(
      enableMove: locked,
      enableScale: locked,
      enableRotate: locked,
    );
    _refresh(
      () => editor.replaceLayer(
        index: editor.getLayerStackIndex(layer),
        layer: copy,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final layers = editor.activeLayers.reversed.toList();
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Layers',
                    style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700),
                  ),
                ),
                Text(
                  '${layers.length} items',
                  style: const TextStyle(color: Colors.white60),
                ),
                IconButton(
                  tooltip: 'Close layers',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const Text(
              'Select layers to group them. The top item appears in front.',
              style: TextStyle(fontSize: 12, color: Colors.white60),
            ),
            const SizedBox(height: 12),
            if (layers.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 36),
                child: Center(
                  child: Text(
                    'Add text, drawings or stickers to create layers.',
                  ),
                ),
              )
            else ...[
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  ActionChip(
                    label: const Text('Select all'),
                    onPressed: () => setState(
                      () => _selected.addAll(layers.map((l) => l.id)),
                    ),
                  ),
                  ActionChip(
                    label: const Text('Clear'),
                    onPressed: () => setState(_selected.clear),
                  ),
                  ActionChip(
                    label: const Text('Group'),
                    onPressed: _selected.length > 1 ? _group : null,
                  ),
                  ActionChip(
                    label: const Text('Merge ink'),
                    onPressed: _selected.length > 1
                        ? () {
                            _select();
                            if (editor.canMergeSelectedLayers) {
                              _refresh(() => editor.mergeSelectedLayers());
                            } else {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Select at least two non-censor drawing layers.',
                                  ),
                                ),
                              );
                            }
                          }
                        : null,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: layers.length,
                  separatorBuilder: (_, _) =>
                      const Divider(height: 1, color: Colors.white12),
                  itemBuilder: (context, index) {
                    final layer = layers[index];
                    return ListTile(
                      key: ValueKey(layer.id),
                      contentPadding: EdgeInsets.zero,
                      leading: Checkbox(
                        value: _selected.contains(layer.id),
                        onChanged: (on) => setState(() {
                          if (on == true) {
                            _selected.add(layer.id);
                          } else {
                            _selected.remove(layer.id);
                          }
                        }),
                      ),
                      title: Text(
                        _title(layer),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        '${(layer.opacity * 100).round()}% opacity${layer.groupId != null ? ' · Grouped' : ''}',
                        style: const TextStyle(fontSize: 11),
                      ),
                      onTap: () {
                        editor.selectLayerById(layer.id);
                        Navigator.pop(context);
                      },
                      trailing: PopupMenuButton<String>(
                        tooltip: 'Layer actions',
                        onSelected: (action) {
                          switch (action) {
                            case 'settings':
                              _properties(layer);
                            case 'textStyle':
                              if (layer is studio.TextLayer) _textStyle(layer);
                            case 'lock':
                              _toggleLock(layer);
                            case 'up':
                              _refresh(() => editor.moveLayerForward(layer));
                            case 'down':
                              _refresh(() => editor.moveLayerBackward(layer));
                            case 'front':
                              _refresh(() => editor.moveLayerToFront(layer));
                            case 'back':
                              _refresh(() => editor.moveLayerToBack(layer));
                            case 'duplicate':
                              _refresh(
                                () => editor.addLayer(
                                  _copy.duplicateLayer(layer),
                                  autoCorrectZoomOffset: false,
                                  autoCorrectZoomScale: false,
                                ),
                              );
                            case 'ungroup':
                              _ungroup(layer);
                            case 'split':
                              _refresh(() {
                                editor.selectLayerById(layer.id);
                                if (editor.canSplitSelectedLayers) {
                                  editor.splitSelectedLayers();
                                }
                              });
                            case 'delete':
                              _refresh(() => editor.removeLayer(layer));
                          }
                        },
                        itemBuilder: (_) => [
                          const PopupMenuItem(
                            value: 'settings',
                            child: Text('Opacity, blend & mask'),
                          ),
                          if (layer is studio.TextLayer)
                            const PopupMenuItem(
                              value: 'textStyle',
                              child: Text('Advanced text style'),
                            ),
                          PopupMenuItem(
                            value: 'lock',
                            child: Text(
                              layer.interaction.enableMove
                                  ? 'Lock position'
                                  : 'Unlock position',
                            ),
                          ),
                          const PopupMenuItem(
                            value: 'duplicate',
                            child: Text('Duplicate'),
                          ),
                          PopupMenuItem(
                            value: 'up',
                            enabled: index > 0,
                            child: const Text('Move forward'),
                          ),
                          PopupMenuItem(
                            value: 'down',
                            enabled: index < layers.length - 1,
                            child: const Text('Move backward'),
                          ),
                          PopupMenuItem(
                            value: 'front',
                            enabled: index > 0,
                            child: const Text('Bring to front'),
                          ),
                          PopupMenuItem(
                            value: 'back',
                            enabled: index < layers.length - 1,
                            child: const Text('Send to back'),
                          ),
                          if (layer.groupId != null)
                            const PopupMenuItem(
                              value: 'ungroup',
                              child: Text('Ungroup'),
                            ),
                          if (layer is studio.PaintLayer)
                            const PopupMenuItem(
                              value: 'split',
                              child: Text('Split drawing'),
                            ),
                          const PopupMenuItem(
                            value: 'delete',
                            child: Text('Delete layer'),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () {
                  _select();
                  Navigator.pop(context);
                },
                child: const Text('Done'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LayerProperties extends StatefulWidget {
  const _LayerProperties({required this.layer});
  final studio.Layer layer;
  @override
  State<_LayerProperties> createState() => _LayerPropertiesState();
}

class _LayerPropertiesState extends State<_LayerProperties> {
  static const _blendModes = <String, BlendMode>{
    'Normal': BlendMode.srcOver,
    'Multiply': BlendMode.multiply,
    'Screen': BlendMode.screen,
    'Overlay': BlendMode.overlay,
    'Soft light': BlendMode.softLight,
    'Hard light': BlendMode.hardLight,
    'Darken': BlendMode.darken,
    'Lighten': BlendMode.lighten,
    'Difference': BlendMode.difference,
    'Color dodge': BlendMode.colorDodge,
    'Color burn': BlendMode.colorBurn,
  };
  studio.Layer get layer => widget.layer;
  studio.LayerMaskShape? _shape;
  double _size = 1,
      _height = 1,
      _feather = 0,
      _x = .5,
      _y = .5,
      _angle = 0,
      _corner = 0;
  bool _invert = false;
  @override
  void initState() {
    super.initState();
    final mask = layer.mask;
    _shape = mask?.shape;
    _size = (mask?.size.width ?? 1).clamp(.1, 1).toDouble();
    _height = (mask?.size.height ?? 1).clamp(.1, 1).toDouble();
    _x = (mask?.center.dx ?? .5).clamp(0, 1).toDouble();
    _y = (mask?.center.dy ?? .5).clamp(0, 1).toDouble();
    _angle = (mask?.rotation ?? 0).clamp(-3.14159, 3.14159).toDouble();
    _corner = (mask?.cornerRadius ?? 0).clamp(0, 1).toDouble();
    _feather = (mask?.feather ?? 0).clamp(0, .4).toDouble();
    _invert = mask?.invert ?? false;
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Layer properties'),
    content: SizedBox(
      width: 340,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Opacity · ${(layer.opacity * 100).round()}%'),
            Slider(
              value: layer.opacity.clamp(0, 1).toDouble(),
              onChanged: (v) => setState(() => layer.opacity = v),
            ),
            const Text('Blend mode'),
            DropdownButton<BlendMode>(
              isExpanded: true,
              value: _blendModes.values.contains(layer.blendMode)
                  ? layer.blendMode
                  : BlendMode.srcOver,
              items: [
                for (final entry in _blendModes.entries)
                  DropdownMenuItem(value: entry.value, child: Text(entry.key)),
              ],
              onChanged: (mode) {
                if (mode != null) setState(() => layer.blendMode = mode);
              },
            ),
            const SizedBox(height: 12),
            const Text('Mask shape'),
            DropdownButton<String>(
              isExpanded: true,
              value: _shape?.name ?? "none",
              items: [
                const DropdownMenuItem(value: 'none', child: Text('None')),
                for (final shape in studio.LayerMaskShape.values.where(
                  (s) => s != studio.LayerMaskShape.custom,
                ))
                  DropdownMenuItem(value: shape.name, child: Text(shape.name)),
              ],
              onChanged: (name) => setState(
                () => _shape = name == null || name == 'none'
                    ? null
                    : studio.LayerMaskShape.values.byName(name),
              ),
            ),
            if (_shape != null) ...[
              const Text('Mask width'),
              Slider(
                min: .1,
                max: 1,
                value: _size,
                onChanged: (v) => setState(() => _size = v),
              ),
              const Text('Mask height'),
              Slider(
                min: .1,
                max: 1,
                value: _height,
                onChanged: (v) => setState(() => _height = v),
              ),
              const Text('Horizontal position'),
              Slider(value: _x, onChanged: (v) => setState(() => _x = v)),
              const Text('Vertical position'),
              Slider(value: _y, onChanged: (v) => setState(() => _y = v)),
              const Text('Mask rotation'),
              Slider(
                min: -3.14159,
                max: 3.14159,
                value: _angle,
                onChanged: (v) => setState(() => _angle = v),
              ),
              if (_shape == studio.LayerMaskShape.rectangle) ...[
                const Text('Corner rounding'),
                Slider(
                  value: _corner,
                  onChanged: (v) => setState(() => _corner = v),
                ),
              ],
              const Text('Feather'),
              Slider(
                min: 0,
                max: .4,
                value: _feather,
                onChanged: (v) => setState(() => _feather = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Invert mask'),
                value: _invert,
                onChanged: (v) => setState(() => _invert = v),
              ),
            ],
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          layer.mask = _shape == null
              ? null
              : studio.LayerMask(
                  shape: _shape!,
                  size: Size(_size, _height),
                  center: Offset(_x, _y),
                  rotation: _angle,
                  cornerRadius: _corner,
                  feather: _feather,
                  invert: _invert,
                );
          Navigator.pop(context, layer);
        },
        child: const Text('Apply'),
      ),
    ],
  );
}
