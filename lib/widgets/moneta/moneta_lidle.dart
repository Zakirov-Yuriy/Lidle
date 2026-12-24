// ============================================================
// "Монета ЛИДЛЕ: вращается сама, нажимать нечего"
// ============================================================
//
// ЗАЧЕМ (задача 132, 24.12.2026). Монета стоит над кнопкой «Поделиться» на
// карточке товара и объявления и привлекает к ней внимание. Это чистое
// украшение: нажатий она не ловит и ничего не делает, смысл появится
// позже, когда к делению ссылками привяжут начисление.
//
// РИСУЕМ КОДОМ, а не картинкой. Монета должна быть чёткой на любом экране и
// в любом размере, а готовая картинка на крупных экранах мылится. Заодно не
// пришлось трогать список ресурсов приложения.
//
// ДВУСТОРОННЯЯ. При повороте за девяносто градусов буква оказалась бы
// зеркальной, как в отражении. Поэтому за этой гранью монета рисуется той
// же лицевой стороной, только развёрнутой: буква читается в любом
// положении, а движение остаётся непрерывным.

import 'dart:math' as math;

import 'package:flutter/material.dart';

class MonetaLidle extends StatefulWidget {
  /// Поперечник монеты в точках.
  final double razmer;

  /// Сколько длится полный оборот.
  final Duration oborot;

  const MonetaLidle({
    super.key,
    this.razmer = 44,
    this.oborot = const Duration(milliseconds: 3400),
  });

  @override
  State<MonetaLidle> createState() => _MonetaLidleState();
}

class _MonetaLidleState extends State<MonetaLidle>
    with SingleTickerProviderStateMixin {
  late final AnimationController _chasy;

  @override
  void initState() {
    super.initState();

    _chasy = AnimationController(vsync: this, duration: widget.oborot)
      ..repeat();
  }

  @override
  void dispose() {
    _chasy.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: SizedBox(
        width: widget.razmer,
        height: widget.razmer,
        child: AnimatedBuilder(
          animation: _chasy,
          builder: (_, __) {
            final ugol = _chasy.value * 2 * math.pi;

            // За гранью в девяносто градусов показываем ту же сторону,
            // довернув её на пол-оборота. Ширина монеты от этого не
            // меняется, потому что косинус по модулю тот же, а буква
            // перестаёт быть зеркальной.
            final licom = math.cos(ugol) >= 0;
            final povorot = licom ? ugol : ugol + math.pi;

            final matrica = Matrix4.identity()
              // Лёгкая перспектива: без неё монета просто сплющивается
              // и разворачивается обратно, без ощущения объёма.
              ..setEntry(3, 2, 0.0014)
              ..rotateY(povorot);

            return Transform(
              alignment: Alignment.center,
              transform: matrica,
              child: CustomPaint(
                size: Size.square(widget.razmer),
                painter: _RisovalshchikMonety(),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _RisovalshchikMonety extends CustomPainter {
  /// Цвета золота: от светлого блика сверху слева к тёмному низу справа.
  static const Color svetloe = Color(0xFFFFE9A8);
  static const Color srednee = Color(0xFFF6C64B);
  static const Color temnoe = Color(0xFFD99E1F);
  static const Color teni = Color(0xFF9A6B0C);
  static const Color riska = Color(0xFF8A5E09);
  static const Color bukva = Color(0xFFFFF3CE);

  @override
  void paint(Canvas holst, Size razmer) {
    final centr = Offset(razmer.width / 2, razmer.height / 2);
    final radius = razmer.width / 2;

    final pryamougolnik = Rect.fromCircle(center: centr, radius: radius);

    // Гурт: внешний круг монеты.
    holst.drawCircle(
      centr,
      radius,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [svetloe, srednee, temnoe, teni],
          stops: [0.0, 0.28, 0.62, 1.0],
        ).createShader(pryamougolnik),
    );

    _nasechki(holst, centr, radius);

    // Поле монеты, то, что внутри гурта.
    holst.drawCircle(
      centr,
      radius * 0.855,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFFFF6D6), Color(0xFFF2BE3C), Color(0xFFB8810F)],
          stops: [0.0, 0.45, 1.0],
        ).createShader(pryamougolnik),
    );

    final obvodka = Paint()
      ..style = PaintingStyle.stroke
      ..color = riska.withValues(alpha: 0.5)
      ..strokeWidth = math.max(1, razmer.width * 0.016);

    holst.drawCircle(centr, radius * 0.855, obvodka);

    holst.drawCircle(
      centr,
      radius * 0.735,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = riska.withValues(alpha: 0.35)
        ..strokeWidth = math.max(0.8, razmer.width * 0.012),
    );

    _bukva(holst, centr, razmer.width);
    _blik(holst, centr, radius);
  }

  /// Насечки по гурту: шестьдесят рисок, как на настоящей монете.
  void _nasechki(Canvas holst, Offset centr, double radius) {
    final kist = Paint()
      ..color = riska.withValues(alpha: 0.55)
      ..strokeWidth = math.max(0.8, radius * 0.035)
      ..strokeCap = StrokeCap.butt;

    const skolko = 60;

    for (var i = 0; i < skolko; i++) {
      final ugol = (i / skolko) * 2 * math.pi;
      final napravlenie = Offset(math.cos(ugol), math.sin(ugol));

      holst.drawLine(
        centr + napravlenie * (radius * 0.88),
        centr + napravlenie * (radius * 0.985),
        kist,
      );
    }
  }

  /// Буква с лёгкой тенью под ней: так она выглядит выпуклой, а не
  /// нарисованной.
  void _bukva(Canvas holst, Offset centr, double shirina) {
    void napisat(Color cvet, Offset smeshchenie) {
      final nadpis = TextPainter(
        text: TextSpan(
          text: 'L',
          style: TextStyle(
            color: cvet,
            fontSize: shirina * 0.52,
            fontWeight: FontWeight.w700,
            fontFamily: 'serif',
            height: 1,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

      nadpis.paint(
        holst,
        centr -
            Offset(nadpis.width / 2, nadpis.height / 2) +
            smeshchenie,
      );
    }

    napisat(const Color(0xFF7A5207).withValues(alpha: 0.45),
        Offset(0, shirina * 0.018));
    napisat(bukva, Offset.zero);
  }

  /// Блик сверху слева: именно он читается как «металл».
  void _blik(Canvas holst, Offset centr, double radius) {
    final mesto = Rect.fromCenter(
      center: centr + Offset(-radius * 0.28, -radius * 0.38),
      width: radius * 0.9,
      height: radius * 0.58,
    );

    holst.save();
    holst.translate(mesto.center.dx, mesto.center.dy);
    holst.rotate(-0.42);
    holst.translate(-mesto.center.dx, -mesto.center.dy);

    holst.drawOval(
      mesto,
      Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.white.withValues(alpha: 0.75),
            Colors.white.withValues(alpha: 0.0),
          ],
        ).createShader(mesto),
    );

    holst.restore();
  }

  @override
  bool shouldRepaint(covariant _RisovalshchikMonety staryy) => false;
}
