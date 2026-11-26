import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The whole app is Persian: layout runs right-to-left.
const TextDirection nlTextDirection = TextDirection.rtl;

/// Netland brand palette and small reusable widgets used by the desktop UI.
class NL {
  NL._();

  static const Color magenta = Color(0xFFB10D93);
  static const Color violet = Color(0xFF8A57E6);
  static const Color blue = Color(0xFF4EAEEE);

  static const LinearGradient brand = LinearGradient(
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
    colors: [magenta, violet, blue],
  );
  static const LinearGradient brandDiagonal = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [magenta, violet, blue],
  );

  static bool isDark(BuildContext c) => Theme.of(c).brightness == Brightness.dark;

  // Surfaces (light / dark), taken from the approved design preview.
  static Color page(BuildContext c) =>
      isDark(c) ? const Color(0xFF05040C) : const Color(0xFFECE8FB);
  static Color win(BuildContext c) =>
      isDark(c) ? const Color(0xFF0A0914) : const Color(0xFFFBFAFF);
  static Color panelTop(BuildContext c) =>
      isDark(c) ? const Color(0xFF1C1347) : const Color(0xFFE9DFFF);
  static Color panel(BuildContext c) =>
      isDark(c) ? const Color(0xFF110F26) : const Color(0xFFF1EDFF);
  static Color card(BuildContext c) =>
      isDark(c) ? const Color(0xFF191636) : const Color(0xFFFFFFFF);
  static Color border(BuildContext c) =>
      isDark(c) ? const Color(0xFF2E2960) : const Color(0xFFDDD5F7);
  static Color text(BuildContext c) =>
      isDark(c) ? const Color(0xFFEDEBFF) : const Color(0xFF1B1740);
  static Color muted(BuildContext c) =>
      isDark(c) ? const Color(0xFF9C98C8) : const Color(0xFF6E699A);
  static Color glow(BuildContext c) => isDark(c)
      ? const Color(0xFFB10D93).withOpacity(.24)
      : const Color(0xFF8A57E6).withOpacity(.14);
  static Color ok(BuildContext c) =>
      isDark(c) ? const Color(0xFF4FD1A0) : const Color(0xFF1F9D6B);

  static const String fontBody = 'Vazirmatn';
  static const String fontNum = 'WorkSans';
}

/// The two overlapping diamonds. Drawn in a 143 x 96 box like the design SVG.
class NetlandMark extends StatelessWidget {
  const NetlandMark({Key? key, this.width = 78}) : super(key: key);
  final double width;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: width * 96 / 143,
      child: CustomPaint(painter: _MarkPainter()),
    );
  }
}

class _MarkPainter extends CustomPainter {
  Path _diamond(double cx, double cy) {
    const side = 73.8;
    final rrect = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset.zero, width: side, height: side),
        const Radius.circular(10));
    final m = Matrix4.identity()
      ..translate(cx, cy)
      ..rotateZ(math.pi / 4);
    return (Path()..addRRect(rrect)).transform(m.storage);
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 143, size.height / 96);
    final left = _diamond(48, 48);
    final right = _diamond(95, 48);

    canvas.drawPath(
        left,
        Paint()
          ..shader = const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFFC21AA3), Color(0xFF9B0E8A)])
              .createShader(left.getBounds()));
    canvas.drawPath(
        right,
        Paint()
          ..shader = const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF63A2E4), Color(0xFF4EAEEE)])
              .createShader(right.getBounds()));

    // Overlap region: right diamond clipped by the left one.
    canvas.save();
    canvas.clipPath(left);
    canvas.drawPath(right,
        Paint()..color = const Color(0xFFA04CB2).withOpacity(.92));
    canvas.drawPath(
        right,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = Colors.white.withOpacity(.28));
    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Text filled with the brand gradient.
class GradientText extends StatelessWidget {
  const GradientText(this.text, {Key? key, required this.style})
      : super(key: key);
  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (r) => NL.brand.createShader(r),
      child: Text(text, style: style.copyWith(color: Colors.white)),
    );
  }
}

/// White card with a 1.2px gradient border (ID / password boards).
class GradientBorderCard extends StatelessWidget {
  const GradientBorderCard({Key? key, required this.child, this.margin})
      : super(key: key);
  final Widget child;
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: margin,
      padding: const EdgeInsets.all(1.2),
      decoration: BoxDecoration(
        gradient: NL.brandDiagonal,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(color: NL.glow(context), blurRadius: 22, offset: const Offset(0, 10))
        ],
      ),
      child: Container(
        padding: const EdgeInsets.fromLTRB(8, 9, 12, 10),
        decoration: BoxDecoration(
          color: NL.card(context),
          borderRadius: BorderRadius.circular(12.8),
        ),
        child: child,
      ),
    );
  }
}

/// Primary action button with the brand gradient.
class GradientButton extends StatefulWidget {
  const GradientButton({Key? key, required this.text, required this.onPressed})
      : super(key: key);
  final String text;
  final VoidCallback onPressed;

  @override
  State<GradientButton> createState() => _GradientButtonState();
}

class _GradientButtonState extends State<GradientButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onPressed,
        child: Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 22),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            gradient: NL.brand,
            borderRadius: BorderRadius.circular(10),
            boxShadow: [
              BoxShadow(
                  color: NL.violet.withOpacity(_hover ? .8 : .5),
                  blurRadius: _hover ? 18 : 10,
                  spreadRadius: -2,
                  offset: const Offset(0, 4))
            ],
          ),
          child: Text(widget.text,
              style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                  height: 1.2)),
        ),
      ),
    );
  }
}
