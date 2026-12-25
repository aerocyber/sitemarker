import 'package:sitemarker/core/data_types/sm_tag.dart';
import 'package:sitemarker/core/db/daos/tags_dao.dart';
import 'package:sitemarker/core/db/daos/tag_mapping_dao.dart';
import 'package:sitemarker/core/logging/logger.dart';

class TagsRepository {
  final TagsDao _tagsDao;
  final TagMappingDao _mappingDao;

  TagsRepository(this._tagsDao, this._mappingDao);

  Future<T> _guard<T>(String action, Future<T> Function() run) async {
    try {
      return await run();
    } catch (e, stack) {
      LogManager.instance.log(
        LogLevel.error,
        '[TAGS REPO]: $action: $e\n$stack',
      );
      rethrow;
    }
  }

  /// Get all tags
  Future<List<SmTag>> getAllTags() {
    LogManager.instance.log(LogLevel.debug, '[TAGS REPO]: Fetching all tags');
    return _guard('Failed to fetch tags', () => _tagsDao.getAllTags);
  }

  /// Create a new tag
  Future<int> createTag(String name) {
    LogManager.instance.log(
      LogLevel.debug,
      '[TAGS REPO]: Creating new tag: $name',
    );
    return _guard('Failed to create tag $name', () => _tagsDao.addNewTag(name));
  }

  /// Rename an existing tag
  Future<bool> renameTag(int tagId, String newName) {
    LogManager.instance.log(
      LogLevel.debug,
      '[TAGS REPO]: Renaming tag $tagId to $newName',
    );
    return _guard(
      'Failed to update tag $tagId',
      () => _tagsDao.updateTag(tagId, newName),
    );
  }

  /// Attach a tag to a bookmark record
  Future<int> attachTagToRecord(int tagId, int bookmarkId) {
    LogManager.instance.log(
      LogLevel.debug,
      '[TAGS REPO]: Mapping tag $tagId to bookmark $bookmarkId',
    );
    return _guard(
      'Failed mapping tag $tagId to bookmark $bookmarkId',
      () => _mappingDao.createMapping(tagId, bookmarkId),
    );
  }

  /// Remove a tag-to-bookmark mapping by mapping ID
  Future<int> removeMapping(int mappingId) {
    LogManager.instance.log(
      LogLevel.debug,
      '[TAGS REPO]: Removing tag mapping ID: $mappingId',
    );
    return _guard(
      'Failed deleting mapping $mappingId',
      () => _mappingDao.deleteMapping(mappingId),
    );
  }

  /// Remove a tag-to-bookmark mapping by bookmark ID and tag ID
  Future<int> removeMappingByBookmarkAndTag(int bookmarkId, int tagId) {
    LogManager.instance.log(
      LogLevel.debug,
      '[TAGS REPO]: Removing tag mapping for bookmark $bookmarkId and tag $tagId',
    );
    return _guard(
      'Failed deleting mapping for bookmark $bookmarkId, tag $tagId',
      () => _mappingDao.deleteMappingByBookmarkAndTag(bookmarkId, tagId),
    );
  }
}