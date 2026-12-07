/// Maximum heading level at which the knowledgebase splitter starts a new
/// section.
///
/// Headings deeper than this stay inside their parent section, so a `##`
/// section is returned complete with all its `###` subsections.
const int knowledgebaseSectionHeadingLevel = 2;

/// A complete Markdown section.
class MarkdownSection {
  const MarkdownSection({
    this.heading,
    required this.level,
    required this.content,
  });

  /// Heading text without the leading `#` characters.
  ///
  /// Null for content that appears before the first heading.
  final String? heading;

  /// Heading level (1-6), or 0 for content before the first heading.
  final int level;

  /// Full section text, including the heading line.
  final String content;
}

/// Splits [markdown] into complete sections at headings up to
/// [maxHeadingLevel].
///
/// A new section starts at every heading whose level is less than or equal to
/// [maxHeadingLevel]. A section keeps its heading and all following content up
/// to the next such heading, including deeper headings and their text, so it
/// is never cut into fragments. Content before the first heading becomes a
/// preamble section with a level of 0.
///
/// Heading-like lines inside fenced code blocks (``` or ~~~) are treated as
/// regular content. Sections without body text are omitted because they carry
/// no searchable information.
List<MarkdownSection> splitMarkdownIntoSections(
  String markdown, {
  int maxHeadingLevel = knowledgebaseSectionHeadingLevel,
}) {
  final sections = <MarkdownSection>[];
  final sectionLines = <String>[];
  String? heading;
  var level = 0;

  void flush() {
    final content = sectionLines.join('\n').trim();
    sectionLines.clear();
    if (content.isEmpty) return;
    if (heading != null) {
      final firstNewline = content.indexOf('\n');
      final body = firstNewline == -1
          ? ''
          : content.substring(firstNewline + 1);
      if (body.trim().isEmpty) return;
    }
    sections.add(
      MarkdownSection(heading: heading, level: level, content: content),
    );
  }

  var inFence = false;
  String? fenceCharacter;
  var fenceLength = 0;

  for (final rawLine in markdown.split('\n')) {
    final line = rawLine.endsWith('\r')
        ? rawLine.substring(0, rawLine.length - 1)
        : rawLine;

    final fence = _fencePattern.firstMatch(line);
    if (inFence) {
      if (fence != null &&
          fence.group(1)![0] == fenceCharacter &&
          fence.group(1)!.length >= fenceLength) {
        inFence = false;
        fenceCharacter = null;
        fenceLength = 0;
      }
      sectionLines.add(line);
      continue;
    }
    if (fence != null) {
      inFence = true;
      fenceCharacter = fence.group(1)![0];
      fenceLength = fence.group(1)!.length;
      sectionLines.add(line);
      continue;
    }

    final headingMatch = _atxHeadingPattern.firstMatch(line);
    if (headingMatch != null) {
      final headingLevel = headingMatch.group(1)!.length;
      if (headingLevel <= maxHeadingLevel) {
        flush();
        heading = _cleanHeadingText(headingMatch.group(2));
        level = headingLevel;
        sectionLines.add(line);
        continue;
      }
    }
    sectionLines.add(line);
  }

  flush();
  return sections;
}

final RegExp _atxHeadingPattern = RegExp(r'^ {0,3}(#{1,6})(?:[ \t]+(.*))?$');
final RegExp _fencePattern = RegExp(r'^ {0,3}(`{3,}|~{3,})(.*)$');
final RegExp _closingHashesPattern = RegExp(r'[ \t]+#+[ \t]*$');

String _cleanHeadingText(String? text) {
  if (text == null) return '';
  return text.replaceFirst(_closingHashesPattern, '').trim();
}
