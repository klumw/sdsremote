/// Read-only edge and timing analysis over one decoded digital acquisition.
///
/// The helpers serve the Digital Panel assistant's `analyzer_data` and
/// `analyzer_measure` tools. They reuse the full-resolution edge lists of
/// [SignalFeatureExtractor] and add the cross-line queries the assistant needs:
/// levels at another line's edges, signed edge delays and pulse/period
/// statistics. The functions do no device I/O and are deterministic, which
/// keeps them unit-testable.
library;

import 'dart:math' as math;

import 'digital_models.dart';
import 'protocols/protocol_display.dart';
import 'protocols/protocol_models.dart';
import 'protocols/signal_features.dart';

/// Pattern accepted by [parseDigitalChannelToken]: `D0` … `D15` or `0` … `15`.
final RegExp _digitalChannelPattern = RegExp(
  r'^D?(\d{1,2})$',
  caseSensitive: false,
);

/// Pattern accepted for the analog channels: `CH1` … `CH4` or `C1` … `C4`.
final RegExp _analogChannelPattern = RegExp(
  r'^(?:CH|C)([1-4])$',
  caseSensitive: false,
);

/// Parses a channel token such as `D3`, `d3`, `3`, `CH1` or `C2`.
///
/// Digital tokens return the channel index (0 = D0). Analog tokens return
/// their combined index in [analogChannelBaseIndex]–`19` (16 = CH1).
/// Returns `null` when the token is invalid.
int? parseDigitalChannelToken(Object? value) {
  if (value is num) {
    final index = value.toInt();
    return index >= 0 && index < digitalChannelCount ? index : null;
  }
  if (value is! String) return null;
  final token = value.trim();
  final analog = _analogChannelPattern.firstMatch(token);
  if (analog != null) {
    return channelIndexForAnalog(int.parse(analog.group(1)!) - 1);
  }
  final match = _digitalChannelPattern.firstMatch(token);
  if (match == null) return null;
  final index = int.parse(match.group(1)!);
  return index >= 0 && index < digitalChannelCount ? index : null;
}

/// Resolves a channel token or a user-assigned line label to a channel.
///
/// The token is tried first: `D3`, `d3` or `3` resolve to channel 3. When it
/// is not a channel token, the labels are compared case-insensitively, so the
/// assistant can address a line by the label shown in the Digital Panel
/// ("CS", "BCLK"). Returns `null` when nothing matches.
int? resolveDigitalChannelToken(Object? value, List<String?> labels) {
  final direct = parseDigitalChannelToken(value);
  if (direct != null) return direct;
  if (value is! String) return null;
  final text = value.trim().toLowerCase();
  if (text.isEmpty) return null;
  for (var channel = 0; channel < labels.length; channel++) {
    final label = labels[channel]?.trim().toLowerCase();
    if (label != null && label.isNotEmpty && label == text) return channel;
  }
  return null;
}

/// Resolves a channel token, a protocol role or a user label to a channel.
///
/// The order is: Dn/number, protocol role from [assignment] (SCLK, CS, MOSI,
/// MISO, BCLK, WS, SD and their long labels), user label. Resolving a role
/// through the current decode assignment prevents the assistant from guessing
/// which Dn carries the role.
int? resolveDigitalLineToken(
  Object? value, {
  ProtocolAssignment? assignment,
  List<String?> labels = const <String?>[],
}) {
  final direct = parseDigitalChannelToken(value);
  if (direct != null) return direct;
  if (value is! String) return null;
  final text = value.trim().toLowerCase();
  if (text.isEmpty) return null;
  if (assignment != null) {
    for (final entry in assignment.channels.entries) {
      final role = entry.key;
      if (role.label.toLowerCase() == text ||
          protocolRoleShortLabel(role).toLowerCase() == text ||
          protocolRoleDisplayLabel(role, assignment).toLowerCase() == text) {
        return entry.value;
      }
    }
  }
  return resolveDigitalChannelToken(value, labels);
}

/// One level transition of a digital line.
class DigitalEdge {
  const DigitalEdge({
    required this.channel,
    required this.sample,
    required this.seconds,
    required this.rising,
  });

  /// Digital channel index (0 = D0).
  final int channel;

  /// Acquisition sample index of the first sample at the new level.
  final int sample;

  /// Time relative to the acquisition start, in seconds.
  final double seconds;

  /// Whether the level changed from low to high.
  final bool rising;

  String get polarity => rising ? 'rising' : 'falling';

  Map<String, dynamic> toJson() => <String, dynamic>{
    'channel': digitalChannelName(channel),
    'sample': sample,
    'timeSeconds': seconds,
    'edge': polarity,
  };
}

/// Edges of one channel, filtered and capped for one query.
class DigitalEdgeSeries {
  const DigitalEdgeSeries({
    required this.channel,
    required this.edges,
    required this.totalCount,
    required this.resolutionSeconds,
    this.fullResolution = true,
    this.capped = false,
  });

  final int channel;

  /// Edges returned to the caller, in ascending time order.
  final List<DigitalEdge> edges;

