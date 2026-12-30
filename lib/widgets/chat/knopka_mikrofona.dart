// ============================================================
//  "Кнопка микрофона с записью по удержанию"
// ============================================================

import 'dart:async';
import 'dart:io';
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lidle/constants.dart';
import 'package:lidle/core/logger.dart';
import 'package:lidle/widgets/chat/okno_zapisi_golosa.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';

/// Запись голосового по удержанию кнопки (решение Анны 30.12.2026).
///
/// КАК В ТЕЛЕГРАМЕ. Зажал, сказал, отпустил, и голосовое ушло. Это самый
/// быстрый способ: ни одного лишнего нажатия на обычном коротком сообщении.
///
/// ОТТЯНУЛ ВВЕРХ, ЗАПИСЬ ЗАКРЕПИЛАСЬ. Длинное сообщение держать пальцем
/// неудобно, да и рука устаёт. После закрепления палец можно убрать, а на
/// экране появляются «Отмена» и «Отправить».
///
/// УВЁЛ ВЛЕВО, ЗАПИСЬ ОТМЕНИЛАСЬ. Привычное движение: передумал на половине
/// фразы, не отпуская палец сдвинул в сторону, и ничего не ушло.
class KnopkaMikrofona extends StatefulWidget {
  const KnopkaMikrofona({
    super.key,
    required this.naZapis,
    required this.naSostoyanie,
    required this.mozhno,
    required this.naZapret,
  });

  /// Запись готова: путь к файлу и длительность.
  final void Function(ZapisGolosa zapis) naZapis;

  /// Идёт ли запись: экран чата прячет на это время поле ввода.
  final void Function(bool idet) naSostoyanie;

  /*
   * ГОЛОСОВОЕ ЭТО ТАКОЕ ЖЕ ВЛОЖЕНИЕ, как фотография и файл.
   *
   * Пока вложения не подключены или кончилось место, писать его нельзя.
   * Забыли об этом сначала, и микрофон спокойно работал рядом с бледной
   * скрепкой: человек наговаривал сообщение и получал отказ уже при
   * отправке. Поймали 30.12.2026.
   */
  final bool mozhno;

  /// Нажали, когда нельзя: экран чата объяснит, в чём дело.
  final VoidCallback naZapret;

  @override
  State<KnopkaMikrofona> createState() => _KnopkaMikrofonaState();
}

