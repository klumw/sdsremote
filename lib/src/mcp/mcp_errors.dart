import '../services/service_exceptions.dart';

/// Stable error codes returned by the MCP tools and reports.
class McpErrorCode {
  static const String deviceOffline = 'device_offline';
  static const String deviceBusy = 'device_busy';
  static const String macroRunning = 'macro_running';
  static const String invalidArgument = 'invalid_argument';
  static const String permissionDenied = 'permission_denied';
  static const String notSupported = 'not_supported';
  static const String acquisitionNotFound = 'acquisition_not_found';
  static const String referenceNotFound = 'reference_not_found';
  static const String rangeOutOfBounds = 'range_out_of_bounds';
  static const String timeout = 'timeout';
  static const String operationFailed = 'operation_failed';
}

/// An error that can be reported safely to an MCP client.
class McpException implements Exception {
  const McpException(this.code, this.message);

  final String code;
  final String message;

  factory McpException.from(Object error) {
    if (error is McpException) return error;
    if (error is DeviceOfflineException) {
      return McpException(McpErrorCode.deviceOffline, error.message);
    }
    if (error is DeviceBusyException) {
      final code =
          error.sessionKind == 'macroPlayback' ||
              error.sessionKind == 'macroDebug'
          ? McpErrorCode.macroRunning
          : McpErrorCode.deviceBusy;
      return McpException(code, error.message);
    }
    if (error is ServiceValidationException) {
      return McpException(McpErrorCode.invalidArgument, error.message);
    }
    if (error is RangeOutOfBoundsException) {
      return McpException(McpErrorCode.rangeOutOfBounds, error.message);
    }
    if (error is AcquisitionNotFoundException) {
      return McpException(McpErrorCode.acquisitionNotFound, error.message);
    }
    if (error is ReferenceNotFoundException) {
      return McpException(McpErrorCode.referenceNotFound, error.message);
    }
    if (error is NotSupportedException) {
      return McpException(McpErrorCode.notSupported, error.message);
    }
    if (error is DeviceOperationException) {
      return McpException(McpErrorCode.operationFailed, error.message);
    }
    return McpException(
      McpErrorCode.operationFailed,
      'The device operation failed: $error',
    );
  }

  Map<String, dynamic> toJson() => {
    'error': {'code': code, 'message': message},
  };

  @override
  String toString() => 'McpException($code): $message';
}
