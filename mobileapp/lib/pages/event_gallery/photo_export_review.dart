import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'photo_edit_engine.dart';

class PhotoExportReview {
  const PhotoExportReview({
    required this.width,
    required this.height,
    required this.bytes,
    required this.preview,
    required this.shadowPercent,
    required this.highlightPercent,
    required this.quality,
  });
  final int width, height, bytes, quality;
  final Uint8List preview;
  final double shadowPercent, highlightPercent;
  bool get exceedsUploadLimit => bytes > 64 * 1024 * 1024;
}

/// Render exactly the same JPEG as Save. Only the small preview and report
/// cross back to the UI isolate; the full-size export is not retained.
PhotoExportReview inspectPhotoExport(PhotoRenderRequest request) {
  final output = renderPhoto((
    bytes: request.bytes,
    recipe: request.recipe,
    maxSide: 0,
    quality: request.quality,
  ));
  final info = img.JpegDecoder().startDecode(output);
  if (info == null)
    throw const FormatException('Unable to inspect exported JPEG.');
  final preview = preparePhotoPreview(output);
  final sample = img.decodeJpg(preview);
  if (sample == null)
    throw const FormatException('Unable to open export preview.');
  var dark = 0, bright = 0, total = 0;
  for (var y = 0; y < sample.height; y += 2) {
    for (var x = 0; x < sample.width; x += 2) {
      final p = sample.getPixel(x, y);
      if (p.r <= 5 && p.g <= 5 && p.b <= 5) dark++;
      if (p.r >= 250 && p.g >= 250 && p.b >= 250) bright++;
      total++;
    }
  }
  return PhotoExportReview(
    width: info.width,
    height: info.height,
    bytes: output.length,
    preview: preview,
    shadowPercent: total == 0 ? 0 : dark * 100 / total,
    highlightPercent: total == 0 ? 0 : bright * 100 / total,
    quality: request.quality,
  );
}

String photoFileSize(int bytes) => bytes >= 1024 * 1024
    ? '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB'
    : '${(bytes / 1024).toStringAsFixed(1)} KB';

class PhotoExportReviewSheet extends StatelessWidget {
  const PhotoExportReviewSheet({super.key, required this.report});
  final PhotoExportReview report;
  Widget _stat(String label, String value) => Expanded(
    child: Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: const Color(0xff24272c),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(color: Colors.white60, fontSize: 11),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
          ),
        ],
      ),
    ),
  );
  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Export review',
            style: TextStyle(fontSize: 23, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 5),
          const Text(
            'Review the actual JPEG before saving it to your gallery.',
            style: TextStyle(fontSize: 13, color: Colors.white70),
          ),
          const SizedBox(height: 12),
          Container(
            height: MediaQuery.sizeOf(context).height * .3,
            width: double.infinity,
            color: Colors.black,
            child: InteractiveViewer(
              minScale: 1,
              maxScale: 4,
              child: Image.memory(report.preview, fit: BoxFit.contain),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _stat('Dimensions', '${report.width} x ${report.height}'),
              const SizedBox(width: 8),
              _stat('JPEG size', photoFileSize(report.bytes)),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _stat(
                'Resolution',
                '${(report.width * report.height / 1000000).toStringAsFixed(1)} MP',
              ),
              const SizedBox(width: 8),
              _stat('Quality', '${report.quality}/100'),
            ],
          ),
          if (report.exceedsUploadLimit)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: Text(
                'This export exceeds the 64 MB upload limit. Lower JPEG quality before saving.',
                style: TextStyle(color: Colors.orangeAccent),
              ),
            ),
          const SizedBox(height: 17),
          const Text(
            'Tonal range',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 7),
          Row(
            children: [
              _stat(
                'Near-black pixels',
                '${report.shadowPercent.toStringAsFixed(1)}%',
              ),
              const SizedBox(width: 8),
              _stat(
                'Near-white pixels',
                '${report.highlightPercent.toStringAsFixed(1)}%',
              ),
            ],
          ),
          const SizedBox(height: 7),
          const Text(
            'Estimated from a small preview. Dark or bright areas may be intentional; these percentages are not a defect score.',
            style: TextStyle(fontSize: 11, color: Colors.white60),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Back to editing'),
            ),
          ),
        ],
      ),
    ),
  );
}
