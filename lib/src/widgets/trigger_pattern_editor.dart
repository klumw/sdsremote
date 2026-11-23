/// Pattern trigger editor of the trigger setup panel.
///
/// All twenty channels are always shown: the four analog inputs and the
/// sixteen digital ones. Digital states are written in full on every apply
/// because the instrument does not report them back, so the app keeps the last
/// values and shows the labels assigned in the digital panel.
library;

import 'package:flutter/material.dart';

import '../trigger/trigger_models.dart';
import 'trigger_controls.dart';

/// Edits the pattern states and logic condition.
class TriggerPatternEditor extends StatelessWidget {
  const TriggerPatternEditor({
    super.key,
    required this.config,
    required this.onChanged,
    this.channelLabels = const <String?>[],
  });

  final TriggerConfig config;
  final ValueChanged<TriggerConfig> onChanged;

  /// User labels of D0–D15, as shown in the digital panel.
  final List<String?> channelLabels;

  /// Wider label column for the digital rows, which carry an optional label.
  static const double digitalLabelWidth = 130;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final channel in PatternChannel.analog) _channelRow(channel),
        TriggerDropdownRow<PatternLogic>(
          key: const ValueKey('trigger-pattern-logic'),
          label: 'Logic',
          value: config.patternLogic,
          items: PatternLogic.values,
          labelOf: (logic) => logic.label,
          onChanged: (logic) {
            if (logic == null) return;
            onChanged(config.copyWith(patternLogic: logic));
          },
        ),
        const SizedBox(height: triggerSectionGap),
        for (final channel in PatternChannel.digital) _channelRow(channel),
        const SizedBox(height: triggerRowGap),
        const Text(
          'Digital states are sent for all D0–D15 and cannot be read back from '
          'the instrument; the app keeps the last values.',
          style: TextStyle(color: Colors.white38, fontSize: 10, height: 1.3),
        ),
      ],
    );
  }

  Widget _channelRow(PatternChannel channel) {
    final String? userLabel = channel.isDigital ? _labelFor(channel) : null;
    final String label = userLabel == null
        ? channel.label
        : '${channel.label} · $userLabel';
    return TriggerDropdownRow<PatternState>(
      key: ValueKey('trigger-pattern-${channel.scpiToken.toLowerCase()}'),
      label: label,
      labelWidth: channel.isDigital ? digitalLabelWidth : triggerLabelWidth,
      value: config.stateFor(channel),
      items: PatternState.values,
      labelOf: (state) => state.label,
      onChanged: (state) {
        if (state == null) return;
        onChanged(config.withPatternState(channel, state));
      },
    );
  }

  /// Label of a digital channel, or null when none was set.
  String? _labelFor(PatternChannel channel) {
    final int index = channel.index - PatternChannel.analog.length;
    if (index < 0 || index >= channelLabels.length) return null;
    final String? label = channelLabels[index]?.trim();
    return label == null || label.isEmpty ? null : label;
  }
}
