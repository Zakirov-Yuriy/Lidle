// ============================================================
// "Монета падает в кошелёк: что видит человек после репоста"
// ============================================================
//
// ЗАДАЧА 132 (24.12.2026). Человек поделился карточкой, ему начислили
// монету. Показываем это: монета падает сверху, подпрыгивает, как настоящая,
// и уходит в кошелёк. Выбор заказчика из трёх вариантов.
//
// УЛЕТАЕТ ВПРАВО ВНИЗ, к значку профиля в нижнем меню: кошелёк человека
// живёт там, в карточке «ФИНАНСЫ». Полёт вверх выглядел бы красиво, но увёл
// бы монету в пустоту.
//
// ПОКАЗЫВАЕМ НАЛОЖЕНИЕМ, А НЕ ЭКРАНОМ. Так было: монета открывалась
// отдельным экраном поверх всего. Пока человек был в почте, этот экран
// успевал открыться и перехватывал возврат: приложение возвращалось на
// него, а он к тому времени уже отыграл и оставался пустым. Человек видел
// черноту вместо карточки, с которой делился. Поймали 24.12.2026.
//
// Наложение живёт поверх текущего экрана и навигацию не трогает вовсе,
// поэтому возврат из почты всегда приводит на карточку.
//
// ПРОПУСКАЕТСЯ НАЖАТИЕМ: анимация приятна один раз, а делятся люди
// десятками карточек.

import 'package:flutter/material.dart';
import 'package:lidle/services/zvuk_monety.dart';

import 'moneta_lidle.dart';

/// Показать полёт монеты. Ждать окончания не нужно: наложение снимет себя
/// само.
void pokazatMonetuVKoshelek(BuildContext context, {int skolko = 1}) {
  final sloy = Overlay.maybeOf(context, rootOverlay: true);

  // Экран мог уже закрыться, пока человек был в чужом приложении. Тогда
  // показывать некуда, и это не повод ругаться.
  if (sloy == null) return;

  late final OverlayEntry zapis;

  zapis = OverlayEntry(
    builder: (_) => _PoletMonety(
      skolko: skolko,
      kogdaKonchitsya: () {
        if (zapis.mounted) zapis.remove();
      },
    ),
  );

  sloy.insert(zapis);
}

class _PoletMonety extends StatefulWidget {
  final int skolko;
  final VoidCallback kogdaKonchitsya;

  const _PoletMonety({required this.skolko, required this.kogdaKonchitsya});

  @override
  State<_PoletMonety> createState() => _PoletMonetyState();
}

class _PoletMonetyState extends State<_PoletMonety>
    with SingleTickerProviderStateMixin {
  late final AnimationController _hod;

  /// Уже сняли наложение: второй раз снимать нельзя.
  bool _snyali = false;

  @override
  void initState() {
    super.initState();

    // Звук начинаем сразу: он короткий, и к моменту, когда монета
    // стукнется о середину экрана, как раз отыграют первые ноты.
    ZvukMonety.igrat();

    _hod = AnimationController(
      vsync: this,
      // Две с половиной секунды, а не полторы (правка 24.12.2026).
      // Полутора секунд не хватало: монета пролетала, и человек не успевал
      // её разглядеть. Дольше всего она теперь просто стоит на месте.
      duration: const Duration(milliseconds: 2500),
    )..forward().whenComplete(_snyat);
  }

  @override
  void dispose() {
    _hod.dispose();
    super.dispose();
  }

  void _snyat() {
    if (_snyali) return;

    _snyali = true;

    widget.kogdaKonchitsya();
  }

  /// Падение сверху, подскок и уход в кошелёк.
  ///
  /// Высота считается в долях экрана, чтобы на маленьком телефоне монета не
  /// улетала за край, а на большом не еле двигалась.
  Offset _gde(Size ekran) {
    final t = _hod.value;

    // Падение: сверху за край экрана до середины.
    if (t < 0.22) {
      final dolya = Curves.easeIn.transform(t / 0.22);

      return Offset(0, -ekran.height * 0.75 * (1 - dolya));
    }

    // Подскок: вверх и обратно, как настоящая монета о стол.
    if (t < 0.36) {
      final dolya = (t - 0.22) / 0.14;
      final podskok = -36 * (4 * dolya * (1 - dolya));

      return Offset(0, podskok);
    }

    // Остановка: самая длинная часть показа. Ради неё всё и затевалось,
    // человек должен успеть разглядеть монету и число.
    if (t < 0.72) return Offset.zero;

    // Уход в кошелёк: вправо вниз, к значку профиля в нижнем меню.
    final dolya = Curves.easeInCubic.transform((t - 0.72) / 0.28);

    return Offset(
      ekran.width * 0.38 * dolya,
      ekran.height * 0.42 * dolya,
    );
  }

  double _razmer() {
    final t = _hod.value;

    if (t < 0.72) return 1;

    // К концу пути монета уменьшается: так читается, что она улетает вдаль,
    // а не просто сползает вбок.
    return 1 - 0.78 * Curves.easeInCubic.transform((t - 0.72) / 0.28);
  }

  double _vidimost() {
    final t = _hod.value;

    if (t < 0.08) return t / 0.08;

    if (t < 0.88) return 1;

    return (1 - (t - 0.88) / 0.12).clamp(0, 1).toDouble();
  }

  /// Затемнение: появляется с монетой и уходит вместе с ней.
  double _zatemnenie() {
    final t = _hod.value;

    if (t < 0.10) return (t / 0.10) * 0.55;

    if (t < 0.80) return 0.55;

    return (0.55 * (1 - (t - 0.80) / 0.20)).clamp(0, 0.55).toDouble();
  }

  @override
  Widget build(BuildContext context) {
    final ekran = MediaQuery.sizeOf(context);

    return Positioned.fill(
      child: GestureDetector(
        onTap: _snyat,
        behavior: HitTestBehavior.opaque,
        child: AnimatedBuilder(
          animation: _hod,
          builder: (_, __) {
            final smeshchenie = _gde(ekran);

            return Material(
              color: Colors.black.withValues(alpha: _zatemnenie()),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Transform.translate(
                    offset: smeshchenie,
                    child: Transform.scale(
                      scale: _razmer(),
                      child: Opacity(
                        opacity: _vidimost(),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const MonetaLidle(razmer: 110),

                            // Подпись держится только на месте, пока монета
                            // стоит: в полёте она бы размазалась.
                            if (_hod.value > 0.22 && _hod.value < 0.78) ...[
                              const SizedBox(height: 16),
                              Text(
                                '+${widget.skolko}',
                                style: const TextStyle(
                                  color: Color(0xFFF6C64B),
                                  fontSize: 32,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 4),
                              const Text(
                                'Монета за то, что поделились',
                                style: TextStyle(
                                  color: Colors.white70,
                                  fontSize: 14,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
