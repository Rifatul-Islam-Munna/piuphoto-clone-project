import 'package:material_ui/material_ui.dart';
import 'package:pro_image_editor/pro_image_editor.dart' as studio;

/// Edits a private copy of the layer; nothing is committed until Apply.
class StudioTextStyleDialog extends StatefulWidget {
  const StudioTextStyleDialog({super.key, required this.layer});
  final studio.TextLayer layer;
  @override
  State<StudioTextStyleDialog> createState() => _StudioTextStyleDialogState();
}

class _StudioTextStyleDialogState extends State<StudioTextStyleDialog> {
  studio.TextLayer get layer => widget.layer;
  late final TextEditingController _text;
  static const _colors = [
    Colors.white,
    Colors.black,
    Color(0xffefc66d),
    Color(0xfffd83ad),
    Color(0xff65bfff),
    Color(0xffb7a2ff),
    Color(0xff85d7aa),
    Color(0xffee6262),
  ];
  static const _gradients = <String, List<Color>>{
    'Gold': [Color(0xff9b632b), Color(0xffffe9a5), Color(0xffc88736)],
    'Sunset': [Color(0xffff936a), Color(0xffed568e), Color(0xffa68aff)],
    'Ocean': [Color(0xff69e4ef), Color(0xff4579ff)],
    'Silver': [Color(0xff707888), Colors.white, Color(0xffa6b2c8)],
  };
  TextStyle get _style => layer.textStyle ?? const TextStyle();
  @override
  void initState() {
    super.initState();
    _text = TextEditingController(text: layer.text);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Widget _slider(
    String label,
    double value,
    double min,
    double max,
    ValueChanged<double> change, {
    String? display,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(child: Text(label)),
          Text(
            display ?? value.toStringAsFixed(1),
            style: const TextStyle(color: Colors.white60),
          ),
        ],
      ),
      Slider(
        value: value.clamp(min, max).toDouble(),
        min: min,
        max: max,
        onChanged: (v) => setState(() => change(v)),
      ),
    ],
  );
  Widget _palette(
    String label,
    Color selected,
    ValueChanged<Color> onChanged,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label),
      const SizedBox(height: 7),
      Wrap(
        spacing: 7,
        runSpacing: 7,
        children: [
          for (final color in _colors)
            Tooltip(
              message:
                  'Color ${color.toARGB32().toRadixString(16).substring(2)}',
              child: InkWell(
                onTap: () => setState(() => onChanged(color)),
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  width: 31,
                  height: 31,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: color,
                    border: Border.all(
                      color: selected == color
                          ? const Color(0xff4e89ff)
                          : Colors.white24,
                      width: selected == color ? 3 : 1,
                    ),
                  ),
                  child: selected == color
                      ? Icon(
                          Icons.check,
                          size: 16,
                          color: color.computeLuminance() > .5
                              ? Colors.black
                              : Colors.white,
                        )
                      : null,
                ),
              ),
            ),
        ],
      ),
    ],
  );
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Text styling'),
    content: SizedBox(
      width: 360,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _text,
              maxLines: 3,
              minLines: 1,
              maxLength: 500,
              decoration: const InputDecoration(
                labelText: 'Text',
                border: OutlineInputBorder(),
              ),
              onChanged: (v) => setState(() => layer.text = v),
            ),
            const Text('Style', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 7,
              runSpacing: 6,
              children: [
                FilterChip(
                  label: const Text('Bold'),
                  selected:
                      (_style.fontWeight?.value ?? 400) >=
                      FontWeight.w600.value,
                  onSelected: (v) => setState(
                    () => layer.textStyle = _style.copyWith(
                      fontWeight: v ? FontWeight.bold : FontWeight.normal,
                    ),
                  ),
                ),
                FilterChip(
                  label: const Text('Italic'),
                  selected: _style.fontStyle == FontStyle.italic,
                  onSelected: (v) => setState(
                    () => layer.textStyle = _style.copyWith(
                      fontStyle: v ? FontStyle.italic : FontStyle.normal,
                    ),
                  ),
                ),
                FilterChip(
                  label: const Text('Underline'),
                  selected: _style.decoration == TextDecoration.underline,
                  onSelected: (v) => setState(
                    () => layer.textStyle = _style.copyWith(
                      decoration: v
                          ? TextDecoration.underline
                          : TextDecoration.none,
                    ),
                  ),
                ),
                FilterChip(
                  label: const Text('Uppercase'),
                  selected: layer.uppercase,
                  onSelected: (v) => setState(() => layer.uppercase = v),
                ),
                FilterChip(
                  label: const Text('Shadow'),
                  selected: _style.shadows?.isNotEmpty ?? false,
                  onSelected: (v) => setState(
                    () => layer.textStyle = _style.copyWith(
                      shadows: v
                          ? const [
                              Shadow(
                                color: Colors.black87,
                                offset: Offset(2, 3),
                                blurRadius: 5,
                              ),
                            ]
                          : const [],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _slider(
              'Letter spacing',
              _style.letterSpacing ?? 0,
              -2,
              10,
              (v) => layer.textStyle = _style.copyWith(letterSpacing: v),
            ),
            _slider(
              'Line spacing',
              _style.height ?? 1.2,
              .7,
              2.5,
              (v) => layer.textStyle = _style.copyWith(height: v),
            ),
            _slider(
              'Curve',
              layer.curvature,
              -1,
              1,
              (v) => layer.curvature = v,
              display: '${(layer.curvature * 100).round()}',
            ),
            const Divider(),
            _palette('Text color', layer.color, (c) {
              layer.color = c;
              layer.gradient = null;
            }),
            const SizedBox(height: 12),
            const Text('Gradient fill'),
            Wrap(
              spacing: 6,
              children: [
                ActionChip(
                  label: const Text('Solid'),
                  onPressed: () => setState(() => layer.gradient = null),
                ),
                for (final entry in _gradients.entries)
                  ActionChip(
                    label: Text(entry.key),
                    onPressed: () => setState(
                      () => layer.gradient = studio.TextGradient(
                        colors: entry.value,
                      ),
                    ),
                  ),
              ],
            ),
            if (layer.gradient != null)
              _slider(
                'Gradient angle',
                layer.gradient!.angle,
                -3.14159,
                3.14159,
                (v) => layer.gradient = studio.TextGradient(
                  colors: layer.gradient!.colors,
                  stops: layer.gradient!.stops,
                  angle: v,
                ),
              ),
            const Divider(),
            _slider(
              'Outline width',
              layer.outlineWidth,
              0,
              8,
              (v) => layer.outlineWidth = v,
            ),
            if (layer.outlineWidth > 0)
              _palette(
                'Outline color',
                layer.outlineColor,
                (c) => layer.outlineColor = c,
              ),
            const SizedBox(height: 12),
            const Text('Text effect'),
            DropdownButton<String>(
              isExpanded: true,
              value: layer.effect?.type.name ?? 'none',
              items: [
                const DropdownMenuItem(value: 'none', child: Text('None')),
                for (final effect in studio.TextLayerEffectType.values.where(
                  (e) => e != studio.TextLayerEffectType.custom,
                ))
                  DropdownMenuItem(
                    value: effect.name,
                    child: Text(switch (effect) {
                      studio.TextLayerEffectType.rgbSplit => 'RGB split',
                      studio.TextLayerEffectType.block => '3D block',
                      _ => effect.name,
                    }),
                  ),
              ],
              onChanged: (name) => setState(
                () => layer.effect = name == null || name == 'none'
                    ? null
                    : studio.TextLayerEffect(
                        type: studio.TextLayerEffectType.values.byName(name),
                        color: layer.effect?.color ?? Colors.white,
                        intensity: layer.effect?.intensity ?? .5,
                      ),
              ),
            ),
            if (layer.effect != null) ...[
              _slider(
                'Effect strength',
                layer.effect!.intensity,
                0,
                1,
                (v) => layer.effect = studio.TextLayerEffect(
                  type: layer.effect!.type,
                  color: layer.effect!.color,
                  intensity: v,
                ),
              ),
              _palette(
                'Effect color',
                layer.effect!.color,
                (c) => layer.effect = studio.TextLayerEffect(
                  type: layer.effect!.type,
                  color: c,
                  intensity: layer.effect!.intensity,
                ),
              ),
              const Text(
                'Animated effects are captured as a still in saved photos.',
                style: TextStyle(fontSize: 11, color: Colors.white60),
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
        onPressed: layer.text.trim().isEmpty
            ? null
            : () => Navigator.pop(context, layer),
        child: const Text('Apply'),
      ),
    ],
  );
}
