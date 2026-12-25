import 'package:material_ui/material_ui.dart';
import 'package:sitemarker/core/util/update_checker.dart';
import 'package:url_launcher/url_launcher.dart';

Future<void> showUpdateResultDialog(
  BuildContext context,
  UpdateCheckResult result, {
  bool silentIfUpToDate = false,
}) async {
  if (!context.mounted) return;
  final theme = Theme.of(context);

  switch (result) {
    case UpdateAvailable(
      :final currentVersion,
      :final latestVersion,
      :final releaseUrl,
      :final releaseNotes,
    ):
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: Icon(Icons.system_update, color: theme.colorScheme.primary),
          title: const Text('Update Available'),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 300),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'A new version of Sitemarker is available: v$latestVersion (installed: v$currentVersion).',
                  ),
                  if (releaseNotes != null && releaseNotes.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      'Release Notes',
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(releaseNotes, style: theme.textTheme.bodySmall),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Later'),
            ),
            FilledButton(
              onPressed: () async {
                Navigator.pop(ctx);
                await launchUrl(
                  Uri.parse(releaseUrl),
                  mode: LaunchMode.externalApplication,
                );
              },
              child: const Text('Download'),
            ),
          ],
        ),
      );

    case UpToDate(:final currentVersion):
      if (silentIfUpToDate) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: Icon(
            Icons.check_circle_outline,
            color: theme.colorScheme.primary,
          ),
          title: const Text('Up to Date'),
          content: Text(
            'You are running the latest version (v$currentVersion).',
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          actions: [
            FilledButton.tonal(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('OK'),
            ),
          ],
        ),
      );

    case UpdateCheckFailed(:final reason):
      if (silentIfUpToDate) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: Icon(Icons.wifi_off, color: theme.colorScheme.error),
          title: const Text('Update Check Failed'),
          content: Text(reason),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          actions: [
            FilledButton.tonal(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('OK'),
            ),
          ],
        ),
      );
  }
}
