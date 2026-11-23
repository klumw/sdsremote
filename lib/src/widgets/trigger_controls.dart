/// Shared controls of the trigger setup panel.
///
/// These follow the GUI design contract: dropdowns use the panel palette,
/// numeric fields sit next to a fixed-width label, and every action button has
/// a rounded box.
library;

import 'package:flutter/material.dart';

import '../app/app_theme.dart';

/// Width of a control label inside a trigger group.
const double triggerLabelWidth = 64;

/// Vertical gap above a titled section frame.
const double triggerSectionGap = 10;

/// Vertical gap between two rows of the same group.
const double triggerRowGap = 4;

/// A labelled dropdown row.
class TriggerDropdownRow<T> extends StatelessWidget {
  const TriggerDropdownRow({
    super.key,
    required this.label,
    required this.value,
    required this.items,
    required this.labelOf,
    required this.onChanged,
    this.enabled = true,
    this.labelWidth = triggerLabelWidth,
  });

  final String label;
  final T value;
  final List<T> items;
  final String Function(T value) labelOf;
  final ValueChanged<T?>? onChanged;
  final bool enabled;

  /// Width of the label column; wider rows fit a channel label.
  final double labelWidth;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: triggerRowGap),
      child: Row(
        children: [
          SizedBox(
            width: labelWidth,
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white54, fontSize: 10),
            ),
          ),
          Expanded(
            child: DropdownButton<T>(
              isExpanded: true,
              value: value,
              dropdownColor: AppColors.panelBackground,
              style: const TextStyle(color: Colors.white70, fontSize: 11),
              underline: Container(height: 1, color: Colors.white24),
              items: [
                for (final item in items)
                  DropdownMenuItem<T>(value: item, child: Text(labelOf(item))),
              ],
              onChanged: enabled ? onChanged : null,
            ),
          ),
        ],
      ),
    );
  }
}

/// A labelled decimal text field with optional unit suffix.
class TriggerNumberRow extends StatefulWidget {
  const TriggerNumberRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.unit,
    this.decimals = 3,
    this.enabled = true,
    this.onValidityChanged,
  });

  final String label;
  final double value;
  final ValueChanged<double> onChanged;
  final String? unit;
  final int decimals;
  final bool enabled;

  /// Reports whether the current text parses to a number.
  final ValueChanged<bool>? onValidityChanged;

  @override
  State<TriggerNumberRow> createState() => _TriggerNumberRowState();
}

class _TriggerNumberRowState extends State<TriggerNumberRow> {
  late final TextEditingController _controller;
  late final FocusNode _focus;

  String get _formatted => widget.value.toStringAsFixed(widget.decimals);

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: _formatted);
    _focus = FocusNode();
  }

  @override
  void didUpdateWidget(covariant TriggerNumberRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_focus.hasFocus && widget.value != oldWidget.value) {
      _controller.text = _formatted;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _handleChanged(String text) {
    final double? parsed = double.tryParse(text.trim());
    widget.onValidityChanged?.call(parsed != null);
    if (parsed != null) widget.onChanged(parsed);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: triggerRowGap),
      child: Row(
        children: [
          SizedBox(
            width: triggerLabelWidth,
            child: Text(
              widget.label,
              style: const TextStyle(color: Colors.white54, fontSize: 10),
            ),
          ),
          Expanded(
            child: TextField(
              controller: _controller,
              focusNode: _focus,
              enabled: widget.enabled,
              style: const TextStyle(color: Colors.white70, fontSize: 12),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              onChanged: _handleChanged,
              decoration: InputDecoration(
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 8,
                ),
                suffixText: widget.unit,
                suffixStyle: const TextStyle(
                  color: Colors.white54,
                  fontSize: 11,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(6),
                  borderSide: const BorderSide(color: Colors.white24),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(6),
                  borderSide: const BorderSide(color: Colors.cyanAccent),
                ),
                disabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(6),
                  borderSide: const BorderSide(color: Colors.white12),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A labelled integer text field.
class TriggerIntegerRow extends StatefulWidget {
  const TriggerIntegerRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.enabled = true,
  });

  final String label;
  final int value;
  final ValueChanged<int> onChanged;
  final bool enabled;

  @override
  State<TriggerIntegerRow> createState() => _TriggerIntegerRowState();
}

class _TriggerIntegerRowState extends State<TriggerIntegerRow> {
  late final TextEditingController _controller;
  late final FocusNode _focus;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: '${widget.value}');
    _focus = FocusNode();
  }

  @override
  void didUpdateWidget(covariant TriggerIntegerRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_focus.hasFocus && widget.value != oldWidget.value) {
      _controller.text = '${widget.value}';
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: triggerRowGap),
      child: Row(
        children: [
          SizedBox(
            width: triggerLabelWidth,
            child: Text(
              widget.label,
              style: const TextStyle(color: Colors.white54, fontSize: 10),
            ),
          ),
          Expanded(
            child: TextField(
              controller: _controller,
              focusNode: _focus,
              enabled: widget.enabled,
              style: const TextStyle(color: Colors.white70, fontSize: 12),
              keyboardType: TextInputType.number,
              onChanged: (text) {
                final int? parsed = int.tryParse(text.trim());
                if (parsed != null) widget.onChanged(parsed);
              },
              decoration: InputDecoration(
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 8,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(6),
                  borderSide: const BorderSide(color: Colors.white24),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(6),
                  borderSide: const BorderSide(color: Colors.cyanAccent),
                ),
                disabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(6),
                  borderSide: const BorderSide(color: Colors.white12),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Slider theme of the trigger setup panel, matching the GUI design rules:
/// 4 px track, 8 px thumb, 14 px overlay, cyan accent and a dark value
/// indicator with white text.
SliderThemeData triggerSliderTheme(BuildContext context) =>
    SliderTheme.of(context).copyWith(
      trackHeight: 4,
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
      activeTrackColor: Colors.cyanAccent,
      inactiveTrackColor: Colors.white24,
      thumbColor: Colors.cyanAccent,
      valueIndicatorColor: const Color(0xFF172A45),
      valueIndicatorTextStyle: const TextStyle(color: Colors.white),
    );

/// An action button with the mandatory rounded box.
class TriggerActionButton extends StatelessWidget {
  const TriggerActionButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.selected = false,
    this.icon,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool selected;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final Color border = selected ? Colors.cyanAccent : const Color(0xFF475569);
    final TextStyle textStyle = TextStyle(
      fontSize: 11,
      color: selected ? Colors.cyanAccent : Colors.white70,
    );
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        minimumSize: const Size(0, 32),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        backgroundColor: const Color(0xFF172A45),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(6),
          side: BorderSide(color: border),
        ),
      ),
      child: icon == null
          ? Text(label, style: textStyle)
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 14, color: textStyle.color),
                const SizedBox(width: 6),
                Text(label, style: textStyle),
              ],
            ),
    );
  }
}
