import 'dart:math';

import 'package:flutter/material.dart';

import '../core/utils.dart';
import 'theme.dart';

class Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;
  final Color? border;
  final double radius;

  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
    this.color,
    this.border,
    this.radius = 20,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color ?? K.card,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius),
        side: BorderSide(color: border ?? K.line),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  final String text;
  final Widget? trailing;
  const SectionTitle(this.text, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 20, 4, 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: const TextStyle(color: K.sub, fontWeight: FontWeight.w700, fontSize: 13, letterSpacing: .3),
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

class Hint extends StatelessWidget {
  final String text;
  final TextAlign align;
  const Hint(this.text, {super.key, this.align = TextAlign.start});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
      child: Text(text, textAlign: align, style: const TextStyle(color: K.sub, fontSize: 13, height: 1.55)),
    );
  }
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String text;
  final Widget? action;
  const EmptyState({super.key, required this.icon, required this.text, this.action});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 46, color: K.line),
            const SizedBox(height: 12),
            Text(text, textAlign: TextAlign.center, style: const TextStyle(color: K.sub, height: 1.6)),
            if (action != null) ...[const SizedBox(height: 14), action!],
          ],
        ),
      ),
    );
  }
}

class SelCheck extends StatelessWidget {
  final bool selected;
  const SelCheck(this.selected, {super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: selected ? K.grad : null,
        color: selected ? null : const Color(0x66000000),
        border: Border.all(color: selected ? K.cyan : K.sub, width: 1.6),
      ),
      child: selected ? const Icon(Icons.check_rounded, size: 16, color: K.onAccent) : null,
    );
  }
}

/// Primary call-to-action with the cyan → blue gradient.
class GradientButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final EdgeInsetsGeometry padding;
  const GradientButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.padding = const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    return Opacity(
      opacity: enabled ? 1 : .45,
      child: Container(
        decoration: BoxDecoration(gradient: K.grad, borderRadius: BorderRadius.circular(14)),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onPressed,
            child: Padding(
              padding: padding,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (icon != null) ...[Icon(icon, color: K.onAccent, size: 18), const SizedBox(width: 8)],
                  Text(label, style: const TextStyle(color: K.onAccent, fontWeight: FontWeight.w800)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Round avatar with initials and a gradient based on the name.
class Avatar extends StatelessWidget {
  final String name;
  final double size;
  final int? palette;
  final IconData? icon;
  const Avatar({super.key, required this.name, this.size = 44, this.palette, this.icon});

  static int paletteFor(String s) {
    var h = 0;
    for (final c in s.codeUnits) {
      h = (h * 31 + c) & 0x7fffffff;
    }
    return h % K.avatars.length;
  }

  @override
  Widget build(BuildContext context) {
    final p = K.avatars[(palette ?? paletteFor(name)) % K.avatars.length];
    final t = name.trim();
    final initials = t.isEmpty ? '?' : String.fromCharCodes(t.runes.take(1)).toUpperCase();
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(colors: p, begin: Alignment.topLeft, end: Alignment.bottomRight),
      ),
      alignment: Alignment.center,
      child: icon != null
          ? Icon(icon, color: Colors.white, size: size * .48)
          : Text(initials, style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: size * .42)),
    );
  }
}

IconData iconForName(String name) {
  switch (kindOf(name)) {
    case 'image':
      return Icons.image_outlined;
    case 'video':
      return Icons.movie_outlined;
    case 'audio':
      return Icons.music_note_outlined;
    case 'archive':
      return Icons.archive_outlined;
    case 'app':
      return extOf(name) == 'apk' ? Icons.android : Icons.install_desktop_outlined;
    case 'doc':
      return extOf(name) == 'pdf' ? Icons.picture_as_pdf_outlined : Icons.description_outlined;
    default:
      return Icons.insert_drive_file_outlined;
  }
}

Color colorForName(String name) {
  switch (kindOf(name)) {
    case 'image':
      return const Color(0xFF22D3EE);
    case 'video':
      return const Color(0xFFA855F7);
    case 'audio':
      return const Color(0xFFF59E0B);
    case 'archive':
      return const Color(0xFFEAB308);
    case 'app':
      return const Color(0xFF10B981);
    case 'doc':
      return extOf(name) == 'pdf' ? const Color(0xFFEF4444) : const Color(0xFF3B82F6);
    default:
      return K.sub;
  }
}

class FileIcon extends StatelessWidget {
  final String name;
  final double size;
  const FileIcon(this.name, {super.key, this.size = 40});

  @override
  Widget build(BuildContext context) {
    final c = colorForName(name);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: c.withAlpha(36), borderRadius: BorderRadius.circular(size * .3)),
      child: Icon(iconForName(name), color: c, size: size * .55),
    );
  }
}

class RadarPeer {
  final String id;
  final String label;
  final IconData? icon;
  final VoidCallback onTap;
  RadarPeer({required this.id, required this.label, required this.onTap, this.icon});
}

