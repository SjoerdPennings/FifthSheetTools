import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../app_state.dart';

/// Where an `img:` target's picture is: a web address, a file, or null when
/// no image source is set (or the file isn't in it).
Uri? resolveBookImage(String path, String source) {
  if (path.startsWith('http://') || path.startsWith('https://')) return Uri.tryParse(path);
  if (source.isEmpty) return null;
  if (source.startsWith('http://') || source.startsWith('https://')) {
    final base = source.endsWith('/') ? source : '$source/';
    return Uri.parse(base).resolve(path.split('/').map(Uri.encodeComponent).join('/'));
  }
  // The folder may be the img folder itself or the folder that holds it.
  for (final candidate in [p.join(source, path), p.join(source, 'img', path)]) {
    if (File(candidate).existsSync()) return Uri.file(candidate);
  }
  return null;
}

/// An image or map from book text, with its caption. Tap to see it full
/// screen with zoom.
class BookImage extends StatelessWidget {
  final String target; // img:<encoded path or URL>/<max width>
  final String caption; // "caption || credit"
  const BookImage(this.target, this.caption, {super.key});

  @override
  Widget build(BuildContext context) {
    final rest = target.substring('img:'.length);
    final slash = rest.lastIndexOf('/');
    final path = Uri.decodeComponent(rest.substring(0, slash));
    final maxWidth = int.tryParse(rest.substring(slash + 1)) ?? 0;
    final parts = caption.split(' || ');
    final title = parts.first.trim();
    final credit = parts.length > 1 ? parts[1].trim() : '';
    final uri = resolveBookImage(path, AppScope.of(context).imageSource);
    final t = Theme.of(context).textTheme;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;

    Widget placeholder(String why) => Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).dividerColor),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(title.startsWith('Map') ? Icons.map_outlined : Icons.image_outlined, color: muted),
          const SizedBox(width: 12),
          Expanded(
            child: Text(why, style: t.bodySmall?.copyWith(color: muted)),
          ),
        ],
      ),
    );

    Widget picture(BoxFit fit) => uri!.scheme == 'file'
        ? Image.file(File(uri.toFilePath()), fit: fit, errorBuilder: (_, _, _) => placeholder('Could not show $path'))
        : Image.network(
            uri.toString(),
            fit: fit,
            errorBuilder: (_, _, _) => placeholder('Could not load ${uri.toString()}'),
            loadingBuilder: (c, child, progress) => progress == null
                ? child
                : const SizedBox(height: 120, child: Center(child: CircularProgressIndicator())),
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (uri == null)
          placeholder(
            AppScope.of(context).imageSource.isEmpty
                ? 'Image not shown: set an image source (the image button at the top) to see book images and maps.'
                : 'Image not found in your image source: $path',
          )
        else
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth > 0 ? maxWidth.toDouble() : double.infinity),
            child: MouseRegion(
              cursor: SystemMouseCursors.zoomIn,
              child: GestureDetector(
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    fullscreenDialog: true,
                    builder: (_) => Scaffold(
                      appBar: AppBar(title: Text(title.isEmpty ? 'Image' : title, overflow: TextOverflow.ellipsis)),
                      body: InteractiveViewer(maxScale: 10, child: SizedBox.expand(child: picture(BoxFit.contain))),
                    ),
                  ),
                ),
                child: picture(BoxFit.contain),
              ),
            ),
          ),
        if (title.isNotEmpty || credit.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              [if (title.isNotEmpty) title, if (credit.isNotEmpty) 'Art: $credit'].join('\n'),
              textAlign: TextAlign.center,
              style: t.bodySmall?.copyWith(fontStyle: FontStyle.italic, color: muted),
            ),
          ),
      ],
    );
  }
}

/// Lets the user say where book images are.
Future<void> editImageSource(BuildContext context) async {
  final state = AppScope.of(context);
  final controller = TextEditingController(text: state.imageSource);
  final result = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Image source'),
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Book text names its images and maps by their place in the external source\'s "img" folder. '
              'Pick that folder (or the folder holding it) on this device, or paste the link to a GitHub '
              'repository of images (or another web address it is served from). Pictures then load when '
              'you open their page. Images from homebrew with full web addresses show without this.',
            ),
            const SizedBox(height: 16),
            TextField(
              controller: controller,
              decoration: const InputDecoration(
                labelText: 'Folder, GitHub link or web address',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            if (!Platform.isAndroid)
              TextButton.icon(
                icon: const Icon(Icons.folder_open),
                label: const Text('Choose folder…'),
                onPressed: () async {
                  final dir = await getDirectoryPath(confirmButtonText: 'Use this folder');
                  if (dir != null) controller.text = dir;
                },
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, controller.text), child: const Text('Save')),
      ],
    ),
  );
  if (result != null) state.setImageSource(result);
}
