// ============================================================
//  "Кнопка микрофона с записью по удержанию"
// ============================================================

import 'dart:async';
import 'dart:io';
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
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
  });

  /// Запись готова: путь к файлу и длительность.
  final void Function(ZapisGolosa zapis) naZapis;

  /// Идёт ли запись: экран чата прячет на это время поле ввода.
  final void Function(bool idet) naSostoyanie;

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
    _chasy?.cancel();
    _volny.dispose();
    _pisec.dispose();
    super.dispose();
  }

  String get _vremya {
    final minut = _sekund ~/ 60;
    final ostatok = _sekund % 60;

    return '$minut:${ostatok.toString().padLeft(2, '0')}';
  }

  Future<void> _nachat() async {
    if (_idet) return;

    final razresheno = await Permission.microphone.request();

    if (!razresheno.isGranted) {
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

      if (!mounted) return;

      setState(() {
        _idet = true;
        _sekund = 0;
        _smeshchenie = Offset.zero;
        _zakrepleno = false;
      });

      widget.naSostoyanie(true);

      _volny.repeat();

      _chasy = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;

        setState(() => _sekund++);

        if (_sekund >= _predelSekund) _zavershit(otpravit: true);
      });
    } catch (e) {
      log.e('Голос: не начали запись, $e');
    }
  }

  /// Закончить запись.
  Future<void> _zavershit({required bool otpravit}) async {
    if (!_idet) return;

    _chasy?.cancel();
    _volny.stop();

    String? put;

    try {
      put = await _pisec.stop();
    } catch (e) {
      log.e('Голос: не остановили запись, $e');
    }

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
      onLongPressStart: (_) => _nachat(),

      onLongPressMoveUpdate: (d) {
        if (!_idet) return;

        setState(() => _smeshchenie = d.offsetFromOrigin);

        // Увёл влево: отменяем, не дожидаясь, пока отпустит.
        if (d.offsetFromOrigin.dx < -_dlyaOtmeny) {
          _zavershit(otpravit: false);

          return;
        }

        // Оттянул вверх: закрепляем, палец больше не нужен.
        if (d.offsetFromOrigin.dy < -_dlyaZakrepleniya) {
          setState(() => _zakrepleno = true);
        }
      },

      onLongPressEnd: (_) {
        if (!_idet || _zakrepleno) return;

        _zavershit(otpravit: true);
      },

      // Короткий тап: объясняем, что делать. Молчащая кнопка оставляет
      // человека в недоумении, почему ничего не произошло.
      onTap: () {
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
              child: const Icon(
                Icons.mic_none,
                color: Colors.white70,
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
        _bolshayaKnopka(otmena: otmena),
      ],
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
