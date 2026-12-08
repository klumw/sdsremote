/// Serial trigger editor of the trigger setup panel.
///
/// One bus is active at a time. Drafts of the other buses are kept for the
/// session, so switching back and forth does not lose edits.
///
/// The instrument cannot report which serial bus is active, so the bus choice
/// lives here and the full bus configuration is re-sent on every apply.
library;

import 'package:flutter/material.dart';

import '../trigger/trigger_models.dart';
import 'section_frame.dart';
import 'trigger_controls.dart';

/// Edits the settings of the active serial bus.
class TriggerSerialEditor extends StatefulWidget {
  const TriggerSerialEditor({
    super.key,
    required this.config,
    required this.onChanged,
    this.channelLabels = const <String?>[],
    this.analogChannelCount = 4,
    this.digitalChannelsAvailable = true,
  });

  final TriggerConfig config;
  final ValueChanged<TriggerConfig> onChanged;

  /// User labels of D0–D15, as shown in the digital panel.
  final List<String?> channelLabels;

  /// Number of analog channels offered (2 or 4).
  final int analogChannelCount;

  /// Whether the digital lines D0–D15 can be used as serial sources.
  final bool digitalChannelsAvailable;

  @override
  State<TriggerSerialEditor> createState() => _TriggerSerialEditorState();
}

class _TriggerSerialEditorState extends State<TriggerSerialEditor> {
  late SerialBus _bus;
  final Map<SerialBus, SerialTriggerConfig> _drafts =
      <SerialBus, SerialTriggerConfig>{};

  @override
  void initState() {
    super.initState();
    _bus = widget.config.serial.bus;
    _drafts[_bus] = widget.config.serial;
  }

  @override
  void didUpdateWidget(covariant TriggerSerialEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    final SerialTriggerConfig incoming = widget.config.serial;
    if (incoming == _drafts[incoming.bus]) return;
    // The parent replaced the serial config (instrument reload, not our own
    // edit). Adopt it and switch to its bus.
    _drafts[incoming.bus] = incoming;
    if (incoming.bus != _bus) {
      _bus = incoming.bus;
    }
  }

  void _selectBus(SerialBus bus) {
    final SerialTriggerConfig selected = _drafts[bus] ?? _defaultFor(bus);
    setState(() {
      _bus = bus;
      _drafts[bus] = selected;
    });
    widget.onChanged(widget.config.copyWith(serial: selected));
  }

  void _update(SerialTriggerConfig value) {
    _drafts[value.bus] = value;
    widget.onChanged(widget.config.copyWith(serial: value));
  }

