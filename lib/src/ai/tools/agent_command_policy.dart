/// SCPI blocklist for commands sent by AI agents.
///
/// The guard is used by the agent VXI-11 tool only. The macro recorder and
/// player and the Control Panel's direct button and knob handlers do not use
/// this policy and remain unchanged.
library;

import '../../devices/device_profile_models.dart';

/// Commands that AI agents must not send to the oscilloscope.
///
/// Classification uses the command id resolved by the active device profile
/// when available. The raw header is the fallback for calls without a loaded
/// profile. Conditional commands are fail-closed: an unparsable or unexpected
/// state blocks the command.
class AgentCommandPolicy {
  const AgentCommandPolicy();

  /// Returns a rejection when [command] is blocked, or null when it may be
  /// sent.
  ///
  /// [resolvedCommandId] is the command id from the profile validator. It is
  /// authoritative because it is independent of header aliases and short or
  /// long SCPI forms.
  DeviceCommandException? evaluate({
    required String command,
    required bool isQuery,
    String? resolvedCommandId,
  }) {
    final trimmed = command.trim();
    if (trimmed.isEmpty) return null;

    if (_containsCommandSeparator(trimmed)) {
      return _reject(
        trimmed,
        'Command chaining and line breaks are not allowed for agent commands.',
      );
    }

    final headerToken = _headerToken(trimmed);
    final headerLooksLikeQuery = headerToken.contains('?');
    if (isQuery != headerLooksLikeQuery) {
      return _reject(
        trimmed,
        'The query flag and the command header do not match.',
      );
    }

    if (headerToken.toUpperCase().startsWith(r'$$SY_FP')) {
      return _evaluateFrontPanelCommand(trimmed);
    }

    if (resolvedCommandId != null) {
      return _evaluateResolved(resolvedCommandId, trimmed, isQuery);
    }
    return _evaluateRawHeader(trimmed, isQuery);
  }

  DeviceCommandException? _evaluateResolved(
    String commandId,
    String command,
    bool isQuery,
  ) {
    switch (commandId) {
      case 'cal':
        return _reject(
          command,
          'Self-calibration (*CAL?) is blocked for agent commands.',
        );
      case 'rst':
        return _reject(
          command,
          'Resetting the oscilloscope (*RST) is blocked for agent commands.',
        );
      case 'sav':
      case 'rcl':
        return _reject(
          command,
          'Saving or recalling a panel setup (*SAV/*RCL) is blocked for '
          'agent commands.',
        );
      case 'stpn':
      case 'rcpn':
        return _reject(
          command,
          'Storing or recalling a setup file (STPN/RCPN) is blocked for '
          'agent commands.',
        );
      case 'conet':
        return isQuery
            ? null
            : _reject(
                command,
                'Changing the instrument IP address (CONET) is blocked for '
                'agent commands.',
              );
      case 'emod':
        return isQuery
            ? null
            : _reject(
                command,
                'Education mode (EMOD) is blocked for agent commands.',
              );
      case 'pnsu':
        return isQuery
            ? null
            : _reject(
                command,
                'Restoring a panel setup (PNSU) is blocked for agent commands.',
              );
      case 'outp':
        if (isQuery) return null;
        if (_parseOnOff(_firstArgument(command)) != _OnOff.off) {
          return _reject(
            command,
            'Enabling the waveform generator output (OUTP ... ON) is blocked '
            'for agent commands.',
          );
        }
        return null;
      case 'voltprt':
        if (isQuery) return null;
        if (_parseOnOff(_firstArgument(command)) != _OnOff.on) {
          return _reject(
            command,
            'Disabling the over-voltage protection (VOLTPRT OFF) is blocked '
            'for agent commands.',
          );
        }
        return null;
      case 'sync':
        if (isQuery) return null;
        if (_parseOnOff(_firstArgument(command)) != _OnOff.off) {
          return _reject(
            command,
            'Enabling the waveform generator sync output (SYNC ON) is blocked '
            'for agent commands.',
          );
        }
        return null;
      case 'chdr':
        if (isQuery) return null;
        final mode = _parseHeaderMode(_firstArgument(command));
        if (mode != _HeaderMode.short && mode != _HeaderMode.long) {
          return _reject(
            command,
            'Turning off the response headers (CHDR OFF) is blocked for '
            'agent commands.',
          );
        }
        return null;
    }
    return null;
  }

