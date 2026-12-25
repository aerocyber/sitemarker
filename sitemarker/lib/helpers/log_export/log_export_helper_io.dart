import 'package:file_picker/file_picker.dart';
import 'package:sitemarker/core/logging/logger.dart';
import 'log_export_helper.dart';

Future<LogExportResult> exportLogsNative({
  required String dialogTitle,
  required String fileName,
}) async {
  final zipFile = await LogManager.instance.exportAsZip();
  if (zipFile == null || !await zipFile.exists()) {
    return const LogExportResult.unavailable();
  }

  try {
    final bytes = await zipFile.readAsBytes();
    final picked = await FilePicker.saveFile(
      dialogTitle: dialogTitle,
      fileName: fileName,
      bytes: bytes,
      darwinOptions: const DarwinOptions(saveExtensions: ['zip']),
      windowsOptions: const WindowsOptions(saveExtensions: ['zip']),
      linuxOptions: const LinuxOptions(saveExtensions: ['zip']),
    );

    if (picked == null) {
      return const LogExportResult.cancelled();
    }

    final destination =
        picked.isScheme('file') ? picked.toFilePath() : picked.toString();
    return LogExportResult.exported(destination);
  } catch (e) {
    return LogExportResult.failed('$e');
  } finally {
    if (await zipFile.exists()) {
      await zipFile.delete();
    }
  }
}