String normalizePartNumber(String partNumber) {
  final normalized = partNumber
      .trim()
      .toUpperCase()
      .replaceAll(RegExp(r'[^A-Z0-9]'), '');
  if (normalized.isEmpty) {
    throw const FormatException('Part number must contain a letter or digit.');
  }
  return normalized;
}
