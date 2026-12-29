// ============================================================
//  "Внешние приложения для отправки ссылки"
// ============================================================

import 'package:flutter/material.dart';
import 'package:lidle/core/logger.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

/// Куда можно отправить ссылку наружу.
class VneshneePrilozhenie {
  final String klyuch;
  final String podpis;
  final IconData znachok;
  final Color cvet;

  /// Схема для проверки «стоит ли оно на телефоне».
  final String shema;

  /// Как собрать адрес с текстом. Текст подставляется уже закодированным.
  final String Function(String) adres;

  const VneshneePrilozhenie({
    required this.klyuch,
    required this.podpis,
    required this.znachok,
    required this.cvet,
    required this.shema,
    required this.adres,
  });
}

/// Отправка ссылки во внешние приложения (задача 133, 29.12.2026).
///
/// ПОЧЕМУ НЕ СИСТЕМНОЕ ОКНО. Системное окно Android рисует сама система:
/// в нём нельзя ни поменять заголовок, ни поставить сверху наших людей.
/// Заказчик просил окно как в Инстаграме, значит окно должно быть своё.
///
/// ПОКАЗЫВАЕМ ТОЛЬКО УСТАНОВЛЕННОЕ. Мёртвая кнопка, которая либо ничего не
/// делает, либо утаскивает в магазин приложений, хуже её отсутствия.
///
/// ЧТОБЫ СПРОСИТЬ СИСТЕМУ, НАДО СПРОСИТЬ ЗАРАНЕЕ. Android с одиннадцатой
/// версии не отвечает, установлено ли приложение, если оно не перечислено
/// в `AndroidManifest.xml`, в разделе `queries`. Список там закрытый:
/// добавить туда новое приложение можно только новой сборкой.
class VneshniePrilozheniya {
  VneshniePrilozheniya._();

  /// Те, что перечислены в манифесте. Порядок тот же, что на экране.
  static const List<VneshneePrilozhenie> vse = [
    VneshneePrilozhenie(
      klyuch: 'telegram',
      podpis: 'Telegram',
      znachok: Icons.send,
      cvet: Color(0xFF2AABEE),
      shema: 'tg://msg',
      adres: _telegram,
    ),
    VneshneePrilozhenie(
      klyuch: 'whatsapp',
      podpis: 'WhatsApp',
      znachok: Icons.chat,
      cvet: Color(0xFF25D366),
      shema: 'whatsapp://send',
      adres: _whatsapp,
    ),
    VneshneePrilozhenie(
      klyuch: 'vk',
      podpis: 'ВКонтакте',
      znachok: Icons.public,
      cvet: Color(0xFF0077FF),
      shema: 'vk://vk.com',
      adres: _vk,
    ),
    /*
     * ПОЧТА ЕСТЬ ВСЕГДА (правка заказчика 29.12.2026).
     *
     * Почтовая программа стоит на любом телефоне, и схема `mailto`
     * открывает ту, что человек выбрал почтовой по умолчанию. Поэтому
     * кнопка почты видна и там, где больше ничего не установлено.
     */
    VneshneePrilozhenie(
      klyuch: 'mail',
      podpis: 'Почта',
      znachok: Icons.mail_outline,
      cvet: Color(0xFFEA4335),
      shema: 'mailto:',
      adres: _pochta,
    ),
    VneshneePrilozhenie(
      klyuch: 'viber',
      podpis: 'Viber',
      znachok: Icons.phone_in_talk,
      cvet: Color(0xFF7360F2),
      shema: 'viber://forward',
      adres: _viber,
    ),
  ];

  static String _telegram(String tekst) => 'tg://msg?text=$tekst';

  static String _whatsapp(String tekst) => 'whatsapp://send?text=$tekst';

  static String _vk(String tekst) => 'https://vk.com/share.php?url=$tekst';

  static String _viber(String tekst) => 'viber://forward?text=$tekst';

  /*
   * У почты текст идёт в тело письма, а тема ставится своя: письмо без
   * темы часто уезжает в спам, да и читать его неприятно.
   */
  static const String _temaPisma = 'Смотри, что нашёл на ЛИДЛЕ';

  static String _pochta(String tekst) {
    final tema = Uri.encodeComponent(_temaPisma);

    return 'mailto:?subject=$tema&body=$tekst';
  }

  /*
   * ПОМНИМ, ЧТО УСТАНОВЛЕНО. Проверка каждого приложения это поход в
   * систему, а окно «Поделиться» открывается часто. За время сеанса
   * приложения не ставят и не удаляют.
   */
  static List<VneshneePrilozhenie>? _ustanovleno;

  /// Какие из них есть на телефоне.
  static Future<List<VneshneePrilozhenie>> ustanovlennye() async {
    if (_ustanovleno != null) return _ustanovleno!;

    final est = <VneshneePrilozhenie>[];

    for (final p in vse) {
      try {
        if (await canLaunchUrl(Uri.parse(p.shema))) {
          est.add(p);
        }
      } catch (e) {
        // Система отказалась отвечать: считаем, что приложения нет.
        // Показать мёртвую кнопку хуже, чем не показать живую.
        log.d('Поделиться: не спросили про ${p.klyuch}, $e');
      }
    }

    _ustanovleno = est;

    return est;
  }

  /// Открыть приложение с готовым текстом.
  ///
  /// Возвращает false, если не получилось: окно тогда предложит общий
  /// способ отправки, чтобы человек не остался ни с чем.
  static Future<bool> otpravit(VneshneePrilozhenie kuda, String tekst) async {
    try {
      return await launchUrl(
        Uri.parse(kuda.adres(Uri.encodeComponent(tekst))),
        mode: LaunchMode.externalApplication,
      );
    } catch (e) {
      log.e('Поделиться: не открыли ${kuda.klyuch}, $e');

      return false;
    }
  }

  /// Системное окно со всеми приложениями телефона. Кнопка «Ещё».
  static Future<void> vseOstalnye(String tekst) async {
    await Share.share(tekst);
  }
}
