/// Shared oscilloscope run-state preflight for AI audio measurements.
library;

import '../core/logger.dart';

/// Puts the oscilloscope into a running, triggerable state before a
/// measurement.
///
/// The trigger source is set to [triggerChannel] when it is a valid analog
/// channel, and a stopped or single-shot acquisition is switched to AUTO.
/// The final mode is read back; a scope that is still in STOP or SINGLE is
/// reported as an error instead of letting the measurement run on a frozen
/// record.
typedef ScopeRunStateProvider = Future<void> Function({int? triggerChannel});

/// A run-state failure that the caller should surface to the user.
class ScopeRunStateException implements Exception {
  const ScopeRunStateException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Ensures that the oscilloscope is running and armed.
Future<void> ensureScopeRunning({
  required Future<String> Function(String command) query,
  required Future<void> Function(String command) write,
  int? triggerChannel,
  String source = 'audio measurement',
}) async {
  try {
    if (triggerChannel != null && triggerChannel >= 1 && triggerChannel <= 4) {
      await write('TRSE EDGE,SR,C$triggerChannel,HT,OFF');
    }

    final before = _modeFromResponse(await query('TRMD?'));
    if (before == 'STOP' || before == 'SINGLE') {
      await write('TRMD AUTO');
    }

    final after = _modeFromResponse(await query('TRMD?'));
    if (after == 'STOP' || after == 'SINGLE') {
      throw ScopeRunStateException(
        'The oscilloscope is still in $after mode after TRMD AUTO. '
        'Start the acquisition and retry the $source.',
      );
    }
    AppLogger().info('Scope run state for $source: $after');
  } on ScopeRunStateException {
    rethrow;
  } on Object catch (error) {
    throw ScopeRunStateException(
      'The oscilloscope run state could not be prepared: $error',
    );
  }
}

String _modeFromResponse(String response) {
  final upper = response.toUpperCase();
  if (upper.contains('STOP')) return 'STOP';
  if (upper.contains('SINGLE')) return 'SINGLE';
  if (upper.contains('AUTO')) return 'AUTO';
  if (upper.contains('NORM')) return 'NORM';
  return response.trim().toUpperCase();
}
