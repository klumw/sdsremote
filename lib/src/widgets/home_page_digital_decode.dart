part of 'home_page.dart';

// Protocol search and decode-export wiring for the digital view.

extension _HomeDigitalDecode on _OsciHomePageState {
  /// Recomputes the search hits from the currently displayed decode.
  ///
  /// Called after a decode refresh or a search edit; callers own the
  /// surrounding `_setState`.
  void _refreshDigitalDecodeSearch() {
    final decode = _digitalController.activeProtocolDecode;
    final query = _digitalDecodeSearchQuery.trim();
    final search = decode == null || query.isEmpty
        ? null
        : searchDecodedItems(decode, query);
    _digitalDecodeSearch = search;
    _digitalDecodeHighlightIndices = search?.indices.toSet() ?? const <int>{};
  }

  /// Applies a new search query to the decode strip.
  void _onDigitalDecodeSearchChanged(String query) {
    _digitalDecodeSearchQuery = query;
    _refreshDigitalDecodeSearch();
    _setState(() {});
  }

  /// Writes the current decode, or the current search hits, as a file.
  Future<void> _exportDigitalDecode(DecodeExportFormat format) async {
    final decode = _digitalController.activeProtocolDecode;
    if (decode == null || decode.items.isEmpty) {
      _showInfoSnackBar('No decoded data to export.');
      return;
    }
    final query = _digitalDecodeSearchQuery.trim();
    final search = query.isEmpty ? null : _digitalDecodeSearch;
    if (search != null && search.isEmpty) {
      _showInfoSnackBar('No decoded elements match "$query".');
      return;
    }
    final indices = search?.indices;
    final text = switch (format) {
      DecodeExportFormat.csv => buildDecodeCsv(decode, itemIndices: indices),
      DecodeExportFormat.hexDump => buildDecodeHexDump(
        decode,
        itemIndices: indices,
      ),
      DecodeExportFormat.stateTable => buildDecodeStateTable(
        decode,
        itemIndices: indices,
      ),
    };
    try {
      final directory = await AppPaths.getOrCreateDigitalExportsDir();
      final base = _digitalDecodeExportBaseName(decode, format, search != null);
      final file = await AppPaths.getUniqueFilePath(
        directory,
        base,
        format.extension,
      );
      await file.writeAsString(text);
      if (!mounted) return;
      final count = search?.count ?? decode.items.length;
      _showInfoSnackBar(
        'Exported $count decoded element${count == 1 ? '' : 's'} to '
        '${file.uri.pathSegments.last}.',
      );
    } catch (error) {
      if (!mounted) return;
      _showErrorSnackBar('Decode export failed: $error');
    }
  }

  String _digitalDecodeExportBaseName(
    ProtocolDecodeResult decode,
    DecodeExportFormat format,
    bool searchOnly,
  ) {
    final now = DateTime.now();
    String two(int value) => value.toString().padLeft(2, '0');
    final stamp =
        '${now.year}${two(now.month)}${two(now.day)}_'
        '${two(now.hour)}${two(now.minute)}${two(now.second)}';
    final suffix = switch (format) {
      DecodeExportFormat.csv => 'csv',
      DecodeExportFormat.hexDump => 'hex',
      DecodeExportFormat.stateTable => 'state',
    };
    return 'decode_${decode.assignment.protocol.name}_$suffix'
        '${searchOnly ? '_matches' : ''}_$stamp';
  }
}
