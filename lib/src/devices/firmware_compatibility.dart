/// Firmware compatibility check for the attached oscilloscope.
///
/// The `*IDN?` response of the SDS1000X-E series carries the firmware in its
/// fourth field. SDS1104X-E and SDS1204X-E report a version with a release
/// token such as `8.1.6.1.37R17`; the SDS1202X-E reports a plain version such
/// as `1.3.27`.
library;

import 'dart:math' as math;

/// Minimum firmware per officially supported oscilloscope model.
///
/// The keys are the models the application is tested with. Models that are not
/// listed here are not checked; the application may still work with them, but
/// their feature set is not verified and the start page warns about them.
const Map<String, String> minimumFirmwareVersions = <String, String>{
  'SDS1104X-E': '8.1.6.1.37R17',
  'SDS1204X-E': '8.1.6.1.37R17',
  'SDS1202X-E': '1.3.27',
};

/// A firmware version reported by the instrument.
///
/// Both the plain form `1.3.27` and the release form `8.1.6.1.37R17` are
/// supported. Segments are compared numerically from left to right; when the
/// numeric parts are equal, the release number decides. A version without a
/// release token counts as release 0.
class FirmwareVersion implements Comparable<FirmwareVersion> {
  const FirmwareVersion._(this.segments, this.release);

  /// Dot-separated numeric components, e.g. `[8, 1, 6, 1, 37]`.
  final List<int> segments;

  /// Release number after `R`, or null when the version has no release token.
  final int? release;

  static final RegExp _pattern = RegExp(
    r'^[vV]?(\d+(?:\.\d+)+)(?:[Rr](\d+))?$',
  );

  /// Parses `8.1.6.1.37R17` or `1.3.27`.
  ///
  /// Returns null when [value] is null, empty or uses an unknown format.
  static FirmwareVersion? tryParse(String? value) {
    if (value == null) return null;
    final Match? match = _pattern.firstMatch(value.trim());
    if (match == null) return null;
    final List<int> segments = match
        .group(1)!
        .split('.')
        .map(int.parse)
        .toList(growable: false);
    final String? releaseText = match.group(2);
    return FirmwareVersion._(
      segments,
      releaseText == null ? null : int.parse(releaseText),
    );
  }

  @override
  int compareTo(FirmwareVersion other) {
    final int length = math.max(segments.length, other.segments.length);
    for (var index = 0; index < length; index++) {
      final int own = index < segments.length ? segments[index] : 0;
      final int theirs = index < other.segments.length
          ? other.segments[index]
          : 0;
      if (own != theirs) return own.compareTo(theirs);
    }
    return (release ?? 0).compareTo(other.release ?? 0);
  }

  @override
  String toString() {
    final String base = segments.join('.');
    return release == null ? base : '${base}R$release';
  }
}

/// Result of the firmware check for one instrument.
class FirmwareCompatibility {
  const FirmwareCompatibility({
    required this.model,
    required this.version,
    required this.minimumVersion,
  });

  /// Model designation without the vendor prefix, e.g. `SDS1104X-E`.
  final String model;

  /// Firmware version reported by the instrument.
  final FirmwareVersion version;

  /// Lowest firmware version the application supports for [model].
  final FirmwareVersion minimumVersion;

  /// Whether the instrument firmware is older than [minimumVersion].
  bool get isOutdated => version.compareTo(minimumVersion) < 0;

  /// Warning shown below the version label on the start page.
  String get warningMessage =>
      'Firmware $version of the $model is outdated '
      '(minimum $minimumVersion).\nNot all features might work as expected.';
}

/// Checks the firmware of [model] against the supported minimum.
///
/// [model] may be the model field of `*IDN?` or the vendor-qualified name.
/// Returns null when the model is not in [minimumFirmwareVersions] or the
/// reported [firmwareVersion] cannot be parsed; the caller then shows no
/// warning instead of guessing.
FirmwareCompatibility? checkFirmwareCompatibility({
  required String? model,
  required String? firmwareVersion,
}) {
  final String? normalizedModel = _normalizeModel(model);
  if (normalizedModel == null) return null;
  final String? minimumText = minimumFirmwareVersions[normalizedModel];
  if (minimumText == null) return null;
  final FirmwareVersion? version = FirmwareVersion.tryParse(firmwareVersion);
  final FirmwareVersion? minimum = FirmwareVersion.tryParse(minimumText);
  if (version == null || minimum == null) return null;
  return FirmwareCompatibility(
    model: normalizedModel,
    version: version,
    minimumVersion: minimum,
  );
}

/// Warning shown on the start page when [model] is not one of the supported
/// oscilloscopes.
///
/// Returns null for a supported model or when no model designation can be
/// extracted, for example while the identity is still unknown.
String? unsupportedOscilloscopeWarning(String? model) {
  final String? normalized = _normalizeModel(model);
  if (normalized == null || minimumFirmwareVersions.containsKey(normalized)) {
    return null;
  }
  final String supported = minimumFirmwareVersions.keys.join(', ');
  return 'The detected oscilloscope "$normalized" is not officially '
      'supported. Only $supported are tested; some features may not work.';
}

/// Reduces a model designation to the bare `SDS…` token.
///
/// Accepts both `SDS1104X-E` and `Siglent Technologies SDS1104X-E`, ignoring
/// whitespace and letter case.
String? _normalizeModel(String? model) {
  if (model == null) return null;
  final String normalized = model.toUpperCase().replaceAll(RegExp(r'\s+'), '');
  final int index = normalized.indexOf('SDS');
  if (index < 0) return null;
  return normalized.substring(index);
}
