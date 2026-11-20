import 'package:flutter/foundation.dart';

import '../digital_models.dart';
import 'protocol_models.dart';
import 'signal_features.dart';

/// Detects protocol candidates in one digital capture.
abstract class DigitalProtocolDetector {
  DigitalProtocol get protocol;

  /// Returns candidates ordered by nothing in particular; the engine ranks
  /// them by [ProtocolDetection.confidence].
  List<ProtocolDetection> detect(
    DigitalCapture capture,
    List<ChannelSignalFeatures?> features,
  );
}

/// Decodes an explicit protocol assignment.
abstract class DigitalProtocolDecoder {
  DigitalProtocol get protocol;

  ProtocolDecodeResult? decode(
    DigitalCapture capture,
    ProtocolAssignment assignment,
  );
}

/// Runs the registered detectors and caches the per-channel signal features.
///
/// The cache is keyed by the identity of the capture's trace list and time
/// base, so a new acquisition or a channel update invalidates it on the next
/// call without an explicit invalidation step.
class DigitalProtocolEngine {
  DigitalProtocolEngine({required List<DigitalProtocolDetector> detectors})
    : detectors = List<DigitalProtocolDetector>.unmodifiable(detectors);

  final List<DigitalProtocolDetector> detectors;

  List<ChannelSignalFeatures?>? _cachedFeatures;
  List<DigitalTrace?>? _cachedTraces;
  DigitalTimebase? _cachedTimebase;

  /// Per-channel features of [capture], recomputed when the traces change.
  List<ChannelSignalFeatures?> featuresFor(DigitalCapture capture) {
    final cached = _cachedFeatures;
    if (cached != null &&
        identical(_cachedTraces, capture.traces) &&
        identical(_cachedTimebase, capture.timebase)) {
      return cached;
    }
    final features = SignalFeatureExtractor.analyzeCapture(capture);
    _cachedTraces = capture.traces;
    _cachedTimebase = capture.timebase;
    _cachedFeatures = features;
    return features;
  }

  /// Drops the feature cache. Only needed when the caller reuses the same
  /// trace list instance for different data.
  void invalidate() {
    _cachedFeatures = null;
    _cachedTraces = null;
    _cachedTimebase = null;
  }

  /// Runs every detector and returns its candidates, best first.
  List<ProtocolDetection> detect(
    DigitalCapture capture, {
    Set<DigitalProtocol>? protocols,
    double minConfidence = 0.0,
  }) {
    final features = featuresFor(capture);
    final detections = <ProtocolDetection>[];
    for (final detector in detectors) {
      if (protocols != null && !protocols.contains(detector.protocol)) {
        continue;
      }
      try {
        detections.addAll(detector.detect(capture, features));
      } on Object catch (error) {
        debugPrint(
          'Protocol detector ${detector.protocol.label} failed: $error',
        );
      }
    }
    detections.removeWhere((detection) => detection.confidence < minConfidence);
    detections.sort((a, b) => b.confidence.compareTo(a.confidence));
    return List<ProtocolDetection>.unmodifiable(detections);
  }

  /// Best candidate, or `null` when no detector found one.
  ProtocolDetection? detectBest(
    DigitalCapture capture, {
    Set<DigitalProtocol>? protocols,
    double minConfidence = 0.0,
  }) {
    final detections = detect(
      capture,
      protocols: protocols,
      minConfidence: minConfidence,
    );
    return detections.isEmpty ? null : detections.first;
  }

  /// Decodes [assignment] with the decoder of its protocol.
  ProtocolDecodeResult? decode(
    DigitalCapture capture,
    ProtocolAssignment assignment,
  ) {
    for (final detector in detectors) {
      if (detector.protocol != assignment.protocol) continue;
      if (detector is! DigitalProtocolDecoder) continue;
      return (detector as DigitalProtocolDecoder).decode(capture, assignment);
    }
    return null;
  }
}
