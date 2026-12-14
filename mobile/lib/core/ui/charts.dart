import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../domain/reports_engine.dart';
import 'tokens.dart';

/// Smooth area line of daily spend; the last point is today.
class SpendLine extends StatelessWidget {
  const SpendLine({super.key, required this.values, this.height = 120});
  final List<int> values;
  final double height;

  @override
  Widget build(BuildContext context) =>
      SizedBox(height: height, width: double.infinity, child: CustomPaint(painter: _SpendLinePainter(values)));
}

class _SpendLinePainter extends CustomPainter {
  _SpendLinePainter(this.values);
  final List<int> values;

  @override
  void paint(Canvas canvas, Size size) {
    const pad = 8.0;
    final h = size.height - pad * 2;
    final maxV = values.fold<int>(0, math.max);
    if (values.length < 2 || maxV == 0) {
      final y = size.height - pad;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), Paint()
        ..color = DT.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round);
      return;
    }
    final dx = size.width / (values.length - 1);
    final pts = [
      for (var i = 0; i < values.length; i++) Offset(i * dx, pad + h - (values[i] / maxV) * h * 0.9),
    ];
    final line = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 0; i < pts.length - 1; i++) {
      final p0 = i == 0 ? pts[i] : pts[i - 1];
      final p1 = pts[i], p2 = pts[i + 1];
      final p3 = i + 2 < pts.length ? pts[i + 2] : p2;
      final c1 = p1 + (p2 - p0) / 6;
      final c2 = p2 - (p3 - p1) / 6;
      line.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, p2.dx, p2.dy);
    }
    final area = Path.from(line)
      ..lineTo(pts.last.dx, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [DT.lime.withValues(alpha: 0.28), DT.lime.withValues(alpha: 0)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(line, Paint()
      ..color = DT.lime
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round);
    canvas.drawCircle(pts.last, 6, Paint()..color = DT.bg);
    canvas.drawCircle(pts.last, 6, Paint()
      ..color = DT.lime
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5);
  }

  @override
  bool shouldRepaint(_SpendLinePainter old) => !_listEq(old.values, values);
}

bool _listEq(List a, List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Thick segmented donut with a caller-supplied centre.
class BudgetRing extends StatelessWidget {
  const BudgetRing({super.key, required this.segments, required this.center, this.size = 200, this.stroke = 18});
  final List<(Color, int)> segments;
  final Widget center;
  final double size;
  final double stroke;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _RingPainter(segments, stroke),
          child: Center(child: Padding(padding: EdgeInsets.all(stroke + 10), child: center)),
        ),
      );
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.segments, this.stroke);
  final List<(Color, int)> segments;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromCircle(center: size.center(Offset.zero), radius: (size.shortestSide - stroke) / 2);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = DT.surfaceHigh;
    canvas.drawArc(rect, 0, math.pi * 2, false, base);
    final parts = segments.where((s) => s.$2 > 0).toList();
    final total = parts.fold<int>(0, (a, s) => a + s.$2);
    if (total == 0) return;
    const gap = 4 * math.pi / 180;
    final usable = math.pi * 2 - (parts.length > 1 ? gap * parts.length : 0);
    var start = -math.pi / 2;
    for (final (color, value) in parts) {
      final sweep = usable * value / total;
      canvas.drawArc(
        rect,
        start,
        math.max(sweep, 0.001),
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = parts.length > 1 ? StrokeCap.round : StrokeCap.butt
          ..color = color,
      );
      start += sweep + (parts.length > 1 ? gap : 0);
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) => !_listEq(old.segments, segments) || old.stroke != stroke;
}

/// Rounded day tiles coloured by status (oldest first).
class HeatGrid extends StatelessWidget {
  const HeatGrid({super.key, required this.days});
  final List<(String, HeatStatus)> days;

  static Color colorFor(HeatStatus s) => switch (s) {
        HeatStatus.safe => DT.lime,
        HeatStatus.close => DT.amber,
        HeatStatus.over => DT.danger,
      };

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final (date, status) in days)
            Tooltip(
              message: date,
              child: Container(
                key: Key('heat_$date'),
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: colorFor(status).withValues(alpha: status == HeatStatus.safe ? 0.85 : 0.9),
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
            ),
        ],
      );
}
