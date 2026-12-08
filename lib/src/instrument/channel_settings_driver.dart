/// SCPI driver for the native per-channel settings of the SDS1000X-E.
library;

import 'channel_settings.dart';

/// Queries one SCPI command.
typedef ChannelQuery =
    Future<String> Function(String command, {int maxLen, Duration? timeout});

/// Writes one SCPI command.
typedef ChannelWrite = Future<void> Function(String command);

/// Waits for the instrument to finish an asynchronous operation.
typedef ChannelSettle = Future<void> Function(Duration duration);

/// Gateway used by the channel-settings dialog; replaceable in tests.
abstract class ChannelSettingsGateway {
  Future<ChannelSnapshot> read(int channel);

  Future<ChannelApplyResult> apply(ChannelSettings settings);
}

/// SCPI implementation of [ChannelSettingsGateway].
class ScpiChannelSettingsGateway implements ChannelSettingsGateway {
  ScpiChannelSettingsGateway({
    required ChannelQuery query,
    required ChannelWrite write,
    required int channelCount,
    ChannelSettle? settle,
  }) : _query = query,
       _write = write,
       _channelCount = channelCount,
       _settle = settle ?? _defaultSettle;

  static Future<void> _defaultSettle(Duration duration) =>
      Future<void>.delayed(duration);

  final ChannelQuery _query;
  final ChannelWrite _write;
  final int _channelCount;
  final ChannelSettle _settle;

  @override
  Future<ChannelSnapshot> read(int channel) async {
    if (channel < 1 || channel > _channelCount) {
      throw ArgumentError.value(channel, 'channel', 'Channel out of range');
    }
    final warnings = <String>[];
    final couplingRaw = await _querySafe('C$channel:CPL?', warnings);
    final attenuationRaw = await _querySafe('C$channel:ATTN?', warnings);
    final bandwidthRaw = await _querySafe('BWL?', warnings, maxLen: 1024);
    final invertRaw = await _querySafe('C$channel:INVS?', warnings);
    final unitRaw = await _querySafe('C$channel:UNIT?', warnings);
    final skewRaw = await _querySafe('C$channel:SKEW?', warnings);
    final vdivRaw = await _querySafe('C$channel:VDIV?', warnings);

    final coupling =
        parseCouplingResponse(couplingRaw ?? '') ?? ChannelCoupling.dc;
    if (couplingRaw != null && parseCouplingResponse(couplingRaw) == null) {
      warnings.add('The coupling could not be read; assuming DC.');
    }
    final attenuation = parseAttenuationResponse(attenuationRaw ?? '') ?? 1;
    if (attenuationRaw != null &&
        parseAttenuationResponse(attenuationRaw) == null) {
      warnings.add('The probe attenuation could not be read; assuming 1X.');
    }
    final bandwidth =
        parseBandwidthLimitResponse(bandwidthRaw ?? '', channel) ?? false;
    if (bandwidthRaw != null &&
        parseBandwidthLimitResponse(bandwidthRaw, channel) == null) {
      warnings.add('The bandwidth limit could not be read; assuming Full.');
    }
    final invert = parseInvertResponse(invertRaw ?? '') ?? false;
    if (invertRaw != null && parseInvertResponse(invertRaw) == null) {
      warnings.add('The invert state could not be read; assuming Off.');
    }
    final unit = parseUnitResponse(unitRaw ?? '') ?? ChannelUnit.volts;
    if (unitRaw != null && parseUnitResponse(unitRaw) == null) {
      warnings.add('The channel unit could not be read; assuming V.');
    }
    final skew = parseSkewResponse(skewRaw ?? '') ?? 0;
    if (skewRaw != null && parseSkewResponse(skewRaw) == null) {
      warnings.add('The channel skew could not be read; assuming 0 ns.');
    }
    final vdiv = parseVdivResponse(vdivRaw ?? '') ?? 1;
    if (vdivRaw != null && parseVdivResponse(vdivRaw) == null) {
      warnings.add('The vertical scale could not be read; assuming 1 V/div.');
    }

    return ChannelSnapshot(
      settings: ChannelSettings(
        channel: channel,
        coupling: coupling,
        probeAttenuation: attenuation,
        bandwidthLimit: bandwidth,
        invert: invert,
        unit: unit,
        skewSeconds: skew,
        vdiv: vdiv,
      ),
      warnings: warnings,
    );
  }