class _KnopkaMikrofonaState extends State<KnopkaMikrofona>
    with SingleTickerProviderStateMixin {
  final AudioRecorder _pisec = AudioRecorder();

  Timer? _chasy;

  int _sekund = 0;

  bool _idet = false;

  /// Запись закреплена: палец отпущен, но она продолжается.
  bool _zakrepleno = false;

  /*
   * ДВА ОТДЕЛЬНЫХ ПРИЗНАКА, И ЭТО НЕ ИЗЛИШЕСТВО.
   *
   * `_palec` это палец на кнопке прямо сейчас. `_pishet` это то, что
   * микрофон действительно включился. Между ними проходит время: система
   * спрашивает разрешение, открывает файл, заводит кодек. Человек за эти
   * доли секунды успевает отпустить палец.
   *
   * Раньше признак был один, и отпускание в этот промежуток просто
   * терялось: запись включалась сама собой уже после того, как палец
   * убрали, а на экране оставалась кнопка, которую надо было жать второй
   * раз. Поймали 30.12.2026.
   */
  bool _palec = false;

  bool _pishet = false;

  /*
   * ВИДЖЕТ УЖЕ СНЯТ С ЭКРАНА.
   *
   * Запись и остановка микрофона асинхронны: ответ приходит, когда
   * виджета может уже не быть, например человек вышел из переписки на
   * полуслове. Обращение к анимации после `dispose` роняет экран с руганью
   * «AnimationController.stop() called after dispose». Поймали
   * 30.12.2026.
   */
  bool _snyat = false;

  /// Куда уехал палец от начальной точки.
  Offset _smeshchenie = Offset.zero;

  /// Волны вокруг кнопки, пока идёт запись.
  late final AnimationController _volny = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  /// Насколько надо оттянуть вверх, чтобы закрепить.
  static const double _dlyaZakrepleniya = 64;

  /// Насколько увести влево, чтобы отменить.
  static const double _dlyaOtmeny = 90;

  static const int _predelSekund = 600;

  @override
  void dispose() {
    _snyat = true;

    _chasy?.cancel();
    _volny.dispose();
    _pisec.dispose();
    super.dispose();
  }

  /// Остановить волну, если виджет ещё жив.
  void _ostanovitVolnu() {
    if (_snyat) return;

    _volny.stop();
  }

  String get _vremya {
    final minut = _sekund ~/ 60;
    final ostatok = _sekund % 60;

    return '$minut:${ostatok.toString().padLeft(2, '0')}';
  }

  /// Палец лёг на кнопку: показываем запись НЕМЕДЛЕННО.
  ///
  /// Отсчёт и волна появляются до того, как микрофон физически включился:
  /// задержка в сотню миллисекунд незаметна, а вот кнопка, которая на
  /// нажатие не отвечает, заметна сразу.
  void _palecLeg() {
    if (_idet) return;

    if (!widget.mozhno) {
      widget.naZapret();

      return;
    }

    _palec = true;
    _pishet = false;

    setState(() {
      _idet = true;
      _sekund = 0;
      _smeshchenie = Offset.zero;
      _zakrepleno = false;
    });

    widget.naSostoyanie(true);

    if (!_snyat) _volny.repeat();

    _chasy = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;

      setState(() => _sekund++);

      if (_sekund >= _predelSekund) _zavershit(otpravit: true);
    });

    _nachat();
  }

  Future<void> _nachat() async {
    final razresheno = await Permission.microphone.request();

    if (!razresheno.isGranted) {
      _otkatit();

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Нужен доступ к микрофону. Разрешите запись звука в настройках телефона.',
          ),
        ),
      );

      return;
    }

    try {
      final papka = await getTemporaryDirectory();

      final put =
          '${papka.path}/golos_${DateTime.now().millisecondsSinceEpoch}.m4a';

      await _pisec.start(
        const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 64000),
        path: put,
      );

      _pishet = true;

      /*
       * ПАЛЕЦ УЖЕ ОТПУСТИЛИ, ПОКА МЫ ЗАВОДИЛИСЬ. Отпускание тогда ничего
       * не сделало, потому что останавливать было нечего. Доводим дело
       * здесь: запись в доли секунды всё равно отсеется по длительности.
       */
      if (!_palec && !_zakrepleno) {
        await _zavershit(otpravit: true);
      }
    } catch (e) {
      log.e('Голос: не начали запись, $e');

      _otkatit();
    }
  }

  /// Вернуть всё как было, не трогая записанное.
  ///
  /// Нужен, когда запись так и не началась: отказали в микрофоне или
  /// система не дала его занять. Показывать отсчёт в такой момент значит
  /// обещать человеку запись, которой нет.
  void _otkatit() {
    _chasy?.cancel();
    _ostanovitVolnu();

    _palec = false;
    _pishet = false;

    if (mounted) {
      setState(() {
        _idet = false;
        _zakrepleno = false;
        _sekund = 0;
        _smeshchenie = Offset.zero;
      });
    }

    widget.naSostoyanie(false);
  }

  /// Закончить запись.
  Future<void> _zavershit({required bool otpravit}) async {
    if (!_idet) return;

    _chasy?.cancel();
    _ostanovitVolnu();

    _palec = false;

    String? put;

    try {
      put = await _pisec.stop();
    } catch (e) {
      log.e('Голос: не остановили запись, $e');
    }

    _pishet = false;

    final sekund = _sekund;

    if (mounted) {
      setState(() {
        _idet = false;
        _zakrepleno = false;
        _smeshchenie = Offset.zero;
        _sekund = 0;
      });
    }

    widget.naSostoyanie(false);

    /*
     * СЛИШКОМ КОРОТКОЕ НЕ ОТПРАВЛЯЕМ. Случайное касание кнопки даёт запись
     * на доли секунды: собеседник получит писк и не поймёт, что это было.
     */
    if (!otpravit || put == null || sekund < 1) {
      if (put != null) {
        try {
          final f = File(put);

          if (await f.exists()) await f.delete();
        } catch (e) {
          log.e('Голос: не убрали отменённую запись, $e');
        }
      }

      if (otpravit && mounted && sekund < 1) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Слишком коротко. Удерживайте кнопку, пока говорите.'),
          ),
        );
      }

      return;
    }

    widget.naZapis(ZapisGolosa(put: put, sekund: sekund));
  }

  @override
  Widget build(BuildContext context) {
    // Закреплённая запись: кнопки вместо удержания.
    if (_idet && _zakrepleno) {
      return Row(
        children: [
          _tochka(),
          const SizedBox(width: 10),
          Text(
            _vremya,
            style: const TextStyle(
              color: textPrimary,
              fontSize: 16,
              // Цифры не должны прыгать по ширине на каждой секунде.
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          Expanded(
            child: Center(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _zavershit(otpravit: false),
                child: const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    'Отмена',
                    style: TextStyle(color: activeIconColor, fontSize: 16),
                  ),
                ),
              ),
            ),
          ),
          GestureDetector(
            onTap: () => _zavershit(otpravit: true),
            child: _bolshayaKnopka(otmena: false),
          ),
        ],
      );
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,

      // Долгое нажатие, а не обычное: короткий тап не должен начинать
      // запись, иначе кнопка срабатывает от случайного касания.
      onLongPressStart: (_) => _palecLeg(),

      onLongPressMoveUpdate: (d) {
        if (!_idet) return;

        /*
         * ПОСЛЕ ЗАКРЕПЛЕНИЯ ДВИЖЕНИЯ НЕ СЛУШАЕМ. Палец ещё лежит на
         * экране и может поехать куда угодно, пока человек его убирает:
         * отменять запись из-за этого было бы обидно.
         */
        if (_zakrepleno) return;

        setState(() => _smeshchenie = d.offsetFromOrigin);

        // Увёл влево: отменяем, не дожидаясь, пока отпустит.
        if (d.offsetFromOrigin.dx < -_dlyaOtmeny) {
          _zavershit(otpravit: false);

          return;
        }

        // Оттянул вверх: закрепляем, палец больше не нужен.
        if (d.offsetFromOrigin.dy < -_dlyaZakrepleniya) {
          // Короткий отклик: защёлкнулось. Так понятно и не глядя, что
          // руку можно убирать.
          HapticFeedback.selectionClick();

          setState(() {
            _zakrepleno = true;
            _smeshchenie = Offset.zero;
          });
        }
      },

      onLongPressEnd: (_) {
        _palec = false;

        if (!_idet || _zakrepleno) return;

        /*
         * МИКРОФОН ЕЩЁ НЕ ЗАПУСТИЛСЯ. Останавливать нечего, и `stop` вернул
         * бы пусто. Доведёт дело `_nachat`, когда стартует: он видит, что
         * палец уже убран.
         */
        if (!_pishet) return;

        _zavershit(otpravit: true);
      },

      // Короткий тап: объясняем, что делать. Молчащая кнопка оставляет
      // человека в недоумении, почему ничего не произошло.
      onTap: () {
        if (!widget.mozhno) {
          widget.naZapret();

          return;
        }

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Удерживайте кнопку и говорите. Вверх, чтобы не держать.'),
            duration: Duration(seconds: 2),
          ),
        );
      },

      child: _idet
          ? _voVremyaZapisi()
          /*
           * В ПОКОЕ ПРОСТО ЗНАЧОК, БЕЗ ЗАЛИВКИ (правка Анны 30.12.2026).
           * Синий круг спорил с кнопкой отправки внутри поля: две яркие
           * кнопки рядом, и непонятно, какая главная.
           */
          : Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              // Та же оправа, что у скрепки: две соседние кнопки должны
              // выглядеть парой, а не случайными соседями.
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: formBackground,
                border: Border.all(color: Colors.white24, width: 1.5),
              ),
              child: Icon(
                Icons.mic_none,
                // Бледный, как и скрепка рядом: обе кнопки про вложения и
                // гаснуть должны вместе.
                color: widget.mozhno ? Colors.white70 : Colors.white24,
                size: 22,
              ),
            ),
    );
  }

  /// Полоса во время удержания: точка, отсчёт, подсказка и кнопка.
  ///
  /// ВО ВСЮ ШИРИНУ, как в Телеграме. Короткий огрызок у правого края не
  /// читается: человек держит палец на кнопке и смотрит именно туда, где
  /// только что было поле ввода.
  Widget _voVremyaZapisi() {
    final otmena = _smeshchenie.dx < -_dlyaOtmeny / 2;

    return Row(
      children: [
        _tochka(),
        const SizedBox(width: 10),
        Text(
          _vremya,
          style: TextStyle(
            color: otmena ? Colors.redAccent : textPrimary,
            fontSize: 16,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        Expanded(
          child: Center(
            /*
             * ПОДСКАЗКА, А НЕ КНОПКА. Палец сейчас лежит на микрофоне, и
             * нажать что-то другое он не может: остаётся сказать, куда
             * вести, чтобы отменить.
             */
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.chevron_left,
                  size: 18,
                  color: otmena ? Colors.redAccent : Colors.white38,
                ),
                Text(
                  otmena ? 'Отпустите для отмены' : 'Влево для отмены',
                  style: TextStyle(
                    color: otmena ? Colors.redAccent : Colors.white38,
                    fontSize: 14,
                  ),
                ),
              ],
            ),
          ),
        ),
        _knopkaSZamkom(otmena: otmena),
      ],
    );
  }

  /// Кнопка, которая едет за пальцем, и замок над ней.
  ///
  /// ПАЛЕЦ ДОЛЖЕН ВИДЕТЬ, ЧТО ЕГО СЛЫШАТ. Раньше при оттягивании вверх не
  /// происходило ровно ничего, а потом запись вдруг закреплялась. Человек
  /// не понимал ни что тянуть можно, ни когда уже хватит.
  ///
  /// Теперь кнопка следует за пальцем, а над ней наливается замок: чем
  /// ближе к порогу, тем он ярче и выше. Дошли до порога, замок
  /// защёлкнулся, и держать больше не нужно.
  Widget _knopkaSZamkom({required bool otmena}) {
    // Вверх дальше порога не пускаем: тянуть бесконечно незачем.
    final dy = _smeshchenie.dy.clamp(-_dlyaZakrepleniya, 0.0);

    // Влево даём уехать, но не дальше, чем нужно для отмены.
    final dx = _smeshchenie.dx.clamp(-_dlyaOtmeny, 0.0);

    final blizost = (-dy / _dlyaZakrepleniya).clamp(0.0, 1.0);

    return SizedBox(
      width: 48,
      height: 48,
      child: Stack(
        // Замок рисуется ВЫШЕ своей клетки, за её границами.
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          if (!otmena)
            Positioned(
              top: -52,
              child: Opacity(
                opacity: blizost,
                child: Container(
                  width: 34,
                  height: 46,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: formBackground,
                    borderRadius: BorderRadius.circular(17),
                    border: Border.all(color: Colors.white24),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.lock_outline,
                        size: 16,
                        // У самого порога замок синеет: ещё чуть-чуть.
                        color: Color.lerp(
                          Colors.white54,
                          activeIconColor,
                          blizost,
                        ),
                      ),
                      const SizedBox(height: 2),
                      const Icon(
                        Icons.keyboard_arrow_up,
                        size: 14,
                        color: Colors.white38,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          Transform.translate(
            offset: Offset(dx, dy),
            child: _bolshayaKnopka(otmena: otmena),
          ),
        ],
      ),
    );
  }

  /// Красная точка: мигает, пока идёт запись.
  Widget _tochka() {
    return AnimatedBuilder(
      animation: _volny,
      builder: (_, __) => Opacity(
        // Полностью не гасим: пропадающая точка выглядит как поломка.
        opacity: 0.35 + 0.65 * (1 - _volny.value),
        child: Container(
          width: 10,
          height: 10,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.redAccent,
          ),
        ),
      ),
    );
  }

  /// Круглая кнопка справа с расходящейся волной.
  Widget _bolshayaKnopka({required bool otmena}) {
    final cvet = otmena ? Colors.redAccent : activeIconColor;

    return AnimatedBuilder(
      animation: _volny,
      builder: (_, __) {
        return Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: cvet,
            boxShadow: [
              // Расходящаяся волна: видно, что запись идёт, а не висит.
              BoxShadow(
                color: cvet.withOpacity(0.35 * (1 - _volny.value)),
                blurRadius: 0,
                spreadRadius: 16 * _volny.value,
              ),
            ],
          ),
          child: Icon(
            otmena ? Icons.close : (_zakrepleno ? Icons.send : Icons.mic),
            color: Colors.white,
            size: 24,
          ),
        );
      },
    );
  }

}
