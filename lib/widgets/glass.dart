import 'dart:ui';
import 'package:flutter/material.dart';
import '../theme/app_colors.dart';

/// "Liquid glass" building blocks, drawn with Flutter only (blur + tinted
/// gradient + light edge + soft shadow) so the look is identical on Android
/// and iOS and needs no extra package.

/// A frosted-glass surface: blurs whatever is behind it, adds a light tint,
/// a bright top-left edge highlight and a soft drop shadow.
class GlassContainer extends StatelessWidget {
  final Widget child;
  final double borderRadius;
  final double blur;
  final Color tint;
  final double opacity;
  final EdgeInsetsGeometry? padding;
  final bool shadow;

  const GlassContainer({
    super.key,
    required this.child,
    this.borderRadius = 24,
    this.blur = 18,
    this.tint = Colors.white,
    this.opacity = 0.62,
    this.padding,
    this.shadow = true,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(borderRadius);
    return Container(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: shadow
            ? [
                BoxShadow(
                  color: Colors.black.withOpacity(0.10),
                  blurRadius: 24,
                  offset: const Offset(0, 8),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              borderRadius: radius,
              // Light tint, a touch brighter toward the top-left like glass
              // catching light.
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  tint.withOpacity((opacity + 0.18).clamp(0.0, 1.0)),
                  tint.withOpacity(opacity),
                ],
              ),
              border: Border.all(color: Colors.white.withOpacity(0.75), width: 1.2),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Red glass button: glossy gradient, light edge and a soft red glow. Used for
/// the main actions (Pay Now, Add To Cart…).
class GlassButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final double height;
  final double borderRadius;
  final double fontSize;
  final bool filled; // false = light glass with red text

  const GlassButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.height = 48,
    this.borderRadius = 14,
    this.fontSize = 16,
    this.filled = true,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final radius = BorderRadius.circular(borderRadius);

    final List<Color> colors = !enabled
        ? [const Color(0xFFE2E2E2), const Color(0xFFCFCFCF)]
        : filled
            ? [AppColors.primary.withOpacity(0.92), AppColors.primary.withOpacity(0.80)]
            : [Colors.white.withOpacity(0.85), Colors.white.withOpacity(0.55)];

    final textColor = !enabled
        ? Colors.white
        : filled
            ? Colors.white
            : AppColors.primary;

    return GestureDetector(
      onTap: onPressed,
      child: Container(
        height: height,
        width: double.infinity,
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: enabled
              ? [
                  BoxShadow(
                    color: (filled ? AppColors.primary : Colors.black).withOpacity(filled ? 0.32 : 0.08),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ]
              : null,
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
            child: Stack(
              children: [
                Container(
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: colors,
                    ),
                    border: Border.all(color: Colors.white.withOpacity(0.55), width: 1.1),
                  ),
                ),
                // Glossy sheen across the top half.
                Positioned(
                  left: 0, right: 0, top: 0,
                  height: height * 0.5,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.white.withOpacity(enabled ? 0.38 : 0.25),
                          Colors.white.withOpacity(0.0),
                        ],
                      ),
                    ),
                  ),
                ),
                Center(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: fontSize,
                      fontWeight: FontWeight.w700,
                      color: textColor,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
