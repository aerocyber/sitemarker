import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:sitemarker/core/data_types/sm_folder.dart';
import 'package:sitemarker/core/data_types/sm_record.dart';
import 'package:sitemarker/core/data_types/sm_tag.dart';
import 'package:sitemarker/core/logging/logger.dart';
import 'package:sitemarker/core/repos/folders_repo.dart';
import 'package:sitemarker/core/repos/records_repo.dart';
import 'package:sitemarker/core/repos/tags_repo.dart';

enum ImportFormat { omio, html }

class ImportIssue {
  final String name;
  final String url;
  final String reason;
  final bool isDuplicate;

  const ImportIssue({
    required this.name,
    required this.url,
    required this.reason,
    this.isDuplicate = false,
  });
}

class ImportSummary {
  final ImportFormat format;
  final String rootFolderName;
  final int? rootFolderId;
  final int foldersCreated;
  final int totalRecords;
  final int bookmarksImported;
  final List<ImportIssue> issues;

  const ImportSummary({
    required this.format,
    required this.rootFolderName,
    required this.rootFolderId,
    required this.foldersCreated,
    required this.totalRecords,
    required this.bookmarksImported,
    required this.issues,
  });

  int get skippedCount => issues.where((i) => i.isDuplicate).length;
  int get failedCount => issues.where((i) => !i.isDuplicate).length;
  int get totalIssueCount => issues.length;

  Map<String, List<ImportIssue>> get groupedIssues {
    final grouped = <String, List<ImportIssue>>{};
    for (final issue in issues) {
      grouped.putIfAbsent(issue.reason, () => []).add(issue);
    }
    return grouped;
  }
}

class BookmarkTransferService {
  final FoldersRepository _foldersRepo;
  final RecordsRepository _recordsRepo;
  final TagsRepository _tagsRepo;
  final LogManager _log = LogManager.instance;

  BookmarkTransferService({
    required FoldersRepository foldersRepo,
    required RecordsRepository recordsRepo,
    required TagsRepository tagsRepo,
  }) : _foldersRepo = foldersRepo,
       _recordsRepo = recordsRepo,
       _tagsRepo = tagsRepo;

  String _todayStamp() => DateTime.now().toIso8601String().split('T').first;

  String _normalizeUrl(String url) => url.trim().toLowerCase();

  Future<Set<String>> _loadExistingUrls() async {
    final existing = await _recordsRepo.getActiveRecords();
    return {for (final r in existing) _normalizeUrl(r.url)};
  }

  Future<Map<String, int>> _loadTagCache() async {
    final existing = await _tagsRepo.getAllTags();
    return {
      for (final tag in existing)
        if (tag.id != null) tag.name.trim().toLowerCase(): tag.id!,
    };
  }

  Future<int> _getOrCreateTag(String rawName, Map<String, int> cache) async {
    final clean = rawName.trim();
    final key = clean.toLowerCase();
    final existingId = cache[key];
    if (existingId != null) return existingId;

    final newId = await _tagsRepo.createTag(clean);
    cache[key] = newId;
    return newId;
  }

  bool _isUniqueConstraintError(Object error) {
    final msg = error.toString().toLowerCase();
    return msg.contains('unique constraint') ||
        msg.contains('code 2067') ||
        msg.contains('duplicate') ||
        msg.contains('already exists');
  }

  bool _isRecordNameConstraintError(Object error) {
    final msg = error.toString().toLowerCase();
    return msg.contains('sitemarker_records.folder_id') &&
        msg.contains('sitemarker_records.name');
  }

  /// Creates a folder under [parentId], automatically appending (2), (3), etc.
  /// if a folder with the same name already exists (active or in Recycle Bin).
  Future<({int id, String name})> _createUniqueFolder(
    String baseName,
    int parentId,
  ) async {
    final now = DateTime.now();
    var candidate = baseName;
    var suffix = 2;

    while (true) {
      try {
        final id = await _foldersRepo.createFolder(
          SmFolder(
            name: candidate,
            parentId: parentId,
            isDeleted: false,
            dateAdded: now,
            dateModified: now,
            lastSynced: null,
          ),
        );
        return (id: id, name: candidate);
      } catch (e) {
        if (_isUniqueConstraintError(e) && suffix <= 100) {
          candidate = '$baseName ($suffix)';
          suffix++;
          continue;
        }
        rethrow;
      }
    }
  }

