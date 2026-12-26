import 'dart:math' as math;
import 'package:flutter/material.dart';

/// A soft, colourful blob made from a seed (the account email). The same seed
/// always draws the same blob, so every person gets their own.
class BlobAvatar extends StatelessWidget {
  const BlobAvatar({super.key, required this.seed, this.size = 56});
  final String seed;
  final double size;

  static const _colors = <Color>[
    Color(0xFFC6F432), // lime
    Color(0xFF7C5CFF), // violet
    Color(0xFFFF7A59), // coral
    Color(0xFF38BDF8), // sky
    Color(0xFFFFC53D), // amber
    Color(0xFFFF5DA2), // pink
    Color(0xFF2DD4A7), // mint
    Color(0xFF1F2A44), // ink
  ];

  /// FNV-1a: stable across runs and platforms (unlike String.hashCode).
  static int _hash(String s) {
    var h = 0x811c9dc5;
    for (final c in s.toLowerCase().trim().codeUnits) {
      h ^= c;
      h = (h * 0x01000193) & 0xffffffff;
    }
    return h;
  }

  /// Three different colours for [seed]: background and two blobs.
  static List<Color> paletteFor(String seed) {
    final h = _hash(seed);
    final picks = <int>[];
    var x = h;
    while (picks.length < 3) {
      final i = x % _colors.length;
      if (!picks.contains(i)) picks.add(i);
      x = (x ~/ _colors.length) + 7 * (picks.length + 1) + (x & 3);
    }
    return [for (final i in picks) _colors[i]];
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: ClipOval(child: CustomPaint(painter: _BlobPainter(paletteFor(seed), _hash(seed)))),
      );
}

class _BlobPainter extends CustomPainter {
  _BlobPainter(this.colors, this.hash);
  final List<Color> colors;
  final int hash;

  double _unit(int shift) => ((hash >> shift) & 0xff) / 255;

  Path _blob(Offset c, double r, int shift) {
    // A wobbly closed curve: 6 points with radii nudged by the hash.
    const n = 6;
    final pts = <Offset>[
      for (var i = 0; i < n; i++)
        c +
            Offset.fromDirection(
                i * 2 * math.pi / n + _unit(shift) * math.pi, r * (0.75 + 0.45 * _unit((shift + i * 3) % 24))),
    ];
    final path = Path();
    for (var i = 0; i < n; i++) {
      final a = pts[i], b = pts[(i + 1) % n];
      final mid = Offset((a.dx + b.dx) / 2, (a.dy + b.dy) / 2);
      if (i == 0) path.moveTo(mid.dx, mid.dy);
      final next = pts[(i + 2) % n];
      final mid2 = Offset((b.dx + next.dx) / 2, (b.dy + next.dy) / 2);
      path.quadraticBezierTo(b.dx, b.dy, mid2.dx, mid2.dy);
    }
    return path..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    canvas.drawRect(Offset.zero & size, Paint()..color = colors[0]);
    final blur = MaskFilter.blur(BlurStyle.normal, s * 0.08);
    canvas.drawPath(
      _blob(Offset(s * (0.2 + 0.5 * _unit(0)), s * (0.25 + 0.4 * _unit(8))), s * 0.45, 2),
      Paint()
        ..color = colors[1]
        ..maskFilter = blur,
    );
    canvas.drawPath(
      _blob(Offset(s * (0.3 + 0.5 * _unit(16)), s * (0.45 + 0.4 * _unit(4))), s * 0.35, 5),
      Paint()
        ..color = colors[2].withValues(alpha: 0.9)
        ..maskFilter = blur,
    );
  }

  @override
  bool shouldRepaint(_BlobPainter old) => old.hash != hash;
}
