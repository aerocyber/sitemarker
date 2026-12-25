import 'package:sitemarker/core/providers/folders_provider.dart';
import 'package:sitemarker/core/providers/records_provider.dart';

class DataIntegrityHelpers {
  /// Checks if an active folder with the same name already exists in the target parent directory.
  static bool isFolderNameDuplicate(
    String folderName,
    int parentId,
    FoldersProvider provider,
  ) {
    // If parentId is 1 (root), check rootFolders. Otherwise, check currentSubDirs.
    final targetList = parentId == 1
        ? provider.rootFolders
        : provider.getSubDirs(parentId);

    return targetList.any(
      (f) => f.name.toLowerCase() == folderName.toLowerCase() && !f.isDeleted,
    );
  }

  /// Checks if a trashed folder with the same name exists in the same parent directory.
  static bool isFolderNameInTrash(
    String folderName,
    int parentId,
    FoldersProvider provider,
  ) {
    return provider.trashFolders.any(
      (f) =>
          (f.parentId ?? 1) == parentId &&
          f.name.toLowerCase() == folderName.toLowerCase(),
    );
  }

  /// Checks if an active bookmark with the same name already exists in the target folder.
  /// The database strictly enforces UNIQUE(folder_id, name).
  static bool isRecordNameDuplicate(
    String recordName,
    int folderId,
    RecordsProvider provider,
  ) {
    return provider
        .getRecordsForFolder(folderId)
        .any(
          (r) =>
              r.name.toLowerCase() == recordName.toLowerCase() && !r.isDeleted,
        );
  }

  /// Checks if a trashed bookmark with the same name exists in the target folder.
  static bool isRecordNameInTrash(
    String recordName,
    int folderId,
    RecordsProvider provider,
  ) {
    return provider.trashRecords.any(
      (r) =>
          r.folderId == folderId &&
          r.name.toLowerCase() == recordName.toLowerCase(),
    );
  }

  /// Checks if an active bookmark with the same URL already exists in the target folder.
  /// The database strictly enforces UNIQUE(folder_id, url).
  static bool isRecordUrlDuplicate(
    String url,
    int folderId,
    RecordsProvider provider,
  ) {
    return provider
        .getRecordsForFolder(folderId)
        .any((r) => r.url.toLowerCase() == url.toLowerCase() && !r.isDeleted);
  }

  /// Checks if a trashed bookmark with the same URL exists in the target folder.
  static bool isRecordUrlInTrash(
    String url,
    int folderId,
    RecordsProvider provider,
  ) {
    return provider.trashRecords.any(
      (r) => r.folderId == folderId && r.url.toLowerCase() == url.toLowerCase(),
    );
  }

  /// Returns true when an error originates from a SQLite UNIQUE constraint violation.
  static bool isUniqueConstraintError(Object error) {
    final msg = error.toString().toLowerCase();
    return msg.contains('unique constraint') || msg.contains('code 2067');
  }

  /// User-facing explanation for SQLite UNIQUE constraint collisions,
  /// including items currently sitting in the Recycle Bin.
  static String friendlyUniqueErrorMessage(
    Object error, {
    required String itemType,
  }) {
    final msg = error.toString().toLowerCase();
    if (msg.contains('sitemarker_records.folder_id') &&
        msg.contains('sitemarker_records.url')) {
      return 'A bookmark with this URL already exists in this folder or in the Recycle Bin. Empty it from the Recycle Bin or use a different URL.';
    }
    if (msg.contains('sitemarker_records.folder_id') &&
        msg.contains('sitemarker_records.name')) {
      return 'A bookmark with this name already exists in this folder or in the Recycle Bin. Empty it from the Recycle Bin or choose a different name.';
    }
    return 'A $itemType with this name already exists here or in the Recycle Bin. Empty it from the Recycle Bin or choose a different name.';
  }
}
