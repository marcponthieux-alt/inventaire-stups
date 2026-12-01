import 'package:flutter/material.dart';

import 'codes.dart';
import 'models.dart';

class C {
  static const ink = Color(0xFF111827);
  static const muted = Color(0xFF4B5563);
  static const line = Color(0xFFE5E7EB);
  static const bg = Color(0xFFF4F6F8);
  static const pri = Color(0xFF0F5C8C);
  static const priBg = Color(0xFFE0EEF7);
  static const ok = Color(0xFF067647);
  static const okBg = Color(0xFFDCFAE6);
  static const ko = Color(0xFFB42318);
  static const koBg = Color(0xFFFEE4E2);
  static const na = Color(0xFF344054);
  static const naBg = Color(0xFFEAECF0);
  static const warn = Color(0xFFB93815);
  static const warnBg = Color(0xFFFDEAD7);
}

ThemeData appTheme() {
  final base = ThemeData(useMaterial3: true, colorSchemeSeed: C.pri, scaffoldBackgroundColor: C.bg);
  return base.copyWith(
    appBarTheme: const AppBarTheme(backgroundColor: C.bg, foregroundColor: C.ink, elevation: 0, centerTitle: false),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: C.pri,
        minimumSize: const Size.fromHeight(56),
        textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: C.ink,
        minimumSize: const Size.fromHeight(50),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        side: const BorderSide(color: Color(0xFFD0D5DD)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
    ),
  );
}

(Color, Color) resultColors(String r) => switch (r) {
      Result.conforme => (C.okBg, C.ok),
      Result.ecart => (C.koBg, C.ko),
      _ => (C.naBg, C.na),
    };

class Chip2 extends StatelessWidget {
  final String text;
  final Color bg;
  final Color fg;
  const Chip2(this.text, this.bg, this.fg, {super.key});

  factory Chip2.result(String r) {
    final (bg, fg) = resultColors(r);
    return Chip2(Result.label(r), bg, fg);
  }

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
        child: Text(text, style: TextStyle(color: fg, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: .3)),
      );
}

class CardBox extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  final Color? color;
  final Color? border;
  const CardBox({super.key, required this.child, this.padding = const EdgeInsets.all(14), this.onTap, this.color, this.border});

  @override
  Widget build(BuildContext context) => Material(
        color: color ?? Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: border ?? C.line, width: border == null ? 1 : 2),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(padding: padding, child: child),
        ),
      );
}

/// Affiche "39 unités = 7 boîtes + 4 unités".
class TheoBox extends StatelessWidget {
  final int theo;
  final int upb;
  const TheoBox({super.key, required this.theo, required this.upb});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: C.priBg, borderRadius: BorderRadius.circular(12)),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Stock théorique', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF0B4566))),
              Text('$theo unités', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: Color(0xFF0B4566))),
            ]),
          ),
          Text('= ${theo ~/ (upb <= 0 ? 1 : upb)} boîtes\n+ ${theo % (upb <= 0 ? 1 : upb)} unités',
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Color(0xFF0B4566))),
        ]),
      );
}

/// Code-barres EAN-13 dessiné à l'écran (pour la douchette du PC).
class Ean13View extends StatelessWidget {
  final String code;
  final double height;
  const Ean13View(this.code, {super.key, this.height = 130});

  @override
  Widget build(BuildContext context) {
    if (!isValidEan13(code)) {
      return Text(code, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700));
    }
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(24, 18, 24, 10),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(
          width: 95 * 3.2,
          height: height,
          child: CustomPaint(painter: _EanPainter(ean13Pattern(code))),
        ),
        const SizedBox(height: 8),
        Text(code, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: 3, color: Colors.black)),
      ]),
    ),
    );
  }
}

class _EanPainter extends CustomPainter {
  final String pattern;
  _EanPainter(this.pattern);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width / pattern.length;
    final paint = Paint()..color = Colors.black;
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    for (var i = 0; i < pattern.length; i++) {
      if (pattern[i] == '1') {
        canvas.drawRect(Rect.fromLTWH(i * w, 0, w + 0.3, size.height), paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _EanPainter old) => old.pattern != pattern;
}

void toast(BuildContext context, String msg) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating));
}

/// Nom de la gamme : un mot par couleur, accolés sans espace.
const brandWords = ['Alice', 'Inventaire', 'Stup'];

class BrandMark extends StatelessWidget {
  final double size;
  const BrandMark({super.key, this.size = 13});

  @override
  Widget build(BuildContext context) => Text.rich(
        TextSpan(children: [
          for (var i = 0; i < brandWords.length; i++)
            TextSpan(text: brandWords[i], style: TextStyle(color: i.isEven ? C.pri : C.warn)),
        ]),
        style: TextStyle(fontSize: size, fontWeight: FontWeight.w800),
      );
}
