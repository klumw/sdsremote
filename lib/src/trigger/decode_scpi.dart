/// Switches the instrument's native serial decode on from the serial trigger.
///
/// Measured on the SDS1104X-E, firmware 8.1.6.1.37R17: the firmware rejects
/// the documented per-bus decode parameter commands (`DCPA BUS,B1` and every
/// `B<n>:DCIC/DCSP/DCUT/DCCN/DCLN` variant) with
/// `-108 "Parameter not allowed"`. The accepted route is the front panel's
/// copy function:
///
/// * `DCPA B1` selects decode bus 1.
/// * `DCPA TR_TO_DC` copies the current serial trigger configuration to the
///   decode bus.
/// * `DCST ON` switches the decode function on.
///
/// The per-bus decode *display* has no working SCPI command on this firmware.
/// It must be switched on once in the scope's Decode menu (`Display On`) and
/// then persists.
library;

/// Outcome of switching the instrument decode on.
class DecodeEnableResult {
  const DecodeEnableResult({
    required this.success,
    this.errors = const <String>[],
    this.warnings = const <String>[],
    this.sentCommands = const <String>[],
  });

  final bool success;
  final List<String> errors;
  final List<String> warnings;
  final List<String> sentCommands;
}

/// Commands of the native decode.
abstract final class DecodeScpi {
  /// Decode bus the serial editor drives.
  static const int busNumber = 1;

  /// Commands that copy the applied trigger settings to bus [busNumber] and
  /// switch the decode function on, in send order.
  static List<String> enableCommands() => <String>[
    'DCPA B$busNumber',
    'DCPA TR_TO_DC',
    'DCST ON',
  ];
}
