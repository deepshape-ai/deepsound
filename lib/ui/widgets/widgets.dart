import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

class GradientScaffold extends StatelessWidget {
  const GradientScaffold({
    super.key,
    required this.child,
    this.appBar,
    this.bottom,
    this.strongMist = false,
    this.extendBody = false,
  });

  final Widget child;
  final PreferredSizeWidget? appBar;
  final Widget? bottom;
  final bool strongMist;
  final bool extendBody;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: strongMist
            ? AppColors.strongMistGradient
            : AppColors.softMistGradient,
      ),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        extendBody: extendBody,
        appBar: appBar,
        body: child,
        bottomNavigationBar: bottom,
      ),
    );
  }
}

class SurfaceCard extends StatelessWidget {
  const SurfaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.onTap,
    this.borderColor,
    this.backgroundColor,
    this.borderRadius = 22,
    this.glow = false,
    this.shadow = true,
  });

  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  final Color? borderColor;
  final Color? backgroundColor;
  final double borderRadius;
  final bool glow;
  final bool shadow;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(borderRadius);
    final card = AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      padding: padding,
      decoration: BoxDecoration(
        color: backgroundColor ?? Colors.white.withValues(alpha: 0.94),
        borderRadius: radius,
        border: Border.all(color: borderColor ?? AppColors.border),
        boxShadow: !shadow
            ? const []
            : glow
            ? [
                BoxShadow(
                  color: AppColors.accent.withValues(alpha: 0.14),
                  blurRadius: 24,
                  offset: const Offset(0, 8),
                ),
                ...AppColors.cardShadow,
              ]
            : AppColors.cardShadow,
      ),
      child: Material(color: Colors.transparent, child: child),
    );
    if (onTap == null) return card;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        splashColor: AppColors.accent.withValues(alpha: 0.08),
        highlightColor: AppColors.accent.withValues(alpha: 0.04),
        child: card,
      ),
    );
  }
}

/// Brand mark matching the v3 Penpot design: soft lavender circle with 5 vertical
/// deep-plum needle bars.
class DeepsoundBrandIcon extends StatelessWidget {
  const DeepsoundBrandIcon({
    super.key,
    this.size = 36,
    this.backgroundColor = AppColors.accentSoft,
    this.barColor = AppColors.accent,
  });

  final double size;
  final Color backgroundColor;
  final Color barColor;

  @override
  Widget build(BuildContext context) {
    final heights = [0.30, 0.52, 0.66, 0.44, 0.28];
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: backgroundColor,
        shape: BoxShape.circle,
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < heights.length; i++) ...[
            if (i > 0) SizedBox(width: size * 0.055),
            Container(
              width: math.max(1.8, size * 0.062),
              height: size * heights[i],
              decoration: BoxDecoration(
                color: barColor,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Fine 2px vertical needle waveform used by live recording and playback scrubbers.
class NeedleWaveform extends StatelessWidget {
  const NeedleWaveform({
    super.key,
    this.barCount = 44,
    this.height = 44,
    this.progress = 0.0,
    this.phase = 0,
    this.activeColor = AppColors.accent,
    this.inactiveColor = AppColors.border,
    this.playheadColor,
    this.onSeek,
  });

  final int barCount;
  final double height;
  final double progress;
  final int phase;
  final Color activeColor;
  final Color inactiveColor;
  final Color? playheadColor;
  final ValueChanged<double>? onSeek;

  static const List<double> _basePattern = [
    0.22,
    0.34,
    0.28,
    0.48,
    0.66,
    0.42,
    0.78,
    0.92,
    0.58,
    0.44,
    0.72,
    0.98,
    0.64,
    0.46,
    0.84,
    0.60,
    0.38,
    0.74,
    0.90,
    0.52,
    0.68,
    0.40,
    0.30,
    0.55,
  ];

  void _handleTouch(Offset localPosition, double width) {
    if (onSeek == null || width <= 0) return;
    onSeek!((localPosition.dx / width).clamp(0.0, 1.0));
  }

  @override
  Widget build(BuildContext context) {
    final clamped = progress.clamp(0.0, 1.0);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : barCount * 6.0;
        final paint = SizedBox(
          width: width,
          height: height,
          child: CustomPaint(
            painter: _NeedleWaveformPainter(
              barCount: barCount,
              progress: clamped,
              phase: phase,
              activeColor: activeColor,
              inactiveColor: inactiveColor,
              playheadColor: playheadColor,
            ),
          ),
        );
        if (onSeek == null) return paint;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => _handleTouch(d.localPosition, width),
          onHorizontalDragUpdate: (d) => _handleTouch(d.localPosition, width),
          child: paint,
        );
      },
    );
  }
}

class _NeedleWaveformPainter extends CustomPainter {
  _NeedleWaveformPainter({
    required this.barCount,
    required this.progress,
    required this.phase,
    required this.activeColor,
    required this.inactiveColor,
    this.playheadColor,
  });

