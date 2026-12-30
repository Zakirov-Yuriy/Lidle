// ============================================================
//  "Вложения в чате"
// ============================================================

import 'package:lidle/core/logger.dart';
import 'package:lidle/google_play_build.dart';
import 'package:lidle/services/api_service.dart';

/// Вложение, пришедшее с сообщением.
class VlozhenieChata {
  final int id;

  /// image, file или voice.
  final String vid;

  final String url;

  /// Имя файла, под которым его прислали. Пусто у фотографий и голосовых.
  final String? imya;

  final int razmer;

  /// Длительность голосового в секундах.
  final int? sekund;

  const VlozhenieChata({
    required this.id,
    required this.vid,
    required this.url,
    this.imya,
    this.razmer = 0,
    this.sekund,
  });

  bool get izobrazhenie => vid == 'image';
  bool get golos => vid == 'voice';
  bool get fayl => vid == 'file';

  /// Размер словами: человеку нужно понять, стоит ли качать по мобильной
  /// связи, а не узнать точное число байт.
  String get razmerStrokoy {
    if (razmer <= 0) return '';

    if (razmer < 1024 * 1024) {
      return '${(razmer / 1024).round()} КБ';
    }

    return '${(razmer / 1024 / 1024).toStringAsFixed(1)} МБ';
  }

  /// Длительность в виде «1:05».
  String get dlitelnostStrokoy {
    final vsego = sekund ?? 0;

    final minut = vsego ~/ 60;
    final ostatok = vsego % 60;

    return '$minut:${ostatok.toString().padLeft(2, '0')}';
  }

  factory VlozhenieChata.izOtveta(Map<String, dynamic> m) {
    return VlozhenieChata(
      id: (m['id'] as num?)?.toInt() ?? 0,
      vid: (m['vid'] ?? 'file').toString(),
      url: (m['url'] ?? '').toString(),
      imya: m['imya']?.toString(),
      razmer: (m['razmer'] as num?)?.toInt() ?? 0,
      sekund: (m['sekund'] as num?)?.toInt(),
    );
  }
}

/// Ответ на вопрос, можно ли прикладывать файлы.
class DostupKVlozheniyam {
  final bool mozhno;

  /// null, 'ne_oplacheno' или 'net_mesta'.
  final String? prichina;

  const DostupKVlozheniyam.da() : mozhno = true, prichina = null;

  const DostupKVlozheniyam.net(this.prichina) : mozhno = false;

  /// Что сказать человеку, когда он нажал на серую скрепку.
  ///
  /// В СБОРКЕ ДЛЯ GOOGLE PLAY НИ СЛОВА ПРО ОПЛАТУ (просьба Александра
  /// 30.12.2026). Окна покупки в приложении нет вовсе, возможность
  /// включается промокодом. Но фраза «компании, подключившие эту
  /// возможность» читается как «кто-то за это заплатил», и проверяющий
  /// вправе спросить, где покупка, и потребовать биллинг Google.
  /// Говорим ровно то, что человек может сделать: ввести код.
  String get obyasnenie {
    if (prichina == 'net_mesta') {
      return 'Место для файлов в этой переписке закончилось. '
          'Текстом писать можно по-прежнему.';
    }

    if (kGooglePlayBuild) {
      return 'Отправка фотографий, файлов и голосовых включается промокодом. '
          'Текстом писать можно всегда.';
    }

    return 'Отправка фотографий, файлов и голосовых доступна в переписках '
        'с компаниями, подключившими эту возможность. '
        'Текстом писать можно всегда.';
  }
}

/// Отправка вложений в чат (задача 133, пункт 4, 30.12.2026).
///
/// ПАЧКА ФАЙЛОВ ЭТО ОДНО СООБЩЕНИЕ. Человек выбирает три фотографии разом,
/// и это один его поступок: в переписке они встанут одной группой, а не
/// тремя подряд идущими картинками.
class VlozheniyaApi {
  VlozheniyaApi._();

  /// Можно ли в этой переписке прикладывать файлы, а если нет, то почему.
  ///
  /// ПОКА ОПЛАТА ВЫКЛЮЧЕНА, СЕРВЕР ОТВЕЧАЕТ ДА ВСЕМ. Когда её включат,
  /// ответ станет зависеть от того, оплатил ли кто-то из собеседников и
  /// осталось ли у него место.
  static Future<DostupKVlozheniyam> dostup(int chatId) async {
    try {
      final otvet = await ApiService.get('/chats/$chatId/attachments/access');

      final data = otvet['data'];

      if (data is! Map) return const DostupKVlozheniyam.net('ne_oplacheno');

      if (data['mozhno'] == true) {
        return const DostupKVlozheniyam.da();
      }

      return DostupKVlozheniyam.net(
        (data['prichina'] ?? 'ne_oplacheno').toString(),
      );
    } catch (e) {
      /*
       * НЕ СПРОСИЛИ: ведём себя как при отсутствии оплаты. Скрепка будет
       * серой, и нажатие объяснит, в чём дело. Прятать её нельзя: человек
       * решит, что вложений у нас нет вовсе.
       */
      log.e('Вложения: не узнали доступ, $e');

      return const DostupKVlozheniyam.net('ne_oplacheno');
    }
  }

  /// Отправить пачку файлов одним сообщением.
  ///
  /// [vid] image, file или voice.
  /// [sekund] длительность голосового: сервер её не вычисляет.
  static Future<Map<String, dynamic>?> otpravit({
    required int chatId,
    required String vid,
    required List<String> puti,
    String? podpis,
    int? sekund,
  }) async {
    if (puti.isEmpty) return null;

    try {
      final otvet = await ApiService.postFormFiles(
        '/chats/$chatId/attachments',
        fields: {
          'vid': vid,
          if ((podpis ?? '').trim().isNotEmpty) 'message': podpis!.trim(),
          if (sekund != null) 'sekund': sekund.toString(),
        },
        filePaths: puti,
      );

      final data = otvet['data'];

      return data is Map ? Map<String, dynamic>.from(data) : null;
    } catch (e) {
      log.e('Вложения: не отправили, $e');

      rethrow;
    }
  }

  /// Активировать промокод.
  ///
  /// Коды раздаются компаниям поштучно и включают вложения без оплаты.
  static Future<String> promokod(String kod) async {
    final otvet = await ApiService.post('/chats/promokod', {'kod': kod.trim()});

    return (otvet['message'] ?? 'Готово.').toString();
  }
}
