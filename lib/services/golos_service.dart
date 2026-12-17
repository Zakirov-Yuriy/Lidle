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
        onError: (oshibka) => log.d('Голос: ${oshibka.errorMsg}'),
        onStatus: (status) => log.d('Голос: $status'),
      );
    } catch (e) {
      log.d('Голос: распознавание недоступно: $e');
      _dostupen = false;
    }

    _gotov = true;

    return _dostupen;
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
      localeId: 'ru_RU',
      listenOptions: SpeechListenOptions(
        // Черновые слова нужны ради ощущения отклика.
        partialResults: true,
        // Текст уходит в строку поиска, а не в письмо: ругательства
        // прятать звёздочками незачем, а поиск по ним ломается.
        onDevice: false,
      ),
      // Молчание дольше трёх секунд означает, что человек договорил.
      pauseFor: const Duration(seconds: 3),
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
