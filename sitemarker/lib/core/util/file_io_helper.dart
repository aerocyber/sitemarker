import 'dart:convert';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;

class PickedTextFile {
  final String name;
  final String content;

  const PickedTextFile({required this.name, required this.content});
}

class FileIoHelper {
  static Future<PickedTextFile?> pickTextFile({
    required List<String> allowedExtensions,
    bool forceAnyOnAndroid = false,
  }) async {
    final useAny =
        !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.android &&
        forceAnyOnAndroid;

    final file = await FilePicker.pickFile(
      type: useAny ? FileType.any : FileType.custom,
      allowedExtensions: useAny ? null : allowedExtensions,
    );

    if (file == null) return null;

    final bytes = await file.readAsBytes();
    return PickedTextFile(
      name: file.name,
      content: utf8.decode(bytes, allowMalformed: true),
    );
  }

  static Future<bool> saveTextFile({
    required String dialogTitle,
    required String fileName,
    required String content,
  }) async {
    final bytes = Uint8List.fromList(utf8.encode(content));

    final outputUri = await FilePicker.saveFile(
      dialogTitle: dialogTitle,
      fileName: fileName,
      bytes: bytes,
    );

    return outputUri != null;
  }
}
