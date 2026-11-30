// ============================================================
//  "Флажок с ценой для карты"
// ============================================================

import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:yandex_maps_mapkit_lite/image.dart' as ymk_image;

/// Метка на карте выдачи: плашка с ценой и остриём вниз (задача 95,
/// 30.11.2026).
///
/// ЗАЧЕМ. До этого на карте стояли одинаковые красные капли, и чтобы узнать
/// цену, нужно было нажать на каждую. Просьба заказчика: пусть цена видна
/// сразу, вместе с местом.
///
/// ПОЧЕМУ КАРТИНКА РИСУЕТСЯ В КОДЕ, А НЕ ЛЕЖИТ В ФАЙЛЕ. Ширина плашки
/// зависит от длины цены: «1,2 млн ₽» и «48 000 ₽» занимают разное место.
/// Картинкой из файла это не решается, растянутая подложка выглядит
/// рвано.
///
/// ЦЕНА ПИШЕТСЯ КОРОТКО. «15 000 000 ₽» на карте превращается в простыню,
/// которая перекрывает соседей. Поэтому миллионы и сотни тысяч
/// сокращаются: «15 млн ₽», «450 тыс ₽». Заодно резко падает число разных
/// подписей, а значит и разных картинок: их мы запоминаем и рисуем один
/// раз на все одинаковые метки.
class PriceFlag {
  /// Готовые картинки по подписи. Ключ это сама подпись: одинаковая цена
  /// у двадцати квартир рисуется один раз.
  static final Map<String, ymk_image.ImageProvider> _cache = {};

  /*
   * ПЛОТНОСТЬ ЭКРАНА (правка 30.11.2026).
   *
   * Сначала здесь стояла тройка, а карте картинка отдавалась с
   * уменьшением втрое. Вышло наоборот: карта считает размер картинки в
   * ФИЗИЧЕСКИХ пикселях, поэтому уменьшение втрое сделало плашку втрое
   * мельче нужного, и цену стало не разобрать ни на каком масштабе.
   *
   * Теперь рисуем ровно во столько раз крупнее, сколько физических
   * пикселей приходится на точку экрана, а карте отдаём как есть. Тогда
   * размеры в коде это обычные экранные точки: шрифт 13 и выглядит как
   * шрифт 13, на любом телефоне.
   */
  static double density = 3.0;

  /// Карта показывает картинку как есть.
  static const double scale = 1.0;

  /// Запомнить плотность экрана. Если она изменилась, готовые картинки
  /// больше не годятся: они нарисованы под прежний размер.
  static void useDensity(double value) {
    if ((value - density).abs() < 0.01) return;

    density = value;
    _cache.clear();
  }

  static const Color _background = Color(0xFFE5484D);
  static const Color _text = Color(0xFFFFFFFF);

  /// Короткая подпись цены для метки.
  static String short(String raw) {
    final clean = raw
        .replaceAll(RegExp(r'[^0-9.,]'), '')
        .replaceAll(' ', '')
        .replaceAll(',', '.');

    final value = double.tryParse(clean);

    // Цены нет вовсе: такое бывает у объявлений «цена договорная» и у
    // части товаров. Пустая плашка непонятна, поэтому так и пишем.
    if (value == null || value <= 0) return 'Без цены';

    if (value >= 1000000) {
      return '${_round(value / 1000000)} млн ₽';
    }

    if (value >= 100000) {
      return '${(value / 1000).round()} тыс ₽';
    }

    return '${_spaced(value.round())} ₽';
  }