  /// Inserts a bookmark, automatically appending (2), (3), etc. to its name
  /// if another bookmark with a different URL already has the same name in the folder.
  Future<int> _addRecordWithUniqueName(SmRecord record) async {
    var candidateName = record.name;
    var suffix = 2;

    while (true) {
      try {
        return await _recordsRepo.addRecord(
          SmRecord(
            id: record.id,
            name: candidateName,
            url: record.url,
            notes: record.notes,
            tags: record.tags,
            folderId: record.folderId,
            isDeleted: record.isDeleted,
            dateAdded: record.dateAdded,
            dateModified: record.dateModified,
            lastSynced: record.lastSynced,
          ),
        );
      } catch (e) {
        if (_isRecordNameConstraintError(e) && suffix <= 100) {
          candidateName = '${record.name} ($suffix)';
          suffix++;
          continue;
        }
        rethrow;
      }
    }
  }

  // ---------------------------------------------------------------------------
  // OMIO IMPORT
  // ---------------------------------------------------------------------------

  Future<ImportSummary> importOmio(String jsonContent) async {
    final dynamic decoded;
    try {
      decoded = jsonDecode(jsonContent);
    } catch (e, stack) {
      _log.log(
        LogLevel.error,
        '[TRANSFER]: Failed to parse OMIO JSON: $e\n$stack',
      );
      throw const FormatException('The selected file is not valid JSON.');
    }

    if (decoded is! Map<String, dynamic> ||
        decoded['Data'] is! Map<String, dynamic>) {
      _log.log(
        LogLevel.error,
        '[TRANSFER]: Invalid OMIO structure: missing "Data" object.',
      );
      throw const FormatException('Invalid OMIO file: missing "Data" object.');
    }

    final dataMap = decoded['Data'] as Map<String, dynamic>;
    final baseRootName = 'Omio-Import-${_todayStamp()}';
    var rootName = baseRootName;

    final existingUrls = await _loadExistingUrls();
    final tagCache = await _loadTagCache();
    final folderPathCache = <String, int>{};
    final issues = <ImportIssue>[];

    int? rootFolderId;
    int foldersCreated = 0;
    int totalRecords = 0;
    int bookmarksImported = 0;

    Future<int> ensureRootFolder() async {
      if (rootFolderId != null) return rootFolderId!;
      final created = await _createUniqueFolder(baseRootName, 1);
      rootFolderId = created.id;
      rootName = created.name;
      folderPathCache[''] = rootFolderId!;
      foldersCreated++;
      return rootFolderId!;
    }

    Future<int> resolveFolderPath(String? rawPath) async {
      final rootId = await ensureRootFolder();
      if (rawPath == null || rawPath.trim().isEmpty) return rootId;

      final segments = rawPath
          .split('/')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty);

      int currentParentId = rootId;
      String currentPath = '';

      for (final segment in segments) {
        currentPath = currentPath.isEmpty ? segment : '$currentPath/$segment';
        final cached = folderPathCache[currentPath];
        if (cached != null) {
          currentParentId = cached;
        } else {
          final created = await _createUniqueFolder(segment, currentParentId);
          folderPathCache[currentPath] = created.id;
          currentParentId = created.id;
          foldersCreated++;
        }
      }
      return currentParentId;
    }

