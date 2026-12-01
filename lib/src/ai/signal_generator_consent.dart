/// Consent handling for signal-generator changes made by chat assistants.
///
/// The assistant asks through the chat's response panel whether its permission
/// to control the signal generator applies to one command or to the entire
/// chat session. The shared [ChatChoicePromptController] remembers the
/// session-wide answer under [signalGeneratorConsentChoiceId], so later
/// generator changes return immediately without showing the panel again.
library;

import 'chat_choice.dart';
import 'tools/chat_choice_tool.dart';
import 'tools/signal_generator_tool.dart';

/// Identifier of the signal-generator consent question.
const String signalGeneratorConsentChoiceId = 'signal_generator_permission';

/// Option value: allow this one generator change only.
const String signalGeneratorConsentCommandValue = 'command';

/// Option value: allow generator control for the rest of the chat session.
const String signalGeneratorConsentSessionValue = 'session';

/// Option value: refuse the proposed generator change.
const String signalGeneratorConsentDenyValue = 'deny';

/// Marks an approved plan execution.
///
/// A plan approval already authorizes the setup changes listed in the plan, so
/// generator writes during plan execution do not ask for consent again.
class SignalGeneratorConsentBypass {
  /// Whether the current generator write runs inside an approved plan.
  bool active = false;
}

/// Asks the user before the assistant changes signal-generator values.
///
/// The question is rendered by the owning chat panel through its
/// [ChatChoicePromptController]. The options are "Only this command",
/// "Entire session" (remembered for the chat session) and "Do not change".
class SignalGeneratorConsentGate {
  SignalGeneratorConsentGate({
    required ChatChoiceProvider requestChoice,
    SignalGeneratorConsentBypass? bypass,
  }) : _requestChoice = requestChoice,
       _bypass = bypass;

  final ChatChoiceProvider _requestChoice;
  final SignalGeneratorConsentBypass? _bypass;

  /// Whether the user grants the change, or an approved plan bypasses it.
  Future<bool> ensureGranted(String changeSummary) async {
    if (_bypass?.active == true) return true;
    final result = await _requestChoice(
      ChatChoiceRequest(
        id: signalGeneratorConsentChoiceId,
        question:
            'Allow the assistant to control the signal generator?\n\n'
            '$changeSummary',
        options: const <ChatChoiceOption>[
          ChatChoiceOption(
            value: signalGeneratorConsentCommandValue,
            label: 'Only this command',
          ),
          ChatChoiceOption(
            value: signalGeneratorConsentSessionValue,
            label: 'Entire session',
            description: 'Do not ask again for this chat session.',
            rememberForSession: true,
          ),
          ChatChoiceOption(
            value: signalGeneratorConsentDenyValue,
            label: 'Do not change',
          ),
        ],
      ),
    );
    if (result.cancelled) return false;
    return result.value != null &&
        result.value != signalGeneratorConsentDenyValue;
  }

  /// Wraps [apply] so every generator setting change asks for consent first.
  SignalGeneratorApplyProvider wrapApply(SignalGeneratorApplyProvider apply) {
    return (settings) async {
      if (!await ensureGranted(describeSignalGeneratorSettings(settings))) {
        return consentDeniedResult();
      }
      return apply(settings);
    };
  }

  /// Wraps [control] so every generator action asks for consent first.
  SignalGeneratorActionProvider wrapControl(
    SignalGeneratorActionProvider control,
  ) {
    return (operation) async {
      if (!await ensureGranted(describeSignalGeneratorAction(operation))) {
        return consentDeniedResult();
      }
      return control(operation);
    };
  }
}

/// Tool result returned when the user does not grant generator control.
Map<String, dynamic> consentDeniedResult() => <String, dynamic>{
  'consent_denied': true,
  'error':
      'The user did not grant signal generator control. The change was not '
      'applied.',
};

/// Human-readable summary of a requested generator settings change.
String describeSignalGeneratorSettings(SignalGeneratorSettings settings) {
  final parts = <String>[];
  final frequency = settings.frequencyHz;
  if (frequency != null) {
    parts.add('frequency ${_formatFrequency(frequency)}');
  }
  final amplitude = settings.amplitudeVpp;
  if (amplitude != null) parts.add('amplitude ${_formatVpp(amplitude)}');
  final offset = settings.offsetV;
  if (offset != null) parts.add('offset ${_formatVoltage(offset)}');
  final waveform = settings.waveform;
  if (waveform != null) parts.add('waveform ${waveform.displayName}');
  final duty = settings.dutyPercent;
  if (duty != null) parts.add('duty ${_formatNumber(duty)} %');
  final phase = settings.phaseDeg;
  if (phase != null) parts.add('phase ${_formatNumber(phase)}°');
  final output = settings.output;
  if (output != null) parts.add('output ${output ? 'on' : 'off'}');
  final changes = parts.isEmpty ? 'no setting change' : parts.join(', ');
  return 'CH${settings.channel}: $changes';
}

/// Human-readable summary of a generator action.
String describeSignalGeneratorAction(String operation) {
  switch (operation) {
    case 'reset_safe_state':
      return 'Reset both channels to sine, 1 kHz, 1 Vpp, 0 V offset and '
          'switch both outputs off';
    case 'stop_action':
      return 'Stop a running modulation or sweep';
    default:
      return 'Signal generator action: $operation';
  }
}

String _formatFrequency(double hz) {
  if (!hz.isFinite) return 'invalid frequency';
  if (hz >= 1e6) return '${_formatNumber(hz / 1e6)} MHz';
  if (hz >= 1e3) return '${_formatNumber(hz / 1e3)} kHz';
  return '${_formatNumber(hz)} Hz';
}

String _formatVpp(double vpp) {
  if (!vpp.isFinite) return 'invalid amplitude';
  if (vpp != 0 && vpp.abs() < 1) {
    return '${_formatNumber(vpp * 1000)} mVpp';
  }
  return '${_formatNumber(vpp)} Vpp';
}

String _formatVoltage(double volts) {
  if (!volts.isFinite) return 'invalid voltage';
  if (volts != 0 && volts.abs() < 1) {
    return '${_formatNumber(volts * 1000)} mV';
  }
  return '${_formatNumber(volts)} V';
}

String _formatNumber(double value) {
  var text = value.toStringAsFixed(3);
  if (text.contains('.')) {
    text = text.replaceFirst(RegExp(r'0+$'), '');
    text = text.replaceFirst(RegExp(r'\.$'), '');
  }
  return text;
}
