import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// "1.2 GB", "340 MB", "12 KB".
String formatBytes(int bytes) {
  if (bytes >= 1 << 30) return '${(bytes / (1 << 30)).toStringAsFixed(1)} GB';
  if (bytes >= 1 << 20) return '${(bytes / (1 << 20)).round()} MB';
  return '${(bytes / 1024).ceil()} KB';
}

/// Explains preview copies and returns 'make' or 'remove' (null = closed).
class PreviewCopiesSheet extends StatelessWidget {
  const PreviewCopiesSheet({
    super.key,
    required this.bigVideos,
    required this.made,
    required this.bytesOnDisk,
  });

  /// Videos in the project larger than 720p.
  final int bigVideos;

  /// Of those, how many already have a copy.
  final int made;
  final int bytesOnDisk;

  @override
  Widget build(BuildContext context) {
    final missing = bigVideos - made;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(sp20, 0, sp20, sp20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Preview copies',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: sp8),
            const Text(
              'Big videos (1080p, 4K) can stutter while you edit. A preview copy is a lighter 720p version the editor plays instead. Export always uses your original videos at full quality.',
              style: pikoCaption,
            ),
            const SizedBox(height: sp16),
            Text(
              bigVideos == 0
                  ? 'Every video here is already light enough. No copies needed.'
                  : missing == 0
                  ? 'All $bigVideos big ${bigVideos == 1 ? 'video has' : 'videos have'} a copy (${formatBytes(bytesOnDisk)}).'
                  : made == 0
                  ? '$bigVideos big ${bigVideos == 1 ? 'video' : 'videos'} without a copy.'
                  : '$made of $bigVideos copies made (${formatBytes(bytesOnDisk)}).',
              key: const ValueKey('preview-copies-status'),
            ),
            const SizedBox(height: sp16),
            if (missing > 0)
              FilledButton.icon(
                key: const ValueKey('preview-copies-make'),
                onPressed: () => Navigator.pop(context, 'make'),
                icon: const Icon(Icons.bolt_rounded),
                label: Text(
                  missing == 1
                      ? 'Make 1 preview copy'
                      : 'Make $missing preview copies',
                ),
              ),
            if (made > 0 || bytesOnDisk > 0) ...[
              const SizedBox(height: sp8),
              OutlinedButton.icon(
                key: const ValueKey('preview-copies-remove'),
                onPressed: () => Navigator.pop(context, 'remove'),
                icon: const Icon(Icons.delete_outline_rounded),
                label: const Text('Remove copies and use originals'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