  /// Number of matching edges before the [edges] cap was applied.
  final int totalCount;

  /// Effective timing resolution in seconds.
  final double? resolutionSeconds;

  /// Whether the edge list was decoded from the full-resolution payload.
  final bool fullResolution;

  /// Whether the decoder itself stopped at its transition cap.
  final bool capped;

  bool get truncated => totalCount > edges.length;
}

/// Mean, spread and median of a value distribution.
class TimingStatistics {
  const TimingStatistics({
    required this.count,
    required this.mean,
    required this.min,
    required this.max,
    required this.standardDeviation,
    required this.median,
  });

  final int count;
  final double mean;
  final double min;
  final double max;
  final double standardDeviation;
  final double median;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'count': count,
    'mean': mean,
    'min': min,
    'max': max,
    'standardDeviation': standardDeviation,
    'median': median,
  };
}

/// Returns statistics of [values], or `null` for an empty input.
TimingStatistics? timingStatistics(Iterable<double> values) {
  final samples = <double>[
    for (final value in values)
      if (value.isFinite) value,
  ];
  if (samples.isEmpty) return null;
  var sum = 0.0;
  var minimum = samples.first;
  var maximum = samples.first;
  for (final value in samples) {
    sum += value;
    if (value < minimum) minimum = value;
    if (value > maximum) maximum = value;
  }
  final mean = sum / samples.length;
  var squared = 0.0;
  for (final value in samples) {
    final difference = value - mean;
    squared += difference * difference;
  }
  final sorted = List<double>.of(samples)..sort();
  final middle = sorted.length ~/ 2;
  final median = sorted.length.isOdd
      ? sorted[middle]
      : (sorted[middle - 1] + sorted[middle]) / 2;
  return TimingStatistics(
    count: samples.length,
    mean: mean,
    min: minimum,
    max: maximum,
    standardDeviation: math.sqrt(squared / samples.length),
    median: median,
  );
}

/// Full-resolution edge list of [channel], or `null` without a time base.
///
/// Set [fullResolution] to false to use the render trace's transition list,
/// which is cheaper and equally precise while the trace is not decimated. The
/// overview statistics use that path for all lines at once; edge timing
/// queries keep the full-resolution payload scan.
DigitalEdgeList? digitalEdgeList(
  DigitalCapture capture,
  int channel, {
  bool fullResolution = true,
}) {
  return SignalFeatureExtractor.buildEdges(
    capture,
    channel,
    fullResolution: fullResolution,
  );
}

/// Effective timing resolution of an edge list in seconds.
double? _resolutionSeconds(DigitalEdgeList edges) {
  if (edges.sampleIntervalSeconds <= 0) return null;
  final stride = edges.fullResolution ? 1 : math.max(1, edges.sampleStride);
  return edges.sampleIntervalSeconds * stride;
}

/// Collects the edges of [channel] inside the optional time window.
///
/// [maxEdges] caps the returned list; [totalCount] always reports every
/// matching edge. Pass a very large [maxEdges] for internal nearest-edge
/// searches, and a small cap for tool output.
DigitalEdgeSeries digitalEdges(
  DigitalCapture capture,
  int channel, {
  String edge = 'both',
  double? startSeconds,
  double? endSeconds,
  int maxEdges = 250,
  DigitalEdgeList? edgeList,
}) {
  final edges = edgeList ?? digitalEdgeList(capture, channel);
  if (edges == null) {
    return DigitalEdgeSeries(
      channel: channel,
      edges: const <DigitalEdge>[],
      totalCount: 0,
      resolutionSeconds: null,
      fullResolution: false,
    );
  }
  final normalizedEdge = edge.trim().toLowerCase();
  final includeRising = normalizedEdge != 'falling';
  final includeFalling = normalizedEdge != 'rising';
  final cap = maxEdges <= 0 ? 1 : maxEdges;
  final collected = <DigitalEdge>[];
  var total = 0;

  void consider(int sample, bool rising) {
    if (rising ? !includeRising : !includeFalling) return;
    final seconds = edges.timeForSample(sample);
    if (startSeconds != null && seconds < startSeconds) return;
    if (endSeconds != null && seconds > endSeconds) return;
    total++;
    if (collected.length < cap) {
      collected.add(
        DigitalEdge(
          channel: channel,
          sample: sample,
          seconds: seconds,
          rising: rising,
        ),
      );
    }
  }

  if (includeRising && includeFalling) {
    final rising = edges.risingSamples;
    final falling = edges.fallingSamples;
    var risingIndex = 0;
    var fallingIndex = 0;
    while (risingIndex < rising.length && fallingIndex < falling.length) {
      if (rising[risingIndex] <= falling[fallingIndex]) {
        consider(rising[risingIndex++], true);
      } else {
        consider(falling[fallingIndex++], false);
      }
    }
    while (risingIndex < rising.length) {
      consider(rising[risingIndex++], true);
    }
    while (fallingIndex < falling.length) {
      consider(falling[fallingIndex++], false);
    }
  } else if (includeRising) {
    for (final sample in edges.risingSamples) {
      consider(sample, true);
    }
  } else if (includeFalling) {
    for (final sample in edges.fallingSamples) {
      consider(sample, false);
    }
  }
  return DigitalEdgeSeries(
    channel: channel,
    edges: collected,
    totalCount: total,
    resolutionSeconds: _resolutionSeconds(edges),
    fullResolution: edges.fullResolution,
    capped: edges.capped,
  );
}

