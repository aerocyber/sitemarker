import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:sitemarker/core/data_types/sm_settings.dart';
import 'package:sitemarker/core/logging/logger.dart';
import 'package:sitemarker/core/providers/folders_provider.dart';
import 'package:sitemarker/core/providers/records_provider.dart';
import 'package:sitemarker/core/providers/settings_provider.dart';
import 'package:sitemarker/core/providers/tags_provider.dart';
import 'package:sitemarker/core/repos/folders_repo.dart';
import 'package:sitemarker/core/repos/records_repo.dart';
import 'package:sitemarker/core/repos/tags_repo.dart';
import 'package:sitemarker/core/util/bookmark_transfer.dart';
import 'package:sitemarker/core/util/file_io_helper.dart';
import 'package:sitemarker/core/util/update_checker.dart';
import 'package:sitemarker/helpers/log_export/log_export_helper.dart';
import 'package:sitemarker/ui/components/import_summary_dialog.dart';
import 'package:sitemarker/ui/components/update_dialog.dart';
import 'package:sitemarker/ui/components/license_dialog.dart';

import 'package:toastification/toastification.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final Future<PackageInfo> _packageInfoFuture;
  bool _isCheckingUpdates = false;
  _TransferAction? _activeTransfer;

  bool get _isTransferring => _activeTransfer != null;

  @override
  void initState() {
    super.initState();
    _packageInfoFuture = PackageInfo.fromPlatform();
  }

  void _showAppToast({
    required String message,
    ToastificationType type = ToastificationType.info,
    Icon? icon,
  }) {
    if (!mounted) return;
    toastification.show(
      type: type,
      style: ToastificationStyle.simple,
      title: Text(message),
      autoCloseDuration: const Duration(seconds: 3),
      alignment: Alignment.bottomCenter,
      icon: icon,
    );
  }

  Widget _buildExportLogsTile(BuildContext context) {
    final isWebTarget = kIsWeb || kIsWasm;

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(
        horizontal: 16.0,
        vertical: 4.0,
      ),
      leading: const Icon(Icons.download_outlined),
      title: const Text(
        'Export logs',
        style: TextStyle(fontWeight: FontWeight.w500),
      ),
      subtitle: Text(
        isWebTarget
            ? 'Logs stream to browser console on web'
            : 'Save sitemarker_logs_export.zip',
      ),
      enabled: !isWebTarget,
      onTap: isWebTarget
          ? null
          : () async {
              final result = await LogExportHelper.exportLogs();
              if (!context.mounted) return;

              switch (result.outcome) {
                case LogExportOutcome.unavailable:
                  _showAppToast(
                    message: 'No log files available to export.',
                    type: ToastificationType.warning,
                  );
                case LogExportOutcome.cancelled:
                  _showAppToast(
                    message: 'Log export cancelled.',
                    type: ToastificationType.info,
                  );
                case LogExportOutcome.exported:
                  _showAppToast(
                    message: 'Logs exported to ${result.destination}',
                    type: ToastificationType.success,
                  );
                case LogExportOutcome.failed:
                  _showAppToast(
                    message: 'Failed to export logs: ${result.error}',
                    type: ToastificationType.error,
                  );
              }
            },
    );
  }

  String _buildExportFileName(String extension) {
    final now = DateTime.now().toLocal();
    String pad(int n) => n.toString().padLeft(2, '0');
    final date = '${now.year}-${pad(now.month)}-${pad(now.day)}';
    final localTime = '${pad(now.hour)}-${pad(now.minute)}-${pad(now.second)}';
    return 'Sitemarker-export-$date-$localTime.$extension';
  }

  bool? _isStableBuild(String? rawBuildNumber) {
    final num = int.tryParse(rawBuildNumber?.trim() ?? '');
    if (num == null) return null;
    return num.isEven;
  }

  BookmarkTransferService _createTransferService() => BookmarkTransferService(
    foldersRepo: context.read<FoldersRepository>(),
    recordsRepo: context.read<RecordsRepository>(),
    tagsRepo: context.read<TagsRepository>(),
  );

  Future<void> _refreshAfterImport(int? importedFolderId) async {
    if (!mounted) return;
    await Future.wait([
      context.read<FoldersProvider>().loadRootFolders(),
      if (importedFolderId != null)
        context.read<RecordsProvider>().loadRecordsByFolder(importedFolderId),
      context.read<TagsProvider>().loadTags(),
    ]);
  }

  Future<void> _checkForUpdatesNow() async {
    if (_isCheckingUpdates) return;
    setState(() => _isCheckingUpdates = true);

    try {
      final channel = context.read<SettingsProvider>().releaseChannel;
      final result = await UpdateChecker.check(channel: channel);
      if (mounted) {
        await showUpdateResultDialog(context, result);
      }
    } finally {
      if (mounted) {
        setState(() => _isCheckingUpdates = false);
      }
    }
  }

  String _friendlyTransferError(_TransferAction action, Object error) {
    if (error is FormatException) {
      return 'Invalid file format. Please check the file and try again.';
    }
    final isImport =
        action == _TransferAction.omioImport ||
        action == _TransferAction.htmlImport;
    return isImport
        ? 'Import failed. Please check the logs for details.'
        : 'Export failed. Please check the logs for details.';
  }

  Future<void> _runTransfer(
    _TransferAction action,
    Future<void> Function() task,
  ) async {
    if (_isTransferring) return;
    setState(() => _activeTransfer = action);
    try {
      await task();
    } catch (e, stack) {
      final level = e is FormatException ? LogLevel.warning : LogLevel.error;
      LogManager.instance.log(
        level,
        '[SETTINGS]: Transfer (${action.name}) failed: $e\n$stack',
      );
      if (mounted) {
        _showAppToast(
          message: _friendlyTransferError(action, e),
          type: ToastificationType.error,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _activeTransfer = null);
      }
    }
  }

  Future<void> _handleOmioImport() => _runTransfer(
    _TransferAction.omioImport,
    () async {
      final picked = await FileIoHelper.pickTextFile(
        allowedExtensions: const ['omio', 'json'],
        forceAnyOnAndroid: true,
      );
      if (picked == null) return;

      final lower = picked.name.toLowerCase();
      if (!lower.endsWith('.omio') && !lower.endsWith('.json')) {
        LogManager.instance.log(
          LogLevel.warning,
          '[SETTINGS]: Rejected non-OMIO file during import: ${picked.name}',
        );
        if (mounted) {
          _showAppToast(
            message: 'Please select a valid .omio file.',
            type: ToastificationType.warning,
          );
        }
        return;
      }

      final summary = await _createTransferService().importOmio(picked.content);
      await _refreshAfterImport(summary.rootFolderId);

      if (mounted) {
        await showImportSummaryDialog(context, summary);
      }
    },
  );

  Future<void> _handleOmioExport() =>
      _runTransfer(_TransferAction.omioExport, () async {
        final omioJson = await _createTransferService().exportOmio();

        final saved = await FileIoHelper.saveTextFile(
          dialogTitle: 'Export Bookmarks (OMIO)',
          fileName: _buildExportFileName('omio'),
          content: omioJson,
        );

        if (saved && mounted) {
          _showAppToast(
            message: 'Bookmarks exported to OMIO.',
            type: ToastificationType.success,
          );
        }
      });

  Future<void> _handleHtmlImport() => _runTransfer(
    _TransferAction.htmlImport,
    () async {
      final picked = await FileIoHelper.pickTextFile(
        allowedExtensions: const ['html', 'htm'],
      );
      if (picked == null) return;

      final summary = await _createTransferService().importHtml(picked.content);
      await _refreshAfterImport(summary.rootFolderId);

      if (mounted) {
        await showImportSummaryDialog(context, summary);
      }
    },
  );

  Future<void> _handleHtmlExport() =>
      _runTransfer(_TransferAction.htmlExport, () async {
        final htmlOutput = await _createTransferService().exportHtml();

        final saved = await FileIoHelper.saveTextFile(
          dialogTitle: 'Export Bookmarks (HTML)',
          fileName: _buildExportFileName('html'),
          content: htmlOutput,
        );

        if (saved && mounted) {
          _showAppToast(
            message: 'Bookmarks exported to HTML.',
            type: ToastificationType.success,
          );
        }
      });

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return ListView(
      // Extra bottom padding so the last card clears HomeScreen's floating BottomAppBar
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 112),
      children: [
        _SectionHeader(title: 'Appearance', color: colorScheme.primary),
        Card(
          margin: const EdgeInsets.symmetric(vertical: 6.0),
          elevation: 0,
          color: colorScheme.surfaceContainerLow,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16.0),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Theme Mode',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<ThemeMode>(
                    segments: const [
                      ButtonSegment<ThemeMode>(
                        value: ThemeMode.system,
                        label: Text('System'),
                        icon: Icon(Icons.brightness_auto_outlined),
                      ),
                      ButtonSegment<ThemeMode>(
                        value: ThemeMode.light,
                        label: Text('Light'),
                        icon: Icon(Icons.light_mode_outlined),
                      ),
                      ButtonSegment<ThemeMode>(
                        value: ThemeMode.dark,
                        label: Text('Dark'),
                        icon: Icon(Icons.dark_mode_outlined),
                      ),
                    ],
                    selected: {settings.themeMode},
                    onSelectionChanged: (selection) {
                      settings.setThemeMode(selection.first);
                    },
                  ),
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 16),
        _SectionHeader(title: 'Data', color: colorScheme.primary),
        _buildCard(
          context: context,
          cardColor: colorScheme.surfaceContainerLow,
          leadingIcon: const Icon(Icons.recycling),
          title: 'Recycle Bin',
          subtitle: 'View and restore deleted bookmarks and folders',
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.push('/trash'),
        ),

        const SizedBox(height: 16),
        _SectionHeader(title: 'Import & Export', color: colorScheme.primary),
        Card(
          margin: const EdgeInsets.symmetric(vertical: 6.0),
          elevation: 0,
          color: colorScheme.surfaceContainerLow,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16.0),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16.0,
                  vertical: 4.0,
                ),
                leading: _activeTransfer == _TransferAction.omioImport
                    ? const SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.file_download_outlined),
                title: const Text(
                  'Import from OMIO',
                  style: TextStyle(fontWeight: FontWeight.w500),
                ),
                subtitle: Text(
                  _activeTransfer == _TransferAction.omioImport
                      ? 'Importing .omio file...'
                      : 'Restore bookmarks and folders from a .omio file',
                ),
                enabled: !_isTransferring,
                onTap: _handleOmioImport,
              ),
              const Divider(height: 1, indent: 16, endIndent: 16),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16.0,
                  vertical: 4.0,
                ),
                leading: _activeTransfer == _TransferAction.omioExport
                    ? const SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.file_upload_outlined),
                title: const Text(
                  'Export to OMIO',
                  style: TextStyle(fontWeight: FontWeight.w500),
                ),
                subtitle: Text(
                  _activeTransfer == _TransferAction.omioExport
                      ? 'Exporting .omio file...'
                      : 'Save all bookmarks and folders to a .omio file',
                ),
                enabled: !_isTransferring,
                onTap: _handleOmioExport,
              ),
              const Divider(height: 1, indent: 16, endIndent: 16),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16.0,
                  vertical: 4.0,
                ),
                leading: _activeTransfer == _TransferAction.htmlImport
                    ? const SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.browser_updated_outlined),
                title: const Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Import from HTML',
                      style: TextStyle(fontWeight: FontWeight.w500),
                    ),
                    _ExperimentalBadge(),
                  ],
                ),
                subtitle: Text(
                  _activeTransfer == _TransferAction.htmlImport
                      ? 'Importing HTML bookmarks...'
                      : 'Import browser bookmarks from a Netscape HTML file',
                ),
                enabled: !_isTransferring,
                onTap: _handleHtmlImport,
              ),
              const Divider(height: 1, indent: 16, endIndent: 16),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16.0,
                  vertical: 4.0,
                ),
                leading: _activeTransfer == _TransferAction.htmlExport
                    ? const SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.open_in_browser_outlined),
                title: const Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Export to HTML',
                      style: TextStyle(fontWeight: FontWeight.w500),
                    ),
                    _ExperimentalBadge(),
                  ],
                ),
                subtitle: Text(
                  _activeTransfer == _TransferAction.htmlExport
                      ? 'Exporting HTML bookmarks...'
                      : 'Export bookmarks to a browser-compatible HTML file',
                ),
                enabled: !_isTransferring,
                onTap: _handleHtmlExport,
              ),
            ],
          ),
        ),

        const SizedBox(height: 16),
        _SectionHeader(title: 'Updates', color: colorScheme.primary),
        FutureBuilder<PackageInfo>(
          future: _packageInfoFuture,
          builder: (context, snapshot) {
            final info = snapshot.data;
            final versionLabel = info != null
                ? 'v${info.version}'
                : 'Loading...';
            final buildNumberLabel = info != null
                ? info.buildNumber
                : 'Loading...';

            return Card(
              margin: const EdgeInsets.symmetric(vertical: 6.0),
              elevation: 0,
              color: colorScheme.surfaceContainerLow,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16.0),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16.0,
                      vertical: 4.0,
                    ),
                    leading: const Icon(Icons.info_outline),
                    title: const Text(
                      'Installed Version',
                      style: TextStyle(fontWeight: FontWeight.w500),
                    ),
                    subtitle: Text(versionLabel),
                  ),
                  const Divider(height: 1, indent: 16, endIndent: 16),
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16.0,
                      vertical: 4.0,
                    ),
                    leading: const Icon(Icons.numbers_outlined),
                    title: const Text(
                      'Build Number',
                      style: TextStyle(fontWeight: FontWeight.w500),
                    ),
                    subtitle: Text(buildNumberLabel),
                    trailing: info != null
                        ? _ChannelBadge(
                            isStable: _isStableBuild(info.buildNumber),
                          )
                        : null,
                  ),
                  const Divider(height: 1, indent: 16, endIndent: 16),
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16.0,
                      vertical: 4.0,
                    ),
                    leading: _isCheckingUpdates
                        ? const SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh),
                    title: const Text(
                      'Check for updates now',
                      style: TextStyle(fontWeight: FontWeight.w500),
                    ),
                    subtitle: Text(
                      _isCheckingUpdates
                          ? 'Checking for new releases...'
                          : 'Manually check for the latest Sitemarker release',
                    ),
                    enabled: !_isCheckingUpdates,
                    onTap: _checkForUpdatesNow,
                  ),
                  const Divider(height: 1, indent: 16, endIndent: 16),
                  SwitchListTile(
                    secondary: const Icon(Icons.system_update_outlined),
                    title: const Text(
                      'Check for updates on startup',
                      style: TextStyle(fontWeight: FontWeight.w500),
                    ),
                    subtitle: const Text(
                      'Only notifies when a new release is available; nothing is downloaded or installed',
                    ),
                    value: settings.checkUpdatesOnStart,
                    onChanged: (_) => settings.toggleCheckUpdatesOnStart(),
                  ),
                  const Divider(height: 1, indent: 16, endIndent: 16),
                  ListTile(
                    enabled: settings.checkUpdatesOnStart,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16.0,
                      vertical: 4.0,
                    ),
                    leading: const Icon(Icons.alt_route_outlined),
                    title: const Text(
                      'Release Channel',
                      style: TextStyle(fontWeight: FontWeight.w500),
                    ),
                    subtitle: Text(
                      settings.checkUpdatesOnStart
                          ? settings.releaseChannel.description
                          : 'Enable startup update checks to change channel',
                    ),
                    trailing: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: settings.checkUpdatesOnStart
                            ? colorScheme.surfaceContainerHighest
                            : colorScheme.surfaceContainerHighest.withValues(
                                alpha: 0.4,
                              ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<ReleaseChannel>(
                          value: settings.releaseChannel,
                          isDense: true,
                          focusColor: Colors.transparent,
                          borderRadius: BorderRadius.circular(12),
                          icon: const Icon(Icons.arrow_drop_down_rounded),
                          items: ReleaseChannel.values.map((channel) {
                            return DropdownMenuItem<ReleaseChannel>(
                              value: channel,
                              child: Text(channel.label),
                            );
                          }).toList(),
                          onChanged: settings.checkUpdatesOnStart
                              ? (newChannel) {
                                  if (newChannel != null) {
                                    settings.setReleaseChannel(newChannel);
                                  }
                                }
                              : null,
                        ),
                      ),
                    ),
                  ),
                  const Divider(height: 1, indent: 16, endIndent: 16),
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16.0,
                      vertical: 4.0,
                    ),
                    leading: const Icon(Icons.balance_outlined),
                    title: const Text(
                      'Sitemarker License',
                      style: TextStyle(fontWeight: FontWeight.w500),
                    ),
                    subtitle: const Text(
                      'View the full license text for Sitemarker',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => showSitemarkerLicenseDialog(context),
                  ),
                  const Divider(height: 1, indent: 16, endIndent: 16),
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16.0,
                      vertical: 4.0,
                    ),
                    leading: const Icon(Icons.description_outlined),
                    title: const Text(
                      'Licenses',
                      style: TextStyle(fontWeight: FontWeight.w500),
                    ),
                    subtitle: const Text('Open-source licenses and notices'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => context.push('/licenses', extra: info),
                  ),
                ],
              ),
            );
          },
        ),

        const SizedBox(height: 16),
        _SectionHeader(title: 'Diagnostics', color: colorScheme.primary),
        Card(
          margin: const EdgeInsets.symmetric(vertical: 6.0),
          elevation: 0,
          color: colorScheme.surfaceContainerLow,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16.0),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16.0,
                  vertical: 4.0,
                ),
                leading: const Icon(Icons.bug_report_outlined),
                title: const Text(
                  'Log Level',
                  style: TextStyle(fontWeight: FontWeight.w500),
                ),
                subtitle: Text(
                  'Current: ${_formatLogLevel(settings.logLevel)}',
                ),
                trailing: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<LogLevel>(
                      value: settings.logLevel,
                      isDense: true,
                      focusColor: Colors.transparent,
                      borderRadius: BorderRadius.circular(12),
                      icon: const Icon(Icons.arrow_drop_down_rounded),
                      items: LogLevel.values.map((level) {
                        return DropdownMenuItem<LogLevel>(
                          value: level,
                          child: Text(_formatLogLevel(level)),
                        );
                      }).toList(),
                      onChanged: (newLevel) {
                        if (newLevel != null) {
                          settings.setLogLevel(newLevel);
                        }
                      },
                    ),
                  ),
                ),
              ),
              const Divider(height: 1, indent: 16, endIndent: 16),
              _buildExportLogsTile(context),
            ],
          ),
        ),

        const SizedBox(height: 16),
        _SectionHeader(title: 'Reset', color: colorScheme.error),
        _buildCard(
          context: context,
          cardColor: colorScheme.surfaceContainerLow,
          leadingIcon: Icon(Icons.restore, color: colorScheme.error),
          title: 'Reset to Defaults',
          subtitle: 'Restore theme, update, and logging preferences',
          titleColor: colorScheme.error,
          onTap: () => _confirmReset(context),
        ),
      ],
    );
  }

  Widget _buildCard({
    required BuildContext context,
    Color? cardColor,
    required Icon leadingIcon,
    required String title,
    String? subtitle,
    Color? titleColor,
    Color? subtitleColor,
    Widget? trailing,
    required VoidCallback onTap,
  }) {
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6.0),
      elevation: 0,
      color: cardColor,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16.0)),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        onTap: onTap,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16.0,
          vertical: 4.0,
        ),
        leading: leadingIcon,
        title: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontWeight: FontWeight.w500, color: titleColor),
        ),
        subtitle: subtitle != null
            ? Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: subtitleColor),
              )
            : null,
        trailing: trailing,
      ),
    );
  }

  String _formatLogLevel(LogLevel level) {
    final name = level.name;
    return name[0].toUpperCase() + name.substring(1);
  }

  Future<void> _confirmReset(BuildContext context) async {
    final theme = Theme.of(context);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: Icon(Icons.restore, color: theme.colorScheme.error),
        title: const Text('Reset Settings?'),
        content: const Text(
          'This will restore theme mode, startup update checks, and log level back to their defaults.',
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: theme.colorScheme.error,
              foregroundColor: theme.colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Reset'),
          ),
        ],
      ),
    );

    if (confirmed == true && context.mounted) {
      await context.read<SettingsProvider>().resetDefaults();
    }
  }
}

enum _TransferAction { omioImport, omioExport, htmlImport, htmlExport }

class _ExperimentalBadge extends StatelessWidget {
  const _ExperimentalBadge();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: colorScheme.tertiaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        'Experimental',
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: colorScheme.onTertiaryContainer,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _ChannelBadge extends StatelessWidget {
  final bool? isStable;

  const _ChannelBadge({required this.isStable});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final label = switch (isStable) {
      true => 'Stable',
      false => 'Dev',
      null => 'Unknown',
    };
    final bgColor = switch (isStable) {
      true => colorScheme.primaryContainer,
      false => colorScheme.tertiaryContainer,
      null => colorScheme.surfaceContainerHighest,
    };
    final fgColor = switch (isStable) {
      true => colorScheme.onPrimaryContainer,
      false => colorScheme.onTertiaryContainer,
      null => colorScheme.onSurfaceVariant,
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: fgColor,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  final Color color;

  const _SectionHeader({required this.title, required this.color});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 8.0, bottom: 4.0),
      child: Text(
        title,
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
          color: color,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
