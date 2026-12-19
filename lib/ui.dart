// SaviorFuel - Copyright (c) 2026 Xavier Chua (Savior). All rights reserved.
// Colours, text styles and the small widgets every screen shares.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'store.dart';

/// Same colour values as the web app. Light green (mint) is this app's default.
class Pal {
  final Color bg, panel, panel2, panel3, line, text, dim, faint, accent, accentDim, danger, protein, proteinText, carbs, fat, water, star;
  final bool light;
  const Pal({
    required this.bg,
    required this.panel,
    required this.panel2,
    required this.panel3,
    required this.line,
    required this.text,
    required this.dim,
    required this.faint,
    required this.accent,
    required this.accentDim,
    required this.danger,
    required this.protein,
    required this.proteinText,
    required this.carbs,
    required this.fat,
    required this.water,
    required this.star,
    this.light = false,
  });

  Color get onAccent => light ? Colors.white : const Color(0xFF14210A);
}

const _dark = Pal(
  bg: Color(0xFF1F232B), panel: Color(0xFF282D36), panel2: Color(0xFF303641), panel3: Color(0xFF383F4B), line: Color(0xFF434A57),
  text: Color(0xFFE9E6DF), dim: Color(0xFFAAB0B9), faint: Color(0xFFA1A7B0), accent: Color(0xFFA6E36B), accentDim: Color(0xFF3B5A24),
  danger: Color(0xFFE0574F), protein: Color(0xFFFFD166), proteinText: Color(0xFFFFD166), carbs: Color(0xFF5AA9FF), fat: Color(0xFFFF6B6B),
  water: Color(0xFF6CC4EE), star: Color(0xFFFFD166),
);

const _glow = Pal(
  bg: Color(0xFF09100C), panel: Color(0xFF121D16), panel2: Color(0xFF18261C), panel3: Color(0xFF213226), line: Color(0xFF2A3F30),
  text: Color(0xFFE9F0E6), dim: Color(0xFFA9BBAC), faint: Color(0xFF93A796), accent: Color(0xFFA6E36B), accentDim: Color(0xFF2F4F1E),
  danger: Color(0xFFE0574F), protein: Color(0xFFFFD166), proteinText: Color(0xFFFFD166), carbs: Color(0xFF5AA9FF), fat: Color(0xFFFF6B6B),
  water: Color(0xFF6CC4EE), star: Color(0xFFFFD166),
);

Pal _lightPal(Color bg, Color panel2, Color panel3, Color line, Color text, Color dim, Color faint, Color accent, Color accentDim) => Pal(
      bg: bg, panel: Colors.white, panel2: panel2, panel3: panel3, line: line, text: text, dim: dim, faint: faint,
      accent: accent, accentDim: accentDim, danger: const Color(0xFFA5372F), protein: const Color(0xFFB98100),
      proteinText: const Color(0xFF8A5D00), carbs: const Color(0xFF2B6FD6), fat: const Color(0xFFD33A3A),
      water: const Color(0xFF1D79AD), star: const Color(0xFFB98100), light: true,
    );

final _warm = _lightPal(const Color(0xFFF3F0E8), const Color(0xFFF1EDE4), const Color(0xFFE9E4D9), const Color(0xFFDCD6C8),
    const Color(0xFF1C1E23), const Color(0xFF5B616A), const Color(0xFF6F747C), const Color(0xFF3F7A12), const Color(0xFFDCEFC8));
final _clean = _lightPal(const Color(0xFFF4F5F7), const Color(0xFFF0F2F5), const Color(0xFFE6E9EE), const Color(0xFFE1E5EA),
    const Color(0xFF16181D), const Color(0xFF566070), const Color(0xFF6B7685), const Color(0xFF2F8F1F), const Color(0xFFD9F0D2));
final _mint = _lightPal(const Color(0xFFEAF4E6), const Color(0xFFE0EEDB), const Color(0xFFD3E6CD), const Color(0xFFCFE2C9),
    const Color(0xFF14201A), const Color(0xFF4D6256), const Color(0xFF5F7566), const Color(0xFF2D7D1C), const Color(0xFFCFE9C4));

Pal get pal {
  final s = store.appSettings;
  if (s['appTheme'] == 'dark') return s['appDark'] == 'glow' ? _glow : _dark;
  return s['appLight'] == 'clean' ? _clean : (s['appLight'] == 'warm' ? _warm : _mint);
}

TextStyle osw(double size, {Color? color, FontWeight w = FontWeight.w700, double spacing = 0, double? height}) =>
    TextStyle(fontFamily: 'Oswald', fontSize: size, fontWeight: w, color: color ?? pal.text, letterSpacing: spacing, height: height);
TextStyle inter(double size, {Color? color, FontWeight w = FontWeight.w400, double? height}) =>
    TextStyle(fontFamily: 'Inter', fontSize: size, fontWeight: w, color: color ?? pal.text, height: height);