    for (final entry in dataMap.entries) {
      totalRecords++;
      final rawName = entry.key.trim();
      final displayName = rawName.isEmpty ? 'Untitled Bookmark' : rawName;

      if (entry.value is! Map<String, dynamic>) {
        _log.log(
          LogLevel.warning,
          '[TRANSFER]: Skipping invalid OMIO entry "$displayName": value is not an object.',
        );
        issues.add(
          ImportIssue(
            name: displayName,
            url: '',
            reason: 'Invalid entry format',
          ),
        );
        continue;
      }

      final item = entry.value as Map<String, dynamic>;
      final url = (item['URL'] as String?)?.trim() ?? '';

      if (url.isEmpty) {
        _log.log(
          LogLevel.warning,
          '[TRANSFER]: Skipping OMIO entry "$displayName": missing URL.',
        );
        issues.add(
          ImportIssue(name: displayName, url: '', reason: 'Missing URL'),
        );
        continue;
      }

      final normalizedUrl = _normalizeUrl(url);
      if (existingUrls.contains(normalizedUrl)) {
        _log.log(
          LogLevel.warning,
          '[TRANSFER]: Skipping duplicate OMIO bookmark "$displayName" ($url).',
        );
        issues.add(
          ImportIssue(
            name: displayName,
            url: url,
            reason: 'Duplicate bookmark (skipped)',
            isDuplicate: true,
          ),
        );
        continue;
      }

      try {
        final addedOnRaw = (item['Added On'] as String?)?.trim();
        final dateAdded = addedOnRaw != null
            ? (DateTime.tryParse(addedOnRaw) ?? DateTime.now())
            : DateTime.now();

        final notes = (item['Notes'] as String?)?.trim();
        final folderPath = (item['Folder'] as String?)?.trim();
        final targetFolderId = await resolveFolderPath(folderPath);

        final recordId = await _addRecordWithUniqueName(
          SmRecord(
            id: null,
            name: rawName.isEmpty ? url : rawName,
            url: url,
            notes: (notes != null && notes.isNotEmpty) ? notes : null,
            tags: const <SmTag>[],
            folderId: targetFolderId,
            isDeleted: false,
            dateAdded: dateAdded,
            dateModified: dateAdded,
            lastSynced: null,
          ),
        );

        existingUrls.add(normalizedUrl);
        bookmarksImported++;

        final categoriesRaw = (item['Categories'] as String?) ?? '';
        final tagNames = categoriesRaw
            .split(',')
            .map((t) => t.trim())
            .where((t) => t.isNotEmpty);

        for (final tagName in tagNames) {
          try {
            final tagId = await _getOrCreateTag(tagName, tagCache);
            await _tagsRepo.attachTagToRecord(tagId, recordId);
          } catch (e, stack) {
            _log.log(
              LogLevel.warning,
              '[TRANSFER]: Failed attaching tag "$tagName" to "$displayName": $e\n$stack',
            );
          }
        }
      } catch (e, stack) {
        if (_isUniqueConstraintError(e)) {
          _log.log(
            LogLevel.warning,
            '[TRANSFER]: Skipping duplicate OMIO bookmark "$displayName" ($url): $e',
          );
          issues.add(
            ImportIssue(
              name: displayName,
              url: url,
              reason: 'Duplicate bookmark (skipped)',
              isDuplicate: true,
            ),
          );
        } else {
          _log.log(
            LogLevel.error,
            '[TRANSFER]: Failed importing OMIO bookmark "$displayName" ($url): $e\n$stack',
          );
          issues.add(
            ImportIssue(
              name: displayName,
              url: url,
              reason: 'Could not save bookmark',
            ),
          );
        }
      }
    }

    _log.log(
      LogLevel.info,
      '[TRANSFER]: OMIO import finished — total: $totalRecords, imported: $bookmarksImported, skipped: ${issues.where((i) => i.isDuplicate).length}, failed: ${issues.where((i) => !i.isDuplicate).length}',
    );

