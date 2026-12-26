import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sitemarker/core/data_types/sm_settings.dart';
import 'package:sitemarker/core/logging/logger.dart' show LogLevel;

class _SettingsKeys {
  // v4.0 keys
  static const themeMode = 'sm_theme_mode';
  static const checkUpdatesOnStart = 'sm_check_updates_on_start';
  static const releaseChannel = 'sm_release_channel';
  static const logLevel = 'sm_log_level';
  static const migratedV4 = 'sm_settings_migrated_v4';

  // Legacy v3.1.2 keys
  static const legacyThemeMode = 'THEME_MODE';
  static const legacyThemeColor = 'THEME_COLOR';

  static const Set<String> allowList = {
    themeMode,
    checkUpdatesOnStart,
    releaseChannel,
    logLevel,
    migratedV4,
  };
}

class SettingsStore {
  final SharedPreferencesWithCache _prefs;

  SettingsStore._(this._prefs);

  static Future<SettingsStore> init() async {
    final prefs = await SharedPreferencesWithCache.create(
      cacheOptions: const SharedPreferencesWithCacheOptions(
        allowList: _SettingsKeys.allowList,
      ),
    );
    final store = SettingsStore._(prefs);
    await store._migrateFromV3IfNeeded();
    return store;
  }

  Future<void> _migrateFromV3IfNeeded() async {
    if (_prefs.getBool(_SettingsKeys.migratedV4) == true) return;

    final legacyPrefs = SharedPreferencesAsync();
    final legacyMode = await legacyPrefs.getString(
      _SettingsKeys.legacyThemeMode,
    );

    if (legacyMode != null &&
        _prefs.getString(_SettingsKeys.themeMode) == null) {
      final normalized = legacyMode.trim().toLowerCase();
      final matchedMode = ThemeMode.values.firstWhere(
        (e) => e.name == normalized,
        orElse: () => SmSettings.defaults.themeMode,
      );
      await _prefs.setString(_SettingsKeys.themeMode, matchedMode.name);
    }

    await legacyPrefs.remove(_SettingsKeys.legacyThemeMode);
    await legacyPrefs.remove(_SettingsKeys.legacyThemeColor);
    await _prefs.setBool(_SettingsKeys.migratedV4, true);
  }

  SmSettings load() {
    final rawTheme = _prefs.getString(_SettingsKeys.themeMode);
    final themeMode = ThemeMode.values.firstWhere(
      (e) => e.name == rawTheme,
      orElse: () => SmSettings.defaults.themeMode,
    );

    final rawChannel = _prefs.getString(_SettingsKeys.releaseChannel);
    final releaseChannel = ReleaseChannel.values.firstWhere(
      (e) => e.name == rawChannel,
      orElse: () => SmSettings.defaults.releaseChannel,
    );

    final rawLogLevel = _prefs.getString(_SettingsKeys.logLevel);
    final logLevel = LogLevel.values.firstWhere(
      (e) => e.name == rawLogLevel,
      orElse: () => SmSettings.defaults.logLevel,
    );

    return SmSettings(
      themeMode: themeMode,
      checkUpdatesOnStartup:
          _prefs.getBool(_SettingsKeys.checkUpdatesOnStart) ??
          SmSettings.defaults.checkUpdatesOnStartup,
      releaseChannel: releaseChannel,
      logLevel: logLevel,
    );
  }

  Future<void> writeThemeMode(ThemeMode mode) =>
      _prefs.setString(_SettingsKeys.themeMode, mode.name);

  Future<void> writeCheckUpdatesOnStart(bool enabled) =>
      _prefs.setBool(_SettingsKeys.checkUpdatesOnStart, enabled);

  Future<void> writeReleaseChannel(ReleaseChannel channel) =>
      _prefs.setString(_SettingsKeys.releaseChannel, channel.name);

  Future<void> writeLogLevel(LogLevel level) =>
      _prefs.setString(_SettingsKeys.logLevel, level.name);

  Future<void> clearAll() async {
    await _prefs.clear();
    await _prefs.setBool(_SettingsKeys.migratedV4, true);
  }
}