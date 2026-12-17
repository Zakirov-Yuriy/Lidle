// ============================================================
// "Голос: человек диктует запрос помощнику"
// ============================================================
//
// Задача 122, 17.12.2026. Четвёртый кусок.
//
// РАСПОЗНАЁТ САМ ТЕЛЕФОН, а не Яндекс и не мы. На Android это встроенная
// служба распознавания, на iPhone своя. Нам это ничего не стоит и не
// требует ключей, а главное, запись не ходит через наш сервер.
//
// ПОЧЕМУ НЕ SPEECHKIT ЯНДЕКСА. Он платный, требует ключа и отправляет звук
// в Яндекс. Для строки поиска это несоразмерно: встроенное распознавание
// справляется с фразой «квартира в Мариуполе» не хуже.
//
// ЧТО ДЕЛАТЬ, ЕСЛИ РАСПОЗНАВАНИЯ НЕТ. На части телефонов службы нет вовсе
// (китайские прошивки без сервисов Google). Тогда `dostupen` остаётся
// ложным, значок микрофона просто не показывается, и человек печатает
// руками. Ошибку в лицо показывать нечего: он ни в чём не виноват.

import 'package:speech_to_text/speech_to_text.dart';

import 'package:lidle/core/logger.dart';

class GolosService {
  GolosService._();

  static final SpeechToText _rech = SpeechToText();

  static bool _gotov = false;
  static bool _dostupen = false;

  /// На каком языке слушаем. Пусто означает «решай сам».
  static String? _yazyk;

  /// Последняя жалоба службы распознавания, для журнала и подсказки.
  static String posledniyaOshibka = '';

  /// Есть ли на телефоне распознавание речи и разрешён ли микрофон.
  static bool get dostupen => _dostupen;

  /// Слушаем ли прямо сейчас.
  static bool get slushaem => _rech.isListening;

  /// Подготовить распознавание. Можно звать сколько угодно раз.
  ///
  /// Первый вызов спрашивает разрешение на микрофон, поэтому зовём его не
  /// при запуске приложения, а когда человек открыл разговор: спрашивать
  /// микрофон на старте, ничего не объяснив, значит получить отказ.
  static Future<bool> podgotovit() async {
    if (_gotov) return _dostupen;

    try {
      _dostupen = await _rech.initialize(
        onError: (oshibka) {
          posledniyaOshibka = oshibka.errorMsg;
          log.i('Голос: ошибка ${oshibka.errorMsg}');
        },
        onStatus: (status) => log.i('Голос: $status'),
      );

      if (_dostupen) await _vybratYazyk();
    } catch (e) {
      log.d('Голос: распознавание недоступно: $e');
      _dostupen = false;
    }

    _gotov = true;

    return _dostupen;
  }

  /*
   * ЯЗЫК БЕРЁМ ИЗ ТОГО, ЧТО ТЕЛЕФОН УМЕЕТ (17.12.2026).
   *
   * Сначала я жёстко просил `ru_RU`. На телефоне и эмуляторе с английской
   * системой русского пакета распознавания может не быть вовсе, и служба
   * тогда отвечает отказом и молчит. Микрофон при этом исправен, в самом
   * Google всё слышно, и понять, в чём дело, невозможно.
   *
   * Поэтому: есть русский, берём русский. Нет, берём системный. Нет и его,
   * не навязываем ничего и даём службе решить самой.
   */
  static Future<void> _vybratYazyk() async {
    try {
      final spisok = await _rech.locales();

      String? russkiy;

      for (final yazyk in spisok) {
        if (yazyk.localeId.toLowerCase().startsWith('ru')) {
          russkiy = yazyk.localeId;
          break;
        }
      }

      _yazyk = russkiy ?? (await _rech.systemLocale())?.localeId;

      log.i('Голос: язык распознавания ${_yazyk ?? "по умолчанию"}, '
          'всего языков ${spisok.length}');
    } catch (e) {
      _yazyk = null;
      log.i('Голос: не удалось выбрать язык: $e');
    }
  }

  /// Начать слушать.
  ///
  /// [naTekst] зовётся по ходу речи: сначала с черновыми словами, потом с
  /// окончательными. Так человек видит, что его слышат, и не говорит в
  /// тишину.
  static Future<void> nachat({
    required void Function(String tekst, bool okonchatelno) naTekst,
  }) async {
    if (!await podgotovit()) return;

    await _rech.listen(
      onResult: (rezultat) => naTekst(
        rezultat.recognizedWords,
        rezultat.finalResult,
      ),
      localeId: _yazyk,
      listenOptions: SpeechListenOptions(
        // Черновые слова нужны ради ощущения отклика.
        partialResults: true,
        // Текст уходит в строку поиска, а не в письмо: ругательства
        // прятать звёздочками незачем, а поиск по ним ломается.
        onDevice: false,
      ),
      // Молчание дольше двух секунд означает, что человек договорил.
      // Столько же ждут голосовой ввод Google и Яндекса: три секунды
      // ощущаются как «меня не слышат», одна обрывает на вдохе.
      pauseFor: const Duration(seconds: 2),
      // Предел на одну реплику: длиннее человек всё равно не диктует.
      listenFor: const Duration(seconds: 30),
    );
  }

  /// Остановить и оставить то, что уже распознано.
  static Future<void> ostanovit() async {
    if (_rech.isListening) await _rech.stop();
  }

  /// Бросить, ничего не оставляя.
  static Future<void> otmenit() async {
    if (_rech.isListening) await _rech.cancel();
  }
}