/// Trace of [channel], or `null` when the channel has no data.
///
/// Exposed for the tool providers so they can report a missing line without
/// duplicating the index checks.
DigitalTrace? traceForChannel(DigitalCapture capture, int channel) {
  if (channel < 0 || channel >= capture.traces.length) return null;
  return capture.traces[channel];
}

/// Edge-time result for one line, including diagnostics for empty results.
///
/// When no edge matches the requested polarity and window, the result still
/// reports the total transition count, the first and last transition and every
/// other line that carries activity. This lets the assistant distinguish a
/// constant line from a wrong polarity, a window that excludes the edges or a
/// wrong line name.
Map<String, dynamic> analyzerEdgeTimes(
  DigitalCapture capture,
  int channel, {
  String edge = 'both',
  double? startSeconds,
  double? endSeconds,
  int maxEdges = 250,
  String? label,
  List<String?> labels = const <String?>[],
}) {
  final edgeList = digitalEdgeList(capture, channel);
  final series = digitalEdges(
    capture,
    channel,
    edge: edge,
    startSeconds: startSeconds,
    endSeconds: endSeconds,
    maxEdges: maxEdges,
    edgeList: edgeList,
  );
  final timebase = capture.timebase;
  final timeRangeStart = timebase?.startTime;
  final timeRangeEnd = timebase != null && timebase.pointCount > 0
      ? timebase.timeForSample(timebase.pointCount - 1)
      : null;
  final firstTransitionSample = _firstTransitionSample(edgeList);
  final lastTransitionSample = _lastTransitionSample(edgeList);
  final firstTransitionSeconds =
      edgeList != null && firstTransitionSample != null
      ? edgeList.timeForSample(firstTransitionSample)
      : null;
  final lastTransitionSeconds = edgeList != null && lastTransitionSample != null
      ? edgeList.timeForSample(lastTransitionSample)
      : null;
  final activeLines = <Map<String, dynamic>>[
    for (var other = 0; other < capture.channelCount; other++)
      if (capture.traces[other] != null &&
          capture.traces[other]!.transitionSamples.isNotEmpty)
        <String, dynamic>{
          'channel': digitalChannelName(other),
          'label': _labelFor(labels, other),
          'transitionCount': capture.traces[other]!.transitionSamples.length,
        },
  ];
  final result = <String, dynamic>{
    'action': 'edge_times',
    'channel': digitalChannelName(channel),
    'label': label ?? _labelFor(labels, channel),
    'edge': edge,
    'edgeCount': series.totalCount,
    'truncated': series.truncated,
    'fullResolution': series.fullResolution,
    'timingResolutionSeconds': series.resolutionSeconds,
    'transitionCount': edgeList?.edgeCount,
    'levelAtStart': edgeList?.initialLevel,
    'acquisitionStartSeconds': timeRangeStart,
    'acquisitionEndSeconds': timeRangeEnd,
    'firstEdgeSeconds': series.edges.isEmpty
        ? null
        : series.edges.first.seconds,
    'lastEdgeSeconds': series.edges.isEmpty ? null : series.edges.last.seconds,
    'firstTransitionSeconds': firstTransitionSeconds,
    'lastTransitionSeconds': lastTransitionSeconds,
    'edges': <Map<String, dynamic>>[
      for (final digitalEdge in series.edges) digitalEdge.toJson(),
    ],
  };
  if (series.edges.isEmpty) {
    final unwindowed = digitalEdges(
      capture,
      channel,
      edge: edge,
      maxEdges: 1,
      edgeList: edgeList,
    );
    result['edgesOutsideWindowCount'] = unwindowed.totalCount;
    result['firstEdgeOutsideWindowSeconds'] = unwindowed.edges.isEmpty
        ? null
        : unwindowed.edges.first.seconds;
    result['linesWithEdges'] = activeLines;
    if (unwindowed.totalCount > 0) {
      result['hint'] =
          'The time window excludes every matching edge. Omit start_seconds '
          'and end_seconds to use the whole record '
          '($timeRangeStart ... $timeRangeEnd s), or widen the window.';
    } else if (edgeList != null && edgeList.edgeCount > 0) {
      result['hint'] =
          'The line has ${edgeList.edgeCount} transition(s), but none match '
          'the requested edge polarity. Retry with edge "both".';
    } else {
      result['hint'] =
          'The line has no transitions in this acquisition. Check that the '
          'requested line is the signal you mean: linesWithEdges lists every '
          'line that carries activity.';
    }
  }
  return result;
}