/// Animated radar. [peers] are drawn as tappable avatars on the rings.
class Radar extends StatefulWidget {
  final double size;
  final Widget child;
  final List<RadarPeer> peers;
  const Radar({super.key, this.size = 220, required this.child, this.peers = const []});

  @override
  State<Radar> createState() => _RadarState();
}

class _RadarState extends State<Radar> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 2800))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    const av = 50.0;
    final children = <Widget>[
      Positioned.fill(child: RepaintBoundary(child: CustomPaint(painter: _RadarPainter(_c)))),
      Center(child: widget.child),
    ];
    for (var i = 0; i < widget.peers.length && i < 10; i++) {
      final p = widget.peers[i];
      final seed = Avatar.paletteFor(p.id) * 53 + i * 97;
      final angle = (seed % 360) * pi / 180;
      final r = (i.isEven ? 0.36 : 0.43) * s;
      final x = s / 2 + r * cos(angle) - av / 2;
      final y = s / 2 + r * sin(angle) - av / 2;
      children.add(Positioned(
        left: x.clamp(0, s - av).toDouble(),
        top: y.clamp(0, s - av - 16).toDouble(),
        child: GestureDetector(
          onTap: p.onTap,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: K.bg, width: 3)),
                child: Avatar(name: p.label, size: av - 6, icon: p.icon),
              ),
              SizedBox(
                width: 76,
                child: Text(
                  p.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 10.5, color: K.text),
                ),
              ),
            ],
          ),
        ),
      ));
    }
    return SizedBox(width: s, height: s, child: Stack(clipBehavior: Clip.none, children: children));
  }
}

class _RadarPainter extends CustomPainter {
  final Animation<double> a;
  _RadarPainter(this.a) : super(repaint: a);

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final maxR = size.shortestSide / 2;
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = K.line;
    canvas.drawCircle(c, maxR * .36, line);
    canvas.drawCircle(c, maxR * .70, line);
    canvas.drawCircle(c, maxR * .98, line);
    for (var i = 0; i < 3; i++) {
      final t = (a.value + i / 3) % 1.0;
      final r = maxR * (0.18 + 0.82 * t);
      var alpha = ((1 - t) * 0.55 * 255).round();
      if (alpha < 0) alpha = 0;
      if (alpha > 255) alpha = 255;
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = Color.fromARGB(alpha, 0x00, 0xE5, 0xFF),
      );
    }
    final sweep = Paint()
      ..shader = SweepGradient(
        colors: const [Color(0x0000E5FF), Color(0x3300E5FF)],
        stops: const [0.75, 1.0],
        transform: GradientRotation(a.value * 2 * pi),
      ).createShader(Rect.fromCircle(center: c, radius: maxR));
    canvas.drawCircle(c, maxR * .98, sweep);
    canvas.drawCircle(c, maxR * .2, Paint()..color = K.accentSoft);
  }

  @override
  bool shouldRepaint(covariant _RadarPainter oldDelegate) => false;
}

/// Small live speed chart.
class Sparkline extends StatelessWidget {
  final List<double> values;
  final double height;
  const Sparkline(this.values, {super.key, this.height = 46});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(painter: _SparkPainter(List<double>.from(values))),
    );
  }
}

class _SparkPainter extends CustomPainter {
  final List<double> v;
  _SparkPainter(this.v);

  @override
  void paint(Canvas canvas, Size size) {
    if (v.length < 2) return;
    var mx = 0.0;
    for (final x in v) {
      if (x > mx) mx = x;
    }
    if (mx <= 0) mx = 1;
    final dx = size.width / (v.length - 1);
    final path = Path();
    for (var i = 0; i < v.length; i++) {
      final x = i * dx;
      final y = size.height - (v[i] / mx) * (size.height - 4) - 2;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    final fill = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x5500E5FF), Color(0x0000E5FF)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..shader = K.grad.createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(covariant _SparkPainter oldDelegate) => true;
}

Future<String?> promptText(
  BuildContext context, {
  required String title,
  String initial = '',
  String hint = '',
  bool ltr = false,
  int? maxLength,
}) {
  final c = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: K.card2,
      title: Text(title),
      content: TextField(
        controller: c,
        autofocus: true,
        maxLength: maxLength,
        textDirection: ltr ? TextDirection.ltr : null,
        decoration: InputDecoration(hintText: hint),
        onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('تمام')),
      ],
    ),
  );
}

void snack(BuildContext context, String msg) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
}

/// "5 GHz • 866 Mbps" style link description (Android Wi-Fi).
String linkLabel(Map<String, dynamic> li) {
  final f = (li['freq'] as num?)?.toInt() ?? 0;
  final mbps = (li['mbps'] as num?)?.toInt() ?? 0;
  if (f <= 0) return '';
  final band = f >= 5900 ? '6 GHz' : (f >= 4900 ? '5 GHz' : '2.4 GHz');
  return mbps > 0 ? '$band • $mbps Mbps' : band;
}
