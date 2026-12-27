import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'photo_color_tools.dart';
import 'photo_edit_engine.dart';

final photoLookKeys = <String>{
  ...PhotoEditRecipe.adjustments,
  ...curveNames,
  for (final color in mixColors)
    for (final axis in ['Hue', 'Saturation', 'Luminance']) '$color $axis',
};

/// A reusable color/effect recipe, deliberately excluding image-specific data.
class PhotoLook {
  PhotoLook({
    required this.name,
    required this.filter,
    required this.filterStrength,
    required Map<String, double> values,
    required this.effect,
    required this.effectStrength,
  }) : values = Map.unmodifiable(values);
  final String name, filter, effect;
  final double filterStrength, effectStrength;
  final Map<String, double> values;
  factory PhotoLook.fromRecipe(String name, PhotoEditRecipe recipe) =>
      PhotoLook(
        name: name.trim(),
        filter: recipe.filter,
        filterStrength: recipe.filterStrength,
        values: {
          for (final e in recipe.values.entries)
            if (photoLookKeys.contains(e.key) && e.value.isFinite)
              e.key: e.value.clamp(-100, 100).toDouble(),
        },
        effect: recipe.effect == 'Mosaic' ? 'None' : recipe.effect,
        effectStrength: recipe.effectStrength,
      );
  factory PhotoLook.fromJson(Map<String, dynamic> json) {
    final name = json['name'];
    if (name is! String || name.trim().isEmpty || name.length > 60)
      throw const FormatException('Invalid look name.');
    final filter = json['filter'],
        effect = json['effect'],
        values = json['values'];
    double strength(Object? n) =>
        n is num && n.isFinite ? n.clamp(0, 100).toDouble() : 100;
    return PhotoLook(
      name: name.trim(),
      filter: PhotoEditRecipe.filters.contains(filter)
          ? filter as String
          : 'No Filter',
      filterStrength: strength(json['filterStrength']),
      effect: PhotoEditRecipe.effects.contains(effect) && effect != 'Mosaic'
          ? effect as String
          : 'None',
      effectStrength: strength(json['effectStrength']),
      values: values is Map
          ? {
              for (final e in values.entries)
                if (e.key is String &&
                    photoLookKeys.contains(e.key) &&
                    e.value is num &&
                    (e.value as num).isFinite)
                  e.key as String: (e.value as num).clamp(-100, 100).toDouble(),
            }
          : {},
    );
  }
  Map<String, dynamic> toJson() => {
    'name': name,
    'filter': filter,
    'filterStrength': filterStrength,
    'values': values,
    'effect': effect,
    'effectStrength': effectStrength,
  };
  PhotoEditRecipe applyTo(PhotoEditRecipe current) => current.copyWith(
    filter: filter,
    filterStrength: filterStrength,
    values: values,
    effect: effect,
    effectStrength: effectStrength,
    // Preserve full-photo pixelation even if the old effect used the legacy field.
    mosaicBounds:
        current.mosaicBounds ??
        (current.effect == 'Mosaic' ? const [0, 0, 1, 1] : null),
  );
  bool get isNeutral =>
      filter == 'No Filter' &&
      effect == 'None' &&
      values.values.every((v) => v == 0);
  String get description {
    final parts = <String>[
      if (filter != 'No Filter') filter,
      if (values.values.any((v) => v != 0))
        '${values.values.where((v) => v != 0).length} adjustments',
      if (effect != 'None') effect,
    ];
    return parts.isEmpty ? 'Neutral color settings' : parts.join(' / ');
  }
}

class PhotoLookStore {
  PhotoLookStore(this.prefs);
  final SharedPreferences prefs;
  static const key = 'photo_editor_saved_looks_v1';
  static const lastKey = 'photo_editor_last_look_v1';
  static const maxLooks = 50;
  List<PhotoLook> read() {
    try {
      final raw = jsonDecode(prefs.getString(key) ?? '[]');
      if (raw is! List) return [];
      final result = <PhotoLook>[];
      for (final item in raw.take(maxLooks)) {
        if (item is Map<String, dynamic>) {
          try {
            result.add(PhotoLook.fromJson(item));
          } catch (_) {}
        }
      }
      return result;
    } catch (_) {
      return [];
    }
  }

  PhotoLook? last() {
    try {
      final raw = jsonDecode(prefs.getString(lastKey) ?? 'null');
      return raw is Map<String, dynamic> ? PhotoLook.fromJson(raw) : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> saveLast(PhotoEditRecipe recipe) async {
    if (!await prefs.setString(
      lastKey,
      jsonEncode(PhotoLook.fromRecipe('Last saved look', recipe).toJson()),
    )) {
      throw StateError('Unable to save last look');
    }
  }

  Future<void> put(PhotoLook look) async {
    if (look.name.trim().isEmpty || look.name.length > 60)
      throw const FormatException('Enter a name of 1-60 characters.');
    final all = read();
    final index = all.indexWhere(
      (l) => l.name.toLowerCase() == look.name.toLowerCase(),
    );
    if (index < 0 && all.length >= maxLooks)
      throw const FormatException(
        'You can save up to 50 looks. Delete one to add another.',
      );
    if (index >= 0) {
      all[index] = look;
    } else {
      all.insert(0, look);
    }
    if (!await prefs.setString(
      key,
      jsonEncode(all.map((l) => l.toJson()).toList()),
    ))
      throw StateError('Unable to save look');
  }

  Future<void> remove(String name) async {
    final all = read()..removeWhere((l) => l.name == name);
    if (!await prefs.setString(
      key,
      jsonEncode(all.map((l) => l.toJson()).toList()),
    ))
      throw StateError('Unable to delete look');
  }
}
