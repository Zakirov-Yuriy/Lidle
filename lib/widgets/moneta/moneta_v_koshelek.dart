// ============================================================
// "Монета падает в кошелёк: что видит человек после репоста"
// ============================================================
//
// ЗАДАЧА 132 (24.12.2026). Человек поделился карточкой, ему начислили
// монету. Показываем это: монета взлетает, уменьшается и уходит в кошелёк,
// рядом всплывает «плюс один». Через секунду экран сам закрывается, и
// человек остаётся там, где был.
//
// ПОВЕРХ ЗАТЕМНЁННОГО ЭКРАНА, а не на своей подложке. Своя подложка
// читается как переход в другое место, а человек никуда не уходил: он
// только что отправил ссылку и ждёт возврата к карточке.
//
// ПРОПУСКАЕТСЯ НАЖАТИЕМ. Анимация приятна один раз, а человек делится
// десятками карточек. Заставлять его ждать секунду каждый раз неуважительно.

import 'package:flutter/material.dart';

import 'moneta_lidle.dart';

/// Показать полёт монеты. Ждать окончания не нужно: экран закроется сам.
Future<void> pokazatMonetuVKoshelek(
  BuildContext context, {
  int skolko = 1,
}) {
  return Navigator.of(context, rootNavigator: true).push(
    PageRouteBuilder(
      opaque: false,
      barrierColor: Colors.black54,
      barrierDismissible: true,
      transitionDuration: const Duration(milliseconds: 160),
      pageBuilder: (_, __, ___) => _OknoMonety(skolko: skolko),
    ),
  );
}

class _OknoMonety extends StatefulWidget {
  final int skolko;

  const _OknoMonety({required this.skolko});

  @override
  State<_OknoMonety> createState() => _OknoMonetyState();
}

class _OknoMonetyState extends State<_OknoMonety>
    with SingleTickerProviderStateMixin {
  late final AnimationController _hod;

  /// Подъём монеты и уход в кошелёк.
  late final Animation<double> _polet;

  /// Уменьшение к концу пути: монета «улетает» в кошелёк.
  late final Animation<double> _razmer;

  /// Исчезновение в самом конце.
  late final Animation<double> _vidimost;

  @override
  void initState() {
    super.initState();

    _hod = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1150),
    );

    _polet = CurvedAnimation(
      parent: _hod,
      curve: const Interval(0.15, 1, curve: Curves.easeInBack),
    );

    _razmer = Tween<double>(begin: 1, end: 0.35).animate(
      CurvedAnimation(
        parent: _hod,
        curve: const Interval(0.35, 1, curve: Curves.easeIn),
      ),
    );

    _vidimost = Tween<double>(begin: 1, end: 0).animate(
      CurvedAnimation(parent: _hod, curve: const Interval(0.82, 1)),
    );

    _hod.forward().whenComplete(_zakryt);
  }

  @override
  void dispose() {
    _hod.dispose();
    super.dispose();
  }

  void _zakryt() {
    if (!mounted) return;

    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final vysota = MediaQuery.sizeOf(context).height;

    return GestureDetector(
      // Нажатие в любом месте пропускает показ.
      onTap: _zakryt,
      behavior: HitTestBehavior.opaque,
      child: Material(
        color: Colors.transparent,
        child: Stack(
          alignment: Alignment.center,
          children: [
            AnimatedBuilder(
              animation: _hod,
              builder: (_, __) {
                // Путь: от середины экрана вверх, к кошельку. Кошелёк живёт
                // в профиле, то есть вверху справа по ощущению человека,
                // поэтому монета уходит туда же.
                final podem = -vysota * 0.28 * _polet.value;
                final vbok = 70 * _polet.value;

                return Transform.translate(
                  offset: Offset(vbok, podem),
                  child: Transform.scale(
                    scale: _razmer.value,
                    child: Opacity(
                      opacity: _vidimost.value.clamp(0, 1),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const MonetaLidle(razmer: 96),
                          const SizedBox(height: 14),
                          Text(
                            '+${widget.skolko}',
                            style: const TextStyle(
                              color: Color(0xFFF6C64B),
                              fontSize: 30,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'Монета за то, что поделились',
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