/// First transition sample of [edges], or `null` when it has none.
int? _firstTransitionSample(DigitalEdgeList? edges) {
  if (edges == null) return null;
  final rising = edges.risingSamples;
  final falling = edges.fallingSamples;
  if (rising.isEmpty) return falling.isEmpty ? null : falling.first;
  if (falling.isEmpty) return rising.first;
  return math.min(rising.first, falling.first);
}

/// Last transition sample of [edges], or `null` when it has none.
int? _lastTransitionSample(DigitalEdgeList? edges) {
  if (edges == null) return null;
  final rising = edges.risingSamples;
  final falling = edges.fallingSamples;
  if (rising.isEmpty) return falling.isEmpty ? null : falling.last;
  if (falling.isEmpty) return rising.last;
  return math.max(rising.last, falling.last);
}

/// Signal statistics of one channel for the analyzer overview.
///
/// Returns `hasData: false` when the channel was not transferred.
Map<String, dynamic> digitalSignalStatistics(
  DigitalCapture capture,
  int channel, {
  String? label,
}) {
  final name = digitalChannelName(channel);
  final edges = digitalEdgeList(capture, channel, fullResolution: false);
  if (edges == null) {
    return <String, dynamic>{
      'channel': name,
      'label': label,
      'hasData': traceForChannel(capture, channel) != null,
    };
  }
  final features = SignalFeatureExtractor.featuresFromEdges(edges);
  final firstTransitionSample = _firstTransitionSample(edges);
  final lastTransitionSample = _lastTransitionSample(edges);
  return <String, dynamic>{
    'channel': name,
    'label': label,
    'hasData': true,
    'pointCount': edges.pointCount,
    'edgeCount': edges.edgeCount,
    'risingEdgeCount': edges.risingSamples.length,
    'fallingEdgeCount': edges.fallingSamples.length,
    'firstTransitionSeconds': firstTransitionSample == null
        ? null
        : edges.timeForSample(firstTransitionSample),
    'lastTransitionSeconds': lastTransitionSample == null
        ? null
        : edges.timeForSample(lastTransitionSample),
    'medianFrequencyHz': features?.medianFrequencyHz,
    'medianPeriodSeconds': features?.medianPeriodSeconds,
    'dutyPercent': features?.dutyPercent,
    'periodJitterPercent': features?.periodJitterPercent,
    'idleHighPercent': features == null
        ? null
        : features.idleHighFraction * 100,
    'observationSeconds': features?.observationSeconds,
    'fullResolution': edges.fullResolution,
    'capped': edges.capped,
    if (features != null) ..._boundaryInfo(edges, features),
    'timingResolutionSeconds': _resolutionSeconds(edges),
  };
}

/// Boundary information of one line at the record start and end.
///
/// A line is marked as truncated at a boundary when its level there differs
/// from the idle level (the level it holds for most of the record). Such a
/// line is cut by the capture window; the partial activity is an acquisition
/// artifact, not a protocol fault.
Map<String, dynamic>? digitalLineBoundaryInfo(
  DigitalCapture capture,
  int channel,
) {
  final edges = digitalEdgeList(capture, channel, fullResolution: false);
  if (edges == null || edges.pointCount <= 1 || edges.edgeCount == 0) {
    return null;
  }
  final features = SignalFeatureExtractor.featuresFromEdges(edges);
  if (features == null) return null;
  return _boundaryInfo(edges, features);
}

Map<String, dynamic> _boundaryInfo(
  DigitalEdgeList edges,
  ChannelSignalFeatures features,
) {
  final bool idleHigh = features.idleHighFraction >= 0.5;
  final bool startLevel = edges.initialLevel;
  final bool endLevel = edges.levelAtSample(edges.pointCount - 1);
  final bool truncatedAtStart = startLevel != idleHigh;
  final bool truncatedAtEnd = endLevel != idleHigh;
  return <String, dynamic>{
    'idleLevel': idleHigh ? 'high' : 'low',
    'startLevel': startLevel ? 'high' : 'low',
    'endLevel': endLevel ? 'high' : 'low',
    'truncatedAtStart': truncatedAtStart,
    'truncatedAtEnd': truncatedAtEnd,
    'truncated': truncatedAtStart || truncatedAtEnd,
    'clockLike': features.isClockLike,
    'capped': edges.capped,
  };
}

/// Index of the edge closest to [seconds], or `null` for an empty list.
int? _nearestEdgeIndex(List<DigitalEdge> edges, double seconds) {
  if (edges.isEmpty) return null;
  var low = 0;
  var high = edges.length;
  while (low < high) {
    final middle = (low + high) >> 1;
    if (edges[middle].seconds < seconds) {
      low = middle + 1;
    } else {
      high = middle;
    }
  }
  if (low == 0) return 0;
  if (low >= edges.length) return edges.length - 1;
  final before = edges[low - 1];
  final after = edges[low];
  return (seconds - before.seconds).abs() <= (after.seconds - seconds).abs()
      ? low - 1
      : low;
}