  @override
  Widget build(BuildContext context) {
    final SerialTriggerConfig serial = _drafts[_bus] ?? _defaultFor(_bus);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TriggerDropdownRow<SerialBus>(
          key: const ValueKey('trigger-serial-bus'),
          label: 'Bus',
          value: _bus,
          items: SerialBus.values,
          labelOf: (bus) => bus.label,
          onChanged: (bus) {
            if (bus != null) _selectBus(bus);
          },
        ),
        const SizedBox(height: triggerSectionGap),
        SectionFrame(
          title: _bus.label,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              switch (serial) {
                final I2cTriggerConfig i2c => _buildI2c(i2c),
                final SpiTriggerConfig spi => _buildSpi(spi),
                final UartTriggerConfig uart => _buildUart(uart),
                final CanTriggerConfig can => _buildCan(can),
                final LinTriggerConfig lin => _buildLin(lin),
              },
            ],
          ),
        ),
        const SizedBox(height: triggerRowGap),
        Text(
          widget.digitalChannelsAvailable
              ? 'Analog and digital sources cannot be mixed within one serial '
                    'trigger: use either C1–C4 or D0–D15.'
              : 'Serial trigger sources are limited to CH1 and CH2 on this '
                    'instrument.',
          style: const TextStyle(
            color: Colors.orangeAccent,
            fontSize: 10,
            height: 1.3,
          ),
        ),
        const SizedBox(height: triggerRowGap),
        const Text(
          'The instrument cannot report which serial bus is active. '
          'Confirm Serial on the scope front panel if the trigger does not '
          'fire.',
          style: TextStyle(color: Colors.white38, fontSize: 10, height: 1.3),
        ),
      ],
    );
  }

  static SerialTriggerConfig _defaultFor(SerialBus bus) => switch (bus) {
    SerialBus.i2c => const I2cTriggerConfig(),
    SerialBus.spi => const SpiTriggerConfig(),
    SerialBus.uart => const UartTriggerConfig(),
    SerialBus.can => const CanTriggerConfig(),
    SerialBus.lin => const LinTriggerConfig(),
  };

  // ---------------------------------------------------------------- I2C

  Widget _buildI2c(I2cTriggerConfig i2c) {
    final bool isAddress =
        i2c.condition == I2cCondition.address7 ||
        i2c.condition == I2cCondition.address10;
    final bool usesData = isAddress || i2c.condition == I2cCondition.eeprom;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sourceRow(
          'SCL',
          i2c.scl,
          (source) => _update(i2c.copyWith(scl: source)),
        ),
        _sourceRow(
          'SDA',
          i2c.sda,
          (source) => _update(i2c.copyWith(sda: source)),
        ),
        TriggerDropdownRow<I2cCondition>(
          key: const ValueKey('trigger-i2c-condition'),
          label: 'Condition',
          value: i2c.condition,
          items: I2cCondition.values,
          labelOf: (condition) => condition.label,
          onChanged: (condition) {
            if (condition == null) return;
            _update(i2c.copyWith(condition: condition));
          },
        ),
        TriggerDropdownRow<I2cAddressLength>(
          key: const ValueKey('trigger-i2c-address-length'),
          label: 'Addr bits',
          value: i2c.addressLength,
          items: I2cAddressLength.values,
          labelOf: (length) => length.label,
          onChanged: (length) {
            if (length == null) return;
            _update(i2c.copyWith(addressLength: length));
          },
        ),
        if (isAddress)
          TriggerIntegerRow(
            key: const ValueKey('trigger-i2c-address'),
            label: 'Address',
            value: i2c.address,
            onChanged: (value) => _update(i2c.copyWith(address: value)),
          ),
        if (i2c.condition == I2cCondition.dataLength)
          TriggerIntegerRow(
            key: const ValueKey('trigger-i2c-data-length'),
            label: 'Length',
            value: i2c.dataLength,
            onChanged: (value) => _update(i2c.copyWith(dataLength: value)),
          ),
        if (usesData) ...[
          TriggerIntegerRow(
            key: const ValueKey('trigger-i2c-data'),
            label: 'Data',
            value: i2c.data,
            onChanged: (value) => _update(i2c.copyWith(data: value)),
          ),
          TriggerIntegerRow(
            key: const ValueKey('trigger-i2c-data2'),
            label: 'Data 2',
            value: i2c.data2,
            onChanged: (value) => _update(i2c.copyWith(data2: value)),
          ),
        ],
        if (i2c.condition == I2cCondition.eeprom)
          TriggerDropdownRow<SerialDataQualifier>(
            key: const ValueKey('trigger-i2c-qualifier'),
            label: 'Qualifier',
            value: i2c.qualifier,
            items: SerialDataQualifier.values,
            labelOf: (qualifier) => qualifier.label,
            onChanged: (qualifier) {
              if (qualifier == null) return;
              _update(i2c.copyWith(qualifier: qualifier));
            },
          ),
        if (isAddress)
          TriggerDropdownRow<I2cReadWrite>(
            key: const ValueKey('trigger-i2c-read-write'),
            label: 'R/W',
            value: i2c.readWrite,
            items: I2cReadWrite.values,
            labelOf: (value) => value.label,
            onChanged: (value) {
              if (value == null) return;
              _update(i2c.copyWith(readWrite: value));
            },
          ),
      ],
    );
  }

  // ---------------------------------------------------------------- SPI

  Widget _buildSpi(SpiTriggerConfig spi) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sourceRow(
          'CLK',
          spi.clk,
          (source) => _update(spi.copyWith(clk: source)),
        ),
        _sourceRow(
          'MOSI',
          spi.mosi,
          (source) => _update(spi.copyWith(mosi: source)),
        ),
        _sourceRow(
          'MISO',
          spi.miso,
          (source) => _update(spi.copyWith(miso: source)),
        ),
        TriggerDropdownRow<SpiChipSelectType>(
          key: const ValueKey('trigger-spi-chip-select'),
          label: 'CS type',
          value: spi.chipSelectType,
          items: SpiChipSelectType.values,
          labelOf: (type) => type.label,
          onChanged: (type) {
            if (type == null) return;
            _update(spi.copyWith(chipSelectType: type));
          },
        ),
        if (spi.chipSelectType == SpiChipSelectType.timeout)
          TriggerNumberRow(
            key: const ValueKey('trigger-spi-clock-timeout'),
            label: 'Timeout',
            value: spi.clockTimeoutSeconds ?? 1e-3,
            unit: 's',
            decimals: 6,
            onChanged: (value) =>
                _update(spi.copyWith(clockTimeoutSeconds: value)),
          )
        else
          _sourceRow(
            spi.chipSelectType == SpiChipSelectType.ncs ? '~CS' : 'CS',
            spi.chipSelect,
            (source) => _update(spi.copyWith(chipSelect: source)),
          ),
        TriggerDropdownRow<SpiTriggerOn>(
          key: const ValueKey('trigger-spi-trigger-on'),
          label: 'Trigger',
          value: spi.triggerOn,
          items: SpiTriggerOn.values,
          labelOf: (line) => line.label,
          onChanged: (line) {
            if (line == null) return;
            _update(spi.copyWith(triggerOn: line));
          },
        ),
        TriggerDropdownRow<SpiClockEdge>(
          key: const ValueKey('trigger-spi-clock-edge'),
          label: 'Clk edge',
          value: spi.clockEdge,
          items: SpiClockEdge.values,
          labelOf: (edge) => edge.label,
          onChanged: (edge) {
            if (edge == null) return;
            _update(spi.copyWith(clockEdge: edge));
          },
        ),
        TriggerDropdownRow<SerialBitOrder>(
          key: const ValueKey('trigger-spi-bit-order'),
          label: 'Bit order',
          value: spi.bitOrder,
          items: SerialBitOrder.values,
          labelOf: (order) => order.label,
          onChanged: (order) {
            if (order == null) return;
            _update(spi.copyWith(bitOrder: order));
          },
        ),
        TriggerIntegerRow(
          key: const ValueKey('trigger-spi-data-length'),
          label: 'Length',
          value: spi.dataLength,
          onChanged: (value) => _update(spi.copyWith(dataLength: value)),
        ),
        _SpiDataRow(
          key: const ValueKey('trigger-spi-data'),
          value: spi.dataPattern,
          onChanged: (value) => _update(spi.copyWith(dataPattern: value)),
        ),
        const Text(
          'The SPI data pattern is write-only; the instrument has no query '
          'for it and it cannot be verified.',
          style: TextStyle(color: Colors.white38, fontSize: 10, height: 1.3),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------- UART

  Widget _buildUart(UartTriggerConfig uart) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sourceRow(
          'RX',
          uart.rx,
          (source) => _update(uart.copyWith(rx: source)),
        ),
        _sourceRow(
          'TX',
          uart.tx,
          (source) => _update(uart.copyWith(tx: source)),
        ),
        TriggerDropdownRow<UartTriggerOn>(
          key: const ValueKey('trigger-uart-trigger-on'),
          label: 'Trigger',
          value: uart.triggerOn,
          items: UartTriggerOn.values,
          labelOf: (line) => line.label,
          onChanged: (line) {
            if (line == null) return;
            _update(uart.copyWith(triggerOn: line));
          },
        ),
        TriggerDropdownRow<UartCondition>(
          key: const ValueKey('trigger-uart-condition'),
          label: 'Condition',
          value: uart.condition,
          items: UartCondition.values,
          labelOf: (condition) => condition.label,
          onChanged: (condition) {
            if (condition == null) return;
            _update(uart.copyWith(condition: condition));
          },
        ),
        TriggerIntegerRow(
          key: const ValueKey('trigger-uart-baud'),
          label: 'Baud',
          value: uart.baudRate,
          onChanged: (value) => _update(uart.copyWith(baudRate: value)),
        ),
        TriggerIntegerRow(
          key: const ValueKey('trigger-uart-data-length'),
          label: 'Length',
          value: uart.dataLength,
          onChanged: (value) => _update(uart.copyWith(dataLength: value)),
        ),
        TriggerDropdownRow<UartParity>(
          key: const ValueKey('trigger-uart-parity'),
          label: 'Parity',
          value: uart.parity,
          items: UartParity.values,
          labelOf: (parity) => parity.label,
          onChanged: (parity) {
            if (parity == null) return;
            _update(uart.copyWith(parity: parity));
          },
        ),
        TriggerDropdownRow<UartIdle>(
          key: const ValueKey('trigger-uart-idle'),
          label: 'Idle',
          value: uart.idle,
          items: UartIdle.values,
          labelOf: (idle) => idle.label,
          onChanged: (idle) {
            if (idle == null) return;
            _update(uart.copyWith(idle: idle));
          },
        ),
        TriggerDropdownRow<SerialBitOrder>(
          key: const ValueKey('trigger-uart-bit-order'),
          label: 'Bit order',
          value: uart.bitOrder,
          items: SerialBitOrder.values,
          labelOf: (order) => order.label,
          onChanged: (order) {
            if (order == null) return;
            _update(uart.copyWith(bitOrder: order));
          },
        ),
        TriggerDropdownRow<UartStopBits>(
          key: const ValueKey('trigger-uart-stop-bits'),
          label: 'Stop bits',
          value: uart.stopBits,
          items: UartStopBits.values,
          labelOf: (stopBits) => stopBits.label,
          onChanged: (stopBits) {
            if (stopBits == null) return;
            _update(uart.copyWith(stopBits: stopBits));
          },
        ),
        if (uart.condition == UartCondition.data) ...[
          TriggerIntegerRow(
            key: const ValueKey('trigger-uart-data'),
            label: 'Data',
            value: uart.data,
            onChanged: (value) => _update(uart.copyWith(data: value)),
          ),
          TriggerDropdownRow<SerialDataQualifier>(
            key: const ValueKey('trigger-uart-qualifier'),
            label: 'Qualifier',
            value: uart.qualifier,
            items: SerialDataQualifier.values,
            labelOf: (qualifier) => qualifier.label,
            onChanged: (qualifier) {
              if (qualifier == null) return;
              _update(uart.copyWith(qualifier: qualifier));
            },
          ),
        ],
      ],
    );
  }

  // ---------------------------------------------------------------- CAN

  Widget _buildCan(CanTriggerConfig can) {
    final bool usesId =
        can.condition == CanCondition.id ||
        can.condition == CanCondition.idAndData;
    final bool usesData = can.condition == CanCondition.idAndData;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sourceRow(
          'CAN H',
          can.canH,
          (source) => _update(can.copyWith(canH: source)),
        ),
        TriggerDropdownRow<CanCondition>(
          key: const ValueKey('trigger-can-condition'),
          label: 'Condition',
          value: can.condition,
          items: CanCondition.values,
          labelOf: (condition) => condition.label,
          onChanged: (condition) {
            if (condition == null) return;
            _update(can.copyWith(condition: condition));
          },
        ),
        TriggerIntegerRow(
          key: const ValueKey('trigger-can-baud'),
          label: 'Baud',
          value: can.baudRate,
          onChanged: (value) => _update(can.copyWith(baudRate: value)),
        ),
        TriggerDropdownRow<CanIdLength>(
          key: const ValueKey('trigger-can-id-length'),
          label: 'ID bits',
          value: can.idLength,
          items: CanIdLength.values,
          labelOf: (length) => length.label,
          onChanged: (length) {
            if (length == null) return;
            _update(can.copyWith(idLength: length));
          },
        ),
        if (usesId)
          TriggerIntegerRow(
            key: const ValueKey('trigger-can-id'),
            label: 'ID',
            value: can.id,
            onChanged: (value) => _update(can.copyWith(id: value)),
          ),
        if (usesData) ...[
          TriggerIntegerRow(
            key: const ValueKey('trigger-can-data'),
            label: 'Data',
            value: can.data,
            onChanged: (value) => _update(can.copyWith(data: value)),
          ),
          TriggerIntegerRow(
            key: const ValueKey('trigger-can-data2'),
            label: 'Data 2',
            value: can.data2,
            onChanged: (value) => _update(can.copyWith(data2: value)),
          ),
        ],
      ],
    );
  }

  // ---------------------------------------------------------------- LIN

  Widget _buildLin(LinTriggerConfig lin) {
    final bool usesId =
        lin.condition == LinCondition.id ||
        lin.condition == LinCondition.idAndData;
    final bool usesData = lin.condition == LinCondition.idAndData;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sourceRow(
          'Source',
          lin.source,
          (source) => _update(lin.copyWith(source: source)),
        ),
        TriggerDropdownRow<LinCondition>(
          key: const ValueKey('trigger-lin-condition'),
          label: 'Condition',
          value: lin.condition,
          items: LinCondition.values,
          labelOf: (condition) => condition.label,
          onChanged: (condition) {
            if (condition == null) return;
            _update(lin.copyWith(condition: condition));
          },
        ),
        TriggerIntegerRow(
          key: const ValueKey('trigger-lin-baud'),
          label: 'Baud',
          value: lin.baudRate,
          onChanged: (value) => _update(lin.copyWith(baudRate: value)),
        ),
        if (usesId)
          TriggerIntegerRow(
            key: const ValueKey('trigger-lin-id'),
            label: 'ID',
            value: lin.id,
            onChanged: (value) => _update(lin.copyWith(id: value)),
          ),
        if (usesData) ...[
          TriggerIntegerRow(
            key: const ValueKey('trigger-lin-data'),
            label: 'Data',
            value: lin.data,
            onChanged: (value) => _update(lin.copyWith(data: value)),
          ),
          TriggerIntegerRow(
            key: const ValueKey('trigger-lin-data2'),
            label: 'Data 2',
            value: lin.data2,
            onChanged: (value) => _update(lin.copyWith(data2: value)),
          ),
        ],
      ],
    );
  }

  // ---------------------------------------------------------------- shared

  /// One source row: the signal name and the channel selector only.
  ///
  /// The comparator threshold is not editable here. It stays at the value
  /// read from the instrument (or the 1.65 V default) because the firmware
  /// requires a threshold for analog sources but it is not part of the
  /// settings this panel changes.
  Widget _sourceRow(
    String label,
    SerialSource source,
    ValueChanged<SerialSource> onChanged,
  ) {
    return TriggerDropdownRow<String>(
      key: ValueKey('trigger-serial-source-$label'),
      label: label,
      value: source.scpiToken,
      items: _sourceTokens,
      labelOf: _sourceLabel,
      onChanged: (token) {
        if (token == null) return;
        onChanged(_sourceForToken(token, source));
      },
    );
  }

  /// Token label with the digital-panel label of a D0-D15 line.
  String _sourceLabel(String token) {
    if (token.startsWith('D')) {
      final int? channel = int.tryParse(token.substring(1));
      if (channel != null) {
        final String? label = _channelLabel(channel);
        if (label != null) return '$token · $label';
      }
    }
    return token;
  }

  /// Label of a digital line, or null when none was set.
  String? _channelLabel(int channel) {
    if (channel < 0 || channel >= widget.channelLabels.length) return null;
    final String? label = widget.channelLabels[channel]?.trim();
    return label == null || label.isEmpty ? null : label;
  }

  SerialSource _sourceForToken(String token, SerialSource previous) {
    final String upper = token.toUpperCase();
    if (upper.startsWith('D')) {
      final int? channel = int.tryParse(upper.substring(1));
      if (channel != null) return SerialSource.digital(channel);
    }
    final TriggerSource? analog = TriggerSource.fromScpiToken(upper);
    if (analog != null) {
      // A digital source carries no threshold; fall back to the trigger's
      // default when the user switches that row to an analog channel.
      return SerialSource.analog(analog, previous.thresholdVolts ?? 1.65);
    }
    return previous;
  }

  int get _availableAnalogCount => widget.analogChannelCount < 1
      ? 1
      : (widget.analogChannelCount > TriggerSource.channels.length
            ? TriggerSource.channels.length
            : widget.analogChannelCount);

  List<String> get _sourceTokens => <String>[
    for (final channel in TriggerSource.channels.take(_availableAnalogCount))
      channel.scpiToken,
    if (widget.digitalChannelsAvailable)
      for (var channel = 0; channel < 16; channel++) 'D$channel',
  ];
}

