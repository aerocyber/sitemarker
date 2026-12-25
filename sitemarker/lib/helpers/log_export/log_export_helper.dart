import 'package:flutter/foundation.dart';
import 'log_export_helper_stub.dart'
    if (dart.library.io) 'log_export_helper_io.dart' as impl;

enum LogExportOutcome {
  unavailable,
  cancelled,
  exported,
  failed,
}

class LogExportResult {
  final LogExportOutcome outcome;
  final String? destination;
  final String? error;

  const LogExportResult._(this.outcome, {this.destination, this.error});

  const factory LogExportResult.unavailable() = _Unavailable;
  const factory LogExportResult.cancelled() = _Cancelled;
  const factory LogExportResult.exported(String destination) = _Exported;
  const factory LogExportResult.failed(String error) = _Failed;
}

class _Unavailable extends LogExportResult {
  const _Unavailable() : super._(LogExportOutcome.unavailable);
}

class _Cancelled extends LogExportResult {
  const _Cancelled() : super._(LogExportOutcome.cancelled);
}

class _Exported extends LogExportResult {
  const _Exported(String destination)
      : super._(LogExportOutcome.exported, destination: destination);
}

class _Failed extends LogExportResult {
  const _Failed(String error) : super._(LogExportOutcome.failed, error: error);
}

class LogExportHelper {
  static Future<LogExportResult> exportLogs({
    String dialogTitle = 'Save Sitemarker logs',
    String fileName = 'sitemarker_logs_export.zip',
  }) async {
    if (kIsWeb || kIsWasm) {
      return const LogExportResult.unavailable();
    }
    return impl.exportLogsNative(
      dialogTitle: dialogTitle,
      fileName: fileName,
    );
  }
}