import 'dart:io';
import 'dart:ui';
import 'package:jni/jni.dart';
import 'package:jni_flutter/jni_flutter.dart';
import 'package:sitemarker/core/platform/android_intent.g.dart' as android;
import 'package:sitemarker/core/platform/share_intent_result.dart';
import 'package:sitemarker/core/util/share_parser.dart';

export 'share_intent_result.dart';

ShareIntentResult? consumeAndroidShareIntent() {
  if (!Platform.isAndroid) return null;

  final engineId = PlatformDispatcher.instance.engineId;
  if (engineId == null) return null;

  final activity = androidActivity(engineId)?.as(android.Activity.type);
  if (activity == null) return null;

  try {
    final intent = activity.intent;
    if (intent == null) return null;

    try {
      final action = intent.action?.toDartString(releaseOriginal: true);

      if (action == 'android.intent.action.SEND') {
        final textKey = 'android.intent.extra.TEXT'.toJString();
        try {
          final rawText = intent
              .getStringExtra(textKey)
              ?.toDartString(releaseOriginal: true);
          intent.removeExtra(textKey);

          if (rawText == null) return null;
          final parsed = parseSharedText(rawText);
          return validateSharedUrl(parsed.url);
        } finally {
          textKey.release();
        }
      }

      if (action == 'android.intent.action.VIEW') {
        final rawData = intent.dataString?.toDartString(releaseOriginal: true);
        if (rawData == null || rawData.trim().isEmpty) return null;

        final uri = Uri.tryParse(rawData.trim());
        // Ignore content:// and file:// (.omio files) here
        if (uri == null ||
            !const {'http', 'https', 'ftp', 'ftps'}.contains(uri.scheme)) {
          return null;
        }

        // Clear data so subsequent app resumes don't re-trigger it
        intent.setAction(null)?.release();
        return validateSharedUrl(rawData);
      }

      return null;
    } finally {
      intent.release();
    }
  } finally {
    activity.release();
  }
}