/// Number of edges whose time lies in the closed interval [from, to].
int _countEdgesInRange(List<DigitalEdge> edges, double from, double to) {
  var low = 0;
  var high = edges.length;
  while (low < high) {
    final middle = (low + high) >> 1;
    if (edges[middle].seconds < from) {
      low = middle + 1;
    } else {
      high = middle;
    }
  }
  final first = low;
  low = first;
  high = edges.length;
  while (low < high) {
    final middle = (low + high) >> 1;
    if (edges[middle].seconds <= to) {
      low = middle + 1;
    } else {
      high = middle;
    }
  }
  return low - first;
}

/// Level of every target line at each edge of a reference line.
///
/// This is the primary relationship query: it shows whether a data line is
/// stable at a clock edge and how close the target edges are to that edge.
/// [windowSeconds] limits the target edges counted around each reference
/// edge; `0` reports levels only.
Map<String, dynamic> analyzerLevelsAtEdges(
  DigitalCapture capture, {
  required int referenceChannel,
  required List<int> targetChannels,
  String edge = 'both',
  List<String?> labels = const <String?>[],
  double windowSeconds = 0,
  int maxReferenceEdges = 100,
}) {
  final referenceName = digitalChannelName(referenceChannel);
  final referenceList = digitalEdgeList(capture, referenceChannel);
  final referenceLabel = _labelFor(labels, referenceChannel);
  if (referenceList == null) {
    return <String, dynamic>{
      'error':
          'The reference line $referenceName has no data in the current '
          'digital acquisition.',
    };
  }
  final referenceEdges = digitalEdges(
    capture,
    referenceChannel,
    edge: edge,
    maxEdges: maxReferenceEdges,
    edgeList: referenceList,
  );
  if (referenceEdges.edges.isEmpty) {
    return <String, dynamic>{
      'channel': referenceName,
      'label': referenceLabel,
      'edge': edge,
      'error':
          'The reference line $referenceName has no matching edges in the '
          'current acquisition.',
    };
  }
  final window = windowSeconds > 0 && windowSeconds.isFinite
      ? windowSeconds
      : 0.0;
  final targets = <Map<String, dynamic>>[];
  for (final target in targetChannels) {
    final targetName = digitalChannelName(target);
    final targetLabel = _labelFor(labels, target);
    final targetList = digitalEdgeList(capture, target);
    if (targetList == null) {
      targets.add(<String, dynamic>{
        'channel': targetName,
        'label': targetLabel,
        'hasData': false,
      });
      continue;
    }
    final allTargetEdges = digitalEdges(
      capture,
      target,
      edge: 'both',
      maxEdges: 1 << 30,
      edgeList: targetList,
    ).edges;
    var highCount = 0;
    var lowCount = 0;
    var edgesWithinWindow = 0;
    final nearestDistances = <double>[];
    for (final reference in referenceEdges.edges) {
      if (capture.levelAtSample(target, reference.sample)) {
        highCount++;
      } else {
        lowCount++;
      }
      final nearestIndex = _nearestEdgeIndex(allTargetEdges, reference.seconds);
      if (nearestIndex != null) {
        final distance =
            (allTargetEdges[nearestIndex].seconds - reference.seconds).abs();
        if (distance <= window) nearestDistances.add(distance);
      }
      if (window > 0) {
        edgesWithinWindow += _countEdgesInRange(
          allTargetEdges,
          reference.seconds - window,
          reference.seconds + window,
        );
      }
    }
    final samples = referenceEdges.edges.length;
    targets.add(<String, dynamic>{
      'channel': targetName,
      'label': targetLabel,
      'hasData': true,
      'samples': samples,
      'highCount': highCount,
      'lowCount': lowCount,
      'highPercent': samples > 0 ? highCount * 100 / samples : null,
      'edgesWithinWindow': edgesWithinWindow,
      'nearestEdgeWithinWindowCount': nearestDistances.length,
      'nearestEdgeSeconds': timingStatistics(nearestDistances)?.toJson(),
      'timingResolutionSeconds': _resolutionSeconds(targetList),
      'capped': targetList.capped,
    });
  }
  return <String, dynamic>{
    'referenceChannel': referenceName,
    'referenceLabel': referenceLabel,
    'edge': edge,
    'referenceEdgeCount': referenceEdges.totalCount,
    'analyzedReferenceEdges': referenceEdges.edges.length,
    'referenceEdgesTruncated': referenceEdges.truncated,
    'windowSeconds': window,
    'referenceTimingResolutionSeconds': referenceEdges.resolutionSeconds,
    'targets': targets,
  };
}

String? _labelFor(List<String?> labels, int channel) {
  if (channel < 0 || channel >= labels.length) return null;
  final label = labels[channel]?.trim();
  return label == null || label.isEmpty ? null : label;
}

