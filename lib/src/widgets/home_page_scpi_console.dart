part of 'home_page.dart';

// Expert SCPI console wiring. The dialog only sends commands entered by the
// user; no AI tool or automatic path calls it.

extension _HomeScpiConsole on _OsciHomePageState {
  Future<void> _openScpiConsole() async {
    if (!_isOnline) {
      _showErrorSnackBar('Device is offline');
      return;
    }
    final instrument = await _getInstrument();
    if (instrument == null) {
      _showErrorSnackBar('Device is offline');
      return;
    }
    if (!mounted) return;
    await showScpiConsoleDialog(
      context,
      transport: ScpiConsoleTransport(
        query: (command) => instrument.queryString(
          command,
          maxLen: 65536,
          timeout: const Duration(seconds: 5),
        ),
        write: (command) => instrument.writeString(command),
      ),
    );
  }
}
