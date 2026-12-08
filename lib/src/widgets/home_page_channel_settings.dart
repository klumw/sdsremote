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
    final instrument = await _getInstrument();
    if (instrument == null) {
      _showErrorSnackBar('Device is offline');
      return;
    }
    final gateway = ScpiChannelSettingsGateway(
      query: (command, {int maxLen = 256, Duration? timeout}) =>
          instrument.queryString(command, maxLen: maxLen, timeout: timeout),
      write: (command) => instrument.writeString(command),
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
