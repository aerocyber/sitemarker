sealed class ShareIntentResult {
  const ShareIntentResult();
}

final class SharedUrl extends ShareIntentResult {
  final Uri uri;
  const SharedUrl(this.uri);
}

final class InvalidSharePayload extends ShareIntentResult {
  final String rawText;
  const InvalidSharePayload(this.rawText);
}

ShareIntentResult validateSharedUrl(String raw) {
  final trimmed = raw.trim();

  // Reject anything containing whitespace (e.g., "Title https://example.com")
  if (trimmed.isEmpty || RegExp(r'\s').hasMatch(trimmed)) {
    return InvalidSharePayload(trimmed);
  }

  final uri = Uri.tryParse(trimmed);
  final isValidHttpUrl =
      uri != null &&
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      uri.host.isNotEmpty;

  return isValidHttpUrl ? SharedUrl(uri) : InvalidSharePayload(trimmed);
}