/// Signed delay between every edge of line A and the nearest edge of line B.
///
/// A positive delta means the edge of B occurs after the edge of A; a
/// negative delta means B leads. The result is the basis for signal-delay and
/// runtime-difference conclusions.
Map<String, dynamic> analyzerEdgeDelayStatistics(
  DigitalCapture capture, {
  required int channelA,
  required int channelB,
  String edgeA = 'rising',
  String edgeB = 'rising',
  double? startSeconds,
  double? endSeconds,
  int maxEdges = 100,
}) {
  final nameA = digitalChannelName(channelA);
  final nameB = digitalChannelName(channelB);
  final listA = digitalEdgeList(capture, channelA);
  final listB = digitalEdgeList(capture, channelB);
  if (listA == null) {
    return <String, dynamic>{
      'error': 'The line $nameA has no data in the current acquisition.',
    };
  }
  if (listB == null) {
    return <String, dynamic>{
      'error': 'The line $nameB has no data in the current acquisition.',
    };
  }
  final edgesA = digitalEdges(
    capture,
    channelA,
    edge: edgeA,
    startSeconds: startSeconds,
    endSeconds: endSeconds,
    maxEdges: maxEdges,
    edgeList: listA,
  );
  if (edgesA.edges.isEmpty) {
    return <String, dynamic>{
      'channelA': nameA,
      'channelB': nameB,
      'edgeA': edgeA,
      'edgeB': edgeB,
      'error': 'The line $nameA has no $edgeA edges in the requested range.',
    };
  }
  final edgesB = digitalEdges(
    capture,
    channelB,
    edge: edgeB,
    maxEdges: 1 << 30,
    edgeList: listB,
  ).edges;
  if (edgesB.isEmpty) {
    return <String, dynamic>{
      'channelA': nameA,
      'channelB': nameB,
      'edgeA': edgeA,
      'edgeB': edgeB,
      'error':
          'The line $nameB has no $edgeB edges. A constant line has no '
          'edge delay to measure.',
    };
  }
  final deltas = <double>[];
  final pairs = <Map<String, dynamic>>[];
  var bBeforeA = 0;
  var bAfterA = 0;
  for (var index = 0; index < edgesA.edges.length; index++) {
    final edge = edgesA.edges[index];
    final nearestIndex = _nearestEdgeIndex(edgesB, edge.seconds);
    if (nearestIndex == null) continue;
    final edgeBAt = edgesB[nearestIndex];
    final delta = edgeBAt.seconds - edge.seconds;
    deltas.add(delta);
    if (delta < 0) {
      bBeforeA++;
    } else {
      bAfterA++;
    }
    if (pairs.length < 20) {
      pairs.add(<String, dynamic>{
        'indexA': index,
        'timeASeconds': edge.seconds,
        'sampleA': edge.sample,
        'timeBSeconds': edgeBAt.seconds,
        'sampleB': edgeBAt.sample,
        'deltaSeconds': delta,
      });
    }
  }
  final statistics = timingStatistics(deltas);
  final absolute = timingStatistics(deltas.map((delta) => delta.abs()));
  final resolution = _maxNullable(
    _resolutionSeconds(listA),
    _resolutionSeconds(listB),
  );
  return <String, dynamic>{
    'channelA': nameA,
    'channelB': nameB,
    'edgeA': edgeA,
    'edgeB': edgeB,
    'analyzedEdges': deltas.length,
    'channelAEdgeCount': edgesA.totalCount,
    'channelAEdgesTruncated': edgesA.truncated,
    'channelAEdgesCapped': listA.capped,
    'channelBEdgesCapped': listB.capped,
    'deltaStatisticsSeconds': statistics?.toJson(),
    'absoluteDeltaStatisticsSeconds': absolute?.toJson(),
    'bBeforeA': bBeforeA,
    'bAfterA': bAfterA,
    'pairs': pairs,
    'timingResolutionSeconds': resolution,
  };
}