  /// Картинка плашки с этой подписью.
  ///
  /// Асинхронная, потому что превращение нарисованного в картинку в
  /// принципе асинхронное. Вызывать её нужно ЗАРАНЕЕ, до того как метки
  /// пойдут на карту: слушателю карты картинка нужна сразу, ждать он не
  /// умеет.
  /// @param sample  по какой строке считать ширину, если она должна быть
  ///                 шире самой подписи. Нужна пустой плашке под число
  ///                 группы: число пишет сама карта, а место под него
  ///                 надо занять заранее.
  static Future<ymk_image.ImageProvider> make(String text, {String? sample}) async {
    final key = '$text|${sample ?? ''}';
    final ready = _cache[key];

    if (ready != null) return ready;

    final painter = TextPainter(
      text: TextSpan(
        text: text.isEmpty ? (sample ?? '') : text,
        style: TextStyle(
          color: _text,
          fontSize: 13 * density,
          fontWeight: FontWeight.w600,
          height: 1.0,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    final padding = 8.0 * density;
    final radius = 7.0 * density;
    final tail = 6.0 * density;

    final boxWidth = painter.width + padding * 2;
    final boxHeight = painter.height + 6.0 * density * 2;

    /*
     * СВЕРХУ ОСТАВЛЯЕМ СТОЛЬКО ЖЕ, СКОЛЬКО ЗАНИМАЕТ ОСТРИЁ СНИЗУ.
     *
     * Карта умеет писать свою подпись поверх картинки и ставит её ровно в
     * середину. У плашки с остриём середина картинки ниже середины самой
     * плашки, и число в группе съезжало бы вниз. Пустая полоска сверху
     * выравнивает это без всяких поправок.
     */
    final width = boxWidth;
    final height = boxHeight + tail * 2;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);

    final box = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, tail, boxWidth, boxHeight),
      Radius.circular(radius),
    );

    // Тень: без неё светлая плашка теряется на светлой карте.
    canvas.drawRRect(
      box.shift(Offset(0, 1.0 * density)),
      Paint()
        ..color = const Color(0x40000000)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 2.0 * density),
    );

    canvas.drawRRect(box, Paint()..color = _background);

    // Остриё: показывает, к какой точке на карте относится плашка.
    final point = Path()
      ..moveTo(width / 2 - tail, tail + boxHeight - 1)
      ..lineTo(width / 2 + tail, tail + boxHeight - 1)
      ..lineTo(width / 2, height)
      ..close();

    canvas.drawPath(point, Paint()..color = _background);

    // Пустую плашку не подписываем: число на ней напишет сама карта.
    if (text.isNotEmpty) {
      painter.paint(
        canvas,
        Offset(padding, tail + (boxHeight - painter.height) / 2),
      );
    }

    final image = await recorder.endRecording().toImage(width.ceil(), height.ceil());
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);

    image.dispose();

    final provider = ymk_image.ImageProvider.fromImageProvider(
      MemoryImage(bytes!.buffer.asUint8List()),
    );

    _cache[key] = provider;

    return provider;
  }

  /// Пустая плашка под число в группе.
  ///
  /// Ширину берём с запасом под три знака: число карта напишет сама,
  /// поверх картинки. Рисовать под каждое число свою картинку нельзя,
  /// слушатель групп работает мгновенно и ждать не умеет.
  static Future<ymk_image.ImageProvider> group() => make('', sample: '99+');

  /// Пустая плашка под цену.
  ///
  /// ОДНА НА ВСЕ МЕТКИ, И ЭТО ВАЖНО (правка 30.11.2026). Сначала под
  /// каждую цену рисовалась своя картинка. Выглядело хорошо, но карта
  /// просит картинку метки в тот момент, когда по ней нажали, и ждёт её
  /// на главном потоке. С десятками разных картинок, собранных в памяти,
  /// приложение намертво вставало при первом же нажатии: в журнале ни
  /// одной ошибки, просто обрыв связи и tombstone.
  ///
  /// Теперь подложка одна, а цену поверх пишет сама карта, ровно так же,
  /// как число в группе. Заодно на карте с пятьюстами метками стало
  /// заметно легче: одна картинка вместо трёх сотен.
  ///
  /// Ширина с запасом под самую длинную короткую цену: «15,5 млн ₽».
  static Future<ymk_image.ImageProvider> price() => make('', sample: '15,5 млн ₽');

  static String _round(double value) {
    // 15.0 это «15», а 1.45 это «1,5»: в хвосте цены на карте смысла нет.
    final rounded = (value * 10).round() / 10;

    if (rounded == rounded.roundToDouble()) {
      return rounded.round().toString();
    }

    return rounded.toStringAsFixed(1).replaceAll('.', ',');
  }

  static String _spaced(int value) {
    final digits = value.toString();
    final out = StringBuffer();

    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) out.write(' ');

      out.write(digits[i]);
    }

    return out.toString();
  }
}
