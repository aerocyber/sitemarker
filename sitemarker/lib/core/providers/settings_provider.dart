import 'package:material_ui/material_ui.dart';
import 'package:sitemarker/core/data_types/sm_settings.dart';
import 'package:sitemarker/core/logging/logger.dart' show LogLevel, LogManager;
import 'package:sitemarker/core/settings/settings_store.dart';

class SettingsProvider extends ChangeNotifier {
  final SettingsStore _store;
  SmSettings _settings;

  SettingsProvider._(this._store, this._settings);

  /// Initialize once in main() before runApp().
  static Future<SettingsProvider> init() async {
    final store = await SettingsStore.init();
    final initial = store.load();
    return SettingsProvider._(store, initial);
  }

  ThemeMode get themeMode => _settings.themeMode;
  bool get checkUpdatesOnStart => _settings.checkUpdatesOnStartup;
  ReleaseChannel get releaseChannel => _settings.releaseChannel;
  LogLevel get logLevel => _settings.logLevel;

  Future<void> setThemeMode(ThemeMode mode) async {
    if (_settings.themeMode == mode) return;
    _settings.changeThemeMode(mode);
    notifyListeners();
    await _store.writeThemeMode(mode);
  }

  Future<void> toggleCheckUpdatesOnStart() async {
    _settings.toggleCheckUpdatesOnStartup();
    notifyListeners();
    await _store.writeCheckUpdatesOnStart(_settings.checkUpdatesOnStartup);
  }

  Future<void> setReleaseChannel(ReleaseChannel channel) async {
    if (_settings.releaseChannel == channel) return;
    _settings.changeReleaseChannel(channel);
    notifyListeners();
    await _store.writeReleaseChannel(channel);
  }

  Future<void> setLogLevel(LogLevel level) async {
    if (_settings.logLevel == level) return;
    _settings.changeLogLevel(level);
    LogManager.instance.setLogLevel(level);
    notifyListeners();
    await _store.writeLogLevel(level);
  }

  Future<void> resetDefaults() async {
    _settings = SmSettings.defaults;
    LogManager.instance.setLogLevel(_settings.logLevel);
    notifyListeners();
    await _store.clearAll();
  }
}