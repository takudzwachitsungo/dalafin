import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'tokens.dart';

enum ToastKind { info, success, error }

OverlayEntry? _current;
GlobalKey<_GooeyToastState>? _currentKey;

/// Shows a short message as a gooey toast: a dark drop falls from the top edge and
/// stretches into a pill. One toast at a time; a new one replaces the old.
/// Lives on the root overlay, so it survives the screen that showed it closing.
void showToast(
  BuildContext context,
  String message, {
  ToastKind kind = ToastKind.info,
  String? actionLabel,
  Key? actionKey,
  VoidCallback? onAction,
  Duration duration = const Duration(seconds: 3),
}) {
  final overlay = Overlay.of(context, rootOverlay: true);
  _current?.remove();
  _current = null;
  final key = GlobalKey<_GooeyToastState>();
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _GooeyToast(
      key: key,
      message: message,
      kind: kind,
      actionLabel: actionLabel,
      actionKey: actionKey,
      onAction: onAction,
      duration: duration,
      onGone: () {
        if (identical(_current, entry)) {
          _current = null;
          _currentKey = null;
        }
        if (entry.mounted) entry.remove();
      },
    ),
  );
  _current = entry;
  _currentKey = key;
  overlay.insert(entry);
}

/// Closes the visible toast, if any.
void hideToast() => _currentKey?.currentState?.dismiss();

class _GooeyToast extends StatefulWidget {
  const _GooeyToast({
    super.key,
    required this.message,
    required this.kind,
    required this.duration,
    required this.onGone,
    this.actionLabel,
    this.actionKey,
    this.onAction,
  });
  final String message;
  final ToastKind kind;
  final String? actionLabel;
  final Key? actionKey;
  final VoidCallback? onAction;
  final Duration duration;
  final VoidCallback onGone;

  @override
  State<_GooeyToast> createState() => _GooeyToastState();
}

class _GooeyToastState extends State<_GooeyToast> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 750),
    reverseDuration: const Duration(milliseconds: 380),
  );
  Timer? _timer;
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    _c.forward();
    _timer = Timer(widget.duration, dismiss);
  }

  Future<void> dismiss() async {
    if (_leaving || !mounted) return;
    _leaving = true;
    _timer?.cancel();
    await _c.reverse();
    widget.onGone();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _c.dispose();
    super.dispose();
  }

  (IconData, Color) get _look => switch (widget.kind) {
        ToastKind.success => (Iconsax.tick_circle_copy, DT.lime),
        ToastKind.error => (Iconsax.warning_2_copy, DT.danger),
        ToastKind.info => (Iconsax.info_circle_copy, DT.lime),
      };

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final width = math.min(media.size.width - 32, 420.0);
    const height = 56.0;
    final top = media.padding.top + 8;
    final (icon, accent) = _look;
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = _c.value;
          // 0–0.4: the drop falls from the edge. 0.3–1: it stretches into a pill.
          final drop = Curves.easeOutCubic.transform((t / 0.4).clamp(0.0, 1.0));
          final stretch = Curves.elasticOut.transform(((t - 0.3) / 0.7).clamp(0.0, 1.0));
          final content = ((t - 0.6) / 0.4).clamp(0.0, 1.0);
          return SizedBox(
            height: top + height + 12,
            child: CustomPaint(
              painter: _GooPainter(
                drop: drop,
                stretch: stretch,
                pillTop: top,
                width: width,
                height: height,
                color: const Color(0xFF111111),
              ),
              child: Align(
                alignment: Alignment.topCenter,
                child: Padding(
                  padding: EdgeInsets.only(top: top),
                  child: Opacity(
                    opacity: content,
                    child: GestureDetector(
                      onVerticalDragEnd: (d) {
                        if ((d.primaryVelocity ?? 0) < 0) dismiss();
                      },
                      child: Material(
                        type: MaterialType.transparency,
                        child: SizedBox(
                          key: const Key('toast'),
                          width: width,
                          height: height,
                          child: Semantics(
                            liveRegion: true,
                            child: Padding(
                              padding: const EdgeInsets.only(left: 18, right: 8),
                              child: Row(children: [
                                Icon(icon, color: accent, size: 20),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    widget.message,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontFamily: DT.font,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      height: 1.25,
                                    ),
                                  ),
                                ),
                                if (widget.actionLabel != null)
                                  TextButton(
                                    key: widget.actionKey,
                                    onPressed: () {
                                      widget.onAction?.call();
                                      dismiss();
                                    },
                                    style: TextButton.styleFrom(foregroundColor: accent),
                                    child: Text(widget.actionLabel!,
                                        style: const TextStyle(
                                            fontFamily: DT.font, fontSize: 14, fontWeight: FontWeight.w700)),
                                  )
                                else
                                  const SizedBox(width: 10),
                              ]),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Draws the drop, its neck to the top edge, and the pill it stretches into.
/// The neck thins out as the pill widens, so it looks like it pulls free.
class _GooPainter extends CustomPainter {
  _GooPainter({
    required this.drop,
    required this.stretch,
    required this.pillTop,
    required this.width,
    required this.height,
    required this.color,
  });
  final double drop;
  final double stretch;
  final double pillTop;
  final double width;
  final double height;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (drop <= 0) return;
    final paint = Paint()..color = color;
    final cx = size.width / 2;
    final w = height + (width - height) * stretch.clamp(0.0, 1.2);
    final top = -height + (pillTop + height) * drop;
    final pill = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(cx, top + height / 2), width: math.max(height * 0.6, w), height: height),
      Radius.circular(height / 2),
    );
    canvas.drawRRect(pill, paint);

    final neck = (1 - stretch).clamp(0.0, 1.0) * height * 0.7;
    if (neck > 1 && top > 0) {
      final path = Path()
        ..moveTo(cx - neck, 0)
        ..quadraticBezierTo(cx - neck * 0.25, top * 0.6, cx - neck * 0.6, top + height * 0.3)
        ..lineTo(cx + neck * 0.6, top + height * 0.3)
        ..quadraticBezierTo(cx + neck * 0.25, top * 0.6, cx + neck, 0)
        ..close();
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(_GooPainter old) =>
      old.drop != drop || old.stretch != stretch || old.width != width || old.pillTop != pillTop;
}