TextStyle mono(double size, {Color? color, FontWeight w = FontWeight.w500, double spacing = 0}) =>
    TextStyle(fontFamily: 'Mono', fontSize: size, fontWeight: w, color: color ?? pal.dim, letterSpacing: spacing);

void buzz() {
  if (store.appSettings['haptic'] != false) HapticFeedback.lightImpact();
}

final messengerKey = GlobalKey<ScaffoldMessengerState>();

void toast(String message, {String? action, VoidCallback? onAction}) {
  final m = messengerKey.currentState;
  if (m == null) return;
  m.clearSnackBars();
  m.showSnackBar(SnackBar(
    behavior: SnackBarBehavior.floating,
    backgroundColor: pal.panel3,
    margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
    duration: Duration(milliseconds: action != null ? 6000 : 2600),
    persist: false,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: pal.line)),
    content: Text(message, style: inter(14, w: FontWeight.w500)),
    action: action == null ? null : SnackBarAction(label: action, textColor: pal.accent, onPressed: () => onAction?.call()),
  ));
}

/// A rounded bottom sheet with a title and a close button. [builder] gets a
/// setState so the contents can redraw while the sheet is open.
Future<T?> showSheet<T>(BuildContext context, {String? title, Color? color, required Widget Function(BuildContext, StateSetter) builder}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: color ?? pal.panel,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: SafeArea(
          top: false,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const SizedBox(height: 10),
            Container(width: 42, height: 4, decoration: BoxDecoration(color: pal.line, borderRadius: BorderRadius.circular(4))),
            if (title != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 10, 8, 4),
                child: Row(children: [
                  Expanded(child: Text(title, style: osw(21), maxLines: 2, overflow: TextOverflow.ellipsis)),
                  IconButton(onPressed: () => Navigator.pop(ctx), icon: Icon(Icons.close, color: pal.dim)),
                ]),
              ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(18, 6, 18, 18),
                child: builder(ctx, setState),
              ),
            ),
          ]),
        ),
      ),
    ),
  );
}

/// Returns true only when the confirm button is pressed.
Future<bool> confirmSheet(
  BuildContext context, {
  required String title,
  String? name,
  String? detail,
  String? kcal,
  required String note,
  String confirmLabel = 'Delete',
  String cancelLabel = 'Cancel',
  bool soft = false,
}) async {
  final r = await showSheet<bool>(context, builder: (ctx, _) {
    final color = soft ? pal.accent : pal.danger;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Icon(soft ? Icons.info_outline : Icons.delete_outline, color: color, size: 40),
      const SizedBox(height: 10),
      Text(title, textAlign: TextAlign.center, style: osw(21)),
      if (name != null)
        Container(
          margin: const EdgeInsets.only(top: 14),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: pal.panel2, borderRadius: BorderRadius.circular(14)),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, style: inter(15, w: FontWeight.w600)),
                if (detail != null) Text(detail, style: mono(12)),
              ]),
            ),
            if (kcal != null) Text('$kcal kcal', style: osw(17)),
          ]),
        ),
      const SizedBox(height: 12),
      Text(note, textAlign: TextAlign.center, style: inter(14, color: pal.dim, height: 1.4)),
      const SizedBox(height: 18),
      PrimaryButton(confirmLabel, color: color, textColor: soft ? pal.onAccent : Colors.white, onTap: () => Navigator.pop(ctx, true)),
      const SizedBox(height: 6),
      TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(cancelLabel, style: inter(15, color: pal.dim, w: FontWeight.w600))),
    ]);
  });
  return r == true;
}

/// Squish: whatever is tapped shrinks a little while pressed and eases back when let go.
class Squish extends StatefulWidget {
  final Widget child;
  final double scale;
  const Squish({super.key, required this.child, this.scale = 0.93});
  @override
  State<Squish> createState() => _SquishState();
}

class _SquishState extends State<Squish> {
  bool down = false;
  Offset? start;

  void _release() {
    // Hold the squish a moment so a quick tap is still seen.
    Future<void>.delayed(const Duration(milliseconds: 70), () {
      if (mounted && down) setState(() => down = false);
    });
  }

  @override
  Widget build(BuildContext context) => Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (e) {
          start = e.position;
          setState(() => down = true);
        },
        onPointerMove: (e) {
          // Scrolling or dragging: let go of the squish.
          if (down && start != null && (e.position - start!).distance > 12) setState(() => down = false);
        },
        onPointerUp: (_) => _release(),
        onPointerCancel: (_) => setState(() => down = false),
        child: AnimatedScale(
          scale: down ? widget.scale : 1,
          duration: Duration(milliseconds: down ? 80 : 160),
          curve: Curves.easeOut,
          child: widget.child,
        ),
      );
}

class PrimaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final Color? color, textColor;
  final IconData? icon;
  const PrimaryButton(this.label, {super.key, this.onTap, this.color, this.textColor, this.icon});
  @override
  Widget build(BuildContext context) => Squish(
      child: SizedBox(
        width: double.infinity,
        child: FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: color ?? pal.accent,
            foregroundColor: textColor ?? pal.onAccent,
            padding: const EdgeInsets.symmetric(vertical: 15),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          onPressed: onTap,
          child: icon == null
              ? Text(label, style: osw(16, color: textColor ?? pal.onAccent, spacing: 0.6))
              : Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(icon, size: 20, color: textColor ?? pal.onAccent),
                  const SizedBox(width: 8),
                  Text(label, style: osw(16, color: textColor ?? pal.onAccent, spacing: 0.6)),
                ]),
        ),
      ));
}

class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding, margin;
  final VoidCallback? onTap;
  const AppCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.margin = const EdgeInsets.only(bottom: 12), this.onTap});
  @override
  Widget build(BuildContext context) {
    final card = Padding(
        padding: margin,
        child: Material(
          color: pal.panel,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: BorderSide(color: pal.line)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(onTap: onTap, child: Padding(padding: padding, child: child)),
        ),
      );
    return onTap == null ? card : Squish(child: card);
  }
}

/// The roomy card used on History, Insights and Profile: no border, a soft shadow in light themes.
class SoftCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding, margin;
  final VoidCallback? onTap;
  const SoftCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.margin = const EdgeInsets.only(bottom: 12), this.onTap});
  @override
  Widget build(BuildContext context) {
    final card = Padding(
        padding: margin,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            boxShadow: pal.light ? const [BoxShadow(color: Color(0x0F14201A), blurRadius: 2, offset: Offset(0, 1)), BoxShadow(color: Color(0x172D7D1C), blurRadius: 24, offset: Offset(0, 8))] : null,
          ),
          child: Material(
            color: pal.panel,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24), side: pal.light ? BorderSide.none : BorderSide(color: pal.line)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(onTap: onTap, child: Padding(padding: padding, child: child)),
          ),
        ),
      );
    return onTap == null ? card : Squish(child: card);
  }
}

class Pill extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;
  const Pill(this.label, {super.key, required this.active, required this.onTap});
  @override
  Widget build(BuildContext context) => Squish(
      scale: 0.9,
      child: Material(
        color: active ? pal.accent : pal.panel2,
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: Text(label, style: inter(13, w: FontWeight.w600, color: active ? pal.onAccent : pal.text)),
          ),
        ),
      ));
}

/// Segmented two/three way switch.
class Seg extends StatelessWidget {
  final Map<String, String> options;
  final String value;
  final ValueChanged<String> onChanged;
  const Seg({super.key, required this.options, required this.value, required this.onChanged});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: pal.panel2, borderRadius: BorderRadius.circular(12)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (final e in options.entries)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onChanged(e.key),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(color: e.key == value ? pal.accent : Colors.transparent, borderRadius: BorderRadius.circular(9)),
                child: Text(e.value, style: mono(11, w: FontWeight.w700, color: e.key == value ? pal.onAccent : pal.dim)),
              ),
            ),
        ]),
      );
}

InputDecoration fieldDeco(String hint, {String? label}) => InputDecoration(
      hintText: hint,
      labelText: label,
      hintStyle: inter(15, color: pal.faint),
      labelStyle: inter(14, color: pal.dim),
      filled: true,
      fillColor: pal.panel2,
      isDense: true,
      counterText: '',
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.line)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.accent, width: 1.6)),
    );

Widget field(TextEditingController c, String hint,
        {String? label, bool number = false, ValueChanged<String>? onChanged, bool autofocus = false, bool obscure = false, int? maxLength}) =>
    TextField(
      controller: c,
      autofocus: autofocus,
      obscureText: obscure,
      maxLength: maxLength,
      keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
      textCapitalization: number || obscure ? TextCapitalization.none : TextCapitalization.sentences,
      style: inter(15),
      decoration: fieldDeco(hint, label: label),
      onChanged: onChanged,
    );

Widget sectionLabel(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(2, 6, 2, 8),
      child: Text(t.toUpperCase(), style: mono(11, spacing: 2, w: FontWeight.w700)),
    );

/// Coloured "P12 · C30 · F9".
Widget macroLine(num p, num c, num f, {double size = 12}) => Text.rich(TextSpan(style: mono(size), children: [
      TextSpan(text: 'P$p', style: TextStyle(color: pal.proteinText)),
      const TextSpan(text: ' · '),
      TextSpan(text: 'C$c', style: TextStyle(color: pal.carbs)),
      const TextSpan(text: ' · '),
      TextSpan(text: 'F$f', style: TextStyle(color: pal.fat)),
    ]));

Widget bar(double fraction, Color color, {double height = 8, Color? track}) => ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: Container(
        height: height,
        color: track ?? pal.panel3,
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(widthFactor: fraction.clamp(0, 1).toDouble(), heightFactor: 1, child: ColoredBox(color: color)),
      ),
    );
