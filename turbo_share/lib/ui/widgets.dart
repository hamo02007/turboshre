import 'package:flutter/material.dart';

import 'theme.dart';

class Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;
  final Color? border;

  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
    this.color,
    this.border,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color ?? K.card,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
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
  const SectionTitle(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 18, 4, 10),
      child: Text(
        text,
        style: const TextStyle(color: K.gold, fontWeight: FontWeight.w700, fontSize: 14, letterSpacing: .3),
      ),
    );
  }
}

class Hint extends StatelessWidget {
  final String text;
  const Hint(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
      child: Text(text, style: const TextStyle(color: K.sub, fontSize: 13, height: 1.5)),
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
        color: selected ? K.gold : Colors.transparent,
        border: Border.all(color: selected ? K.gold : K.sub, width: 1.6),
      ),
      child: selected ? const Icon(Icons.check_rounded, size: 16, color: Colors.black) : null,
    );
  }
}

IconData iconForName(String name) {
  final dot = name.lastIndexOf('.');
  final ext = dot >= 0 ? name.substring(dot + 1).toLowerCase() : '';
  const img = {'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp', 'heic', 'heif', 'svg', 'tif', 'tiff', 'raw', 'dng', 'ico', 'avif'};
  const vid = {'mp4', 'mkv', 'avi', 'mov', 'wmv', 'flv', 'webm', '3gp', 'm4v', 'ts', 'mpeg', 'mpg'};
  const aud = {'mp3', 'wav', 'aac', 'm4a', 'flac', 'ogg', 'opus', 'wma', 'amr', 'mid', 'midi'};
  const arc = {'zip', 'rar', '7z', 'tar', 'gz', 'xz', 'bz2', 'iso'};
  const doc = {'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx', 'txt', 'rtf', 'odt', 'csv', 'md', 'epub'};
  const app = {'apk', 'apks', 'xapk', 'exe', 'msi', 'deb', 'rpm', 'appimage'};
  if (img.contains(ext)) return Icons.image_outlined;
  if (vid.contains(ext)) return Icons.movie_outlined;
  if (aud.contains(ext)) return Icons.music_note_outlined;
  if (arc.contains(ext)) return Icons.archive_outlined;
  if (ext == 'pdf') return Icons.picture_as_pdf_outlined;
  if (doc.contains(ext)) return Icons.description_outlined;
  if (app.contains(ext)) return Icons.android;
  return Icons.insert_drive_file_outlined;
}

/// Pulsing gold rings used while searching / waiting.
class Radar extends StatefulWidget {
  final double size;
  final Widget child;
  const Radar({super.key, this.size = 200, required this.child});

  @override
  State<Radar> createState() => _RadarState();
}

class _RadarState extends State<Radar> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 2600))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: CustomPaint(
          painter: _RadarPainter(_c),
          child: Center(child: widget.child),
        ),
      ),
    );
  }
}

class _RadarPainter extends CustomPainter {
  final Animation<double> a;
  _RadarPainter(this.a) : super(repaint: a);

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final maxR = size.shortestSide / 2;
    for (var i = 0; i < 3; i++) {
      final t = (a.value + i / 3) % 1.0;
      final r = maxR * (0.28 + 0.72 * t);
      var alpha = ((1 - t) * 0.6 * 255).round();
      if (alpha < 0) alpha = 0;
      if (alpha > 255) alpha = 255;
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = Color.fromARGB(alpha, 0xD4, 0xAF, 0x37),
      );
    }
    canvas.drawCircle(c, maxR * 0.28, Paint()..color = K.goldSoft);
  }

  @override
  bool shouldRepaint(covariant _RadarPainter oldDelegate) => false;
}
