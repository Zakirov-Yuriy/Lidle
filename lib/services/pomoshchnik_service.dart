// ============================================================
// "Помощник ЛИДЛЕ: разговор с нашим навыком"
// ============================================================
//
// ЗАЧЕМ (задача 122, 17.12.2026).
//
// Александр просил вывести на экран приложения виджет Яндекс Диалога с
// нашим навыком. Встраиваемого виджета у Яндекса нет: чат с компанией он
// закрыл в 2021 году, а из живого остались бейдж для сайта и прямая ссылка,
// которая уводит человека в Алису.
//
// Поэтому разговор идёт у НАС. Навык это наш собственный веб-сервис, Яндекс
// только пересылает ему реплики, и приложение обращается к нему напрямую,
// ручкой `POST /v1/assistant/message`. Работает у всех, в том числе у тех, у
// кого Алисы на телефоне нет вовсе.

import 'package:lidle/core/logger.dart';
import 'package:lidle/services/api_service.dart';

/// Одна кнопка под репликой помощника.
class KnopkaPomoshchnika {
  /// Подпись на кнопке.
  final String nazvanie;

  /// Ссылка, если кнопка ведёт на объявление. Иначе null.
  final String? ssylka;

  /// Что уйдёт на сервер при нажатии: шаг сценария надёжнее разбора слов.
  final Map<String, dynamic> payload;

  const KnopkaPomoshchnika({
    required this.nazvanie,
    this.ssylka,
    this.payload = const {},
  });

  factory KnopkaPomoshchnika.izJson(Map<String, dynamic> json) {
    final ssylka = (json['url']?.toString() ?? '').trim();
    final payload = json['payload'];

    return KnopkaPomoshchnika(
      nazvanie: json['title']?.toString() ?? '',
      ssylka: ssylka.isEmpty ? null : ssylka,
      // Сервер отдаёт пустой payload объектом, но подстрахуемся: список сюда
      // приехать не должен, а если приедет, разбор не должен падать.
      payload: payload is Map ? Map<String, dynamic>.from(payload) : const {},
    );
  }
}

/// Ответ помощника на одну реплику.
class OtvetPomoshchnika {
  final String tekst;
  final List<KnopkaPomoshchnika> knopki;

  /// Память разговора. Возвращается серверу с каждой следующей репликой.
  final Map<String, dynamic> pamyat;

  /// Разговор закончен: сценарий сам сказал «до свидания».
  final bool konec;

  /// Не удалось достучаться до сервера.
  final bool oshibka;

  const OtvetPomoshchnika({
    required this.tekst,
    this.knopki = const [],
    this.pamyat = const {},
    this.konec = false,
    this.oshibka = false,
  });
}

/// Одна реплика разговора.
class ReplikaPomoshchnika {
  final String tekst;
  final bool moya;
  final List<KnopkaPomoshchnika> knopki;

  const ReplikaPomoshchnika({
    required this.tekst,
    required this.moya,
    this.knopki = const [],
  });
}

/*
 * РАЗГОВОР ЖИВЁТ ДО ЗАКРЫТИЯ ПРИЛОЖЕНИЯ (17.12.2026, решение Анны).
 *
 * Человек закрыл шторку, открыл снова и видел чистый лист: и переписка, и
 * память сценария терялись вместе с экраном. Для брони это особенно обидно,
 * там разговор идёт в несколько шагов.
 *
 * Поэтому держим разговор ЗДЕСЬ, рядом со службой, а не в состоянии экрана.
 * На диск не пишем намеренно: перезапуск приложения начинает разговор
 * заново, и человек не возвращается в недоделанную вчерашнюю запись.
 */
class RazgovorPomoshchnika {
  RazgovorPomoshchnika._();

  static final List<ReplikaPomoshchnika> repliki = [];

  /// Память сценария, та самая, которую возвращаем серверу.
  static Map<String, dynamic> pamyat = const {};

  static bool get pustoy => repliki.isEmpty;

  /// Начать заново: и лента, и память сценария.
  static void sbros() {
    repliki.clear();
    pamyat = const {};
  }
}

class PomoshchnikService {
  PomoshchnikService._();

  /// Отправить реплику и получить ответ.
  ///
  /// [novyy] при открытии экрана: навык здоровается и предлагает подсказки.
  /// [pamyat] это то, что он вернул в прошлый раз. Её надо отдавать ВСЕГДА,
  /// даже пустую: пустая означает «сценарий закончен», и без неё человек,
  /// спросивший уже про другое, снова окажется в записи на бронь.
  static Future<OtvetPomoshchnika> otpravit({
    String tekst = '',
    Map<String, dynamic> pamyat = const {},
    Map<String, dynamic> payload = const {},
    bool novyy = false,
    String? sessiya,
  }) async {
    try {
      final otvet = await ApiService.post('/assistant/message', {
        'text': tekst,
        'session_state': pamyat,
        'payload': payload,
        'new': novyy,
        if (sessiya != null) 'session_id': sessiya,
      });

      final data = otvet['data'];

      if (data is! Map) {
        return const OtvetPomoshchnika(
          tekst: 'Помощник не ответил. Попробуйте ещё раз.',
          oshibka: true,
        );
      }

      final knopki = <KnopkaPomoshchnika>[];

      for (final k in (data['buttons'] as List? ?? const [])) {
        if (k is Map) {
          knopki.add(KnopkaPomoshchnika.izJson(Map<String, dynamic>.from(k)));
        }
      }

      final pamyatOtveta = data['session_state'];

      return OtvetPomoshchnika(
        tekst: data['text']?.toString() ?? '',
        knopki: knopki,
        pamyat: pamyatOtveta is Map
            ? Map<String, dynamic>.from(pamyatOtveta)
            : const {},
        konec: data['end'] == true,
      );
    } catch (e) {
      log.d('Помощник: не удалось отправить реплику: $e');

      return const OtvetPomoshchnika(
        tekst: 'Не получилось связаться с помощником. Проверьте связь.',
        oshibka: true,
      );
    }
  }
}
