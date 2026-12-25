import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

/// Initialize the connection to db.
DatabaseConnection connect() {
  return DatabaseConnection.delayed(
    Future(() async {
      if (Platform.isAndroid) {
        sqlite3.tempDirectory = (await getTemporaryDirectory()).path;
      }

      return NativeDatabase.createBackgroundConnection(await getDatabaseFile);
    }),
  );
}

/// Get the db file.
Future<File> get getDatabaseFile async {
  final dbPath = await getPath();
  return File(dbPath);
}

/// Get the path to db file.
Future<String> getPath() async {
  final fileName = kReleaseMode ? 'sitemarker.db' : 'sitemarker-debugdb.db';
  final Directory dbDir;

  if (Platform.isLinux) {
    final snapCommon = Platform.environment['SNAP_USER_COMMON']?.trim();
    final xdgDataHome = Platform.environment['XDG_DATA_HOME']?.trim();

    if (snapCommon != null && snapCommon.isNotEmpty) {
      dbDir = Directory('$snapCommon/sitemarker');
    } else if (xdgDataHome != null && xdgDataHome.isNotEmpty) {
      dbDir = Directory('$xdgDataHome/sitemarker');
    } else {
      final appSupport = await getApplicationSupportDirectory();
      dbDir = Directory('${appSupport.path}/sitemarker');
    }
  } else {
    dbDir = await getApplicationSupportDirectory();
  }

  if (!await dbDir.exists()) {
    await dbDir.create(recursive: true);
  }

  final filePath = '${dbDir.path}${Platform.pathSeparator}$fileName';

  if (!kReleaseMode) {
    debugPrint('Using debug database file: $filePath');
  }

  return filePath;
}