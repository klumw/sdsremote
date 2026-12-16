import 'dart:math' as math;

/// Result of a rate limit check.
class McpRateLimitDecision {
  const McpRateLimitDecision._({
    required this.allowed,
    required this.retryAfterSeconds,
  });

  const McpRateLimitDecision.allowed()
    : this._(allowed: true, retryAfterSeconds: 0);

  const McpRateLimitDecision.denied(int retryAfterSeconds)
    : this._(allowed: false, retryAfterSeconds: retryAfterSeconds);

  final bool allowed;

  /// Seconds until the next request may pass; zero when allowed.
  final int retryAfterSeconds;
}

/// Sliding-window request limiter keyed by token ID.
///
/// Each token gets [maxRequests] requests per [window]. The limiter is
/// in-memory and resets when the server stops or restarts.
class McpRateLimiter {
  McpRateLimiter({
    this.maxRequests = 120,
    this.window = const Duration(minutes: 1),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final int maxRequests;
  final Duration window;
  final DateTime Function() _now;
  final Map<String, List<DateTime>> _hits = {};

  /// Checks whether [tokenId] may perform one more request.
  McpRateLimitDecision check(String tokenId) {
    final current = _now();
    final cutoff = current.subtract(window);
    final hits = _hits.putIfAbsent(tokenId, () => []);
    while (hits.isNotEmpty && !hits.first.isAfter(cutoff)) {
      hits.removeAt(0);
    }
    if (hits.length >= maxRequests) {
      final remaining = hits.first.add(window).difference(current);
      final seconds = math.max(1, (remaining.inMilliseconds + 999) ~/ 1000);
      return McpRateLimitDecision.denied(seconds);
    }
    hits.add(current);
    return const McpRateLimitDecision.allowed();
  }

  /// Drops all recorded requests.
  void clear() => _hits.clear();
}