  @override
  Future<ChannelApplyResult> apply(ChannelSettings settings) async {
    final validation = validateChannelSettings(settings);
    if (validation != null) {
      return ChannelApplyResult(
        snapshot: await read(settings.channel),
        errors: <String>[validation],
      );
    }

    final warnings = <String>[];
    final errors = <String>[];
    await _drainErrors();

    for (final command in buildChannelCommands(settings)) {
      final written = await _writeSafe(command, errors, warnings);
      if (written) {
        await _settle(_commandSettle(command));
      }
      errors.addAll(await _drainErrors());
    }

    var snapshot = await read(settings.channel);
    warnings.addAll(snapshot.warnings);
    final actual = snapshot.settings;
    if (actual.coupling != settings.coupling) {
      errors.add(
        'The scope did not accept the coupling '
        '(read back ${actual.coupling.label}).',
      );
    }
    if ((actual.probeAttenuation - settings.probeAttenuation).abs() >
        settings.probeAttenuation * 0.01) {
      errors.add(
        'The scope did not accept the probe attenuation '
        '(read back ${actual.probeAttenuation}).',
      );
    }
    if (actual.bandwidthLimit != settings.bandwidthLimit) {
      errors.add(
        'The scope did not accept the bandwidth limit '
        '(read back ${actual.bandwidthLimit ? '20 MHz' : 'Full'}).',
      );
    }
    if (actual.invert != settings.invert) {
      errors.add(
        'The scope did not accept the invert state '
        '(read back ${actual.invert ? 'On' : 'Off'}).',
      );
    }
    if (actual.unit != settings.unit) {
      errors.add(
        'The scope did not accept the channel unit '
        '(read back ${actual.unit.label}).',
      );
    }
    if ((actual.skewSeconds - settings.skewSeconds).abs() > 1e-9) {
      errors.add(
        'The scope did not accept the skew '
        '(read back ${(actual.skewSeconds * 1e9).toStringAsFixed(1)} ns).',
      );
    }
    if ((actual.vdiv - settings.vdiv).abs() > settings.vdiv * 0.01) {
      errors.add(
        'The scope did not accept the vertical scale '
        '(read back ${actual.vdiv} V/div).',
      );
    }

    if (errors.isEmpty) {
      // Read once more so the caller gets the final state after all writes.
      snapshot = await read(settings.channel);
      warnings.addAll(snapshot.warnings);
    }

    return ChannelApplyResult(
      snapshot: snapshot,
      errors: errors,
      warnings: warnings,
    );
  }

  Future<String?> _querySafe(
    String command,
    List<String> warnings, {
    int maxLen = 256,
  }) async {
    try {
      return await _query(command, maxLen: maxLen);
    } on Object catch (error) {
      warnings.add('$command failed: $error');
      return null;
    }
  }

  Future<bool> _writeSafe(
    String command,
    List<String> errors,
    List<String> warnings,
  ) async {
    try {
      await _write(command);
      return true;
    } on Object catch (error) {
      errors.add('$command failed: $error');
      return false;
    }
  }

  Future<List<String>> _drainErrors() async {
    final errors = <String>[];
    for (var attempt = 0; attempt < 6; attempt++) {
      try {
        final raw = (await _query('SYST:ERR?')).trim();
        if (raw.startsWith('0,') || raw.toLowerCase().contains('no error')) {
          break;
        }
        if (raw.isNotEmpty) errors.add(raw);
      } on Object {
        break;
      }
    }
    return errors;
  }

  Duration _commandSettle(String command) {
    if (command.contains(':ATTN')) {
      return const Duration(milliseconds: 600);
    }
    if (command.startsWith('BWL')) {
      return const Duration(milliseconds: 500);
    }
    return const Duration(milliseconds: 300);
  }
}
