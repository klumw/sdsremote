import 'dart:convert';

const String _xmlStartMarker = '<?xml';
const String _xmlEndMarker = '</nsp_config>';

/// Normalizes a raw `PNSU?` setup response before it is stored or uploaded.
///
/// The SDS1000X-E occasionally returns extra bytes after the closing
/// `</nsp_config>` tag over VXI-11. Uploading such a response unchanged makes
/// the instrument reject the setup and fall back to a default configuration,
/// so the XML is truncated at the root end and the IEEE 488.2 block header is
/// rebuilt with the correct UTF-8 byte length.
///
/// Returns [raw] unchanged when it does not contain both markers, so callers
/// can safely pass legacy or foreign profiles.
String sanitizeProfileData(String raw) {
  final int xmlStart = raw.indexOf(_xmlStartMarker);
  if (xmlStart < 0) return raw;

  final int xmlEnd = raw.indexOf(_xmlEndMarker, xmlStart);
  if (xmlEnd < 0) return raw;

  final int xmlEndExclusive = xmlEnd + _xmlEndMarker.length;
  final String xml = raw.substring(xmlStart, xmlEndExclusive);
  final String trailing = _trailingWhitespace(raw.substring(xmlEndExclusive));
  final int length = utf8.encode(xml).length;
  return 'PNSU #9${length.toString().padLeft(9, '0')}$xml$trailing';
}

/// Returns the leading whitespace of [text] or a single newline.
///
/// Keeping the original newlines preserves the byte layout of clean profiles;
/// a single newline is used when the original text contained junk directly
/// after the root element.
String _trailingWhitespace(String text) {
  final StringBuffer buffer = StringBuffer();
  for (final int codeUnit in text.codeUnits) {
    final bool isWhitespace =
        codeUnit == 0x20 ||
        codeUnit == 0x09 ||
        codeUnit == 0x0a ||
        codeUnit == 0x0d;
    if (!isWhitespace) break;
    buffer.writeCharCode(codeUnit);
  }
  return buffer.length == 0 ? '\n' : buffer.toString();
}
