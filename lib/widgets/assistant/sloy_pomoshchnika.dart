// ============================================================
// "Кнопка помощника поверх всех экранов"
// ============================================================
//
// ЗАЧЕМ (задача 122, 17.12.2026). Александр: «кнопка ложится поверх экрана,
// человек нажимает и начинает всё, что наш диалог умеет». Так же сделано у
// Авито и у Розетки, только там это их собственные помощники.
//
// ПОЧЕМУ ОДИН СЛОЙ НА ВСЁ ПРИЛОЖЕНИЕ, А НЕ КНОПКА НА КАЖДОМ ЭКРАНЕ. Экранов
// у нас около сотни. Положить кнопку по месту значит забыть половину, а
// потом ещё раз забыть при добавлении нового экрана. Слой стоит один раз
// над навигатором, и дальше он есть везде сам собой.
//
// ПОВЕДЕНИЕ, как договорились с Анной 17.12.2026:
//  - перетаскивается пальцем и остаётся ровно там, куда её поставили;
//  - место запоминается на телефоне;
//  - прячется, как только человек начал листать;
//  - возвращается через три секунды после остановки;
//  - не мешает: при открытой клавиатуре и на самом экране разговора её нет.

import 'dart:async';

import 'package:flutter/material.dart';

import 'package:lidle/constants.dart';
import 'package:lidle/hive_service.dart';
import 'package:lidle/pages/assistant/ekran_pomoshchnika.dart';

class SloyPomoshchnika extends StatefulWidget {
  final Widget child;

  const SloyPomoshchnika({super.key, required this.child});

  /// Спрятать кнопку принудительно.
  ///
  /// Нужно самому экрану разговора: кнопка, открывающая то, что и так
  /// открыто, только занимает место.
  static final ValueNotifier<bool> skryta = ValueNotifier<bool>(false);

  @override
  State<SloyPomoshchnika> createState() => _SloyPomoshchnikaState();
}

class _SloyPomoshchnikaState extends State<SloyPomoshchnika> {
  /// Сторона кнопки и отступ от края.
  static const double _razmer = 56;
  static const double _otstup = 12;

  /// Сколько ждать после остановки прокрутки, прежде чем вернуть кнопку.
  static const Duration _pauza = Duration(seconds: 3);

  static const String _klyuchX = 'pomoshchnikX';
  static const String _klyuchY = 'pomoshchnikY';

  Offset? _mesto;
  bool _vidno = true;
  bool _tashchim = false;
  Timer? _vozvrat;

  @override
  void dispose() {
    _vozvrat?.cancel();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    // Место считаем, когда уже известен размер экрана: сохранённое могло
    // прийти с другого телефона или с другого поворота.
    _mesto = _podnyat(MediaQuery.sizeOf(context));
  }

  /// Поднять сохранённое место, а если его нет, встать над нижним меню
  /// справа: там кнопка никому не мешает и видна сразу.
  Offset _podnyat(Size ekran) {
    final x = HiveService.getUserData(_klyuchX);
    final y = HiveService.getUserData(_klyuchY);

    if (x is num && y is num) {
      return _vgranitsah(Offset(x.toDouble(), y.toDouble()), ekran);
    }

    return Offset(
      ekran.width - _razmer - _otstup,
      ekran.height - bottomNavHeight - _razmer - 40,
    );
  }

  /// Не дать кнопке уехать за край экрана.
  Offset _vgranitsah(Offset tochka, Size ekran) {
    return Offset(
      tochka.dx.clamp(_otstup, ekran.width - _razmer - _otstup),
      tochka.dy.clamp(_otstup, ekran.height - _razmer - _otstup),
    );
  }

  /*
   * ПРОКРУТКУ ЛОВИМ ОДНИМ СЛУШАТЕЛЕМ НАД ВСЕМ ДЕРЕВОМ.
   *
   * Любой список в приложении рассылает уведомления о прокрутке наверх, и
   * слой над навигатором слышит их все. Значит прятать кнопку умеет и лента
   * главной, и витрина магазина, и выдача, и любой список, который появится
   * завтра, без единой правки по месту.
   */
  bool _prokrutka(ScrollNotification uvedomlenie) {
    if (uvedomlenie is ScrollStartNotification ||
        uvedomlenie is ScrollUpdateNotification) {
      _vozvrat?.cancel();

      if (_vidno && !_tashchim) {
        setState(() => _vidno = false);
      }
    }

    if (uvedomlenie is ScrollEndNotification) {
      _vozvrat?.cancel();
      _vozvrat = Timer(_pauza, () {
        if (mounted) setState(() => _vidno = true);
      });
    }

    // false: уведомление идёт дальше, своим подписчикам.
    return false;
  }

  void _tyanem(DragUpdateDetails detali, Size ekran) {
    final mesto = _mesto;

    if (mesto == null) return;

    setState(() {
      _tashchim = true;
      _vidno = true;
      _mesto = _vgranitsah(mesto + detali.delta, ekran);
    });
  }

  /*
   * ОТПУСТИЛИ: КНОПКА ОСТАЁТСЯ ТАМ, КУДА ЕЁ ПОСТАВИЛИ (17.12.2026).
   *
   * Сначала она прилипала к ближнему краю, как это принято у плавающих
   * кнопок. Анна на проверке сказала прямо: хочу оставить посреди экрана, а
   * она уезжает. Так что никакого прилипания: место человека, ему и решать.
   * Границы остаются, чтобы кнопку нельзя было загнать за край и потерять.
   */
  Future<void> _otpustili(Size ekran) async {
    final mesto = _mesto;

    if (mesto == null) return;

    setState(() => _tashchim = false);

    await HiveService.saveUserData(_klyuchX, mesto.dx);
    await HiveService.saveUserData(_klyuchY, mesto.dy);
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: _prokrutka,
      child: Stack(
        children: [
          widget.child,
          _knopka(context),
        ],
      ),
    );
  }

  Widget _knopka(BuildContext context) {
    final ekran = MediaQuery.sizeOf(context);
    final mesto = _mesto ?? _podnyat(ekran);

    // Клавиатура открыта: кнопка висела бы поверх текста, который человек
    // как раз набирает.
    final klaviatura = MediaQuery.viewInsetsOf(context).bottom > 0;

    return ValueListenableBuilder<bool>(
      valueListenable: SloyPomoshchnika.skryta,
      builder: (context, skryta, _) {
        final pokazat = _vidno && !skryta && !klaviatura;

        return AnimatedPositioned(
          duration: _tashchim
              ? Duration.zero
              : const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          left: mesto.dx,
          top: mesto.dy,
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 180),
            opacity: pokazat ? 1 : 0,
            child: IgnorePointer(
              ignoring: !pokazat,
              child: GestureDetector(
                onPanUpdate: (d) => _tyanem(d, ekran),
                onPanEnd: (_) => _otpustili(ekran),
                onTap: pokazatPomoshchnika,
                child: _kruzhok(),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _kruzhok() {
    return Container(
      width: _razmer,
      height: _razmer,
      decoration: BoxDecoration(
        color: activeIconColor,
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: .35),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: const Icon(
        Icons.auto_awesome,
        color: Colors.white,
        size: 26,
      ),
    );
  }
}
