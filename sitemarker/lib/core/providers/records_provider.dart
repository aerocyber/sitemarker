import 'package:flutter/foundation.dart';
import 'package:sitemarker/core/data_types/sm_record.dart';
import 'package:sitemarker/core/logging/logger.dart';
import 'package:sitemarker/core/repos/records_repo.dart';

class RecordsProvider extends ChangeNotifier {
  final RecordsRepository _repo;

  int _creationId = -1;
  int get creationId => _creationId;
  final LogManager log = LogManager.instance;

  RecordsProvider(this._repo);

  final Map<int, List<SmRecord>> _recordsCache = {};
  List<SmRecord> getRecordsForFolder(int folderId) =>
      _recordsCache[folderId] ?? [];

  final Map<int, int> _folderVersion = {};

  int _bumpFolderVersion(int folderId) {
    final next = (_folderVersion[folderId] ?? 0) + 1;
    _folderVersion[folderId] = next;
    return next;
  }

  List<SmRecord> _trashRecords = [];
  List<SmRecord> get trashRecords => _trashRecords;

  bool _isLoading = false;
  bool get isLoading => _isLoading;

  Future<void> loadRecordsByFolder(int folderId) async {
    log.log(
      LogLevel.debug,
      '[RECORDS PROVIDER]: Received request for loadRecordsByFolder for folder id $folderId',
    );

    final requestVersion = _folderVersion[folderId] ?? 0;

    try {
      if (!_recordsCache.containsKey(folderId)) {
        _isLoading = true;
        notifyListeners();
      }

      final fetched = await _repo.getRecordsByFolder(folderId);

      // Drop stale reads if a mutation happened while this query was in flight
      if ((_folderVersion[folderId] ?? 0) != requestVersion) return;

      _recordsCache[folderId] = fetched;
    } catch (e, stack) {
      log.log(
        LogLevel.error,
        '[RECORDS PROVIDER]: Failed to get records from folder. Error: $e\n$stack',
      );
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> loadTrash() async {
    log.log(
      LogLevel.debug,
      '[RECORDS PROVIDER]: Received request for loadTrash',
    );
    _isLoading = true;
    notifyListeners();
    try {
      _trashRecords = await _repo.getDeletedRecords();
    } catch (e, stack) {
      log.log(
        LogLevel.error,
        '[RECORDS PROVIDER]: Failed to load trash. Error: $e\n$stack',
      );
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<int> addRecord(SmRecord record) async {
    log.log(
      LogLevel.debug,
      '[RECORDS PROVIDER]: Received request to addRecord',
    );
    final version = _bumpFolderVersion(record.folderId);
    _creationId = -1;
    _isLoading = true;
    notifyListeners();
    try {
      _creationId = await _repo.addRecord(record);

      if (_recordsCache.containsKey(record.folderId)) {
        final fetched = await _repo.getRecordsByFolder(record.folderId);
        if (_folderVersion[record.folderId] == version) {
          _recordsCache[record.folderId] = fetched;
        }
      }
      return _creationId;
    } catch (e, stack) {
      _creationId = -1;
      log.log(
        LogLevel.error,
        '[RECORDS PROVIDER]: Failed to add record. Error: $e\n$stack',
      );
      rethrow;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> updateRecord(SmRecord record) async {
    log.log(
      LogLevel.debug,
      '[RECORDS PROVIDER]: Received request to updateRecord',
    );
    _bumpFolderVersion(record.folderId);
    try {
      await _repo.updateRecord(record);
      await loadRecordsByFolder(record.folderId);
    } catch (e, stack) {
      log.log(
        LogLevel.error,
        '[RECORDS PROVIDER]: Failed to update record. Error: $e\n$stack',
      );
      rethrow;
    }
  }

  Future<void> sendToTrash(SmRecord record) async {
    log.log(
      LogLevel.debug,
      '[RECORDS PROVIDER]: Received request to sendToTrash',
    );
    final version = _bumpFolderVersion(record.folderId);
    try {
      if (_recordsCache.containsKey(record.folderId)) {
        _recordsCache[record.folderId] = _recordsCache[record.folderId]!
            .where((r) => r.id != record.id)
            .toList();
        notifyListeners();
      }

      await _repo.sendRecordToTrash(record);
      final fetched = await _repo.getRecordsByFolder(record.folderId);
      if (_folderVersion[record.folderId] == version) {
        _recordsCache[record.folderId] = fetched;
      }
    } catch (e, stack) {
      log.log(
        LogLevel.error,
        '[RECORDS PROVIDER]: Error sending record to trash Error: $e\n$stack',
      );
    } finally {
      notifyListeners();
      await loadTrash();
    }
  }

  Future<void> restoreFromTrash(SmRecord record) async {
    log.log(
      LogLevel.debug,
      '[RECORDS PROVIDER]: Received request to restoreFromTrash',
    );

    final folderVersion = _bumpFolderVersion(record.folderId);
    final rootVersion = record.folderId != 1 ? _bumpFolderVersion(1) : null;

    _isLoading = true;
    notifyListeners();

    try {
      await _repo.restoreRecordFromTrash(record);

      final fetchedFolder = await _repo.getRecordsByFolder(record.folderId);
      if (_folderVersion[record.folderId] == folderVersion) {
        _recordsCache[record.folderId] = fetchedFolder;
      }

      if (record.folderId != 1) {
        final fetchedRoot = await _repo.getRecordsByFolder(1);
        if (_folderVersion[1] == rootVersion) {
          _recordsCache[1] = fetchedRoot;
        }
      }
    } catch (e, stack) {
      log.log(
        LogLevel.error,
        '[RECORDS PROVIDER]: Failed to restore record from trash. Error: $e\n$stack',
      );
    } finally {
      await loadTrash();
    }
  }

  Future<void> permaDelete(SmRecord record) async {
    log.log(
      LogLevel.debug,
      '[RECORDS PROVIDER]: Received request to permaDelete',
    );
    try {
      await _repo.permaDeleteRecord(record);
    } catch (e, stack) {
      log.log(
        LogLevel.error,
        '[RECORDS PROVIDER]: Failed to perma delete record. Error: $e\n$stack',
      );
    } finally {
      await loadTrash();
    }
  }

  Future<List<SmRecord>> searchAdvanced({
    String? nameQuery,
    String? urlQuery,
    List<String>? tags,
    int? folderId,
  }) async {
    log.log(
      LogLevel.debug,
      '[RECORDS PROVIDER]: Received request for searchAdvanced',
    );
    try {
      return await _repo.searchAdvanced(
        nameQuery: nameQuery,
        urlQuery: urlQuery,
        tags: tags,
        folderId: folderId,
      );
    } catch (e, stack) {
      log.log(
        LogLevel.error,
        '[RECORDS PROVIDER]: Error searching for records. Error: $e\n$stack',
      );
      return [];
    }
  }

  void removeFolderFromCache(int folderId) {
    log.log(
      LogLevel.debug,
      '[RECORDS PROVIDER]: Received request to removeFolderFromCache',
    );
    try {
      _recordsCache.remove(folderId);
      _folderVersion.remove(folderId);
    } catch (e, stack) {
      log.log(
        LogLevel.error,
        '[RECORDS PROVIDER]: Error removing folder from cache. Error: $e\n$stack',
      );
    }
    notifyListeners();
  }
}