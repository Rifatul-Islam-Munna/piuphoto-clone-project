import 'dart:async';
import 'package:crop_your_image/crop_your_image.dart';
import 'package:mobileapp/core/utils/image_loader.dart';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobileapp/core/network/dio_helper.dart';
import 'package:mobileapp/models/event_image_model.dart';
import 'package:mobileapp/pages/event_gallery/photo_edit_engine.dart';
import 'photo_color_tools.dart';
import 'photo_saved_looks.dart';
import 'photo_saved_looks_sheet.dart';
import 'photo_export_review.dart';
import 'photo_studio_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _blue = Color(0xff2869f5);
const _panel = Color(0xff303030);

class PhotoEditorPage extends StatefulWidget {
  const PhotoEditorPage({
    super.key,
    required this.image,
    this.loadOriginal,
    this.persistEdit,
  });
  final EventImageModel image;
  @visibleForTesting
  final Future<Uint8List> Function()? loadOriginal;
  @visibleForTesting
  final Future<void> Function(Uint8List bytes, bool replace)? persistEdit;

  @override
  State<PhotoEditorPage> createState() => _PhotoEditorPageState();
}

class _PhotoEditorPageState extends State<PhotoEditorPage> {
  final _network = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 30),
      receiveTimeout: const Duration(minutes: 2),
    ),
  );
  final _cancel = CancelToken();
  final _history = <({Uint8List source, PhotoEditRecipe recipe})>[];
  final _redo = <({Uint8List source, PhotoEditRecipe recipe})>[];
  Uint8List? _original, _source, _basePreview, _preview, _originalPreview;
  Map<String, Uint8List> _thumbnails = {};
  PhotoEditRecipe _recipe = const PhotoEditRecipe();
  PhotoEditRecipe? _entry;
  String _category = 'Adjustment', _panelName = '', _adjustment = 'Exposure';
  int _quality = 92, _generation = 0;
  String _filterGroup = 'All',
      _colorGroup = 'Light',
      _mixColor = 'Orange',
      _curvePoint = 'Curve midtones';
  List<List<int>>? _histogram;
  bool _showHistogram = true;
  bool _loading = true, _saving = false, _rendering = false, _compare = false;
  String? _error;
  String _busyLabel = '';
  Timer? _debounce;
  String? _operationId;
  bool _aiIncluded = false, _cloudAvailable = false, _canReplace = true;
  int _aiCredits = 0;
  final _toolsController = ScrollController();
  bool _scrollingToCategory = false;
  bool get _busy => _saving || _loading;
  bool get _dirty =>
      _history.isNotEmpty || _entry != null || _source != _original;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _toolsController.dispose();
    _cancel.cancel();
    _network.close(force: true);
    super.dispose();
  }

  String _message(Object error) {
    if (error is DioException) {
      final data = error.response?.data;
      if (data is Map && data['message'] != null) {
        return data['message'].toString();
      }
      if (data is List<int>) {
        try {
          final message = String.fromCharCodes(data);
          if (message.isNotEmpty && message.length < 500) return message;
        } catch (_) {}
      }
      if (error.response?.statusCode == 403) {
        return 'Your plan or event permissions do not allow this action.';
      }
      if (error.response?.statusCode == 409) {
        return 'Photo has changed or AI is processing. Refresh the gallery and try again.';
      }
      return 'Network request failed. Please try again.';
    }
    return error is FormatException
        ? error.message
        : 'Could not process the photo. Please try again.';
  }

  void _notice(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final Uint8List bytes;
      if (widget.loadOriginal != null) {
        bytes = await widget.loadOriginal!();
      } else {
        await _refreshCapabilities();
        final url = Uri.parse(UrlHelper.fixLocalUrl(widget.image.imageUrl));
        if (!['http', 'https'].contains(url.scheme)) {
          throw const FormatException('Invalid original image URL.');
        }
        final response = await _network.get<List<int>>(
          url.toString(),
          options: Options(responseType: ResponseType.bytes),
          cancelToken: _cancel,
          onReceiveProgress: (count, total) {
            if (count > 64 * 1024 * 1024 || total > 64 * 1024 * 1024) {
              _cancel.cancel('Photo exceeds 64 MB');
            }
          },
        );
        bytes = Uint8List.fromList(response.data ?? []);
      }
      final preview = await compute(preparePhotoPreview, bytes);
      if (!mounted) return;
      setState(() {
        _original = _source = bytes;
        _originalPreview = _basePreview = _preview = preview;
        _loading = false;
      });
      _loadThumbnails(preview);
      final prefs = await SharedPreferences.getInstance();
      if (mounted) {
        setState(
          () => _quality = (prefs.getInt('photo_editor_quality') ?? 92).clamp(
            1,
            100,
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = _message(error);
        });
      }
    }
  }

  Future<void> _refreshCapabilities() async {
    final response = await DioHelper.get(
      '/eventImage/editor/capabilities',
      queryParameters: {'id': widget.image.id},
    );
    final data = response.data;
    if (data is! Map || data['canEdit'] != true) {
      throw const FormatException(
        'You do not have permission to edit this photo.',
      );
    }
    if (mounted) {
      setState(() {
        _aiIncluded = data['aiIncluded'] == true;
        _cloudAvailable = data['cloudAvailable'] == true;
        _aiCredits = (data['aiCredits'] as num?)?.toInt() ?? 0;
        _canReplace = data['canReplace'] != false;
      });
    }
  }

  Future<void> _loadThumbnails(Uint8List base) async {
    try {
      final thumbnails = await compute(photoFilterThumbnails, base);
      if (mounted && identical(_basePreview, base)) {
        setState(() => _thumbnails = thumbnails);
      }
    } catch (_) {}
  }

  void _change(PhotoEditRecipe recipe) {
    setState(() {
      _recipe = recipe;
      _operationId = null;
    });
    _schedulePreview();
  }

  void _schedulePreview() {
    final generation = ++_generation;
    _debounce?.cancel();
    final bytes = _basePreview;
    if (bytes == null) return;
    final recipe = _recipe;
    _debounce = Timer(const Duration(milliseconds: 90), () async {
      if (!mounted) return;
      if (_rendering) {
        _schedulePreview();
        return;
      }
      setState(() => _rendering = true);
      try {
        final output = await compute(renderPhoto, (
          bytes: bytes,
          recipe: recipe,
          maxSide: 1200,
          quality: 88,
        ));
        if (mounted && generation == _generation) {
          setState(() => _preview = output);
          if (_entry != null && _panelName == 'Colors') {
            unawaited(_updateHistogram(output, generation));
          }
        }
      } catch (error) {
        if (mounted && generation == _generation) _notice(_message(error));
      } finally {
        if (mounted) setState(() => _rendering = false);
      }
    });
  }

  void _openPanel(String name) {
    setState(() {
      _panelName = name;
      _entry = _recipe;
    });
    if (name == 'Crop') unawaited(_visualCrop());
    if (name == 'Colors' && _preview != null) {
      unawaited(_updateHistogram(_preview!, _generation));
    }
  }

  Future<void> _updateHistogram(Uint8List bytes, int generation) async {
    try {
      final result = await compute(photoHistogram, bytes);
      if (mounted && generation == _generation) {
        setState(() => _histogram = result);
      }
    } catch (_) {}
  }

  void _setValue(String key, double value) =>
      _change(_recipe.copyWith(values: {..._recipe.values, key: value}));

  Future<void> _autoTone() async {
    final base = _basePreview;
    if (base == null || _busy) return;
    final originalRecipe = _recipe;
    final values = await compute(autoPhotoTone, base);
    if (mounted &&
        identical(base, _basePreview) &&
        identical(originalRecipe, _recipe) &&
        _panelName == 'Colors') {
      _change(_recipe.copyWith(values: {..._recipe.values, ...values}));
      _notice('Auto light applied. Fine-tune any slider.');
    }
  }

  Future<void> _openStudio({PhotoStudioTool tool = PhotoStudioTool.all}) async {
    if (_source == null || _busy) return;
    final source = _source!, recipe = _recipe, entry = _entry;
    setState(() {
      _saving = true;
      _busyLabel = 'Preparing full-resolution studio...';
    });
    try {
      final input = await compute(renderPhoto, (
        bytes: source,
        recipe: recipe,
        maxSide: 0,
        quality: 100,
      ));
      final size = await compute(photoDimensions, input);
      if (size.$1 > 8192 || size.$2 > 8192 || size.$1 * size.$2 > 40000000) {
        throw const FormatException(
          'Studio supports up to 40 megapixels and 8192 pixels per side. Crop the photo first. Manual tools still support larger photos.',
        );
      }
      if (!mounted) return;
      setState(() => _saving = false);
      final studioResult = await Navigator.of(context).push<PhotoStudioResult>(
        MaterialPageRoute(
          builder: (_) => PhotoStudioPage(bytes: input, tool: tool),
        ),
      );
      if (!mounted || studioResult == null) return;
      final result = studioResult.bytes;
      if (identical(result, input)) return;
      setState(() {
        _saving = true;
        _busyLabel = 'Applying studio changes...';
      });
      final outputSize = await compute(photoDimensions, result);
      final unexpectedSize = studioResult.transformed
          ? outputSize.$1 * outputSize.$2 >
                    size.$1 * size.$2 + 2 * (size.$1 + size.$2) ||
                outputSize.$1 > 8192 ||
                outputSize.$2 > 8192
          : (size.$1 - outputSize.$1).abs() > 1 ||
                (size.$2 - outputSize.$2).abs() > 1;
      if (unexpectedSize) {
        throw const FormatException(
          'Studio returned an unexpected image size. Your previous draft has been kept.',
        );
      }
      final preview = await compute(preparePhotoPreview, result);
      if (!mounted) return;
      _debounce?.cancel();
      ++_generation;
      _history.add((source: source, recipe: entry ?? recipe));
      _redo.clear();
      setState(() {
        _source = result;
        _basePreview = preview;
        _preview = preview;
        _recipe = const PhotoEditRecipe();
        _entry = null;
        _panelName = '';
        _thumbnails = {};
        _histogram = null;
        _operationId = null;
      });
      unawaited(_loadThumbnails(preview));
      _notice('Studio changes applied. Save as new or Replace when ready.');
    } catch (error) {
      _notice(_message(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _finishPanel(bool apply) {
    final entry = _entry;
    final changed = entry != null && !identical(entry, _recipe);
    if (entry != null && _source != null) {
      if (apply && !identical(entry, _recipe)) {
        _history.add((source: _source!, recipe: entry));
        _redo.clear();
      } else if (!apply) {
        _recipe = entry;
      }
    }
    setState(() {
      _entry = null;
      _panelName = '';
    });
    if (!apply && changed) _schedulePreview();
  }

  Future<void> _restore(
    ({Uint8List source, PhotoEditRecipe recipe}) state,
  ) async {
    final changed = !identical(state.source, _source);
    if (changed) {
      setState(() => _loading = true);
      try {
        final base = await compute(preparePhotoPreview, state.source);
        if (!mounted) return;
        setState(() {
          _basePreview = base;
          _thumbnails = {};
        });
        _loadThumbnails(base);
      } finally {
        if (mounted) setState(() => _loading = false);
      }
    }
    if (!mounted) return;
    setState(() {
      _source = state.source;
      _recipe = state.recipe;
      _operationId = null;
    });
    _schedulePreview();
  }

  Future<void> _undo(bool redo) async {
    final from = redo ? _redo : _history;
    final to = redo ? _history : _redo;
    if (_busy || from.isEmpty || _source == null || _entry != null) return;
    to.add((source: _source!, recipe: _recipe));
    await _restore(from.removeLast());
  }

  Future<void> _exit() async {
    if (_saving) return;
    if (_entry != null) {
      _finishPanel(false);
      return;
    }
    if (!_dirty) {
      Navigator.pop(context);
      return;
    }
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Discard changes?'),
        content: const Text('Your unsaved edits will be lost.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep editing'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (discard == true && mounted) Navigator.pop(context);
  }

  Future<void> _qualitySettings() async {
    var value = _quality;
    final result = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Quality Settings',
                        style: TextStyle(
                          fontSize: 21,
                          color: Colors.black,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close, color: Colors.black54),
                    ),
                  ],
                ),
                const SizedBox(height: 15),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  children: [
                    const Text(
                      'Clarity',
                      style: TextStyle(color: Colors.black),
                    ),
                    Wrap(
                      spacing: 3,
                      children: [
                        for (final preset in [
                          ('Medium', 75),
                          ('High', 92),
                          ('Ultra High', 100),
                        ])
                          ChoiceChip(
                            label: Text(preset.$1),
                            selected: value == preset.$2,
                            onSelected: (_) => update(() => value = preset.$2),
                          ),
                      ],
                    ),
                  ],
                ),
                Row(
                  children: [
                    IconButton(
                      onPressed: () =>
                          update(() => value = (value - 1).clamp(1, 100)),
                      icon: const Icon(
                        Icons.remove_circle_outline,
                        color: _blue,
                      ),
                    ),
                    Expanded(
                      child: Slider(
                        value: value.toDouble(),
                        min: 1,
                        max: 100,
                        divisions: 99,
                        activeColor: _blue,
                        onChanged: (n) => update(() => value = n.round()),
                      ),
                    ),
                    IconButton(
                      onPressed: () =>
                          update(() => value = (value + 1).clamp(1, 100)),
                      icon: const Icon(Icons.add_circle_outline, color: _blue),
                    ),
                    SizedBox(
                      width: 42,
                      child: Text(
                        '$value',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.black),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  'JPEG export quality · original pixel dimensions are retained unless cropped.',
                  style: TextStyle(color: Colors.black54, fontSize: 12),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xffeeeeee),
                          foregroundColor: Colors.black,
                        ),
                        onPressed: () => update(() => value = 92),
                        child: const Text('Reset'),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: FilledButton(
                        style: FilledButton.styleFrom(backgroundColor: _blue),
                        onPressed: () => Navigator.pop(context, value),
                        child: const Text('Save'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      _quality = result;
      _operationId = null;
    });
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('photo_editor_quality', result);
  }

  List<String> get _allAdjustmentKeys => photoLookKeys.toList();

  Future<void> _myLooks() async {
    if (_busy || _source == null || _entry != null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted || _busy) return;
      final look = await showModalBottomSheet<PhotoLook>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        backgroundColor: const Color(0xff18191c),
        builder: (_) =>
            PhotoLooksSheet(store: PhotoLookStore(prefs), recipe: _recipe),
      );
      if (!mounted || look == null || _source == null) return;
      _history.add((source: _source!, recipe: _recipe));
      _redo.clear();
      _change(look.applyTo(_recipe));
      _notice('Applied "${look.name}". Undo is available.');
    } catch (error) {
      _notice(_message(error));
    }
  }

  Future<void> _exportReview() async {
    if (_busy || _source == null || _entry != null) return;
    setState(() {
      _saving = true;
      _busyLabel = 'Checking full-resolution export...';
    });
    try {
      final report = await compute(inspectPhotoExport, (
        bytes: _source!,
        recipe: _recipe,
        maxSide: 0,
        quality: _quality,
      ));
      if (!mounted) return;
      setState(() => _saving = false);
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        backgroundColor: const Color(0xff18191c),
        builder: (_) => PhotoExportReviewSheet(report: report),
      );
    } catch (error) {
      _notice(_message(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _reapply() async {
    final prefs = await SharedPreferences.getInstance();
    final values = <String, double>{};
    for (final key in _allAdjustmentKeys) {
      final saved = prefs.getDouble('photo_editor_adjustment_$key');
      if (saved != null) values[key] = saved;
    }
    if (!mounted) return;
    if (values.isEmpty) {
      _notice('No saved color adjustments yet.');
      return;
    }
    _change(_recipe.copyWith(values: values));
  }

  Future<void> _save(bool replace) async {
    if (_busy || _source == null || _entry != null) return;
    if (replace && !_canReplace) {
      _notice(
        'This photo is still being processed by AI. Save as new, or wait for the current enhancement to finish.',
      );
      return;
    }
    if (replace) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Replace original?'),
          content: const Text(
            'The edited photo will replace this gallery image. Its gallery ID and visibility will be retained.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Replace'),
            ),
          ],
        ),
      );
      if (yes != true || !mounted) return;
    }
    setState(() {
      _saving = true;
      _busyLabel = 'Rendering full-resolution photo...';
    });
    try {
      final bytes = await compute(renderPhoto, (
        bytes: _source!,
        recipe: _recipe,
        maxSide: 0,
        quality: _quality,
      ));
      if (!mounted) return;
      if (bytes.length > 64 * 1024 * 1024) {
        throw const FormatException(
          'Export exceeds 64 MB. Reduce JPEG quality in Quality Settings.',
        );
      }
      setState(() => _busyLabel = 'Saving to gallery...');
      _operationId ??=
          'edit-${DateTime.now().microsecondsSinceEpoch}-${widget.image.id}';
      if (widget.persistEdit != null) {
        await widget.persistEdit!(bytes, replace);
      } else {
        final response = await DioHelper.post(
          '/eventImage/editor/save',
          queryParameters: {
            'id': widget.image.id,
            'mode': replace ? 'replace' : 'copy',
          },
          data: FormData.fromMap({
            'expectedUrl': widget.image.imageUrl,
            'operationId': _operationId,
            'image': MultipartFile.fromBytes(bytes, filename: 'edited.jpg'),
          }),
          options: Options(
            receiveTimeout: const Duration(minutes: 3),
            sendTimeout: const Duration(minutes: 3),
          ),
          cancelToken: _cancel,
        );
        if (response.data is! Map || response.data['data'] == null) {
          throw StateError('Missing save receipt');
        }
      }
      try {
        final prefs = await SharedPreferences.getInstance();
        await PhotoLookStore(prefs).saveLast(_recipe);
        for (final key in _allAdjustmentKeys) {
          await prefs.setDouble(
            'photo_editor_adjustment_$key',
            _recipe.values[key] ?? 0,
          );
        }
      } catch (_) {}
      if (mounted) {
        setState(() => _saving = false);
        Navigator.pop(context, true);
      }
    } catch (error) {
      if (mounted) _notice(_message(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<Uint8List?> _pickReference() async {
    final file = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (file == null) return null;
    if (await file.length() > 50 * 1024 * 1024) {
      throw const FormatException('Reference photo exceeds 50 MB.');
    }
    return file.readAsBytes();
  }

  Future<void> _multipleExposure() async {
    _openPanel('Multiple Exposure');
    if (_recipe.overlay != null) return;
    await _selectOverlay();
  }

  Future<void> _selectOverlay() async {
    try {
      final bytes = await _pickReference();
      if (mounted && bytes != null) {
        // Validate and retain an appropriately sized reference.
        final prepared = await compute(preparePhotoOverlay, bytes);
        if (mounted) _change(_recipe.copyWith(overlay: prepared));
      }
    } catch (error) {
      _notice(_message(error));
    }
  }

  Future<void> _ai(String tool, String label) async {
    if (!_aiIncluded || !_cloudAvailable || _aiCredits < 3) {
      if (!_aiIncluded) {
        _notice(
          'AI Beauty and Perfect Group Photo require an eligible subscription plan.',
        );
      } else if (!_cloudAvailable)
        _notice(
          'Cloud Editing is unavailable. Manual editing is still available.',
        );
      else
        _notice('Not enough event-owner AI credits. 3 credits are required.');
      return;
    }
    var strength = 50.0;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text(label),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Cloud AI editing uses 3 event-owner AI credits. $_aiCredits credits available. Your current draft is sent to the AI provider. Review the result before saving.',
              ),
              const SizedBox(height: 12),
              Text('Intensity: ${strength.round()}'),
              Slider(
                value: strength,
                min: 1,
                max: 100,
                onChanged: (v) => update(() => strength = v),
              ),
              if (tool == 'group')
                const Text(
                  'Choose a second photo of the same group after confirming.',
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Apply AI'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted || _source == null) return;
    try {
      final reference = tool == 'group' ? await _pickReference() : null;
      if (tool == 'group' && reference == null || !mounted) return;
      setState(() {
        _saving = true;
        _busyLabel = 'Cloud Editing...';
      });
      final bytes = await compute(renderPhoto, (
        bytes: _source!,
        recipe: _recipe,
        maxSide: 4096,
        quality: 95,
      ));
      final ref = reference == null
          ? null
          : await compute(renderPhoto, (
              bytes: reference,
              recipe: const PhotoEditRecipe(),
              maxSide: 4096,
              quality: 95,
            ));
      final response = await DioHelper.post(
        '/eventImage/editor/ai',
        queryParameters: {'id': widget.image.id},
        data: FormData.fromMap({
          'tool': tool,
          'strength': strength.round().toString(),
          'image': MultipartFile.fromBytes(bytes, filename: 'draft.jpg'),
          if (ref != null)
            'reference': MultipartFile.fromBytes(
              ref,
              filename: 'reference.jpg',
            ),
        }),
        options: Options(
          responseType: ResponseType.bytes,
          receiveTimeout: const Duration(minutes: 4),
          sendTimeout: const Duration(minutes: 3),
        ),
        cancelToken: _cancel,
      );
      final output = Uint8List.fromList((response.data as List).cast<int>());
      final base = await compute(preparePhotoPreview, output);
      if (!mounted) return;
      _history.add((source: _source!, recipe: _recipe));
      _redo.clear();
      setState(() {
        _source = output;
        _basePreview = base;
        _preview = base;
        _recipe = const PhotoEditRecipe();
        _thumbnails = {};
        _operationId = null;
      });
      _loadThumbnails(base);
      _notice('AI draft ready. Review it, then save as new or replace.');
      try {
        await _refreshCapabilities();
      } catch (_) {
        if (mounted) {
          setState(() => _aiCredits = (_aiCredits - 3).clamp(0, 100000000));
        }
      }
    } catch (error) {
      _notice(_message(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _action(
    String text,
    IconData icon,
    VoidCallback? action, {
    String? badge,
    bool active = false,
  }) => InkWell(
    onTap: action,
    borderRadius: BorderRadius.circular(8),
    child: SizedBox(
      width: 96,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Icon(icon, color: active ? _blue : Colors.white, size: 30),
              if (badge != null)
                Positioned(
                  top: -7,
                  right: -22,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: badge == 'AI'
                          ? const Color(0xff7747f4)
                          : const Color(0xff52616d),
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Text(
                      badge,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 7),
          Text(
            text,
            textAlign: TextAlign.center,
            maxLines: 2,
            style: TextStyle(
              color: active ? _blue : Colors.white70,
              fontSize: 12,
            ),
          ),
        ],
      ),
    ),
  );

  Widget _horizontal(List<Widget> items) => SizedBox(
    height: 98,
    child: ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 7),
      children: items,
    ),
  );

  Future<void> _scrollTools(String category) async {
    setState(() => _category = category);
    if (!_toolsController.hasClients) return;
    _scrollingToCategory = true;
    final offset = switch (category) {
      'Beauty' => 302.0,
      'Creative' => 604.0,
      _ => 0.0,
    };
    try {
      await _toolsController.animateTo(
        offset.clamp(0, _toolsController.position.maxScrollExtent),
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    } finally {
      _scrollingToCategory = false;
    }
  }

  Widget _mainTools() {
    final adjustment = <Widget>[
      _action(
        'Filters',
        Icons.filter_vintage_outlined,
        () => _openPanel('Filters'),
      ),
      _action('Colors', Icons.palette_outlined, () => _openPanel('Colors')),
      _action('Crop', Icons.crop_rotate, () => _openPanel('Crop')),
    ];
    final beauty = <Widget>[
      _action(
        'Skin Beautification',
        Icons.face_retouching_natural,
        () => _ai('skin', 'Skin Beautification'),
        badge: 'AI',
      ),
      _action(
        'Facial Beautification',
        Icons.face_outlined,
        () => _ai('facial', 'Facial Beautification'),
        badge: 'AI',
      ),
      _action(
        'Body Beautification',
        Icons.accessibility_new,
        () => _ai('body', 'Body Beautification'),
        badge: 'AI',
      ),
    ];
    final creative = <Widget>[
      _action(
        'Effects',
        Icons.auto_awesome_outlined,
        () => _openPanel('Effects'),
      ),
      _action('Multiple Exposure', Icons.filter_none, _multipleExposure),
      _action(
        'Perfect Group Photo',
        Icons.groups_2_outlined,
        () => _ai('group', 'Perfect Group Photo'),
        badge: 'VIP',
      ),
      _action('Mosaic', Icons.grid_on, () => _openPanel('Mosaic')),
      _action(
        'Photo Studio',
        Icons.dashboard_customize_outlined,
        () => _openStudio(),
      ),
      _action(
        'Stickers',
        Icons.sticky_note_2_outlined,
        () => _openStudio(tool: PhotoStudioTool.stickers),
      ),
      _action(
        'Draw & Censor',
        Icons.draw_outlined,
        () => _openStudio(tool: PhotoStudioTool.drawing),
      ),
      _action(
        'Text & Emoji',
        Icons.text_fields,
        () => _openStudio(tool: PhotoStudioTool.text),
      ),
      _action(
        'Blur',
        Icons.blur_on,
        () => _openStudio(tool: PhotoStudioTool.blur),
      ),
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 2),
          child: Row(
            children: [
              Expanded(
                flex: 3,
                child: OutlinedButton.icon(
                  key: const ValueKey('open-photo-studio'),
                  onPressed: () => _openStudio(),
                  icon: const Icon(
                    Icons.dashboard_customize_outlined,
                    size: 18,
                  ),
                  label: const Text(
                    'Open Photo Studio',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Color(0xff416cae)),
                    backgroundColor: const Color(0xff18243a),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: OutlinedButton.icon(
                  key: const ValueKey('open-my-looks'),
                  onPressed: _myLooks,
                  icon: const Icon(Icons.bookmarks_outlined, size: 18),
                  label: const Text(
                    'My looks',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    foregroundColor: Colors.white,
                  ),
                ),
              ),
            ],
          ),
        ),
        Row(
          children: [
            for (final tab in ['Adjustment', 'Beauty', 'Creative'])
              Expanded(
                child: InkWell(
                  onTap: () => _scrollTools(tab),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(
                          tab,
                          style: TextStyle(
                            color: tab == _category ? _blue : Colors.white,
                            fontSize: 15,
                          ),
                        ),
                      ),
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        height: 3,
                        width: 40,
                        decoration: BoxDecoration(
                          color: tab == _category ? _blue : Colors.transparent,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        const Divider(height: 1, color: Colors.white24),
        SizedBox(
          height: 98,
          child: NotificationListener<ScrollNotification>(
            onNotification: (notification) {
              if (notification is ScrollUpdateNotification &&
                  !_scrollingToCategory) {
                final metrics = notification.metrics;
                final x = metrics.pixels;
                final next = x >= metrics.maxScrollExtent - 8 && x > 300
                    ? 'Creative'
                    : x >= 590
                    ? 'Creative'
                    : x >= 285
                    ? 'Beauty'
                    : 'Adjustment';
                if (next != _category) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted && !_scrollingToCategory && _entry == null) {
                      setState(() => _category = next);
                    }
                  });
                }
              }
              return false;
            },
            child: ListView(
              controller: _toolsController,
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 7),
              children: [
                ...adjustment,
                const VerticalDivider(
                  width: 14,
                  indent: 24,
                  endIndent: 24,
                  color: Colors.white38,
                ),
                ...beauty,
                const VerticalDivider(
                  width: 14,
                  indent: 24,
                  endIndent: 24,
                  color: Colors.white38,
                ),
                ...creative,
              ],
            ),
          ),
        ),
        if (_category == 'Creative')
          const Padding(
            padding: EdgeInsets.fromLTRB(12, 0, 12, 5),
            child: Text(
              'Blend photos, add effects, draw, add text, or hide private details.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11, color: Colors.white60),
            ),
          ),
        if (_category == 'Beauty')
          Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: Text(
              _aiIncluded
                  ? 'Cloud Editing · $_aiCredits AI credits'
                  : 'Cloud AI tools require an eligible plan',
              style: const TextStyle(color: Colors.white54, fontSize: 11),
            ),
          ),
      ],
    );
  }

  Widget _slider(
    String label,
    double value,
    double min,
    double max,
    ValueChanged<double> changed,
  ) => Row(
    children: [
      SizedBox(
        width: 66,
        child: Text(
          label,
          style: const TextStyle(fontSize: 12, color: Colors.white70),
        ),
      ),
      Expanded(
        child: Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          activeColor: _blue,
          onChanged: changed,
        ),
      ),
      SizedBox(
        width: 40,
        child: Text(
          value.toStringAsFixed(max <= 4 ? 1 : 0),
          style: const TextStyle(color: Colors.white),
        ),
      ),
    ],
  );

  List<String> get _visibleFilters => _filterGroup == 'All'
      ? PhotoEditRecipe.filters
      : ['No Filter', ...photoPresetGroups[_filterGroup] ?? const <String>[]];

  Widget _filterCategories() => SizedBox(
    height: 40,
    child: ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      children: [
        Padding(
          padding: const EdgeInsets.only(right: 6),
          child: ActionChip(
            avatar: const Icon(Icons.auto_awesome, size: 16),
            label: const Text('Pro filters'),
            onPressed: () => _openStudio(tool: PhotoStudioTool.filters),
          ),
        ),
        for (final name in ['All', ...photoPresetGroups.keys])
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: ChoiceChip(
              label: Text(name),
              selected: _filterGroup == name,
              onSelected: (_) => setState(() => _filterGroup = name),
            ),
          ),
      ],
    ),
  );

  Widget _filters() => SizedBox(
    height: 110,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      itemCount: _visibleFilters.length,
      separatorBuilder: (_, _) => const SizedBox(width: 6),
      itemBuilder: (context, index) {
        final name = _visibleFilters[index], thumb = _thumbnails[name];
        return InkWell(
          onTap: () => _change(_recipe.copyWith(filter: name)),
          child: Container(
            width: 82,
            decoration: BoxDecoration(
              color: _panel,
              border: Border.all(
                color: _recipe.filter == name ? _blue : Colors.transparent,
                width: 2,
              ),
              borderRadius: BorderRadius.circular(5),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                Expanded(
                  child: name == 'No Filter'
                      ? const Center(
                          child: Icon(
                            Icons.block,
                            color: Colors.white,
                            size: 32,
                          ),
                        )
                      : thumb == null
                      ? const Center(
                          child: Icon(
                            Icons.image_outlined,
                            color: Colors.white54,
                          ),
                        )
                      : Image.memory(
                          thumb,
                          width: 82,
                          fit: BoxFit.cover,
                          gaplessPlayback: true,
                        ),
                ),
                Padding(
                  padding: const EdgeInsets.all(4),
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, color: Colors.white),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );

  static const _colorSections = <String, List<(String, IconData)>>{
    'Light': [
      ('Exposure', Icons.wb_sunny_outlined),
      ('Contrast', Icons.contrast),
      ('Highlights', Icons.brightness_high),
      ('Shadows', Icons.brightness_3_outlined),
      ('Whites', Icons.circle_outlined),
      ('Blacks', Icons.circle),
      ('Brightness', Icons.light_mode),
      ('Gamma', Icons.tonality),
    ],
    'Color': [
      ('Temp', Icons.thermostat),
      ('Tint', Icons.color_lens_outlined),
      ('Saturation', Icons.water_drop_outlined),
      ('Vibrance', Icons.colorize),
      ('Hue', Icons.palette_outlined),
      ('Teal Grade', Icons.water),
      ('Warm Grade', Icons.wb_twilight),
    ],
    'Detail': [
      ('Texture', Icons.texture),
      ('Clarity', Icons.details),
      ('Sharpness', Icons.change_history),
      ('Dehaze', Icons.filter_drama),
      ('Noise Reduction', Icons.blur_off),
      ('Fade', Icons.blur_on),
      ('Vignette', Icons.center_focus_weak),
      ('Grain', Icons.grain),
    ],
  };

  Widget _groupTabs(
    List<String> names,
    String selected,
    ValueChanged<String> onChanged,
  ) {
    if (names.first == 'Light') {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          children: [
            for (final name in names)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Semantics(
                    selected: name == selected,
                    button: true,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => onChanged(name),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        height: 38,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: name == selected
                              ? _blue
                              : const Color(0xff252525),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          name,
                          maxLines: 1,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    }
    return SizedBox(
      height: 40,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        children: [
          for (final name in names)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                label: Text(name),
                selected: name == selected,
                onSelected: (_) => onChanged(name),
                visualDensity: VisualDensity.compact,
              ),
            ),
        ],
      ),
    );
  }

  Widget _valueSlider(
    String label,
    String key, {
    double min = -100,
    double max = 100,
  }) => _slider(
    label,
    _recipe.values[key] ?? 0,
    min,
    max,
    (v) => _setValue(key, v),
  );

  Widget _mixTools() => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12),
    child: Column(
      children: [
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (var i = 0; i < mixColors.length; i++)
                Padding(
                  padding: const EdgeInsets.only(right: 7),
                  child: Tooltip(
                    message: mixColors[i],
                    child: InkWell(
                      onTap: () => setState(() => _mixColor = mixColors[i]),
                      borderRadius: BorderRadius.circular(20),
                      child: Container(
                        width: 34,
                        height: 34,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: HSLColor.fromAHSL(
                            1,
                            mixCenters[i],
                            .75,
                            .52,
                          ).toColor(),
                          border: Border.all(
                            color: _mixColor == mixColors[i]
                                ? Colors.white
                                : Colors.transparent,
                            width: 3,
                          ),
                        ),
                        child: _mixColor == mixColors[i]
                            ? const Icon(
                                Icons.check,
                                color: Colors.white,
                                size: 17,
                              )
                            : null,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        Row(
          children: [
            Expanded(
              child: Text(
                '$_mixColor color mix',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            TextButton(
              onPressed: () => _change(
                _recipe.copyWith(
                  values: {
                    ..._recipe.values,
                    for (final axis in ['Hue', 'Saturation', 'Luminance'])
                      '$_mixColor $axis': 0,
                  },
                ),
              ),
              child: const Text('Reset'),
            ),
          ],
        ),
        for (final axis in ['Hue', 'Saturation', 'Luminance'])
          _valueSlider(axis, '$_mixColor $axis'),
      ],
    ),
  );

  Widget _curveTools() => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12),
    child: Column(
      children: [
        SizedBox(
          height: 84,
          width: double.infinity,
          child: CustomPaint(
            painter: _ToneCurvePainter(
              makeToneCurve((key) => (_recipe.values[key] ?? 0) / 100),
            ),
          ),
        ),
        _groupTabs(
          curveNames,
          _curvePoint,
          (name) => setState(() => _curvePoint = name),
        ),
        Row(
          children: [
            Expanded(
              child: _valueSlider(
                _curvePoint.replaceFirst('Curve ', ''),
                _curvePoint,
              ),
            ),
            IconButton(
              tooltip: 'Reset curve',
              onPressed: () => _change(
                _recipe.copyWith(
                  values: {
                    ..._recipe.values,
                    for (final key in curveNames) key: 0,
                  },
                ),
              ),
              icon: const Icon(Icons.restart_alt),
            ),
          ],
        ),
      ],
    ),
  );

  Widget _colors() => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Row(
        children: [
          TextButton.icon(
            onPressed: _autoTone,
            icon: const Icon(Icons.auto_awesome, size: 17),
            label: const Text('Auto'),
          ),
          TextButton.icon(
            onPressed: _reapply,
            icon: const Icon(Icons.history, size: 17),
            label: const Text('Reapply'),
          ),
          const Spacer(),
          IconButton(
            tooltip: 'Toggle histogram',
            onPressed: () => setState(() => _showHistogram = !_showHistogram),
            icon: Icon(
              Icons.bar_chart,
              color: _showHistogram ? _blue : Colors.white,
            ),
          ),
          IconButton(
            tooltip: 'Reset color adjustments',
            onPressed: () => _change(_recipe.copyWith(values: const {})),
            icon: const Icon(Icons.restart_alt),
          ),
        ],
      ),
      if (_showHistogram &&
          _histogram != null &&
          _colorGroup != 'Curve' &&
          _colorGroup != 'HSL')
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SizedBox(
            height: 46,
            width: double.infinity,
            child: CustomPaint(painter: _PhotoHistogramPainter(_histogram!)),
          ),
        ),
      _groupTabs(
        ['Light', 'Color', 'Detail', 'HSL', 'Curve'],
        _colorGroup,
        (name) => setState(() {
          _colorGroup = name;
          if (_colorSections.containsKey(name)) {
            _adjustment = _colorSections[name]!.first.$1;
          }
        }),
      ),
      if (_colorGroup == 'HSL')
        _mixTools()
      else if (_colorGroup == 'Curve')
        _curveTools()
      else ...[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              Expanded(
                child: _valueSlider(
                  _adjustment,
                  _adjustment,
                  min: _adjustment == 'Noise Reduction' ? 0 : -100,
                ),
              ),
              IconButton(
                tooltip: 'Reset $_adjustment',
                onPressed: () => _setValue(_adjustment, 0),
                icon: const Icon(Icons.restart_alt),
              ),
            ],
          ),
        ),
        _horizontal([
          for (final (name, icon) in _colorSections[_colorGroup]!)
            _action(
              name,
              icon,
              () => setState(() => _adjustment = name),
              active: _adjustment == name,
            ),
        ]),
      ],
    ],
  );

  Future<void> _visualCrop() async {
    if (_basePreview == null || _busy) return;
    final recipe = _recipe;
    setState(() {
      _saving = true;
      _busyLabel = 'Preparing crop...';
    });
    try {
      final base = await compute(renderPhoto, (
        bytes: _basePreview!,
        recipe: PhotoEditRecipe(
          turns: recipe.turns,
          flipX: recipe.flipX,
          flipY: recipe.flipY,
        ),
        maxSide: 1200,
        quality: 95,
      ));
      if (!mounted) return;
      setState(() => _saving = false);
      final bounds = await Navigator.of(context).push<List<double>>(
        MaterialPageRoute(
          builder: (_) =>
              _VisualCropPage(bytes: base, initial: recipe.cropBounds),
        ),
      );
      if (mounted && bounds != null) {
        _change(recipe.copyWith(cropBounds: bounds));
      }
    } catch (error) {
      _notice(_message(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _crop() => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: _visualCrop,
            icon: const Icon(Icons.crop_free),
            label: const Text('Visual crop · drag handles & grid'),
          ),
        ),
      ),
      SizedBox(
        height: 43,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          children: [
            for (final ratio in [
              ('Original', 0.0),
              ('1:1', 1.0),
              ('4:3', 4 / 3),
              ('3:2', 3 / 2),
              ('16:9', 16 / 9),
              ('9:16', 9 / 16),
              ('4:5', 4 / 5),
            ])
              Padding(
                padding: const EdgeInsets.only(right: 5),
                child: ChoiceChip(
                  label: Text(ratio.$1),
                  selected: _recipe.aspect == ratio.$2,
                  onSelected: (_) => _change(
                    _recipe.copyWith(aspect: ratio.$2, clearCropBounds: true),
                  ),
                ),
              ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Column(
          children: [
            _slider(
              'Zoom',
              _recipe.cropZoom,
              1,
              4,
              (v) =>
                  _change(_recipe.copyWith(cropZoom: v, clearCropBounds: true)),
            ),
            _slider(
              'Left/right',
              _recipe.cropX,
              -1,
              1,
              (v) => _change(_recipe.copyWith(cropX: v, clearCropBounds: true)),
            ),
            _slider(
              'Up/down',
              _recipe.cropY,
              -1,
              1,
              (v) => _change(_recipe.copyWith(cropY: v, clearCropBounds: true)),
            ),
          ],
        ),
      ),
      _horizontal([
        _action(
          'Rotate left',
          Icons.rotate_left,
          () => _change(
            _recipe.copyWith(turns: _recipe.turns - 1, clearCropBounds: true),
          ),
        ),
        _action(
          'Rotate right',
          Icons.rotate_right,
          () => _change(
            _recipe.copyWith(turns: _recipe.turns + 1, clearCropBounds: true),
          ),
        ),
        _action(
          'Flip horizontal',
          Icons.flip,
          () => _change(
            _recipe.copyWith(flipX: !_recipe.flipX, clearCropBounds: true),
          ),
        ),
        _action(
          'Flip vertical',
          Icons.flip_camera_android,
          () => _change(
            _recipe.copyWith(flipY: !_recipe.flipY, clearCropBounds: true),
          ),
        ),
        _action(
          'Reset crop',
          Icons.restart_alt,
          () => _change(
            _recipe.copyWith(
              turns: 0,
              flipX: false,
              flipY: false,
              aspect: 0,
              cropZoom: 1,
              cropX: 0,
              cropY: 0,
              clearCropBounds: true,
            ),
          ),
        ),
      ]),
    ],
  );

  static const _effectDescriptions = <String, String>{
    'None': 'Remove the creative effect without changing other edits.',
    'Soft Glow': 'Feather bright details for a gentle, dreamy look.',
    'Sepia': 'Apply a warm brown monochrome finish.',
    'Matte': 'Lift dark tones and soften contrast.',
    'Dramatic': 'Increase tonal contrast for a punchier look.',
    'Duotone': 'Map dark tones to blue and bright tones to warm gold.',
    'Light Leak': 'Add a soft warm light from the upper left.',
    'Film Grain': 'Add a film-like texture.',
    'Radial Blur':
        'Soften the outside of the photo while keeping the center clearer.',
    'White Frame': 'Add a thin white border inside the photo.',
    'Black Frame': 'Add a thin black border inside the photo.',
  };
  Widget _effects() => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 5, 12, 0),
        child: Text(
          _effectDescriptions[_recipe.effect] ?? 'Choose a creative effect.',
          style: const TextStyle(fontSize: 12, color: Colors.white70),
        ),
      ),
      if (_recipe.effect != 'None')
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: _slider(
            'Strength',
            _recipe.effectStrength,
            0,
            100,
            (v) => _change(_recipe.copyWith(effectStrength: v)),
          ),
        ),
      SizedBox(
        height: 104,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          children: [
            for (final name in PhotoEditRecipe.effects.where(
              (name) => name != 'Mosaic',
            ))
              Padding(
                padding: const EdgeInsets.only(right: 7),
                child: InkWell(
                  onTap: () => _change(_recipe.copyWith(effect: name)),
                  child: Container(
                    width: 86,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(7),
                      color: _panel,
                      border: Border.all(
                        color: _recipe.effect == name
                            ? _blue
                            : Colors.transparent,
                        width: 2,
                      ),
                    ),
                    child: Column(
                      children: [
                        Expanded(
                          child: _thumbnails['effect:$name'] != null
                              ? Image.memory(
                                  _thumbnails['effect:$name']!,
                                  width: 86,
                                  fit: BoxFit.cover,
                                )
                              : const Center(child: Icon(Icons.auto_awesome)),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(4),
                          child: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ],
  );

  Future<void> _selectMosaicArea() async {
    if (_basePreview == null || _busy) return;
    final recipe = _recipe;
    setState(() {
      _saving = true;
      _busyLabel = 'Preparing mosaic...';
    });
    try {
      final preview = await compute(renderPhoto, (
        bytes: _basePreview!,
        recipe: recipe.copyWith(
          clearMosaic: true,
          effect: recipe.effect == 'Mosaic' ? 'None' : recipe.effect,
        ),
        maxSide: 1200,
        quality: 92,
      ));
      if (!mounted) return;
      setState(() => _saving = false);
      final region = await Navigator.of(context).push<List<double>>(
        MaterialPageRoute(
          builder: (_) => _VisualCropPage(
            bytes: preview,
            initial: recipe.mosaicBounds ?? const [.25, .25, .75, .75],
            title: 'Mosaic area',
          ),
        ),
      );
      if (mounted && region != null) {
        _change(recipe.copyWith(mosaicBounds: region));
      }
    } catch (error) {
      _notice(_message(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _mosaicTools() => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      const Padding(
        padding: EdgeInsets.fromLTRB(12, 5, 12, 0),
        child: Text(
          'Pixelate a selected area, such as a face or number plate. Check the final preview after cropping.',
          style: TextStyle(fontSize: 12, color: Colors.white70),
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: _slider(
          'Pixel size',
          _recipe.mosaicSize,
          5,
          100,
          (v) => _change(_recipe.copyWith(mosaicSize: v)),
        ),
      ),
      _horizontal([
        _action(
          'Select area',
          Icons.crop_free,
          _selectMosaicArea,
          active: _recipe.mosaicBounds != null,
        ),
        _action(
          'Full photo',
          Icons.grid_on,
          () => _change(_recipe.copyWith(mosaicBounds: const [0, 0, 1, 1])),
        ),
        _action(
          'Remove',
          Icons.clear,
          () => _change(
            _recipe.copyWith(
              clearMosaic: true,
              effect: _recipe.effect == 'Mosaic' ? 'None' : _recipe.effect,
            ),
          ),
        ),
      ]),
    ],
  );

  Widget _subTools() => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      switch (_panelName) {
        'Filters' => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_recipe.filter != 'No Filter')
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: _slider(
                  'Strength',
                  _recipe.filterStrength,
                  0,
                  100,
                  (v) => _change(_recipe.copyWith(filterStrength: v)),
                ),
              ),
            _filterCategories(),
            _filters(),
          ],
        ),
        'Colors' => _colors(),
        'Crop' => _crop(),
        'Effects' => _effects(),
        'Mosaic' => _mosaicTools(),
        'Multiple Exposure' => Column(
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(12, 5, 12, 0),
              child: Text(
                'Blend a second photo into the first using photographic blend modes.',
                style: TextStyle(fontSize: 12, color: Colors.white70),
              ),
            ),
            _groupTabs(
              PhotoEditRecipe.blendModes,
              _recipe.blendMode,
              (name) => _change(_recipe.copyWith(blendMode: name)),
            ),
            _slider(
              'Blend',
              _recipe.blend,
              0,
              1,
              (v) => _change(_recipe.copyWith(blend: v)),
            ),
            _horizontal([
              _action(
                'Choose photo',
                Icons.add_photo_alternate_outlined,
                _selectOverlay,
              ),
              _action(
                'Remove photo',
                Icons.delete_outline,
                () => _change(_recipe.copyWith(clearOverlay: true)),
              ),
            ]),
          ],
        ),
        _ => const SizedBox.shrink(),
      },
      const Divider(height: 1, color: Colors.white24),
      Row(
        children: [
          IconButton(
            tooltip: 'Cancel changes',
            onPressed: () => _finishPanel(false),
            icon: const Icon(Icons.close, color: Colors.white, size: 28),
          ),
          if (['Filters', 'Colors', 'Crop'].contains(_panelName))
            for (final name in ['Filters', 'Colors', 'Crop'])
              Expanded(
                child: TextButton(
                  onPressed: () {
                    setState(() => _panelName = name);
                    if (name == 'Crop') unawaited(_visualCrop());
                    if (name == 'Colors' && _preview != null) {
                      unawaited(_updateHistogram(_preview!, _generation));
                    }
                  },
                  child: Text(
                    name,
                    style: TextStyle(
                      color: _panelName == name ? _blue : Colors.white70,
                    ),
                  ),
                ),
              )
          else
            Expanded(
              child: Text(
                _panelName,
                textAlign: TextAlign.center,
                style: const TextStyle(color: _blue),
              ),
            ),
          IconButton(
            tooltip: 'Apply changes',
            onPressed: () => _finishPanel(true),
            icon: const Icon(Icons.check, color: Colors.white, size: 28),
          ),
        ],
      ),
    ],
  );

  Widget _topButton(
    String label,
    VoidCallback? onPressed, {
    bool primary = false,
  }) => FilledButton(
    onPressed: onPressed,
    style: FilledButton.styleFrom(
      backgroundColor: primary ? _blue : _panel,
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 12),
      minimumSize: const Size(0, 44),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.compact,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
    child: Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(color: Colors.white, fontSize: 13),
    ),
  );

  Widget _header() => _entry != null
      ? Center(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Chip(
              avatar: Icon(
                _cloudAvailable && _aiIncluded
                    ? Icons.cloud_outlined
                    : Icons.tune,
                size: 17,
              ),
              label: Text(
                _cloudAvailable && _aiIncluded
                    ? 'Cloud Editing'
                    : 'Photo Editing',
              ),
            ),
          ),
        )
      : Row(
          children: [
            Expanded(
              flex: 2,
              child: _topButton('Exit', _saving ? null : _exit),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 3,
              child: _topButton(
                'Save as new',
                _busy || _source == null ? null : () => _save(false),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              flex: 2,
              child: _topButton(
                'Replace',
                _busy || _source == null || !_canReplace
                    ? null
                    : () => _save(true),
                primary: true,
              ),
            ),
            SizedBox(
              width: 40,
              child: PopupMenuButton<String>(
                enabled: !_busy,
                icon: const Icon(Icons.more_vert, color: Colors.white),
                onSelected: (value) async {
                  if (value == 'quality') await _qualitySettings();
                  if (value == 'review') await _exportReview();
                  if (value == 'looks') await _myLooks();
                  if (value == 'undo') await _undo(false);
                  if (value == 'redo') await _undo(true);
                  if (value == 'reset' &&
                      _original != null &&
                      _source != null) {
                    _history.add((source: _source!, recipe: _recipe));
                    _redo.clear();
                    await _restore((
                      source: _original!,
                      recipe: const PhotoEditRecipe(),
                    ));
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(
                    value: 'quality',
                    child: Text('Quality Settings'),
                  ),
                  PopupMenuItem(
                    value: 'review',
                    enabled: _source != null,
                    child: const Text('Export review'),
                  ),
                  PopupMenuItem(
                    value: 'looks',
                    enabled: _source != null,
                    child: const Text('My looks'),
                  ),
                  PopupMenuItem(
                    value: 'undo',
                    enabled: _history.isNotEmpty,
                    child: const Text('Undo'),
                  ),
                  PopupMenuItem(
                    value: 'redo',
                    enabled: _redo.isNotEmpty,
                    child: const Text('Redo'),
                  ),
                  const PopupMenuItem(
                    value: 'reset',
                    child: Text('Reset all edits'),
                  ),
                ],
              ),
            ),
          ],
        );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_dirty && !_saving,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _exit();
    },
    child: Theme(
      data: ThemeData.dark(useMaterial3: true).copyWith(
        colorScheme: const ColorScheme.dark(primary: _blue),
        scaffoldBackgroundColor: Colors.black,
      ),
      child: Scaffold(
        body: SafeArea(
          child: Stack(
            children: [
              Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 5, 4, 5),
                    child: _header(),
                  ),
                  Expanded(
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        if (_loading)
                          const CircularProgressIndicator(color: _blue)
                        else if (_error != null)
                          Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(_error!, textAlign: TextAlign.center),
                                TextButton(
                                  onPressed: _exit,
                                  child: const Text('Close'),
                                ),
                              ],
                            ),
                          )
                        else if (_preview != null)
                          Positioned.fill(
                            child: InteractiveViewer(
                              minScale: 1,
                              maxScale: 5,
                              child: Image.memory(
                                (_compare ? _originalPreview : _preview)!,
                                fit: BoxFit.contain,
                                gaplessPlayback: true,
                              ),
                            ),
                          ),
                        if (_preview != null && !_busy)
                          Positioned(
                            right: 8,
                            bottom: 8,
                            child: GestureDetector(
                              onLongPressStart: (_) =>
                                  setState(() => _compare = true),
                              onLongPressEnd: (_) =>
                                  setState(() => _compare = false),
                              onLongPressCancel: () =>
                                  setState(() => _compare = false),
                              child: const Chip(
                                avatar: Icon(Icons.compare_outlined, size: 18),
                                label: Text('Hold to compare'),
                              ),
                            ),
                          ),
                        if (_rendering)
                          const Positioned(
                            top: 4,
                            right: 10,
                            child: SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: _blue,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (_source != null)
                    Flexible(
                      flex: 0,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: MediaQuery.sizeOf(context).height * .42,
                        ),
                        child: SingleChildScrollView(
                          child: AbsorbPointer(
                            absorbing: _busy,
                            child: _entry == null ? _mainTools() : _subTools(),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              if (_saving)
                Positioned.fill(
                  child: ColoredBox(
                    color: Colors.black54,
                    child: Center(
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(22),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const CircularProgressIndicator(),
                              const SizedBox(height: 16),
                              Text(_busyLabel),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The package handles the on-screen drag handles and pan/zoom. We store only
/// normalized coordinates, never the cropped preview, so export uses original pixels.
class _VisualCropPage extends StatefulWidget {
  const _VisualCropPage({
    required this.bytes,
    this.initial,
    this.title = 'Crop',
  });
  final Uint8List bytes;
  final List<double>? initial;
  final String title;

  @override
  State<_VisualCropPage> createState() => _VisualCropPageState();
}

class _VisualCropPageState extends State<_VisualCropPage> {
  final _controller = CropController();
  Size? _size;
  Rect? _rect;
  double? _ratio;
  bool _ready = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    _readSize();
  }

  Future<void> _readSize() async {
    try {
      final image = await decodeImageFromList(widget.bytes);
      final size = Size(image.width.toDouble(), image.height.toDouble());
      image.dispose();
      if (!mounted) return;
      final initial = widget.initial;
      setState(() {
        _size = size;
        _rect = initial == null
            ? Offset.zero & size
            : Rect.fromLTRB(
                initial[0] * size.width,
                initial[1] * size.height,
                initial[2] * size.width,
                initial[3] * size.height,
              );
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'Unable to open the crop tool.');
    }
  }

  void _apply() {
    final size = _size;
    final rect = _rect;
    if (size == null || rect == null) return;
    Navigator.pop(context, <double>[
      (rect.left / size.width).clamp(0, 1),
      (rect.top / size.height).clamp(0, 1),
      (rect.right / size.width).clamp(0, 1),
      (rect.bottom / size.height).clamp(0, 1),
    ]);
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: ThemeData.dark(useMaterial3: true).copyWith(
      scaffoldBackgroundColor: Colors.black,
      colorScheme: const ColorScheme.dark(primary: _blue),
    ),
    child: Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.black,
        title: Text(widget.title),
        actions: [
          IconButton(
            tooltip: 'Apply crop',
            onPressed: _ready ? _apply : null,
            icon: const Icon(Icons.check),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: _size == null
                  ? Center(
                      child: _error == null
                          ? const CircularProgressIndicator()
                          : Text(_error!),
                    )
                  : Crop(
                      image: widget.bytes,
                      controller: _controller,
                      onCropped: (_) {},
                      initialRectBuilder: InitialRectBuilder.withArea(_rect!),
                      baseColor: Colors.black,
                      maskColor: Colors.black54,
                      interactive: true,
                      onMoved: (_, rect) => _rect = rect,
                      onStatusChanged: (status) {
                        if (status == CropStatus.ready) {
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (mounted && !_ready) {
                              setState(() => _ready = true);
                            }
                          });
                        }
                      },
                      overlayBuilder: (_, _) => const IgnorePointer(
                        child: CustomPaint(painter: _CropGrid()),
                      ),
                    ),
            ),
            const Text(
              'Drag the handles or pinch to zoom',
              style: TextStyle(color: Colors.white70),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 48,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  for (final (name, ratio) in <(String, double?)>[
                    ('Free', null),
                    ('1:1', 1),
                    ('4:3', 4 / 3),
                    ('3:2', 3 / 2),
                    ('16:9', 16 / 9),
                    ('9:16', 9 / 16),
                    ('4:5', 4 / 5),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(name),
                        selected: _ratio == ratio,
                        onSelected: _ready
                            ? (_) {
                                _controller.aspectRatio = ratio;
                                setState(() => _ratio = ratio);
                              }
                            : null,
                      ),
                    ),
                ],
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  tooltip: 'Undo crop adjustment',
                  onPressed: _ready ? _controller.undo : null,
                  icon: const Icon(Icons.undo),
                ),
                IconButton(
                  tooltip: 'Redo crop adjustment',
                  onPressed: _ready ? _controller.redo : null,
                  icon: const Icon(Icons.redo),
                ),
                const SizedBox(width: 20),
                FilledButton.icon(
                  onPressed: _ready ? _apply : null,
                  icon: const Icon(Icons.check),
                  label: const Text('Apply crop'),
                ),
              ],
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    ),
  );
}

class _CropGrid extends CustomPainter {
  const _CropGrid();
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white54
      ..strokeWidth = 1;
    for (var i = 1; i < 3; i++) {
      final x = size.width * i / 3, y = size.height * i / 3;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _CropGrid oldDelegate) => false;
}

class _PhotoHistogramPainter extends CustomPainter {
  const _PhotoHistogramPainter(this.bins);
  final List<List<int>> bins;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xff161616),
    );
    var max = 1;
    for (final channel in bins) {
      for (final n in channel) {
        if (n > max) max = n;
      }
    }
    for (var channel = 0; channel < bins.length; channel++) {
      final data = bins[channel];
      final path = Path()..moveTo(0, size.height);
      for (var i = 0; i < data.length; i++) {
        final x = i / (data.length - 1) * size.width;
        final y = size.height * (1 - data[i] / max);
        path.lineTo(x, y);
      }
      path.lineTo(size.width, size.height);
      path.close();
      canvas.drawPath(
        path,
        Paint()
          ..color = [
            Colors.redAccent,
            Colors.greenAccent,
            Colors.blueAccent,
          ][channel].withValues(alpha: .43),
      );
    }
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = Colors.white24,
    );
  }

  @override
  bool shouldRepaint(covariant _PhotoHistogramPainter oldDelegate) =>
      oldDelegate.bins != bins;
}

class _ToneCurvePainter extends CustomPainter {
  const _ToneCurvePainter(this.curve);
  final List<double> curve;
  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = Colors.white24
      ..strokeWidth = 1;
    for (var i = 0; i <= 4; i++) {
      final x = size.width * i / 4, y = size.height * i / 4;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    canvas.drawLine(
      Offset(0, size.height),
      Offset(size.width, 0),
      Paint()..color = Colors.white38,
    );
    final path = Path()..moveTo(0, size.height * (1 - curve.first));
    for (var i = 1; i < curve.length; i++) {
      path.lineTo(
        size.width * i / (curve.length - 1),
        size.height * (1 - curve[i]),
      );
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = _blue,
    );
    for (var i = 0; i <= 4; i++) {
      canvas.drawCircle(
        Offset(
          size.width * i / 4,
          size.height * (1 - curve[(255 * i / 4).round()]),
        ),
        4,
        Paint()..color = Colors.white,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ToneCurvePainter oldDelegate) =>
      oldDelegate.curve != curve;
}
