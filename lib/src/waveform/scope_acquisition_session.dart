import '../core/logger.dart';
import '../instrument/dart_vxi11.dart';
import '../instrument/scpi_parser.dart';

/// Saves, freezes and restores a coherent acquisition frame on a Siglent
/// SDS oscilloscope.
///
/// The digital acquisition and the analog waveform acquisition share the same
/// sequence: read the trigger mode, let a running acquisition finish, stop the
/// scope so the transferred frame is stable, and restore the original mode
/// afterwards. Keeping this in one class prevents the two paths from drifting.
class ScopeAcquisitionSession {
  ScopeAcquisitionSession(this.instr);

  final Vxi11Instrument instr;

  String? _originalTriggerMode;
  bool _triggerStateChanged = false;
  bool _freshFrameRequired = false;

  String? get originalTriggerMode => _originalTriggerMode;

  /// Whether the session stopped or re-armed the scope.
  bool get triggerStateChanged => _triggerStateChanged;

  /// Whether a new frame had to complete before it could be frozen.
  bool get freshFrameRequired => _freshFrameRequired;

  /// Reads and remembers the current trigger mode (`TRMD?`).
  ///
  /// The instrument may echo the command, e.g. `TRMD AUTO`, so only the value
  /// after the last space is kept. Failures are logged and tolerated.
  Future<void> captureTriggerMode() async {
    try {
      final rawResponse = (await instr.queryString('TRMD?')).trim();
      final lastSpace = rawResponse.lastIndexOf(' ');
      _originalTriggerMode = lastSpace >= 0
          ? rawResponse.substring(lastSpace + 1).trim()
          : rawResponse;
    } catch (e) {
      AppLogger().error('Failed to query trigger mode: $e');
    }
  }

  /// Freezes a complete frame, arming one acquisition when necessary.
  ///
  /// Returns whether the armed acquisition completed. When the trigger never
  /// fires (wrong level, missing signal), the scope is resumed in its original
  /// continuous mode so a complete frame exists before it is frozen.
  Future<bool> prepareFrozenFrame({required double timebase}) async {
    _freshFrameRequired = await _needsFreshFrame();
    final bool completed = _freshFrameRequired
        ? await _armAndWaitForComplete(timebase: timebase)
        : true;
    var changed = _freshFrameRequired;
    if (_freshFrameRequired && !completed) {
      // The single shot is still waiting for a trigger with an empty frame
      // buffer. Resume the original mode before freezing so the scope
      // produces a complete frame again.
      await _resumeAfterStalledArm();
    }

    // Freeze the display so the transferred frame stays stable. When the
    // single acquisition above already stopped the scope this is a no-op.
    final mode = _originalTriggerMode;
    if (mode != null && mode.isNotEmpty && mode != 'STOP') {
      try {
        await instr.writeString('TRMD STOP');
        changed = true;
      } catch (e) {
        AppLogger().error('Failed to stop trigger: $e');
      }
    }
    _triggerStateChanged = changed;
    return completed;
  }

  /// Freezes the current frame without arming a new acquisition.
  ///
  /// The analog-only two-channel path uses this instead of
  /// [prepareFrozenFrame]: `ARM` starts a new single acquisition on the
  /// SDS1202X-E, reports `SAST Ready` instead of `Stop`, and then `TRMD STOP`
  /// freezes an empty memory. Stopping the running acquisition keeps the
  /// current frame and leaves the waveform data readable.
  Future<bool> freezeCurrentFrame() async {
    _freshFrameRequired = false;
    final mode = _originalTriggerMode;
    var changed = false;
    // Stop unless the scope is already frozen. An unreadable mode also stops
    // the scope; restoreTriggerMode then resumes AUTO because the state
    // changed.
    if (mode != 'STOP') {
      try {
        await instr.writeString('TRMD STOP');
        changed = true;
        // Give the firmware a moment to finish the current frame and freeze
        // it before the waveform memory is read.
        await Future<void>.delayed(const Duration(milliseconds: 120));
      } catch (e) {
        AppLogger().error('Failed to stop trigger: $e');
      }
    }
    _triggerStateChanged = changed;
    return true;
  }

