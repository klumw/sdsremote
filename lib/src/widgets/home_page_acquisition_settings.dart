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
    final gateway = _runtime.configuration.acquisitionSettingsGateway(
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
