part of 'home_page.dart';

// Native acquisition settings wiring. Kept in a separate part so the main
// page does not grow another device-specific branch.

extension _HomeAcquisitionSettings on _OsciHomePageState {
  /// Opens the native acquisition-settings dialog and refreshes the compact
  /// summary in the Wave Tools panel.
  Future<void> _openAcquisitionSettings() async {
    if (!_isOnline) {
      _showErrorSnackBar('Device is offline');
      return;
    }
    final instrument = await _getInstrument();
    if (instrument == null) {
      _showErrorSnackBar('Device is offline');
      return;
    }
    final gateway = ScpiAcquisitionSettingsGateway(
      query: (command, {int maxLen = 256, Duration? timeout}) =>
          instrument.queryString(command, maxLen: maxLen, timeout: timeout),
      write: (command) => instrument.writeString(command),
      channelCount: _numChannels,
    );
    if (!mounted) return;
    final snapshot = await showAcquisitionSettingsDialog(
      context,
      gateway: gateway,
      fullMemoryTransfer: _acquisitionController.fullMemoryTransfer,
      onFullMemoryTransferChanged: _setFullMemoryTransfer,
    );
    if (!mounted || snapshot == null) return;
    _setState(() {
      _acquisitionSummary = snapshot.summary;
    });
  }
}
