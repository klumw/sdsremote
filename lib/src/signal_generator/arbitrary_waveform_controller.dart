/// State and preview/upload orchestration for the arbitrary-waveform dialog.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'arbitrary_formula.dart';
import 'arbitrary_waveform.dart';
import 'models.dart';
import 'siggen_window_client.dart';

/// Owns the current ARB design, its debounced preview and the upload call.
class ArbitraryWaveformController extends ChangeNotifier {
  ArbitraryWaveformController({
    required this.client,
    required this.deviceInfo,
    required ArbDesignRequest initial,
    this.debounce = const Duration(milliseconds: 250),
  }) : _request = initial {
    _previewNow();
  }

  final SigGenWindowClient client;
  final Jds6600DeviceInfo deviceInfo;
  final Duration debounce;
  final ArbWaveformSynthesizer _synth = const ArbWaveformSynthesizer();

  ArbDesignRequest _request;
  ArbWaveformResult? _result;
  String? _error;
  bool _uploading = false;
  String? _message;
  bool _messageIsError = false;
  Timer? _timer;
  bool _disposed = false;

  SiggenArbCapabilities get capabilities => deviceInfo.arbitraryCapabilities;
  ArbDesignRequest get request => _request;
  ArbWaveformResult? get result => _result;
  String? get error => _error;
  bool get uploading => _uploading;
  String? get message => _message;
  bool get messageIsError => _messageIsError;

  bool get canUpload => _result != null && _error == null && !_uploading;

  /// Replaces the design and schedules a preview.
  void setRequest(ArbDesignRequest request, {bool immediate = false}) {
    _request = request;
    _message = null;
    if (immediate) {
      _timer?.cancel();
      _previewNow();
    } else {
      _schedulePreview();
    }
    _notify();
  }

  /// Loads a design from the AI without debouncing.
  void loadDesign(ArbDesignRequest request) {
    setRequest(request, immediate: true);
  }

  void _schedulePreview() {
    _timer?.cancel();
    _timer = Timer(debounce, _previewNow);
  }

  void _previewNow() {
    try {
      final compiled = _request.isDrawn
          ? null
          : ArbFormula.compile(_request.formula);
      _result = _synth.synthesize(
        _request,
        capabilities: capabilities,
        compiled: compiled,
      );
      _error = null;
    } on ArbFormulaException catch (error) {
      _error = error.toString();
    } on ArbWaveformException catch (error) {
      _error = error.toString();
    }
    _notify();
  }

  /// Pure preview entry point used by the AI tool. Never touches hardware.
  Map<String, dynamic> previewDesign(ArbDesignRequest request) {
    if (request.channel != 1 && request.channel != 2) {
      return {
        'ok': false,
        'operation': 'preview',
        'error_code': 'INVALID_CHANNEL',
        'error': 'Channel must be 1 or 2',
      };
    }
    if (request.slot < capabilities.firstSlot ||
        request.slot > capabilities.lastSlot) {
      return {
        'ok': false,
        'operation': 'preview',
        'error_code': 'INVALID_SLOT',
        'error':
            'Slot ${request.slot} is outside '
            '${capabilities.firstSlot}..${capabilities.lastSlot}',
      };
    }
    try {
      final compiled = request.isDrawn
          ? null
          : ArbFormula.compile(request.formula);
      final result = _synth.synthesize(
        request,
        capabilities: capabilities,
        compiled: compiled,
      );
      return {
        'ok': true,
        'operation': 'preview',
        'design': request.toJson(),
        'stats': result.stats.toJson(),
        'warnings': result.warnings,
        'preview': result.preview(),
        'signature': request.signature,
      };
    } on ArbFormulaException catch (error) {
      return {
        'ok': false,
        'operation': 'preview',
        'error_code': 'INVALID_FORMULA',
        'error': error.toString(),
      };
    } on ArbWaveformException catch (error) {
      return {
        'ok': false,
        'operation': 'preview',
        'error_code': 'INVALID_WAVEFORM',
        'error': error.toString(),
      };
    }
  }

  /// Uploads a design through the window bridge. Returns a tool-friendly map.
  ///
  /// [updateEditorState] is false for AI-originated uploads: they must not
  /// replace the formula editor's draft with a drawn or AI formula design.
  Future<Map<String, dynamic>> uploadDesign(
    ArbDesignRequest request, {
    bool updateEditorState = true,
  }) async {
    if (_uploading) {
      return {
        'ok': false,
        'operation': 'apply',
        'error_code': 'BUSY',
        'error': 'A waveform upload is already running',
      };
    }

    _uploading = true;
    _message = null;
    _messageIsError = false;
    _notify();
    try {
      final result = await client.uploadArbitraryWaveform(request);
      if (!result.ok) {
        _uploading = false;
        _message = result.error ?? 'Waveform upload failed';
        _messageIsError = true;
        _notify();
        return {
          'ok': false,
          'operation': 'apply',
          'error_code': 'UPLOAD_FAILED',
          'error': _message,
        };
      }

      if (updateEditorState) {
        _request = request;
        _previewNow();
      }
      _uploading = false;
      _message = 'Arbitrary waveform applied to slot ${request.slot}';
      _messageIsError = false;
      _notify();
      return {
        'ok': true,
        'operation': 'apply',
        'applied': true,
        'message': _message,
        'design': request.toJson(),
        'signature': request.signature,
      };
    } catch (error) {
      _uploading = false;
      _message = 'Waveform upload failed: $error';
      _messageIsError = true;
      _notify();
      return {
        'ok': false,
        'operation': 'apply',
        'error_code': 'UPLOAD_FAILED',
        'error': _message,
      };
    }
  }

  Future<Map<String, dynamic>> uploadAndApply() => uploadDesign(_request);

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }
}
