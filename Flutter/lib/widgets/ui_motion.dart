import 'dart:async';

import 'package:flutter/material.dart';

class RevealOnMount extends StatefulWidget {
  final Widget child;
  final Duration delay;
  final Duration duration;
  final Offset beginOffset;

  const RevealOnMount({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.duration = const Duration(milliseconds: 420),
    this.beginOffset = const Offset(0, .06),
  });

  @override
  State<RevealOnMount> createState() => _RevealOnMountState();
}

class _RevealOnMountState extends State<RevealOnMount> {
  bool _visible = false;
  Timer? _revealTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.delay == Duration.zero) {
        setState(() => _visible = true);
      } else {
        _revealTimer = Timer(widget.delay, () {
          if (mounted) setState(() => _visible = true);
        });
      }
    });
  }

  @override
  void dispose() {
    _revealTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.of(context).disableAnimations;
    if (reduce) return widget.child;
    return AnimatedSlide(
      offset: _visible ? Offset.zero : widget.beginOffset,
      duration: widget.duration,
      curve: Curves.easeOutCubic,
      child: AnimatedOpacity(
        opacity: _visible ? 1 : 0,
        duration: widget.duration,
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}

class PremiumPressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final BorderRadius borderRadius;

  const PremiumPressable({
    super.key,
    required this.child,
    this.onTap,
    this.borderRadius = const BorderRadius.all(Radius.circular(18)),
  });

  @override
  State<PremiumPressable> createState() => _PremiumPressableState();
}

class _PremiumPressableState extends State<PremiumPressable> {
  bool _pressed = false;
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.of(context).disableAnimations;
    final scale = reduce ? 1.0 : (_pressed ? .975 : (_hovered ? 1.012 : 1.0));

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: AnimatedScale(
        scale: scale,
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOutCubic,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: widget.borderRadius,
            onTap: widget.onTap,
            onTapDown: (_) => setState(() => _pressed = true),
            onTapCancel: () => setState(() => _pressed = false),
            onTapUp: (_) => setState(() => _pressed = false),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// Shared metallic surface for both storefront and administration.
class MetalSurface extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final double radius;
  final bool dark;
  const MetalSurface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.margin,
    this.radius = 24,
    this.dark = true,
  });

  @override
  Widget build(BuildContext context) {
    final corners = BorderRadius.circular(radius);
    final reduce = MediaQuery.of(context).disableAnimations;
    return Container(
      margin: margin,
      decoration: BoxDecoration(
        borderRadius: corners,
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: dark ? .20 : .07), blurRadius: 22, offset: const Offset(0, 9))],
      ),
      child: ClipRRect(
        borderRadius: corners,
        child: Stack(children: [
          Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft, end: Alignment.bottomRight,
              colors: dark
                ? const [Color(0xFF0F1116), Color(0xFF383D46), Color(0xFF171A20), Color(0xFF29231D)]
                : const [Color(0xFFFFFFFF), Color(0xFFF1F3F6), Color(0xFFFCFCFD)],
              stops: dark ? const [0, .36, .66, 1] : const [0, .5, 1],
            ),
          ))),
          Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _MetalGrain(dark)))),
          if (!reduce) Positioned.fill(child: IgnorePointer(child: TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: -1.8, end: 1.8),
            duration: const Duration(milliseconds: 1100),
            curve: Curves.easeOutCubic,
            builder: (context, value, child) => CustomPaint(painter: _MetalSweep(value, dark)),
          ))),
          Padding(padding: padding, child: child),
          Positioned.fill(child: IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(
            borderRadius: corners,
            border: Border.all(color: dark ? const Color(0xFF8B7552) : const Color(0xFFDDE1E7)),
          )))),
        ]),
      ),
    );
  }
}

class _MetalGrain extends CustomPainter {
  final bool dark;
  const _MetalGrain(this.dark);
  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()..color = (dark ? Colors.white : Colors.black).withValues(alpha: .022)..strokeWidth = .7;
    for (double y = 0; y < size.height; y += 5) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
    }
    final accent = Paint()..color = const Color(0xFFFFB649).withValues(alpha: dark ? .5 : .24)..strokeWidth = 1.2;
    canvas.drawLine(const Offset(20, 1), Offset(size.width * .67, 1), accent);
  }
  @override
  bool shouldRepaint(covariant _MetalGrain oldDelegate) => dark != oldDelegate.dark;
}

class _MetalSweep extends CustomPainter {
  final double progress;
  final bool dark;
  const _MetalSweep(this.progress, this.dark);
  @override
  void paint(Canvas canvas, Size size) {
    final x = size.width * (.5 + progress);
    final rect = Offset.zero & size;
    final paint = Paint()..shader = LinearGradient(
      begin: Alignment.topLeft, end: Alignment.bottomRight,
      colors: [Colors.transparent, Colors.white.withValues(alpha: dark ? .10 : .45), Colors.transparent],
    ).createShader(Rect.fromLTWH(x - 50, 0, 100, size.height));
    canvas.drawRect(rect, paint);
  }
  @override
  bool shouldRepaint(covariant _MetalSweep oldDelegate) => progress != oldDelegate.progress || dark != oldDelegate.dark;
}
