// ============================================================
// Монеты ЛИДЛЕ: баланс, история и начисление за репост.
// ============================================================
//
// ЗАДАЧА 132 (24.12.2026). Человек делится карточкой и получает монету.
// Вторая монета приходит, когда по его ссылке кто-то перешёл: о переходе
// сообщает сайт, приложение в этом не участвует.
//
// Отказ в начислении это НЕ ошибка. Монет может быть ноль, потому что этой
// карточкой сегодня уже делились или человек упёрся в суточный потолок.
// Сервер в таком случае отвечает успехом и объясняет причину словами.

import 'package:lidle/services/api_service.dart';
import 'package:lidle/services/token_service.dart';

/// Что ответил сервер на репост.
class ItogReposta {
  /// Метка для ссылки: по ней считаются переходы.
  final String kod;

  /// Сколько монет начислено. Ноль это обычное дело, см. шапку файла.
  final int nachisleno;

  /// Почему не начислено, словами. Пусто, если начислено.
  final String? otkaz;

  /// Баланс после начисления.
  final int balans;

  const ItogReposta({
    required this.kod,
    required this.nachisleno,
    required this.balans,
    this.otkaz,
  });
}

/// Одна строка истории.
class OperaciyaSMonetami {
  final int id;
  final int skolko;
  final String prichina;
  final String prichinaSlovami;
  final DateTime? kogda;

  /// Артикул карточки, буква плюс номер: А3864 или Т1330. Тот же, что в
  /// поиске, см. задачу 126. По нему человек узнаёт, чем он делился.
  final String? artikul;

  /// Название карточки. Может быть пустым: карточку с тех пор могли снять.
  final String? nazvanie;

  const OperaciyaSMonetami({
    required this.id,
    required this.skolko,
    required this.prichina,
    required this.prichinaSlovami,
    this.kogda,
    this.artikul,
    this.nazvanie,
  });

  factory OperaciyaSMonetami.izOtveta(Map<String, dynamic> raw) {
    String? nePusto(dynamic znachenie) {
      final tekst = '${znachenie ?? ''}'.trim();

      return tekst.isEmpty ? null : tekst;
    }

    return OperaciyaSMonetami(
      id: raw['id'] is int ? raw['id'] as int : int.tryParse('${raw['id']}') ?? 0,
      skolko: raw['amount'] is int
          ? raw['amount'] as int
          : int.tryParse('${raw['amount']}') ?? 0,
      prichina: '${raw['reason'] ?? ''}',
      prichinaSlovami: '${raw['reason_text'] ?? ''}',
      kogda: DateTime.tryParse('${raw['created_at'] ?? ''}'),
      artikul: nePusto(raw['target_artikul']),
      nazvanie: nePusto(raw['target_name']),
    );
  }
}

class CoinsApi {
  /// Вошёл ли человек. Гостю монеты не начисляются.
  static bool voshel() {
    final token = TokenService.currentToken;

    return token != null && token.isNotEmpty;
  }

  /// Баланс и история.
  ///
  /// История нужна с первого дня: монеты станут деньгами, и человек вправе
  /// видеть, откуда взялся его счёт.
  static Future<({int balans, int segodnya, List<OperaciyaSMonetami> istoriya})>
      vzyatBalans({int stranica = 1}) async {
    final otvet = await ApiService.get('/me/coins?page=$stranica&per_page=30');

    final data = otvet['data'];

    if (data is! Map) {
      return (balans: 0, segodnya: 0, istoriya: <OperaciyaSMonetami>[]);
    }

    final spisok = data['transactions'];

    return (
      balans: data['balance'] is int
          ? data['balance'] as int
          : int.tryParse('${data['balance']}') ?? 0,
      segodnya: data['today_earned'] is int
          ? data['today_earned'] as int
          : int.tryParse('${data['today_earned']}') ?? 0,
      istoriya: spisok is List
          ? spisok
              .whereType<Map>()
              .map((e) => OperaciyaSMonetami.izOtveta(Map<String, dynamic>.from(e)))
              .toList()
          : <OperaciyaSMonetami>[],
    );
  }

  /// Сказать серверу, что человек поделился карточкой.
  ///
  /// [vid] это `advert` или `product`. Возвращает метку для ссылки и сколько
  /// начислено. Пусто, если запрос не удался: репост из-за этого отменять
  /// нельзя, человек уже нажал «Поделиться».
  static Future<ItogReposta?> podelilsya(String vid, int nomer) async {
    // Гостю начислять некому: монеты лежат у человека, а человека нет.
    // Спрашивать сервер в этом случае незачем, он всё равно откажет.
    if (!voshel()) return null;

    try {
      final otvet = await ApiService.post(
        '/me/coins/share',
        {'target_type': vid, 'target_id': nomer},
      );

      final data = otvet['data'];

      if (data is! Map) return null;

      return ItogReposta(
        kod: '${data['code'] ?? ''}',
        nachisleno: data['awarded'] is int
            ? data['awarded'] as int
            : int.tryParse('${data['awarded']}') ?? 0,
        balans: data['balance'] is int
            ? data['balance'] as int
            : int.tryParse('${data['balance']}') ?? 0,
        otkaz: data['reason'] == null ? null : '${data['reason']}',
      );
    } catch (_) {
      // Монета это приятное дополнение, а не смысл действия. Сорвалась
      // сеть, значит человек просто поделится без начисления, и ругаться
      // на него за это незачем.
      return null;
    }
  }
}