/// Time difference between one selected edge of line A and the nearest edge
/// of line B.
Map<String, dynamic> analyzerEdgeDelta(
  DigitalCapture capture, {
  required int channelA,
  required int channelB,
  String edgeA = 'rising',
  String edgeB = 'rising',
  int edgeIndex = 0,
  double? startSeconds,
  double? endSeconds,
}) {
  final nameA = digitalChannelName(channelA);
  final nameB = digitalChannelName(channelB);
  final listA = digitalEdgeList(capture, channelA);
  final listB = digitalEdgeList(capture, channelB);
  if (listA == null) {
    return <String, dynamic>{
      'error': 'The line $nameA has no data in the current acquisition.',
    };
  }
  if (listB == null) {
    return <String, dynamic>{
      'error': 'The line $nameB has no data in the current acquisition.',
    };
  }
  if (edgeIndex < 0) {
    return <String, dynamic>{'error': 'edgeIndex must be zero or greater.'};
  }
  final edgesA = digitalEdges(
    capture,
    channelA,
    edge: edgeA,
    startSeconds: startSeconds,
    endSeconds: endSeconds,
    maxEdges: edgeIndex + 1,
    edgeList: listA,
  );
  if (edgesA.edges.length <= edgeIndex) {
    return <String, dynamic>{
      'channelA': nameA,
      'channelB': nameB,
      'edgeA': edgeA,
      'edgeB': edgeB,
      'edgeIndex': edgeIndex,
      'availableEdges': edgesA.totalCount,
      'error':
          'Edge $edgeIndex of $nameA is not available in the requested '
          'range; found ${edgesA.totalCount} matching edge(s).',
    };
  }
  final edgeAAt = edgesA.edges[edgeIndex];
  final edgesB = digitalEdges(
    capture,
    channelB,
    edge: edgeB,
    maxEdges: 1 << 30,
    edgeList: listB,
  ).edges;
  final nearestIndex = _nearestEdgeIndex(edgesB, edgeAAt.seconds);
  if (nearestIndex == null) {
    return <String, dynamic>{
      'channelA': nameA,
      'channelB': nameB,
      'edgeA': edgeA,
      'edgeB': edgeB,
      'error': 'The line $nameB has no $edgeB edges.',
    };
  }
  final edgeBAt = edgesB[nearestIndex];
  return <String, dynamic>{
    'channelA': nameA,
    'channelB': nameB,
    'edgeA': edgeA,
    'edgeB': edgeB,
    'edgeIndex': edgeIndex,
    'timeASeconds': edgeAAt.seconds,
    'sampleA': edgeAAt.sample,
    'timeBSeconds': edgeBAt.seconds,
    'sampleB': edgeBAt.sample,
    'deltaSeconds': edgeBAt.seconds - edgeAAt.seconds,
    'bBeforeA': edgeBAt.seconds < edgeAAt.seconds,
    'channelAEdgesCapped': listA.capped,
    'channelBEdgesCapped': listB.capped,
    'timingResolutionSeconds': _maxNullable(
      _resolutionSeconds(listA),
      _resolutionSeconds(listB),
    ),
  };
}

/// High and low pulse widths of one line.
Map<String, dynamic> analyzerPulseWidthStatistics(
  DigitalCapture capture,
  int channel, {
  double? startSeconds,
  double? endSeconds,
  int maxPulses = 10000,
}) {
  final name = digitalChannelName(channel);
  final edges = digitalEdgeList(capture, channel);
  if (edges == null) {
    return <String, dynamic>{
      'error': 'The line $name has no data in the current acquisition.',
    };
  }
  final highWidths = <double>[];
  final lowWidths = <double>[];
  final cap = maxPulses <= 0 ? 0 : maxPulses;

  bool inWindow(int startSample, int endSample) {
    final start = edges.timeForSample(startSample);
    final end = edges.timeForSample(endSample);
    if (startSeconds != null && start < startSeconds) return false;
    if (endSeconds != null && end > endSeconds) return false;
    return true;
  }

  for (final sample in edges.risingSamples) {
    final nextFalling = _firstGreater(edges.fallingSamples, sample);
    if (nextFalling == null || !inWindow(sample, nextFalling)) continue;
    final width = (nextFalling - sample) * edges.sampleIntervalSeconds;
    if (width <= 0) continue;
    if (cap == 0 || highWidths.length < cap) highWidths.add(width);
  }
  for (final sample in edges.fallingSamples) {
    final nextRising = _firstGreater(edges.risingSamples, sample);
    if (nextRising == null || !inWindow(sample, nextRising)) continue;
    final width = (nextRising - sample) * edges.sampleIntervalSeconds;
    if (width <= 0) continue;
    if (cap == 0 || lowWidths.length < cap) lowWidths.add(width);
  }
  final highStatistics = timingStatistics(highWidths);
  final lowStatistics = timingStatistics(lowWidths);
  final highTotal = highWidths.fold<double>(0, (sum, value) => sum + value);
  final lowTotal = lowWidths.fold<double>(0, (sum, value) => sum + value);
  final total = highTotal + lowTotal;
  return <String, dynamic>{
    'channel': name,
    'highPulseWidthSeconds': highStatistics?.toJson(),
    'lowPulseWidthSeconds': lowStatistics?.toJson(),
    'dutyPercent': total > 0 ? highTotal * 100 / total : null,
    'analyzedPulses': highWidths.length + lowWidths.length,
    'timingResolutionSeconds': _resolutionSeconds(edges),
    'capped': edges.capped,
  };
}

/// Period statistics of one line for the requested edge polarity.
Map<String, dynamic> analyzerPeriodStatistics(
  DigitalCapture capture,
  int channel, {
  String edge = 'rising',
  double? startSeconds,
  double? endSeconds,
  int maxEdges = 10000,
}) {
  final name = digitalChannelName(channel);
  final edges = digitalEdgeList(capture, channel);
  if (edges == null) {
    return <String, dynamic>{
      'error': 'The line $name has no data in the current acquisition.',
    };
  }
  final series = digitalEdges(
    capture,
    channel,
    edge: edge,
    startSeconds: startSeconds,
    endSeconds: endSeconds,
    maxEdges: maxEdges,
    edgeList: edges,
  );
  if (series.edges.length < 2) {
    return <String, dynamic>{
      'channel': name,
      'edge': edge,
      'edgeCount': series.totalCount,
      'error':
          'At least two $edge edges are needed to measure a period; found '
          '${series.totalCount}.',
    };
  }
  final periods = <double>[
    for (var index = 1; index < series.edges.length; index++)
      series.edges[index].seconds - series.edges[index - 1].seconds,
  ].where((period) => period > 0).toList(growable: false);
  final statistics = timingStatistics(periods);
  return <String, dynamic>{
    'channel': name,
    'edge': edge,
    'edgeCount': series.totalCount,
    'analyzedPeriods': periods.length,
    'periodSeconds': statistics?.toJson(),
    'frequencyHz': statistics != null && statistics.mean > 0
        ? 1 / statistics.mean
        : null,
    'edgeCountTruncated': series.truncated,
    'timingResolutionSeconds': series.resolutionSeconds,
    'capped': edges.capped,
  };
}