  /// Restores the trigger mode saved by [captureTriggerMode].
  ///
  /// When the original mode could not be read but the session changed the run
  /// state, continuous acquisition is resumed with `AUTO`. A user-frozen
  /// `STOP` or `SINGLE` frame is never overwritten.
  Future<void> restoreTriggerMode() async {
    String? restore;
    if (_originalTriggerMode != null && _originalTriggerMode!.isNotEmpty) {
      restore = _originalTriggerMode;
    } else if (_triggerStateChanged) {
      restore = 'AUTO';
      AppLogger().warning(
        'Trigger mode could not be read; resuming continuous acquisition '
        'with AUTO after the acquisition stopped the scope.',
      );
    }
    if (restore != null && restore != 'STOP') {
      try {
        await instr.writeString('TRMD $restore');
      } catch (e) {
        AppLogger().error('Failed to restore trigger mode: $e');
      }
    }
  }

  /// Sends [cmd], reads a status response, and parses it via
  /// [ScpiParser.parseStatus].
  Future<bool> queryStatus(String cmd) async {
    String response;
    try {
      response = await instr.queryString(cmd);
    } catch (e) {
      throw StateError('$cmd query failed: $e');
    }
    return ScpiParser.parseStatus(response);
  }

  /// Sends [cmd] and returns the parsed ON/OFF state, or `null` when the
  /// response is unparseable.
  Future<bool?> queryOptionalStatus(String cmd) async {
    try {
      final response = await instr.queryString(cmd);
      return ScpiParser.tryParseStatus(response);
    } catch (_) {
      return null;
    }
  }

  /// Sends [cmd], reads a string response, and parses it via
  /// [ScpiParser.parseValue].
  Future<double> queryValue(String cmd) async {
    String response;
    try {
      response = await instr.queryString(cmd);
    } catch (e) {
      throw StateError('$cmd query failed: $e');
    }
    try {
      return ScpiParser.parseValue(response);
    } catch (e) {
      throw StateError('$cmd parse failed: $e');
    }
  }

  /// Reads the `WFSU` sparsing factor that the instrument actually uses.
  ///
  /// The firmware may reject or clamp the requested factor, so the value from
  /// `WFSU?` is authoritative. `SP,0` and `SP,1` both mean "every sample".
  Future<int> querySparsing({required int fallback}) async {
    try {
      final response = (await instr.queryString('WFSU?')).trim();
      final match = RegExp(r'SP,(\d+)').firstMatch(response);
      final value = match == null ? null : int.tryParse(match.group(1)!);
      if (value == null || value <= 1) return fallback <= 1 ? 1 : fallback;
      return value;
    } catch (_) {
      return fallback <= 1 ? 1 : fallback;
    }
  }

  /// Returns a normalized `WFSU` command for the current transfer setup.
  ///
  /// Returns `null` when the setup cannot be read, so the caller can skip the
  /// restore step instead of writing an invalid command.
  Future<String?> saveTransferSetup() async {
    try {
      final response = (await instr.queryString('WFSU?')).trim();
      final match = RegExp(
        r'SP\s*,\s*(\d+)\s*,\s*NP\s*,\s*(\d+)\s*,\s*FP\s*,\s*(\d+)',
      ).firstMatch(response);
      if (match == null) return null;
      return 'WFSU SP,${match.group(1)},NP,${match.group(2)},FP,${match.group(3)}';
    } catch (_) {
      return null;
    }
  }

  /// Restores a transfer setup returned by [saveTransferSetup].
  Future<void> restoreTransferSetup(String? saved) async {
    if (saved == null || saved.isEmpty) return;
    try {
      // The firmware accepts WFSU but queues a spurious -108; the transport
      // helper drains it so the message does not pile up in the error queue.
      await instr.writeWaveformTransferSetup(saved);
    } catch (e) {
      AppLogger().warning('Failed to restore waveform transfer setup: $e');
    }
  }

  /// Number of acquisition samples per transferred point required to fit the
  /// complete record into [transferPoints].
  static int sparsingFactorFor(int desiredPoints, int transferPoints) {
    if (transferPoints <= 0 || desiredPoints <= transferPoints) return 1;
    return (desiredPoints / transferPoints).ceil();
  }

