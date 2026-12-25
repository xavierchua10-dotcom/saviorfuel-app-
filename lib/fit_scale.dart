import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Keeps the app looking the same on small phones and on phones set to a big
/// display size. Below the reference width the whole UI is shrunk to fit, and
/// the phone's font size setting is kept in a sensible range.
class FitScale extends StatelessWidget {
  final Widget child;
  const FitScale({super.key, required this.child});

  /// Width (in dp) the screens were designed for.
  static const double _ref = 392;

  /// Smallest shrink we allow, so text never gets too tiny.
  static const double _minScale = 0.8;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final w = mq.size.width;
    final h = mq.size.height;
    final text = mq.textScaler.clamp(minScaleFactor: 0.9, maxScaleFactor: 1.1);
    if (w <= 0 || h <= 0 || w >= _ref - 8) {
      return MediaQuery(data: mq.copyWith(textScaler: text), child: child);
    }
    final s = math.max(w / _ref, _minScale);
    final vw = w / s;
    final vh = h / s;
    final data = mq.copyWith(
      size: Size(vw, vh),
      textScaler: text,
      padding: mq.padding / s,
      viewPadding: mq.viewPadding / s,
      viewInsets: mq.viewInsets / s,
      systemGestureInsets: mq.systemGestureInsets / s,
    );
    return SizedBox(
      width: w,
      height: h,
      child: FittedBox(
        fit: BoxFit.fill,
        child: SizedBox(
          width: vw,
          height: vh,
          child: MediaQuery(data: data, child: child),
        ),
      ),
    );
  }
}
