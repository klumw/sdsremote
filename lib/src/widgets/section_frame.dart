import 'package:flutter/material.dart';

import '../app/app_theme.dart';

/// Recessed frame for grouped controls in SDS-Remote.
///
/// This widget is the single source of the GUI design rules: a uniform line,
/// a darker surface than the surrounding panel, and inner shadows cast from
/// the top-left light source. Named functional groups pass [title];
/// structural frames and self-explanatory clusters leave it null.
class SectionFrame extends StatelessWidget {
  const SectionFrame({
    super.key,
    this.title,
    required this.child,
    this.surfaceColor,
    this.borderColor,
    this.titleColor,
  });

  /// Legend drawn on the top line. Use a short English name for functional
  /// groups; leave null for structural frames.
  final String? title;

  /// Content shown inside the frame. The child determines the size; the
  /// frame is purely decorative and imposes no minimum size.
  final Widget child;

  /// Optional surface override for dialogs with a different palette.
  final Color? surfaceColor;

  /// Optional border override for dialogs with a different palette.
  final Color? borderColor;

  /// Optional legend color override for dialogs with a different palette.
  final Color? titleColor;

  /// Opaque surface, deliberately darker than the panel background.
  static const Color surface = Color(0xFF0E1E35);

  /// Width of the inner shadow bands along the top and left edges.
  static const double shadowBand = 5;

  @override
  Widget build(BuildContext context) {
    final resolvedSurface = surfaceColor ?? surface;
    final resolvedBorder = borderColor ?? AppColors.border;
    final resolvedTitle = titleColor ?? Colors.blueAccent;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: Container(
            decoration: BoxDecoration(
              color: resolvedSurface,
              border: Border.all(color: resolvedBorder),
              borderRadius: BorderRadius.circular(8),
            ),
            clipBehavior: Clip.antiAlias,
            // Light falls in from the top left, so the recess casts its
            // shadow along the top and left inner edges.
            child: Stack(
              children: [
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: _buildShadowBand(height: shadowBand),
                ),
                Positioned(
                  top: 0,
                  left: 0,
                  bottom: 0,
                  child: _buildShadowBand(width: shadowBand, horizontal: true),
                ),
              ],
            ),
          ),
        ),
        Padding(padding: const EdgeInsets.all(8.0), child: child),
        if (title != null)
          Positioned(
            top: -8,
            left: 10,
            child: Container(
              color: resolvedSurface,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                title!,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  color: resolvedTitle,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildShadowBand({
    double? width,
    double? height,
    bool horizontal = false,
  }) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: horizontal ? Alignment.centerLeft : Alignment.topCenter,
          end: horizontal ? Alignment.centerRight : Alignment.bottomCenter,
          colors: [Colors.black.withValues(alpha: 0.3), Colors.transparent],
        ),
      ),
    );
  }
}