  final int barCount;
  final double progress;
  final int phase;
  final Color activeColor;
  final Color inactiveColor;
  final Color? playheadColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (barCount <= 0 || size.width <= 0 || size.height <= 0) return;
    const strokeWidth = 2.0;
    final step = barCount == 1 ? 0.0 : (size.width - strokeWidth) / (barCount - 1);
    final midY = size.height / 2;
    final activeBars = (progress * barCount).round();
    final activePaint = Paint()
      ..color = activeColor
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    final inactivePaint = Paint()
      ..color = inactiveColor
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    const pattern = NeedleWaveform._basePattern;
    for (var i = 0; i < barCount; i++) {
      final idx = (i + phase) % pattern.length;
      // Taper gently at the left/right edges for the airy Misty Purple silhouette.
      final edgeDist = math.min(i, barCount - 1 - i) / math.max(1, barCount * 0.25);
      final envelope = 0.45 + 0.55 * edgeDist.clamp(0.0, 1.0);
      final barHeight = math.max(
        4.0,
        size.height * pattern[idx] * envelope,
      );
      final x = strokeWidth / 2 + i * step;
      final isActive = i <= activeBars && progress > 0;
      canvas.drawLine(
        Offset(x, midY - barHeight / 2),
        Offset(x, midY + barHeight / 2),
        isActive ? activePaint : inactivePaint,
      );
    }

    if (playheadColor != null && progress > 0 && progress < 1) {
      final px = (strokeWidth / 2 + progress * (size.width - strokeWidth))
          .clamp(strokeWidth, size.width - strokeWidth);
      final headPaint = Paint()
        ..color = playheadColor!
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(
        Offset(px, 2),
        Offset(px, size.height - 2),
        headPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _NeedleWaveformPainter old) =>
      old.barCount != barCount ||
      old.progress != progress ||
      old.phase != phase ||
      old.activeColor != activeColor ||
      old.inactiveColor != inactiveColor ||
      old.playheadColor != playheadColor;
}

class StatusPill extends StatelessWidget {
  const StatusPill({
    super.key,
    required this.label,
    required this.color,
    this.icon,
    this.backgroundColor,
  });

  final String label;
  final Color color;
  final IconData? icon;
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: backgroundColor ?? color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: color),
            const SizedBox(width: 5),
          ] else ...[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
          ],
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.2,
            ),
          ),
        ],
      ),
    );
  }
}

class BatteryRing extends StatelessWidget {
  const BatteryRing({
    super.key,
    required this.percent,
    this.size = 88,
    this.charging = false,
  });

  final int percent;
  final double size;
  final bool charging;

  @override
  Widget build(BuildContext context) {
    final p = percent.clamp(0, 100) / 100.0;
    final color = percent > 50
        ? AppColors.mint
        : percent > 20
        ? AppColors.amber
        : AppColors.stopCrimson;

    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _RingPainter(progress: p, color: color),
        child: Padding(
          padding: EdgeInsets.all(size * 0.14),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (charging)
                  const Icon(
                    Icons.bolt_rounded,
                    color: AppColors.amber,
                    size: 14,
                  ),
                Text(
                  '$percent%',
                  style: TextStyle(
                    fontSize: size * 0.21,
                    height: 1,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  charging ? '充电中' : '电量',
                  style: TextStyle(
                    fontSize: size * 0.1,
                    height: 1,
                    color: AppColors.textMuted,
                    fontWeight: FontWeight.w500,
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

class _RingPainter extends CustomPainter {
  _RingPainter({required this.progress, required this.color});

  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width / 2 - 6;
    final bg = Paint()
      ..color = AppColors.accentSoft
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round;
    final fg = Paint()
      ..shader = SweepGradient(
        startAngle: -math.pi / 2,
        colors: [color.withValues(alpha: 0.45), color],
      ).createShader(Rect.fromCircle(center: c, radius: r))
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round;

    canvas.drawCircle(c, r, bg);
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: r),
      -math.pi / 2,
      2 * math.pi * progress,
      false,
      fg,
    );
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) =>
      old.progress != progress || old.color != color;
}

class AccentButton extends StatelessWidget {
  const AccentButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.filled = true,
    this.color,
    this.foregroundColor,
    this.backgroundColor,
    this.borderRadius = 999,
    this.expand = true,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool filled;
  final Color? color;
  final Color? foregroundColor;
  final Color? backgroundColor;
  final double borderRadius;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final c = color ?? AppColors.accent;
    final fg = foregroundColor ?? (filled ? Colors.white : c);
    final enabled = onPressed != null;
    final radius = BorderRadius.circular(borderRadius);
    final child = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 18, color: fg),
          const SizedBox(width: 8),
        ],
        Flexible(
          child: Text(
            label,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: fg,
              fontWeight: FontWeight.w600,
              fontSize: 14,
            ),
          ),
        ),
      ],
    );

    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onPressed,
          borderRadius: radius,
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: radius,
              color: filled
                  ? (backgroundColor ?? c)
                  : (backgroundColor ?? AppColors.pillSoft),
              border: filled
                  ? null
                  : Border.all(
                      color: color != null
                          ? c.withValues(alpha: 0.35)
                          : AppColors.border,
                    ),
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: expand ? 16 : 18,
                vertical: 13,
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

class InfoRow extends StatelessWidget {
  const InfoRow({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                color: AppColors.textMuted,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10, top: 4, left: 2),
      child: Text(
        text,
        style: const TextStyle(
          color: AppColors.textSecondary,
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}
