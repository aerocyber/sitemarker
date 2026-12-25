import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sitemarker/core/logging/logger.dart';
import 'package:sitemarker/core/util/bookmark_transfer.dart';
import 'package:url_launcher/url_launcher.dart';

Future<void> showImportSummaryDialog(
  BuildContext context,
  ImportSummary summary,
) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => _ImportSummaryDialog(summary: summary),
  );
}

class _ImportSummaryDialog extends StatelessWidget {
  final ImportSummary summary;

  const _ImportSummaryDialog({required this.summary});

  void _showMessage(BuildContext context, String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _copyEntry(BuildContext context, ImportIssue issue) async {
    final textToCopy = issue.url.isNotEmpty ? issue.url : issue.name;
    await Clipboard.setData(ClipboardData(text: textToCopy));
    if (context.mounted) {
      _showMessage(context, 'Copied to clipboard.');
    }
  }

  Future<void> _openInBrowser(BuildContext context, String rawUrl) async {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return;

    final normalized = trimmed.contains('://') ? trimmed : 'https://$trimmed';
    final uri = Uri.tryParse(normalized);
    if (uri == null || !uri.hasScheme) {
      _showMessage(context, 'Cannot open invalid URL.');
      return;
    }

    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && context.mounted) {
        LogManager.instance.log(
          LogLevel.warning,
          '[IMPORT DIALOG]: Failed to launch URL: $normalized',
        );
        _showMessage(context, 'Could not open link in browser.');
      }
    } catch (e, stack) {
      LogManager.instance.log(
        LogLevel.error,
        '[IMPORT DIALOG]: Error launching URL $normalized: $e\n$stack',
      );
      if (context.mounted) {
        _showMessage(context, 'Could not open link in browser.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final formatLabel = summary.format == ImportFormat.omio ? 'OMIO' : 'HTML';
    final grouped = summary.groupedIssues;

    final IconData headerIcon;
    final Color headerIconColor;
    if (summary.failedCount > 0) {
      headerIcon = Icons.warning_amber_rounded;
      headerIconColor = colorScheme.error;
    } else if (summary.skippedCount > 0) {
      headerIcon = Icons.info_outline;
      headerIconColor = colorScheme.tertiary;
    } else {
      headerIcon = Icons.check_circle_outline;
      headerIconColor = colorScheme.primary;
    }

    return AlertDialog(
      icon: Icon(headerIcon, color: headerIconColor, size: 32),
      title: Text('$formatLabel Import Summary'),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      content: SizedBox(
        width: double.maxFinite,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 420),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerHighest.withValues(
                      alpha: 0.5,
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _StatRow(
                        label: 'Total records',
                        value: '${summary.totalRecords}',
                      ),
                      const SizedBox(height: 4),
                      _StatRow(
                        label: 'Imported successfully',
                        value: '${summary.bookmarksImported}',
                        valueColor: colorScheme.primary,
                      ),
                      if (summary.skippedCount > 0) ...[
                        const SizedBox(height: 4),
                        _StatRow(
                          label: 'Skipped (duplicates)',
                          value: '${summary.skippedCount}',
                          valueColor: colorScheme.tertiary,
                        ),
                      ],
                      const SizedBox(height: 4),
                      _StatRow(
                        label: 'Failed',
                        value: '${summary.failedCount}',
                        valueColor: summary.failedCount > 0
                            ? colorScheme.error
                            : null,
                      ),
                      if (summary.bookmarksImported > 0) ...[
                        const Divider(height: 16),
                        Text(
                          'Saved to folder: ${summary.rootFolderName}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (grouped.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(
                    'Skipped & Failed Entries',
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (final entry in grouped.entries)
                    Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      elevation: 0,
                      color: colorScheme.surfaceContainerLow,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Theme(
                        data: theme.copyWith(dividerColor: Colors.transparent),
                        child: ExpansionTile(
                          tilePadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                          ),
                          childrenPadding: const EdgeInsets.fromLTRB(
                            12,
                            0,
                            12,
                            8,
                          ),
                          title: Text(
                            entry.key,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          trailing: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: colorScheme.secondaryContainer,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              '${entry.value.length}',
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: colorScheme.onSecondaryContainer,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          children: [
                            for (final issue in entry.value)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 4,
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            issue.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.bodyMedium
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w500,
                                                ),
                                          ),
                                          Text(
                                            issue.url.isNotEmpty
                                                ? issue.url
                                                : 'No URL',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.bodySmall
                                                ?.copyWith(
                                                  color: colorScheme
                                                      .onSurfaceVariant,
                                                ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    IconButton(
                                      icon: const Icon(
                                        Icons.copy_outlined,
                                        size: 18,
                                      ),
                                      tooltip: 'Copy URL',
                                      visualDensity: VisualDensity.compact,
                                      onPressed: () =>
                                          _copyEntry(context, issue),
                                    ),
                                    IconButton(
                                      icon: const Icon(
                                        Icons.open_in_new_outlined,
                                        size: 18,
                                      ),
                                      tooltip: 'Open in browser',
                                      visualDensity: VisualDensity.compact,
                                      onPressed: issue.url.isNotEmpty
                                          ? () => _openInBrowser(
                                              context,
                                              issue.url,
                                            )
                                          : null,
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Done'),
        ),
      ],
    );
  }
}

class _StatRow extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;

  const _StatRow({required this.label, required this.value, this.valueColor});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: theme.textTheme.bodyMedium),
        Text(
          value,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w700,
            color: valueColor,
          ),
        ),
      ],
    );
  }
}