    return ImportSummary(
      format: ImportFormat.omio,
      rootFolderName: rootName,
      rootFolderId: rootFolderId,
      foldersCreated: foldersCreated,
      totalRecords: totalRecords,
      bookmarksImported: bookmarksImported,
      issues: issues,
    );
  }

  // ---------------------------------------------------------------------------
  // OMIO EXPORT
  // ---------------------------------------------------------------------------

  Future<String> exportOmio() async {
    try {
      final folders = await _foldersRepo.getAllFolders();
      final records = await _recordsRepo.getActiveRecords();

      final folderById = <int, SmFolder>{
        for (final f in folders)
          if (f.id != null) f.id!: f,
      };

      String buildFolderPath(int folderId) {
        if (folderId == 1) return '';
        final parts = <String>[];
        int? current = folderId;
        final visited = <int>{};
        while (current != null && current != 1 && !visited.contains(current)) {
          visited.add(current);
          final folder = folderById[current];
          if (folder == null) break;
          parts.add(folder.name);
          current = folder.parentId;
        }
        return parts.reversed.join('/');
      }

      final dataMap = <String, Map<String, dynamic>>{};
      for (final record in records) {
        if (record.isDeleted) continue;
        if (record.folderId != 1 && !folderById.containsKey(record.folderId)) {
          continue;
        }

        var key = record.name.trim().isEmpty ? record.url : record.name.trim();
        if (dataMap.containsKey(key)) {
          var suffix = 2;
          while (dataMap.containsKey('$key ($suffix)')) {
            suffix++;
          }
          key = '$key ($suffix)';
        }

        final folderPath = buildFolderPath(record.folderId);
        final categories = record.tags.map((t) => t.name).join(', ');

        dataMap[key] = {
          'URL': record.url,
          'Categories': categories,
          'Added On': record.dateAdded.toIso8601String().replaceFirst('T', ' '),
          if (folderPath.isNotEmpty) 'Folder': folderPath,
          if (record.notes != null && record.notes!.isNotEmpty)
            'Notes': record.notes,
        };
      }

      final dataHash = sha256
          .convert(utf8.encode(jsonEncode(dataMap)))
          .toString();

      final header = <String, dynamic>{
        'Omio Version': '4.1.1',
        'Created On': DateTime.now().toUtc().toIso8601String().replaceFirst(
          'T',
          ' ',
        ),
        'Record Count': '${dataMap.length}',
        'Data Hash': dataHash,
      };

      final headerHash = sha256
          .convert(utf8.encode(jsonEncode(header)))
          .toString();

      final payload = <String, dynamic>{
        'Header': header,
        'Data': dataMap,
        'Omio Info': {'Header Hash': headerHash},
      };

      return jsonEncode(payload);
    } catch (e, stack) {
      _log.log(
        LogLevel.error,
        '[TRANSFER]: Failed exporting OMIO bookmarks: $e\n$stack',
      );
      rethrow;
    }
  }

  // ---------------------------------------------------------------------------
  // HTML IMPORT (Experimental - Netscape Bookmark Format)
  // ---------------------------------------------------------------------------

  Future<ImportSummary> importHtml(String htmlContent) async {
    final baseRootName = 'Html-Import-${_todayStamp()}';
    var rootName = baseRootName;
    final existingUrls = await _loadExistingUrls();
    final issues = <ImportIssue>[];

    int? rootFolderId;
    final folderPathCache = <String, int>{};
    final pathStack = <String>[];
    String? pendingFolderName;
    int foldersCreated = 0;
    int totalRecords = 0;
    int bookmarksImported = 0;

    Future<int> ensureCurrentFolder() async {
      if (rootFolderId == null) {
        final created = await _createUniqueFolder(baseRootName, 1);
        rootFolderId = created.id;
        rootName = created.name;
        folderPathCache[''] = rootFolderId!;
        foldersCreated++;
      }

      int currentParentId = rootFolderId!;
      String currentPath = '';

      for (final segment in pathStack) {
        currentPath = currentPath.isEmpty ? segment : '$currentPath/$segment';
        final cached = folderPathCache[currentPath];
        if (cached != null) {
          currentParentId = cached;
        } else {
          final created = await _createUniqueFolder(segment, currentParentId);
          folderPathCache[currentPath] = created.id;
          currentParentId = created.id;
          foldersCreated++;
        }
      }
      return currentParentId;
    }

    final tokenRegex = RegExp(
      r'<H3\b[^>]*>(.*?)</H3>|<A\b([^>]*)>(.*?)</A>|<DL\b[^>]*>|</DL>',
      caseSensitive: false,
      dotAll: true,
    );
    final hrefRegex = RegExp(r'HREF="([^"]*)"', caseSensitive: false);
    final addDateRegex = RegExp(r'ADD_DATE="(\d+)"', caseSensitive: false);

    for (final match in tokenRegex.allMatches(htmlContent)) {
      final token = match.group(0)!;
      final upper = token.toUpperCase();

      if (upper.startsWith('<H3')) {
        final folderTitle = _unescapeHtml(match.group(1)?.trim() ?? '');
        if (folderTitle.isNotEmpty) {
          pendingFolderName = folderTitle;
        }
      } else if (upper.startsWith('<DL')) {
        if (pendingFolderName != null) {
          pathStack.add(pendingFolderName);
          pendingFolderName = null;
        }
      } else if (upper.startsWith('</DL')) {
        if (pathStack.isNotEmpty) {
          pathStack.removeLast();
        }
      } else if (upper.startsWith('<A')) {
        totalRecords++;
        final attrs = match.group(2) ?? '';
        final rawTitle = _unescapeHtml(match.group(3)?.trim() ?? '');
        final displayName = rawTitle.isEmpty ? 'Untitled Bookmark' : rawTitle;
        final hrefMatch = hrefRegex.firstMatch(attrs);
        final url = _unescapeHtml(hrefMatch?.group(1)?.trim() ?? '');

        if (url.isEmpty) {
          _log.log(
            LogLevel.warning,
            '[TRANSFER]: Skipping HTML bookmark "$displayName": missing URL.',
          );
          issues.add(
            ImportIssue(name: displayName, url: '', reason: 'Missing URL'),
          );
          continue;
        }

        final normalizedUrl = _normalizeUrl(url);
        if (existingUrls.contains(normalizedUrl)) {
          _log.log(
            LogLevel.warning,
            '[TRANSFER]: Skipping duplicate HTML bookmark "$displayName" ($url).',
          );
          issues.add(
            ImportIssue(
              name: displayName,
              url: url,
              reason: 'Duplicate bookmark (skipped)',
              isDuplicate: true,
            ),
          );
          continue;
        }

        try {
          final addDateMatch = addDateRegex.firstMatch(attrs);
          final epochSec = int.tryParse(addDateMatch?.group(1) ?? '');
          final dateAdded = epochSec != null
              ? DateTime.fromMillisecondsSinceEpoch(epochSec * 1000)
              : DateTime.now();

          final targetFolderId = await ensureCurrentFolder();

          await _addRecordWithUniqueName(
            SmRecord(
              id: null,
              name: rawTitle.isEmpty ? url : rawTitle,
              url: url,
              notes: null,
              tags: const <SmTag>[],
              folderId: targetFolderId,
              isDeleted: false,
              dateAdded: dateAdded,
              dateModified: dateAdded,
              lastSynced: null,
            ),
          );
          existingUrls.add(normalizedUrl);
          bookmarksImported++;
        } catch (e, stack) {
          if (_isUniqueConstraintError(e)) {
            _log.log(
              LogLevel.warning,
              '[TRANSFER]: Skipping duplicate HTML bookmark "$displayName" ($url): $e',
            );
            issues.add(
              ImportIssue(
                name: displayName,
                url: url,
                reason: 'Duplicate bookmark (skipped)',
                isDuplicate: true,
              ),
            );
          } else {
            _log.log(
              LogLevel.error,
              '[TRANSFER]: Failed importing HTML bookmark "$displayName" ($url): $e\n$stack',
            );
            issues.add(
              ImportIssue(
                name: displayName,
                url: url,
                reason: 'Could not save bookmark',
              ),
            );
          }
        }
      }
    }

    _log.log(
      LogLevel.info,
      '[TRANSFER]: HTML import finished — total: $totalRecords, imported: $bookmarksImported, skipped: ${issues.where((i) => i.isDuplicate).length}, failed: ${issues.where((i) => !i.isDuplicate).length}',
    );

    return ImportSummary(
      format: ImportFormat.html,
      rootFolderName: rootName,
      rootFolderId: rootFolderId,
      foldersCreated: foldersCreated,
      totalRecords: totalRecords,
      bookmarksImported: bookmarksImported,
      issues: issues,
    );
  }

  // ---------------------------------------------------------------------------
  // HTML EXPORT (Experimental - Netscape Bookmark Format)
  // ---------------------------------------------------------------------------

  Future<String> exportHtml() async {
    try {
      final folders = await _foldersRepo.getAllFolders();
      final records = await _recordsRepo.getActiveRecords();

      final foldersByParent = <int, List<SmFolder>>{};
      for (final f in folders) {
        if (f.id == null || f.id == 1) continue;
        final parent = f.parentId ?? 1;
        foldersByParent.putIfAbsent(parent, () => []).add(f);
      }

      final recordsByFolder = <int, List<SmRecord>>{};
      for (final r in records) {
        recordsByFolder.putIfAbsent(r.folderId, () => []).add(r);
      }

      final buf = StringBuffer()
        ..writeln('<!DOCTYPE NETSCAPE-Bookmark-file-1>')
        ..writeln('<!-- This is an automatically generated file. -->')
        ..writeln(
          '<META HTTP-EQUIV="Content-Type" CONTENT="text/html; charset=UTF-8">',
        )
        ..writeln('<TITLE>Sitemarker Bookmarks</TITLE>')
        ..writeln('<H1>Sitemarker Bookmarks</H1>')
        ..writeln('<DL><p>');

      void writeFolderContents(int folderId, int depth) {
        final indent = '    ' * depth;

        for (final record in recordsByFolder[folderId] ?? const <SmRecord>[]) {
          final addDate = record.dateAdded.millisecondsSinceEpoch ~/ 1000;
          buf.writeln(
            '$indent<DT><A HREF="${_escapeHtml(record.url)}" ADD_DATE="$addDate">${_escapeHtml(record.name)}</A>',
          );
        }

        for (final sub in foldersByParent[folderId] ?? const <SmFolder>[]) {
          final addDate = sub.dateAdded.millisecondsSinceEpoch ~/ 1000;
          buf.writeln(
            '$indent<DT><H3 ADD_DATE="$addDate">${_escapeHtml(sub.name)}</H3>',
          );
          buf.writeln('$indent<DL><p>');
          writeFolderContents(sub.id!, depth + 1);
          buf.writeln('$indent</DL><p>');
        }
      }

      writeFolderContents(1, 1);
      buf.writeln('</DL><p>');
      return buf.toString();
    } catch (e, stack) {
      _log.log(
        LogLevel.error,
        '[TRANSFER]: Failed exporting HTML bookmarks: $e\n$stack',
      );
      rethrow;
    }
  }

  String _escapeHtml(String input) => input
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');

  String _unescapeHtml(String input) => input
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&amp;', '&');
}
