part of 'home_page.dart';

// Native channel-settings wiring. Kept in a separate part so the main page
// does not grow another device-specific branch.

extension _HomeChannelSettings on _OsciHomePageState {
  /// Opens the native channel-settings dialog for the connected scope.
  Future<void> _openChannelSettings() async {
    if (!_isOnline) {
      _showErrorSnackBar('Device is offline');
      return;
    }
    final gateway = _runtime.configuration.channelSettingsGateway(
      channelCount: _numChannels,
    );
    if (!mounted) return;
    await showChannelSettingsDialog(
      context,
      gateway: gateway,
      channelCount: _numChannels,
    );
  }
}