  /// Arms one single acquisition and waits until the scope has stopped.
  ///
  /// Used by acquisitions that need to retry after an empty transfer.
  Future<bool> armAndWaitForComplete({required double timebase}) =>
      _armAndWaitForComplete(timebase: timebase);

  /// Reads the acquisition status via `SAST?`.
  Future<String?> _queryAcquisitionStatus() async {
    try {
      final raw = (await instr.queryString('SAST?')).trim();
      if (raw.isEmpty) return null;
      final lastSpace = raw.lastIndexOf(' ');
      final value = lastSpace >= 0 ? raw.substring(lastSpace + 1) : raw;
      final status = value.trim().toLowerCase();
      if (status.isEmpty ||
          status.startsWith('-') ||
          status.contains('error') ||
          status.contains('undefined')) {
        return null;
      }
      return status;
    } catch (_) {
      return null;
    }
  }

  /// Whether the scope must complete a fresh acquisition before it is frozen.
  ///
  /// Only an actively triggered sweep (`SAST?` reports `Trig'd`) can complete
  /// a single-shot `ARM` and stop on its own, so only that state is frozen
  /// after a fresh frame. A free-running `Auto` scope has no trigger event,
  /// and `Ready`/`Arm` means the acquisition is waiting for one; `ARM` would
  /// stay armed, time out, and `TRMD STOP` would freeze an empty memory and
  /// wipe the displayed trace. Those states are stopped directly to keep the
  /// last completed frame.
  Future<bool> _needsFreshFrame() async {
    final status = await _queryAcquisitionStatus();
    if (status == null) return false;
    return status.contains('trig');
  }

  /// Arms one single acquisition and waits until the scope has stopped.
  Future<bool> _armAndWaitForComplete({required double timebase}) async {
    try {
      await instr.writeString('ARM');
    } catch (e) {
      AppLogger().warning('Failed to arm a single acquisition: $e');
      return false;
    }
    final double sweepSeconds = (timebase * 14).abs();
    final int timeoutMs = ((sweepSeconds + 3) * 1000)
        .round()
        .clamp(2000, 30000)
        .toInt();
    final deadline = DateTime.now().add(Duration(milliseconds: timeoutMs));
    while (DateTime.now().isBefore(deadline)) {
      final status = await _queryAcquisitionStatus();
      if (status != null && status.contains('stop')) return true;
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }
    AppLogger().warning(
      'The single acquisition did not complete within '
      '${(timeoutMs / 1000).round()} s (TDIV=$timebase); resuming the '
      'original trigger mode instead of freezing the empty memory.',
    );
    return false;
  }

  /// Leaves a single-shot `ARM` that never triggered and waits for a frame.
  ///
  /// `ARM` clears the displayed frame buffer and waits for a trigger event.
  /// When none arrives (`SAST?` stays `Ready`/`Arm`), the buffer remains
  /// empty. Resuming the original continuous trigger mode lets the scope
  /// produce a complete frame again so the following `TRMD STOP` freezes
  /// valid data instead of an empty memory.
  Future<void> _resumeAfterStalledArm() async {
    final mode = _originalTriggerMode?.toUpperCase();
    final resumeMode =
        mode == null || mode.isEmpty || mode == 'STOP' || mode == 'SINGLE'
        ? 'AUTO'
        : _originalTriggerMode!;
    try {
      await instr.writeString('TRMD $resumeMode');
    } catch (e) {
      AppLogger().error(
        'Failed to resume trigger mode after the ARM timeout: $e',
      );
      return;
    }
    final deadline = DateTime.now().add(const Duration(seconds: 2));
    while (DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 60));
      final status = await _queryAcquisitionStatus();
      if (status != null &&
          (status.contains('auto') || status.contains('trig'))) {
        return;
      }
    }
    AppLogger().warning(
      'The scope did not resume continuous acquisition after the ARM '
      'timeout (TRMD $resumeMode); the frozen frame may be empty.',
    );
  }
}
