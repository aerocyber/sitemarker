import 'package:material_ui/material_ui.dart';
import 'package:sitemarker/core/logging/logger.dart' show LogLevel;

class SmSettings {
  ThemeMode themeMode;
  bool checkUpdatesOnStartup;
  LogLevel logLevel;

  SmSettings({
    this.themeMode = ThemeMode.system,
    this.checkUpdatesOnStartup = true,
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
}