/// Structured summary of a protocol decode for the analyzer tools.
Map<String, dynamic> analyzerDecodeSummary(
  ProtocolDecodeResult decode, {
  ProtocolDetection? detection,
  List<String?> labels = const <String?>[],
  int maxItems = 40,
  Map<String, dynamic>? boundary,
}) {
  final assignment = decode.assignment;
  final roles = <Map<String, dynamic>>[
    for (final entry in assignment.channels.entries)
      <String, dynamic>{
        'role': protocolRoleDisplayLabel(entry.key, assignment),
        'channel': digitalChannelName(entry.value),
        'label': _labelFor(labels, entry.value),
      },
  ];
  final items = decode.items;
  final cap = maxItems <= 0 ? 0 : maxItems;
  final shown = cap == 0 ? items.length : math.min(items.length, cap);
  return <String, dynamic>{
    'protocol': assignment.protocol.label,
    if (assignment.protocol == DigitalProtocol.can ||
        assignment.protocol == DigitalProtocol.canFd)
      'lineMode': assignment.hasRole(ProtocolRole.canLow)
          ? 'differential'
          : 'single',
    if (assignment.protocol == DigitalProtocol.canFd)
      'canFd': <String, dynamic>{
        'classicFrames': items
            .where((item) => item.metadata['format'] == 'classic')
            .length,
        'fdFrames': items
            .where((item) => item.metadata['format'] == 'fd')
            .length,
        'brsFrames': items.where((item) => item.metadata['brs'] == true).length,
        'errorFrames': items
            .where((item) => item.metadata['kind'] == 'errorFrame')
            .length,
      },
    'roles': roles,
    'settings': <String, dynamic>{
      for (final entry in assignment.settings.entries)
        entry.key: _jsonSafe(entry.value),
    },
    if (boundary != null) 'boundary': boundary,
    'frameCount': decode.frameCount,
    'framesPerSecond': decode.framesPerSecond,
    'wordLength': decode.wordLength,
    'warnings': decode.warnings,
    'decodedItemCount': items.length,
    'decodedItemsTruncated': items.length > shown,
    'decodedItems': <Map<String, dynamic>>[
      for (var index = 0; index < shown; index++)
        <String, dynamic>{
          'index': index + 1,
          'channel': digitalChannelName(items[index].channel),
          'role': protocolRoleDisplayLabel(items[index].role, assignment),
          'startSeconds': items[index].startSeconds,
          'endSeconds': items[index].endSeconds,
          'durationSeconds': items[index].durationSeconds,
          'label': items[index].label,
          'value': items[index].value,
          'hexValue': items[index].value == null
              ? null
              : _formatHex(items[index].value!),
          'bitCount': items[index].bitCount,
          'metadata': _jsonSafe(_aiMetadata(items[index].metadata)),
        },
    ],
    if (detection != null)
      'detection': <String, dynamic>{
        'confidence': detection.confidence,
        'evidence': detection.evidence,
        'warnings': detection.warnings,
      },
  };
}

int? _firstGreater(List<int> values, int value) {
  var low = 0;
  var high = values.length;
  while (low < high) {
    final middle = (low + high) >> 1;
    if (values[middle] <= value) {
      low = middle + 1;
    } else {
      high = middle;
    }
  }
  return low < values.length ? values[low] : null;
}

String _formatHex(int value) {
  final hex = value.toRadixString(16).toUpperCase();
  return '0x${hex.length.isOdd ? '0$hex' : hex}';
}

Map<String, Object?> _aiMetadata(Map<String, Object?> metadata) =>
    <String, Object?>{
      for (final entry in metadata.entries)
        if (entry.key != 'fieldRanges') entry.key: entry.value,
    };

Object? _jsonSafe(Object? value) {
  if (value == null || value is String || value is bool || value is num) {
    return value;
  }
  if (value is Iterable) {
    return <Object?>[for (final entry in value) _jsonSafe(entry)];
  }
  if (value is Map) {
    return <String, Object?>{
      for (final entry in value.entries)
        entry.key.toString(): _jsonSafe(entry.value),
    };
  }
  return value.toString();
}

double? _maxNullable(double? first, double? second) {
  if (first == null) return second;
  if (second == null) return first;
  return math.max(first, second);
}
