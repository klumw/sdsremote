/// Where the screenshot hotkey delivers the captured image.
library;

/// Delivery target of a screenshot taken with the configured hotkey.
enum ScreenshotDestination {
  /// Writes a numbered PNG file under `screenshots/<panel>/`.
  file(id: 'file', label: 'Save to file'),

  /// Copies the image to the operating-system clipboard.
  clipboard(id: 'clipboard', label: 'Copy to clipboard');

  const ScreenshotDestination({required this.id, required this.label});

  final String id;
  final String label;

  /// Save-to-file is the default so a hotkey press never overwrites earlier
  /// captures.
  static const ScreenshotDestination defaultDestination =
      ScreenshotDestination.file;

  static ScreenshotDestination fromPreference(String? value) {
    final normalized = value?.trim().toLowerCase();
    for (final destination in values) {
      if (destination.id == normalized) return destination;
    }
    return defaultDestination;
  }
}
