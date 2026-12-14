import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:google_fonts/google_fonts.dart';

/// Shared look for the subscription screens: deep navy with purple/gold glow,
/// glass cards, gradient buttons and a membership card.
abstract class Premium {
  Premium._();

  static const bg = Color(0xFF0B0818);
  static const purple = Color(0xFF7B1FE0);
  static const violet = Color(0xFF9B6BFF);
  static const gold = Color(0xFFE9C46A);
  static const goldDeep = Color(0xFFB8862B);
  static const green = Color(0xFF2ECC71);
  static const amber = Color(0xFFE0A11F);

  static const goldGradient = LinearGradient(
    colors: [Color(0xFFF7E3A1), gold, goldDeep],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const purpleGradient = LinearGradient(
    colors: [Color(0xFFA46BFF), purple, Color(0xFF5A12B0)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static TextStyle label({Color color = Colors.white38}) => GoogleFonts.poppins(
        fontSize: 10.sp,
        fontWeight: FontWeight.w600,
        letterSpacing: 1.6,
        color: color,
      );
}

/// Full-screen background with soft glows; always fills the screen.
class PremiumBackground extends StatelessWidget {
  final Widget child;
  final Color glow;
  const PremiumBackground({
    super.key,
    required this.child,
    this.glow = Premium.purple,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Premium.bg,
      child: Stack(
        children: [
          Positioned(
            top: -140.h,
            left: -80.w,
            right: -80.w,
            child: _Glow(color: glow, size: 420.w, opacity: 0.35),
          ),
          Positioned(
            bottom: -160.h,
            right: -120.w,
            child: _Glow(color: Premium.gold, size: 340.w, opacity: 0.10),
          ),
          Positioned.fill(child: child),
        ],
      ),
    );
  }
}

class _Glow extends StatelessWidget {
  final Color color;
  final double size;
  final double opacity;
  const _Glow({required this.color, required this.size, required this.opacity});

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 600),
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [
            color.withValues(alpha: opacity),
            color.withValues(alpha: 0)
          ],
        ),
      ),
    );
  }
}

/// Frosted card with a hairline border.
class GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final Color? borderColor;
  const GlassCard(
      {super.key, required this.child, this.padding, this.borderColor});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: padding ?? EdgeInsets.all(18.w),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20.r),
        gradient: LinearGradient(
          colors: [
            Colors.white.withValues(alpha: 0.07),
            Colors.white.withValues(alpha: 0.02),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border.all(
          color: borderColor ?? Colors.white.withValues(alpha: 0.09),
        ),
      ),
      child: child,
    );
  }
}

/// Primary (gradient + glow) or secondary (outlined) button.
class PremiumButton extends StatelessWidget {
  final String text;
  final VoidCallback? onTap;
  final bool primary;
  final bool gold;
  final IconData? icon;
  final bool loading;

  const PremiumButton({
    super.key,
    required this.text,
    required this.onTap,
    this.primary = true,
    this.gold = false,
    this.icon,
    this.loading = false,
  });

  @override
  Widget build(BuildContext context) {
    final gradient = gold ? Premium.goldGradient : Premium.purpleGradient;
    final fg = primary && gold ? const Color(0xFF2A1A00) : Colors.white;
    return GestureDetector(
      onTap: loading ? null : onTap,
      child: Container(
        height: 54.h,
        width: double.infinity,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16.r),
          gradient: primary ? gradient : null,
          color: primary ? null : Colors.white.withValues(alpha: 0.04),
          border: primary
              ? null
              : Border.all(color: Colors.white.withValues(alpha: 0.14)),
          boxShadow: primary
              ? [
                  BoxShadow(
                    color: (gold ? Premium.gold : Premium.purple)
                        .withValues(alpha: 0.35),
                    blurRadius: 22,
                    offset: const Offset(0, 8),
                  ),
                ]
              : null,
        ),
        child: loading
            ? SizedBox(
                width: 20.w,
                height: 20.w,
                child: CircularProgressIndicator(strokeWidth: 2, color: fg),
              )
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    text,
                    style: GoogleFonts.poppins(
                      fontSize: 15.sp,
                      fontWeight: FontWeight.w600,
                      color: fg,
                    ),
                  ),
                  if (icon != null) ...[
                    SizedBox(width: 8.w),
                    Icon(icon, size: 18.sp, color: fg),
                  ],
                ],
              ),
      ),
    );
  }
}

/// Text painted with the gold gradient.
class GoldText extends StatelessWidget {
  final String text;
  final TextStyle style;
  final TextAlign? align;
  const GoldText(this.text, {super.key, required this.style, this.align});

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      shaderCallback: (r) => Premium.goldGradient.createShader(r),
      child: Text(text,
          textAlign: align, style: style.copyWith(color: Colors.white)),
    );
  }
}

