import 'package:flutter/material.dart';
import 'photo_edit_engine.dart';
import 'photo_saved_looks.dart';

class PhotoLooksSheet extends StatefulWidget {
  const PhotoLooksSheet({super.key, required this.store, required this.recipe});
  final PhotoLookStore store;
  final PhotoEditRecipe recipe;
  @override
  State<PhotoLooksSheet> createState() => _PhotoLooksSheetState();
}

class _PhotoLooksSheetState extends State<PhotoLooksSheet> {
  final _name = TextEditingController();
  bool _busy = false;
  String? _error;
  late List<PhotoLook> _looks;
  @override
  void initState() {
    super.initState();
    _looks = widget.store.read();
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter a name for your look.');
      return;
    }
    final existing = _looks.any(
      (look) => look.name.toLowerCase() == name.toLowerCase(),
    );
    if (existing) {
      final replace = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Update saved look?'),
          content: Text('Replace the settings in "$name"?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Update'),
            ),
          ],
        ),
      );
      if (replace != true || !mounted) return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.store.put(PhotoLook.fromRecipe(name, widget.recipe));
      if (mounted)
        setState(() {
          _looks = widget.store.read();
          _name.clear();
        });
    } catch (e) {
      if (mounted)
        setState(
          () => _error = e is FormatException
              ? e.message
              : 'Could not save the look.',
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete(PhotoLook look) async {
    if (_busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete saved look?'),
        content: Text('Remove "${look.name}" from this device?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.store.remove(look.name);
      if (mounted) setState(() => _looks = widget.store.read());
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not delete the look.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _look(PhotoLook look, {bool last = false}) => ListTile(
    key: ValueKey(last ? 'last-look' : 'saved-look-${look.name}'),
    contentPadding: const EdgeInsets.symmetric(horizontal: 10),
    leading: CircleAvatar(
      backgroundColor: const Color(0xff253958),
      child: Icon(
        last ? Icons.history : Icons.bookmark_outline,
        color: const Color(0xff9ac0ff),
      ),
    ),
    title: Text(look.name, maxLines: 1, overflow: TextOverflow.ellipsis),
    subtitle: Text(
      look.description,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    ),
    trailing: last
        ? const Icon(Icons.chevron_right)
        : IconButton(
            tooltip: 'Delete ${look.name}',
            onPressed: _busy ? null : () => _delete(look),
            icon: const Icon(Icons.delete_outline),
          ),
    onTap: _busy ? null : () => Navigator.pop(context, look),
  );
  @override
  Widget build(BuildContext context) {
    final last = widget.store.last();
    final current = PhotoLook.fromRecipe('Current look', widget.recipe);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'My looks',
                style: TextStyle(fontSize: 23, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 5),
              const Text(
                'Match the color and mood of a whole event. Saved on this device.',
                style: TextStyle(color: Colors.white70, fontSize: 13),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: const Color(0xff25272c),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Save current look',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      current.description,
                      style: const TextStyle(
                        color: Colors.white60,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _name,
                      maxLength: 60,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _save(),
                      decoration: const InputDecoration(
                        hintText: 'e.g. Wedding warm tones',
                        border: OutlineInputBorder(),
                        counterText: '',
                      ),
                    ),
                    const SizedBox(height: 9),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _busy ? null : _save,
                        icon: const Icon(Icons.bookmark_add_outlined),
                        label: const Text('Save look'),
                      ),
                    ),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          _error!,
                          style: const TextStyle(color: Colors.redAccent),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              if (last != null) ...[
                const Text(
                  'Recent',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                _look(last, last: true),
                const Divider(),
              ],
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Saved looks',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  Text(
                    '${_looks.length}/50',
                    style: const TextStyle(color: Colors.white60, fontSize: 12),
                  ),
                ],
              ),
              if (_looks.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    'Save a look to reuse it on another photo.',
                    style: TextStyle(color: Colors.white60),
                  ),
                ),
              for (final look in _looks) _look(look),
              const Divider(),
              const Text(
                'Includes current manual filters, colors, curves, HSL and creative effects. Excludes crop, rotation, overlays, mosaic, AI and already-applied Studio layers.',
                style: TextStyle(color: Colors.white54, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
