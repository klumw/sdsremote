/// Domain errors raised by the application services.
///
/// They are independent of MCP so the UI and MCP can share the services. The
/// MCP layer maps them to stable protocol error codes.
library;

/// The oscilloscope is not connected or the connection could not be opened.
class DeviceOfflineException implements Exception {
  const DeviceOfflineException([this.message = 'The oscilloscope is offline.']);

  final String message;

  @override
  String toString() => 'DeviceOfflineException: $message';
}

/// The instrument is owned by another operation or a long-running session.
class DeviceBusyException implements Exception {
  const DeviceBusyException({required this.sessionLabel, this.sessionKind});

  final String sessionLabel;
  final String? sessionKind;

  String get message {
    final kind = sessionKind;
    return kind == null
        ? '$sessionLabel is active.'
        : '$sessionLabel ($kind) is active.';
  }

  @override
  String toString() => 'DeviceBusyException: $message';
}

/// A request parameter is outside the range or set supported by the device.
class ServiceValidationException implements Exception {
  const ServiceValidationException(this.message);

  final String message;

  @override
  String toString() => 'ServiceValidationException: $message';
}

/// A queued device operation did not complete (failed, cancelled or timed out).
class DeviceOperationException implements Exception {
  const DeviceOperationException(this.message);

  final String message;

  @override
  String toString() => 'DeviceOperationException: $message';
}

/// A requested data range is outside the available acquisition data.
class RangeOutOfBoundsException implements Exception {
  const RangeOutOfBoundsException(this.message);

  final String message;

  @override
  String toString() => 'RangeOutOfBoundsException: $message';
}

/// An acquisition over the given channel cannot be performed.
class AcquisitionRequestException implements Exception {
  const AcquisitionRequestException(this.message);

  final String message;

  @override
  String toString() => 'AcquisitionRequestException: $message';
}

/// No completed acquisition with the requested ID is available.
class AcquisitionNotFoundException implements Exception {
  const AcquisitionNotFoundException(this.message);

  final String message;

  @override
  String toString() => 'AcquisitionNotFoundException: $message';
}

/// No reference waveform is loaded or the referenced one is unavailable.
class ReferenceNotFoundException implements Exception {
  const ReferenceNotFoundException(this.message);

  final String message;

  @override
  String toString() => 'ReferenceNotFoundException: $message';
}

/// The connected instrument or its firmware does not support the operation.
class NotSupportedException implements Exception {
  const NotSupportedException(this.message);

  final String message;

  @override
  String toString() => 'NotSupportedException: $message';
}
