import 'package:flutter/foundation.dart';

import '../core/logger.dart';

/// One MCP activity entry shown in the settings dialog and written to the log.
class McpActivityEntry {
  const McpActivityEntry({
    required this.timestamp,
    required this.event,
    required this.success,
    this.tokenId,
    this.name,
    this.durationMs,
    this.errorCode,
  });

  final DateTime timestamp;
  final String event;
  final bool success;
  final String? tokenId;
  final String? name;
  final int? durationMs;
  final String? errorCode;

  String summary() {
    final parts = <String>[
      event,
      ?name,
      if (tokenId != null) 'token=$tokenId',
      success ? 'ok' : 'failed',
      ?errorCode,
      if (durationMs != null) '${durationMs}ms',
    ];
    return parts.join(' ');
  }
}

/// Bounded in-memory activity ring buffer for the MCP server.
///
/// Entries never contain authorization headers, tokens or full tool inputs.
class McpActivityLog extends ChangeNotifier {
  McpActivityLog({this.maxEntries = 100});

  final int maxEntries;
  final List<McpActivityEntry> _entries = [];

  List<McpActivityEntry> get entries => List.unmodifiable(_entries);

  void add(McpActivityEntry entry) {
    _entries.insert(0, entry);
    if (_entries.length > maxEntries) {
      _entries.removeRange(maxEntries, _entries.length);
    }
    AppLogger(agentName: 'Mcp', toolName: entry.event).log(entry.summary());
    notifyListeners();
  }

  void log({
    required String event,
    required bool success,
    String? tokenId,
    String? name,
    int? durationMs,
    String? errorCode,
  }) {
    add(
      McpActivityEntry(
        timestamp: DateTime.now(),
        event: event,
        success: success,
        tokenId: tokenId,
        name: name,
        durationMs: durationMs,
        errorCode: errorCode,
      ),
    );
  }

  void clear() {
    _entries.clear();
    notifyListeners();
  }
}