  DeviceCommandException? _evaluateRawHeader(String command, bool isQuery) {
    final segments = _headerSegments(command);
    if (segments.isEmpty) return null;

    final first = segments.first;

    if (first.startsWith('*RST')) {
      return _reject(
        command,
        'Resetting the oscilloscope (*RST) is blocked for agent commands.',
      );
    }
    if (first.startsWith('*CAL')) {
      return _reject(
        command,
        'Self-calibration (*CAL?) is blocked for agent commands.',
      );
    }
    if (first.startsWith('*SAV') || first.startsWith('*RCL')) {
      return _reject(
        command,
        'Saving or recalling a panel setup (*SAV/*RCL) is blocked for '
        'agent commands.',
      );
    }

    if (segments.any((segment) => segment == 'CONET')) {
      return isQuery
          ? null
          : _reject(
              command,
              'Changing the instrument IP address (CONET) is blocked for '
              'agent commands.',
            );
    }
    if (segments.any((segment) => segment == 'STPN' || segment == 'RCPN')) {
      return _reject(
        command,
        'Storing or recalling a setup file (STPN/RCPN) is blocked for '
        'agent commands.',
      );
    }
    if (segments.any((segment) => segment == 'PNSU')) {
      return isQuery
          ? null
          : _reject(
              command,
              'Restoring a panel setup (PNSU) is blocked for agent commands.',
            );
    }
    if (segments.any((segment) => segment == 'EMOD')) {
      return isQuery
          ? null
          : _reject(
              command,
              'Education mode (EMOD) is blocked for agent commands.',
            );
    }
    if (segments.any((segment) => segment == 'CHDR')) {
      if (isQuery) return null;
      final mode = _parseHeaderMode(_firstArgument(command));
      if (mode != _HeaderMode.short && mode != _HeaderMode.long) {
        return _reject(
          command,
          'Turning off the response headers (CHDR OFF) is blocked for '
          'agent commands.',
        );
      }
    }
    if (_isOutp(segments)) {
      if (isQuery) return null;
      if (_parseOnOff(_firstArgument(command)) != _OnOff.off) {
        return _reject(
          command,
          'Enabling the waveform generator output (OUTP ... ON) is blocked '
          'for agent commands.',
        );
      }
    }
    if (segments.any((segment) => segment == 'VOLTPRT')) {
      if (isQuery) return null;
      if (_parseOnOff(_firstArgument(command)) != _OnOff.on) {
        return _reject(
          command,
          'Disabling the over-voltage protection (VOLTPRT OFF) is blocked '
          'for agent commands.',
        );
      }
    }
    if (segments.any((segment) => segment == 'SYNC')) {
      if (isQuery) return null;
      if (_parseOnOff(_firstArgument(command)) != _OnOff.off) {
        return _reject(
          command,
          'Enabling the waveform generator sync output (SYNC ON) is blocked '
          'for agent commands.',
        );
      }
    }
    return null;
  }

  DeviceCommandException? _evaluateFrontPanelCommand(String command) {
    final code = int.tryParse(_firstArgument(command) ?? '');
    if (code == null) {
      return _reject(
        command,
        'The front-panel simulation command does not name a valid control.',
      );
    }
    final control = _blockedFrontPanelControls[code];
    if (control != null) {
      return _reject(
        command,
        'The $control control is blocked for agent commands. Use the '
        'Control Panel directly.',
      );
    }
    return null;
  }

  bool _containsCommandSeparator(String command) =>
      command.contains(';') ||
      command.contains('\n') ||
      command.contains('\r') ||
      command.contains('\u0000');

  bool _isOutp(List<String> segments) =>
      segments.first.startsWith('OUTP') || segments.last == 'OUTP';

  String _headerToken(String command) => command.split(RegExp(r'\s+')).first;

  List<String> _headerSegments(String command) {
    var header = _headerToken(command).toUpperCase();
    if (header.endsWith('?')) {
      header = header.substring(0, header.length - 1);
    }
    return header
        .split(':')
        .map((segment) => _segmentAliases[segment] ?? segment)
        .toList(growable: false);
  }

  String? _firstArgument(String command) {
    final parts = command.trim().split(RegExp(r'\s+'));
    if (parts.length < 2) return null;
    final argument = parts.sublist(1).join(' ').trim();
    if (argument.isEmpty) return null;
    final first = argument.split(',').first.trim();
    return first.isEmpty ? null : first;
  }

  _OnOff _parseOnOff(String? token) {
    switch (token?.toUpperCase()) {
      case 'ON':
      case '1':
        return _OnOff.on;
      case 'OFF':
      case '0':
        return _OnOff.off;
    }
    return _OnOff.unknown;
  }

  _HeaderMode _parseHeaderMode(String? token) {
    switch (token?.toUpperCase()) {
      case 'SHORT':
        return _HeaderMode.short;
      case 'LONG':
        return _HeaderMode.long;
      case 'OFF':
        return _HeaderMode.off;
    }
    return _HeaderMode.unknown;
  }

  DeviceCommandException _reject(String command, String message) {
    return DeviceCommandException(
      DeviceErrorCode.agentSafetyBlocked,
      message,
      requestedValue: command,
      details: const {'blocked_by': 'agent_command_policy'},
    );
  }
}

/// Destructive front-panel controls that agents must not operate.
///
/// The codes follow the Control Panel's button and knob table. Menus,
/// softkeys, measurement keys, display keys and non-destructive knobs remain
/// available to agents.
const Map<int, String> _blockedFrontPanelControls = {
  11: 'Auto Setup',
  12: 'Run/Stop',
  13: 'Default',
  17: 'Trigger Auto',
  19: 'Trigger Normal',
  20: 'Trigger Single',
  35: 'CH1 voltage knob',
  36: 'CH2 voltage knob',
  37: 'CH3 voltage knob',
  38: 'CH4 voltage knob',
  39: 'CH1 on/off key',
  40: 'CH2 on/off key',
  41: 'CH3 on/off key',
  42: 'CH4 on/off key',
  43: 'CH1 position knob',
  44: 'CH2 position knob',
  45: 'CH3 position knob',
  46: 'CH4 position knob',
};

const Map<String, String> _segmentAliases = {
  'COMM_NET': 'CONET',
  'STORE_PANEL': 'STPN',
  'RECALL_PANEL': 'RCPN',
  'PANEL_SETUP': 'PNSU',
  'EDUMODE': 'EMOD',
  'COMM_HEADER': 'CHDR',
  'OUTPUT': 'OUTP',
};

enum _OnOff { on, off, unknown }

enum _HeaderMode { short, long, off, unknown }
