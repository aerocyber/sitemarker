import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:sitemarker/core/data_types/sm_settings.dart';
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

class _ParsedVersion implements Comparable<_ParsedVersion> {
  final int major;
  final int minor;
  final int patch;
  final ReleaseChannel channel;
  final int preReleaseNumber;
  final String raw;

  const _ParsedVersion({
    required this.major,
    required this.minor,
    required this.patch,
    required this.channel,
    required this.preReleaseNumber,
    required this.raw,
  });

  /// Ordering: beta (0) < rc (1) < stable (2)
  int get _channelRank => switch (channel) {
    ReleaseChannel.beta => 0,
    ReleaseChannel.rc => 1,
    ReleaseChannel.stable => 2,
  };

  static final _pattern = RegExp(
    r'^v?(\d+)\.(\d+)\.(\d+)(?:-(b|rc)(\d*))?(?:\+.*)?$',
    caseSensitive: false,
  );

  static _ParsedVersion? tryParse(String input) {
    final trimmed = input.trim();
    final match = _pattern.firstMatch(trimmed);
    if (match == null) return null;

    final preTag = match.group(4)?.toLowerCase();
    final preNumRaw = match.group(5);

    final channel = switch (preTag) {
      'b' => ReleaseChannel.beta,
      'rc' => ReleaseChannel.rc,
      _ => ReleaseChannel.stable,
    };

    final cleaned = trimmed.startsWith('v') || trimmed.startsWith('V')
        ? trimmed.substring(1)
        : trimmed;

    return _ParsedVersion(
      major: int.parse(match.group(1)!),
      minor: int.parse(match.group(2)!),
      patch: int.parse(match.group(3)!),
      channel: channel,
      preReleaseNumber: (preNumRaw != null && preNumRaw.isNotEmpty)
          ? int.parse(preNumRaw)
          : 0,
      raw: cleaned.split('+').first,
    );
  }

  @override
  int compareTo(_ParsedVersion other) {
    if (major != other.major) return major.compareTo(other.major);
    if (minor != other.minor) return minor.compareTo(other.minor);
    if (patch != other.patch) return patch.compareTo(other.patch);
    if (_channelRank != other._channelRank) {
      return _channelRank.compareTo(other._channelRank);
    }
    return preReleaseNumber.compareTo(other.preReleaseNumber);
  }
}

class UpdateChecker {
  static final Uri _latestReleaseUri = Uri.parse(
    'https://api.github.com/repos/aerocyber/sitemarker/releases/latest',
  );
  static final Uri _allReleasesUri = Uri.parse(
    'https://api.github.com/repos/aerocyber/sitemarker/releases?per_page=20',
  );

  static Future<UpdateCheckResult> check({
    ReleaseChannel channel = ReleaseChannel.stable,
    String? currentVersionOverride,
    http.Client? client,
  }) async {
    final httpClient = client ?? http.Client();
    try {
      final currentRaw =
          currentVersionOverride ?? (await PackageInfo.fromPlatform()).version;
      final current = _ParsedVersion.tryParse(currentRaw);

      final uri = channel == ReleaseChannel.stable
          ? _latestReleaseUri
          : _allReleasesUri;

      final response = await httpClient
          .get(
            uri,
            headers: {
              'Accept': 'application/vnd.github+json',
              'User-Agent': 'Sitemarker-Client/$currentRaw',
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

      final Map<String, dynamic>? candidate = channel == ReleaseChannel.stable
          ? jsonDecode(response.body) as Map<String, dynamic>
          : _pickBestRelease(
              jsonDecode(response.body) as List<dynamic>,
              channel,
            );

      if (candidate == null) {
        return UpToDate(current?.raw ?? currentRaw);
      }

      final rawTag = (candidate['tag_name'] as String?)?.trim() ?? '';
      final releaseUrl =
          (candidate['html_url'] as String?)?.trim() ??
          'https://github.com/aerocyber/sitemarker/releases';
      final releaseNotes = (candidate['body'] as String?)?.trim();

      if (rawTag.isEmpty) {
        return const UpdateCheckFailed('Invalid release metadata received.');
      }

      final latest = _ParsedVersion.tryParse(rawTag);
      if (latest == null) {
        return const UpdateCheckFailed('Unrecognized release tag format.');
      }

      if (current != null && latest.compareTo(current) > 0) {
        return UpdateAvailable(
          currentVersion: current.raw,
          latestVersion: latest.raw,
          releaseUrl: releaseUrl,
          releaseNotes: releaseNotes,
        );
      }

      return UpToDate(current?.raw ?? currentRaw);
    } catch (e) {
      LogManager.instance.log(LogLevel.warning, 'Update check error: $e');
      return const UpdateCheckFailed(
        'Could not reach GitHub. Check your internet connection.',
      );
    } finally {
      if (client == null) httpClient.close();
    }
  }

  static Map<String, dynamic>? _pickBestRelease(
    List<dynamic> releases,
    ReleaseChannel subscription,
  ) {
    Map<String, dynamic>? bestRelease;
    _ParsedVersion? bestVersion;

    for (final entry in releases) {
      if (entry is! Map<String, dynamic>) continue;
      if (entry['draft'] == true) continue;

      final tag = (entry['tag_name'] as String?)?.trim() ?? '';
      final parsed = _ParsedVersion.tryParse(tag);
      if (parsed == null) continue;
      if (!subscription.allows(parsed.channel)) continue;

      if (bestVersion == null || parsed.compareTo(bestVersion) > 0) {
        bestVersion = parsed;
        bestRelease = entry;
      }
    }

    return bestRelease;
  }
}