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

/// Цвет помощника: и кнопки, и его экрана.
///
/// НЕ наш синий `activeIconColor`. Синим у нас покрашено полприложения, и
/// на главном кнопка сливалась с корзинами на карточках товаров (Анна,
/// 17.12.2026). Фиолетовый нигде больше не используется, поэтому кнопку
/// видно сразу и ни с чем не спутать.
const Color tsvetPomoshchnika = Color(0xFF7C3AED);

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
  ///
  /// Внутри квадрата помещаются и сам пузырь, и волны вокруг него, поэтому
  /// пузырь заметно меньше: 32 против 42 у всей кнопки.
  ///
  /// Было 52, стало 42: Анна попросила убавить ещё на пятую часть
  /// (17.12.2026), кнопка закрывала собой содержимое экрана.
  static const double _razmer = 42;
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
                child: PuzyrPomoshchnika(
                  storona: _razmer,
                  // Волны идут, только пока кнопку видно. Прятать её и
                  // продолжать крутить анимацию значит жечь батарею и
                  // кадры впустую на каждом экране приложения.
                  zhivaya: pokazat,
                ),
              ),
            ),
          ),
        );
      },
    );
  }

}

/*
 * ПУЗЫРЬ С ВОЛНАМИ (17.12.2026, просьба Анны).
 *
 * Сначала кнопка была обычным кружком. Анна попросила три вещи: сделать
 * поменьше, придать форму пузыря сообщения, как у значка чатов в нижнем
 * меню, и чтобы от неё расходились волны. Волны нужны, чтобы человек
 * заметил кнопку и понял, что она живая, а не часть вёрстки.
 *
 * Волны именно расходятся и гаснут, а не увеличивают сам пузырь: прыгающая
 * кнопка раздражает через минуту, а тихие круги в стороне нет.
 */
class PuzyrPomoshchnika extends StatefulWidget {
  /// Сторона квадрата, в который всё помещается.
  final double storona;

  /// Крутить ли волны. Спрятанная кнопка их не крутит.
  final bool zhivaya;

  const PuzyrPomoshchnika({
    super.key,
    required this.storona,
    this.zhivaya = true,
  });

  @override
  State<PuzyrPomoshchnika> createState() => _PuzyrPomoshchnikaState();
}

class _PuzyrPomoshchnikaState extends State<PuzyrPomoshchnika>
    with SingleTickerProviderStateMixin {
  late final AnimationController _volny = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );

  @override
  void initState() {
    super.initState();

    if (widget.zhivaya) _volny.repeat();
  }

  @override
  void didUpdateWidget(PuzyrPomoshchnika staraya) {
    super.didUpdateWidget(staraya);

    if (widget.zhivaya && !_volny.isAnimating) {
      _volny.repeat();
    }

    if (!widget.zhivaya && _volny.isAnimating) {
      _volny.stop();
    }
  }

  @override
  void dispose() {
    _volny.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.storona,
      height: widget.storona,
      child: AnimatedBuilder(
        animation: _volny,
        builder: (context, _) {
          return CustomPaint(
            painter: _RisovalshchikPuzyrya(_volny.value),
            child: const Center(
              child: Icon(
                Icons.auto_awesome,
                color: Colors.white,
                size: 16,
              ),
            ),
          );
        },
      ),
    );
  }
}

class _RisovalshchikPuzyrya extends CustomPainter {
  /// Текущий шаг круга анимации, от нуля до единицы.
  final double shag;

  const _RisovalshchikPuzyrya(this.shag);

  /// Доля стороны, которую занимает сам пузырь.
  static const double _dolyaPuzyrya = 0.77;

  @override
  void paint(Canvas canvas, Size size) {
    final centr = Offset(size.width / 2, size.height / 2);
    final radius = size.width * _dolyaPuzyrya / 2;

    _volny(canvas, centr, radius);
    _ten(canvas, centr, radius);
    _puzyr(canvas, centr, radius);
  }

  /*
   * Две волны, вторая отстаёт от первой на половину круга.
   *
   * ОБВОДКОЙ, А НЕ ЗАЛИВКОЙ. Залитые круги на тёмном фоне сливаются в одно
   * мутное пятно вокруг кнопки, и волны не читаются вовсе. Тонкое кольцо
   * видно сразу, и оно не спорит с самим пузырём.
   *
   * Уходят ЗА пределы своего квадрата, до двух радиусов: иначе волне негде
   * разойтись, и выходит не волна, а ободок. Рисовать за краем можно,
   * CustomPaint ничего не обрезает.
   */
  void _volny(Canvas canvas, Offset centr, double radius) {
    final predel = radius * 1.95;

    for (final sdvig in [0.0, 0.5]) {
      final t = (shag + sdvig) % 1.0;

      // Прозрачность падает к концу: волна не обрывается, а растворяется.
      final kraska = Paint()
        ..color = tsvetPomoshchnika.withValues(alpha: (1 - t) * 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2;

      canvas.drawCircle(centr, radius + (predel - radius) * t, kraska);
    }
  }

  void _ten(Canvas canvas, Offset centr, double radius) {
    final kraska = Paint()
      ..color = Colors.black.withValues(alpha: .22)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5);

    canvas.drawCircle(centr.translate(0, 2), radius, kraska);
  }

  /// Сам пузырь: круг с хвостиком слева снизу, как значок чатов в меню.
  void _puzyr(Canvas canvas, Offset centr, double radius) {
    final kraska = Paint()..color = tsvetPomoshchnika;

    final put = Path()
      ..addOval(Rect.fromCircle(center: centr, radius: radius));

    // Хвостик. Три точки: две на окружности, одна вынесена наружу вниз и
    // влево. Получается капля, приросшая к кругу, а не отдельный угол.
    final hvostik = Path()
      ..moveTo(centr.dx - radius * 0.72, centr.dy + radius * 0.52)
      ..lineTo(centr.dx - radius * 0.98, centr.dy + radius * 1.02)
      ..lineTo(centr.dx - radius * 0.22, centr.dy + radius * 0.86)
      ..close();

    canvas.drawPath(Path.combine(PathOperation.union, put, hvostik), kraska);
  }

  @override
  bool shouldRepaint(_RisovalshchikPuzyrya staryy) => staryy.shag != shag;
}
