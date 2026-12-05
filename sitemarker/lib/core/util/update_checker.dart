import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:sitemarker/core/logging/logger.dart';

sealed class UpdateCheckResult {
  const UpdateCheckResult();
}

final class UpdateAvailable extends UpdateCheckResult {
  final String currentVersion;
  final String latestVersion;
  final String releaseUrl;
  final String? releaseNotes;

  const UpdateAvailable({
    required this.currentVersion,
    required this.latestVersion,
    required this.releaseUrl,
    this.releaseNotes,
  });
}

final class UpToDate extends UpdateCheckResult {
  final String currentVersion;
  const UpToDate(this.currentVersion);
}

final class UpdateCheckFailed extends UpdateCheckResult {
  final String reason;
  const UpdateCheckFailed(this.reason);
}

class UpdateChecker {
  static final Uri _latestReleaseUri = Uri.parse(
    'https://api.github.com/repos/aerocyber/sitemarker/releases/latest',
  );

  static Future<UpdateCheckResult> check({
    String? currentVersionOverride,
    http.Client? client,
  }) async {
    final httpClient = client ?? http.Client();
    try {
      final current =
          currentVersionOverride ?? (await PackageInfo.fromPlatform()).version;

      final response = await httpClient
          .get(
            _latestReleaseUri,
            headers: {
              'Accept': 'application/vnd.github+json',
              'User-Agent': 'Sitemarker/$current',
            },
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode != 200) {
        LogManager.instance.log(
          LogLevel.warning,
          'Update check failed with HTTP ${response.statusCode}',
        );
        return UpdateCheckFailed(
          'Server returned HTTP ${response.statusCode}.',
        );
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final rawTag = (data['tag_name'] as String?)?.trim() ?? '';
      final releaseUrl =
          (data['html_url'] as String?)?.trim() ??
          'https://github.com/aerocyber/sitemarker/releases';
      final releaseNotes = (data['body'] as String?)?.trim();

      if (rawTag.isEmpty) {
        return const UpdateCheckFailed('Invalid release metadata received.');
      }

      final latest = _stripPrefix(rawTag);
      if (_isNewer(latest, current)) {
        return UpdateAvailable(
          currentVersion: current,
          latestVersion: latest,
          releaseUrl: releaseUrl,
          releaseNotes: releaseNotes,
        );
      }

      return UpToDate(current);
    } catch (e) {
      LogManager.instance.log(LogLevel.warning, 'Update check error: $e');
      return const UpdateCheckFailed(
        'Could not reach GitHub. Check your internet connection.',
      );
    } finally {
      if (client == null) httpClient.close();
    }
  }

  static String _stripPrefix(String version) {
    final cleaned = version.startsWith('v') || version.startsWith('V')
        ? version.substring(1)
        : version;
    // Drop +build or -prerelease suffixes for core semver comparison
    return cleaned.split(RegExp(r'[+\-]')).first;
  }

  static bool _isNewer(String latest, String current) {
    final latestParts = latest
        .split('.')
        .map((p) => int.tryParse(p) ?? 0)
        .toList();
    final currentParts = _stripPrefix(
      current,
    ).split('.').map((p) => int.tryParse(p) ?? 0).toList();

    final maxLen = latestParts.length > currentParts.length
        ? latestParts.length
        : currentParts.length;

    for (var i = 0; i < maxLen; i++) {
      final l = i < latestParts.length ? latestParts[i] : 0;
      final c = i < currentParts.length ? currentParts[i] : 0;
      if (l > c) return true;
      if (l < c) return false;
    }
    return false;
  }
}