/// Credit-card style membership card.
class MembershipCard extends StatelessWidget {
  final String planName;
  final String memberName;
  final String statusLabel;
  final String? validThrough;
  final String priceLabel;
  final String? assetPath;

  const MembershipCard({
    super.key,
    required this.planName,
    required this.memberName,
    required this.statusLabel,
    required this.priceLabel,
    this.validThrough,
    this.assetPath,
  });

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 1.62,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22.r),
          gradient: const LinearGradient(
            colors: [Color(0xFF3B1F7A), Color(0xFF1E1244), Color(0xFF120B2A)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          border: Border.all(color: Premium.gold.withValues(alpha: 0.55)),
          boxShadow: [
            BoxShadow(
              color: Premium.purple.withValues(alpha: 0.35),
              blurRadius: 30,
              offset: const Offset(0, 14),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(22.r),
          child: Stack(
            children: [
              // Decorative rings
              Positioned(
                right: -60.w,
                top: -60.w,
                child: _Ring(size: 200.w),
              ),
              Positioned(
                right: -20.w,
                top: -20.w,
                child: _Ring(size: 120.w),
              ),
              Padding(
                padding: EdgeInsets.all(20.w),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (assetPath != null)
                          Image.asset(assetPath!,
                              width: 30.w,
                              height: 30.w,
                              errorBuilder: (_, __, ___) =>
                                  const SizedBox.shrink()),
                        if (assetPath != null) SizedBox(width: 10.w),
                        Text('ELITE TRADING',
                            style: Premium.label(color: Colors.white70)),
                        const Spacer(),
                        Container(
                          padding: EdgeInsets.symmetric(
                              horizontal: 10.w, vertical: 4.h),
                          decoration: BoxDecoration(
                            gradient: Premium.goldGradient,
                            borderRadius: BorderRadius.circular(20.r),
                          ),
                          child: Text(
                            statusLabel,
                            style: GoogleFonts.poppins(
                              fontSize: 9.sp,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1,
                              color: const Color(0xFF2A1A00),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const Spacer(),
                    GoldText(
                      planName.toUpperCase(),
                      style: GoogleFonts.poppins(
                        fontSize: 28.sp,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 3,
                      ),
                    ),
                    Text('MEMBERSHIP', style: Premium.label()),
                    const Spacer(),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: _CardField(
                            label: 'MEMBER',
                            value: memberName,
                          ),
                        ),
                        if (validThrough != null)
                          _CardField(
                            label: 'VALID THRU',
                            value: validThrough!,
                            end: true,
                          ),
                      ],
                    ),
                    SizedBox(height: 4.h),
                    Text(priceLabel,
                        style: GoogleFonts.poppins(
                            fontSize: 11.sp, color: Colors.white54)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CardField extends StatelessWidget {
  final String label;
  final String value;
  final bool end;
  const _CardField(
      {required this.label, required this.value, this.end = false});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment:
          end ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        Text(label, style: Premium.label()),
        SizedBox(height: 2.h),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.poppins(
            fontSize: 13.sp,
            fontWeight: FontWeight.w600,
            color: Colors.white,
            letterSpacing: 0.5,
          ),
        ),
      ],
    );
  }
}

class _Ring extends StatelessWidget {
  final double size;
  const _Ring({required this.size});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border:
            Border.all(color: Premium.gold.withValues(alpha: 0.12), width: 1.2),
      ),
    );
  }
}

/// Spinning gradient arc around [child].
class SpinningRing extends StatefulWidget {
  final double size;
  final Widget child;
  const SpinningRing({super.key, required this.size, required this.child});

  @override
  State<SpinningRing> createState() => _SpinningRingState();
}

class _SpinningRingState extends State<SpinningRing>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          RotationTransition(
            turns: _c,
            child: CustomPaint(
              size: Size.square(widget.size),
              painter: _ArcPainter(),
            ),
          ),
          widget.child,
        ],
      ),
    );
  }
}

class _ArcPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final stroke = size.width * 0.035;
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = Colors.white.withValues(alpha: 0.06);
    canvas.drawCircle(rect.center, size.width / 2 - stroke, track);

    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..shader = const SweepGradient(
        colors: [Color(0x007B1FE0), Premium.violet, Premium.gold],
        stops: [0.0, 0.7, 1.0],
      ).createShader(rect);
    canvas.drawArc(rect.deflate(stroke), 0, math.pi * 1.5, false, arc);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Scale + fade in once when first built.
class PopIn extends StatelessWidget {
  final Widget child;
  final int delayMs;
  const PopIn({super.key, required this.child, this.delayMs = 0});

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 550 + delayMs),
      curve: Interval(delayMs / (550 + delayMs), 1, curve: Curves.easeOutBack),
      builder: (_, t, child) => Opacity(
        opacity: t.clamp(0.0, 1.0),
        child: Transform.scale(scale: 0.85 + 0.15 * t, child: child),
      ),
      child: child,
    );
  }
}
