import 'dart:async';
import 'dart:io';
import 'package:archive/archive_io.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

enum LogLevel { debug, info, warning, error, fatal }

class LogManager {
  static final LogManager instance = LogManager._internal();
  LogManager._internal();

  // Config
  LogLevel _currentLogLevel = LogLevel.info;
  final int _maxFileSizeBytes = 5 * 1024 * 1024; // 5MB deterministic limit

  Directory? _logsDir;
  File? _currentLog;
  File? _bkpLog;

  bool get _supportsFileLogging => !(kIsWeb || kIsWasm);

  // Queue state
  final _logStreamController = StreamController<String>();
  final List<String> _writeBuffer = [];
  bool _isWriting = false;

  /// Timestamp format for the log entry (DD-MM-YYYY HH:mm:ss)
  String _getFormattedTimestamp(DateTime now) {
    final day = now.day.toString().padLeft(2, '0');
    final month = now.month.toString().padLeft(2, '0');
    final year = now.year.toString().padLeft(4, '0');
    final hour = now.hour.toString().padLeft(2, '0');
    final minute = now.minute.toString().padLeft(2, '0');
    final second = now.second.toString().padLeft(2, '0');

    return '$day-$month-$year $hour:$minute:$second';
  }

  /// Initialization & Startup Rotation
  Future<void> initialize(LogLevel savedUserSetting) async {
    _currentLogLevel = savedUserSetting;

    if (!_supportsFileLogging) {
      _logStreamController.stream.listen(_onLogReceived);
      return;
    }

    final supportDir = await getApplicationSupportDirectory();
    final logsDir = Directory(p.join(supportDir.path, 'sitemarker', 'logs'));
    _logsDir = logsDir;

    if (!await logsDir.exists()) {
      await logsDir.create(recursive: true);
    }

    String fname = 'sitemarker';
    if (kDebugMode) {
      fname += '-DEBUG';
    }

    _currentLog = File(p.join(logsDir.path, '$fname.log'));
    _bkpLog = File(p.join(logsDir.path, '$fname.log.bkp'));

    // Startup rotation (keep exactly 2 files - current log and the previous log)
    await _rotateLogs();

    if (kDebugMode) {
      debugPrint('Logs location: ${_currentLog!.absolute}');
      debugPrint('Backup logs location: ${_bkpLog!.absolute}');
      debugPrint('Logging level: $_currentLogLevel');
    }

    // Start listening to the UI-safe queue
    _logStreamController.stream.listen(_onLogReceived);
  }

  /// Updates the log level purely based on User Settings (ignores Release/Debug modes)
  void setLogLevel(LogLevel newLevel) {
    _currentLogLevel = newLevel;
  }

  /// The Deterministic Rotation Logic
  Future<void> _rotateLogs() async {
    final currentLog = _currentLog;
    final bkpLog = _bkpLog;
    if (currentLog == null || bkpLog == null) return;

    if (await currentLog.exists()) {
      // Overwrite the old backup with the current log
      if (await bkpLog.exists()) {
        await bkpLog.delete();
      }
      await currentLog.rename(bkpLog.path);
    }
    // Create a fresh current log
    await currentLog.create();
  }

  /// The Public Logging API
  void log(LogLevel level, String message) {
    // Strict Settings Check: Drop logs below the user's configured threshold
    if (level.index < _currentLogLevel.index) return;

    final timestamp = _getFormattedTimestamp(DateTime.now());
    final levelStr = level.name.toUpperCase();

    // Exact format: [<timestamp in DD-MM-YYYY HH:MM:SS>]: [<log level>]: <event>
    final formattedMessage = '[$timestamp]: [$levelStr]: $message\n';

    // Drop into the async queue so the UI thread is never blocked
    if (!_logStreamController.isClosed) {
      _logStreamController.add(formattedMessage);
    }
  }

  /// The Non-Blocking Writer Loop
  Future<void> _onLogReceived(String message) async {
    _writeBuffer.add(message);
    unawaited(_processBuffer());
  }

  Future<void> _processBuffer() async {
    // Dump the logs to console if running the web/WASM version of Sitemarker
    if (!_supportsFileLogging) {
      for (final msg in _writeBuffer) {
        debugPrint(msg);
      }
      _writeBuffer.clear();
      return;
    }

    if (_isWriting || _writeBuffer.isEmpty) return;
    _isWriting = true;

    try {
      final currentLog = _currentLog;
      if (currentLog == null) return;

      final batch = _writeBuffer.join('');
      _writeBuffer.clear();

      // Enforce deterministic size during active sessions
      if (await currentLog.exists() &&
          (await currentLog.length()) >= _maxFileSizeBytes) {
        await _rotateLogs();
      }

      await currentLog.writeAsString(batch, mode: FileMode.append, flush: true);
    } catch (e) {
      debugPrint('Disk write failed: $e');
    } finally {
      _isWriting = false;
      // Flush anything that arrived while writing
      if (_writeBuffer.isNotEmpty) {
        unawaited(_processBuffer());
      }
    }
  }

  /// UI Export Methods (Helper functions)

  /// Returns the actual File objects separately (e.g., for standard share sheets)
  Future exportSeparately() async {
    final Map<String, File?> availableLogs = {
      'Backup Log': null,
      'Current Log': null,
    };
    if (!_supportsFileLogging) return availableLogs;

    final currentLog = _currentLog;
    final bkpLog = _bkpLog;

    if (currentLog != null && await currentLog.exists()) {
      availableLogs['Current Log'] = currentLog;
    }
    if (bkpLog != null && await bkpLog.exists()) {
      availableLogs['Backup Log'] = bkpLog;
    }
    return availableLogs;
  }

  /// Zips both logs into a single package for API upload or UI dumping
  Future<File?> exportAsZip() async {
    if (!_supportsFileLogging) return null;

    final logsDir = _logsDir;
    final currentLog = _currentLog;
    final bkpLog = _bkpLog;
    if (logsDir == null) return null;

    // Flush any buffered log lines before archiving
    if (_writeBuffer.isNotEmpty) {
      await _processBuffer();
    }

    final filesToZip = <File>[
      if (currentLog != null && await currentLog.exists()) currentLog,
      if (bkpLog != null && await bkpLog.exists()) bkpLog,
    ];
    if (filesToZip.isEmpty) return null;

    try {
      final zipPath = p.join(logsDir.path, 'sitemarker_logs_export.zip');
      final zipFile = File(zipPath);

      if (await zipFile.exists()) {
        await zipFile.delete();
      }

      final encoder = ZipFileEncoder();
      encoder.create(zipPath);

      for (final file in filesToZip) {
        await encoder.addFile(file);
      }

      await encoder.close();
      return zipFile;
    } catch (e) {
      log(LogLevel.error, 'Failed to create zip export: $e');
      return null;
    }
  }

  Future<void> dispose() async {
    await _logStreamController.close();

    if (!_supportsFileLogging) {
      _writeBuffer.clear();
      return;
    }

    if (_writeBuffer.isNotEmpty) {
      final batch = _writeBuffer.join('');
      _writeBuffer.clear();
      final currentLog = _currentLog;
      if (currentLog != null && await currentLog.exists()) {
        await currentLog.writeAsString(
          batch,
          mode: FileMode.append,
          flush: true,
        );
      }
    }
  }
}
