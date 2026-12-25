class ParsedShare {
  final String url;
  final String title;

  const ParsedShare({required this.url, required this.title});
}

ParsedShare parseSharedText(String rawText, {String? subject}) {
  final urlRegex = RegExp(r'https?://[^\s]+', caseSensitive: false);
  final match = urlRegex.firstMatch(rawText);

  final url = match?.group(0) ?? rawText.trim();

  // Prefer explicit EXTRA_SUBJECT; otherwise use whatever text wasn't the URL
  String title = subject?.trim() ?? '';
  if (title.isEmpty && match != null) {
    title = rawText.replaceFirst(url, '').trim();
  }

  return ParsedShare(url: url, title: title);
}
