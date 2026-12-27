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
      ..color = DT.limeInk
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round);
    canvas.drawCircle(pts.last, 6, Paint()..color = DT.bg);
    canvas.drawCircle(pts.last, 6, Paint()
      ..color = DT.limeInk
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

/// Gap between ring segments.
const _ringGap = 5 * math.pi / 180;

/// Arc length (radians) of each non-zero segment. The ring fills only as far as
/// spending has gone against [budgetCents] (the whole ring once over, or with no budget),
/// minus a small gap per segment.
List<double> ringSweeps(List<int> values, {required int budgetCents}) {
  final parts = values.where((v) => v > 0).toList();
  final spent = parts.fold<int>(0, (a, v) => a + v);
  if (spent == 0) return const [];
  final share = budgetCents > 0 && spent < budgetCents ? spent / budgetCents : 1.0;
  final usable = (math.pi * 2 - _ringGap * parts.length) * share;
  return [for (final v in parts) usable * v / spent];
}

/// Thick segmented donut with a caller-supplied centre.
class BudgetRing extends StatelessWidget {
  const BudgetRing(
      {super.key, required this.segments, required this.center, this.size = 200, this.stroke = 18, this.budgetCents = 0});
  final List<(Color, int)> segments;
  final Widget center;
  final double size;
  final double stroke;

  /// What the period's budget is; the unspent part of the ring stays empty.
  final int budgetCents;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _RingPainter(segments, stroke, budgetCents),
          child: Center(child: Padding(padding: EdgeInsets.all(stroke + 10), child: center)),
        ),
      );
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.segments, this.stroke, this.budgetCents);
  final List<(Color, int)> segments;
  final double stroke;
  final int budgetCents;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = (size.shortestSide - stroke) / 2;
    final rect = Rect.fromCircle(center: size.center(Offset.zero), radius: radius);
    canvas.drawArc(rect, 0, math.pi * 2, false, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = DT.surfaceHigh);
    final parts = segments.where((s) => s.$2 > 0).toList();
    final sweeps = ringSweeps([for (final p in parts) p.$2], budgetCents: budgetCents);
    // Round caps reach stroke/2 past each end; pull the arcs in so the gaps show.
    var start = -math.pi / 2 + _ringGap / 2;
    for (var i = 0; i < parts.length; i++) {
      final sweep = sweeps[i];
      final inset = math.min(stroke / 2 / radius, sweep / 2 - 0.001);
      canvas.drawArc(
        rect,
        start + inset,
        math.max(sweep - inset * 2, 0.002),
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round
          ..color = parts[i].$1,
      );
      start += sweep + _ringGap;
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) => true;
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