/// SPI data pattern field.
///
/// Empty input means "leave the scope's current pattern untouched", because
/// `TRSPI:DATA` has no query and sending it blindly would overwrite it.
class _SpiDataRow extends StatefulWidget {
  const _SpiDataRow({super.key, required this.value, required this.onChanged});

  final String? value;
  final ValueChanged<String?> onChanged;

  @override
  State<_SpiDataRow> createState() => _SpiDataRowState();
}

class _SpiDataRowState extends State<_SpiDataRow> {
  late final TextEditingController _controller;
  late final FocusNode _focus;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.value ?? '');
    _focus = FocusNode();
  }

  @override
  void didUpdateWidget(covariant _SpiDataRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_focus.hasFocus && widget.value != oldWidget.value) {
      _controller.text = widget.value ?? '';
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
          const SizedBox(
            width: triggerLabelWidth,
            child: Text(
              'Data',
              style: TextStyle(color: Colors.white54, fontSize: 10),
            ),
          ),
          Expanded(
            child: TextField(
              controller: _controller,
              focusNode: _focus,
              style: const TextStyle(color: Colors.white70, fontSize: 12),
              onChanged: (text) {
                final String trimmed = text.trim().toUpperCase();
                widget.onChanged(trimmed.isEmpty ? null : trimmed);
              },
              decoration: InputDecoration(
                isDense: true,
                hintText: 'e.g. 101X (optional)',
                hintStyle: const TextStyle(color: Colors.white24, fontSize: 11),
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
              ),
            ),
          ),
        ],
      ),
    );
  }
}
