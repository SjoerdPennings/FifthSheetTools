import 'package:material_ui/material_ui.dart';

import 'app_updater.dart';

/// Checks GitHub for a newer release. With [quiet], says nothing unless an
/// update is found (used at start).
Future<void> checkForAppUpdate(BuildContext context, {bool quiet = false}) async {
  final messenger = ScaffoldMessenger.of(context);
  if (!AppUpdater.supported) {
    if (!quiet) {
      messenger.showSnackBar(
        const SnackBar(content: Text('This copy was built by hand, so it can\'t update itself. Release builds can.')),
      );
    }
    return;
  }
  try {
    final release = await AppUpdater.checkForUpdate();
    if (!context.mounted) return;
    if (release == null) {
      if (!quiet) messenger.showSnackBar(const SnackBar(content: Text('You have the latest version.')));
      return;
    }
    messenger.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 12),
        content: Text('${release.name} is available.'),
        action: SnackBarAction(label: 'Update', onPressed: () => installAppUpdate(context, release)),
      ),
    );
  } on UpdateException catch (e) {
    if (!quiet) messenger.showSnackBar(SnackBar(content: Text(e.message)));
  } catch (_) {
    // Offline at start: try again next time.
  }
}

/// Confirms, then downloads and installs the update with a progress dialog.
Future<void> installAppUpdate(BuildContext context, AppRelease release) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('Update to ${release.name}?'),
      content: const Text(
        'The new version is downloaded from GitHub. On a computer the app then restarts; your characters and '
        'game data are kept. On Android your browser downloads the new app and Android offers to install it.',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Not now')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Update')),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  final status = ValueNotifier('Starting…');
  final nav = Navigator.of(context);
  final messenger = ScaffoldMessenger.of(context);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => AlertDialog(
      content: ValueListenableBuilder<String>(
        valueListenable: status,
        builder: (_, s, _) => Row(
          children: [
            const CircularProgressIndicator(),
            const SizedBox(width: 16),
            Expanded(child: Text(s)),
          ],
        ),
      ),
    ),
  );
  try {
    await AppUpdater.install(release, onStatus: (s) => status.value = s);
    nav.pop(); // Android: the browser takes over from here.
  } catch (e) {
    nav.pop();
    messenger.showSnackBar(SnackBar(content: Text('Update failed: $e')));
  }
}
