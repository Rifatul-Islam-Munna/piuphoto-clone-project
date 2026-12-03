import 'package:flutter/material.dart';
import 'package:mobileapp/models/album_model.dart';

/// Only changes the upload destination. It never starts, stops or configures a camera.
class UploadSetPicker extends StatelessWidget {
  const UploadSetPicker({
    super.key,
    required this.albums,
    required this.selectedAlbumId,
    required this.enabled,
    required this.onChanged,
    this.onCreate,
    this.onRename,
    this.onDelete,
  });

  final List<AlbumModel> albums;
  final String? selectedAlbumId;
  final bool enabled;
  final ValueChanged<String?> onChanged;
  final VoidCallback? onCreate;
  final ValueChanged<AlbumModel>? onRename;
  final ValueChanged<AlbumModel>? onDelete;

  @override
  Widget build(BuildContext context) {
    AlbumModel? selected;
    for (final album in albums) {
      if (album.id == selectedAlbumId) selected = album;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Upload to set',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            if (onCreate != null)
              TextButton.icon(
                onPressed: enabled ? onCreate : null,
                icon: const Icon(Icons.create_new_folder_outlined, size: 18),
                label: const Text('New set'),
              ),
          ],
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              ChoiceChip(
                label: const Text('Unsorted'),
                selected: selectedAlbumId == null,
                onSelected: enabled ? (_) => onChanged(null) : null,
              ),
              for (final album in albums) ...[
                const SizedBox(width: 8),
                ChoiceChip(
                  avatar: const Icon(Icons.folder_outlined, size: 16),
                  label: Text(album.title),
                  selected: selectedAlbumId == album.id,
                  onSelected: enabled && !album.deleting
                      ? (_) => onChanged(album.id)
                      : null,
                ),
              ],
            ],
          ),
        ),
        if (selected != null)
          Row(
            children: [
              Expanded(
                child: Text(
                  '${selected.title} • ${selected.imagesCount} items',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              if (onRename != null)
                IconButton(
                  tooltip: 'Rename set',
                  icon: const Icon(Icons.edit_outlined, size: 19),
                  onPressed: enabled && !selected.deleting
                      ? () => onRename!(selected!)
                      : null,
                ),
              if (onDelete != null)
                IconButton(
                  tooltip: 'Delete set',
                  icon: Icon(
                    Icons.delete_outline,
                    size: 20,
                    color: enabled ? Theme.of(context).colorScheme.error : null,
                  ),
                  onPressed: enabled ? () => onDelete!(selected!) : null,
                ),
            ],
          )
        else if (albums.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text(
              'Create a set to keep photos together.',
              style: TextStyle(fontSize: 12),
            ),
          ),
        if (!enabled)
          const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text(
              'Finish the current transfer before changing sets.',
              style: TextStyle(fontSize: 11),
            ),
          ),
      ],
    );
  }
}
