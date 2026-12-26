import 'package:material_ui/material_ui.dart';
import 'package:sitemarker/core/logging/logger.dart' show LogLevel;

enum ReleaseChannel {
  stable,
  rc,
  beta;

  String get label => switch (this) {
    ReleaseChannel.stable => 'Stable',
    ReleaseChannel.rc => 'Release Candidate',
    ReleaseChannel.beta => 'Beta',
  };

  String get description => switch (this) {
    ReleaseChannel.stable => 'Only final releases (e.g. 4.0.0)',
    ReleaseChannel.rc => 'Stable and release candidates (e.g. 4.0.0-rc1)',
    ReleaseChannel.beta => 'All releases including betas (e.g. 4.0.0-b)',
  };

  bool allows(ReleaseChannel candidate) => switch (this) {
    ReleaseChannel.stable => candidate == ReleaseChannel.stable,
    ReleaseChannel.rc =>
      candidate == ReleaseChannel.stable || candidate == ReleaseChannel.rc,
    ReleaseChannel.beta => true,
  };
}

class SmSettings {
  ThemeMode themeMode;
  bool checkUpdatesOnStartup;
  ReleaseChannel releaseChannel;
  LogLevel logLevel;

  SmSettings({
    this.themeMode = ThemeMode.system,
    this.checkUpdatesOnStartup = true,
    this.releaseChannel = ReleaseChannel.stable,
    this.logLevel = LogLevel.info,
  });

  static SmSettings get defaults => SmSettings();

  void toggleCheckUpdatesOnStartup() =>
      checkUpdatesOnStartup = !checkUpdatesOnStartup;

  void changeThemeMode(ThemeMode newTheme) {
    if (!ThemeMode.values.contains(newTheme)) {
      throw Exception('Invalid theme mode');
    }

    themeMode = newTheme;
  }

  void changeLogLevel(LogLevel newLevel) {
    if (!LogLevel.values.contains(newLevel)) {
      throw Exception('Invalid log level');
    }

    logLevel = newLevel;
  }

  void changeReleaseChannel(ReleaseChannel channel) {
    releaseChannel = channel;
  }
}
