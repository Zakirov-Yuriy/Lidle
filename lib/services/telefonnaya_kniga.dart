// ============================================================
//  "Телефонная книга: доступ, список, скрытые"
// ============================================================

import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:lidle/core/logger.dart';
import 'package:lidle/hive_service.dart';
import 'package:lidle/services/api/znakomye_api.dart';
import 'package:lidle/services/contacts_check_service.dart';
import 'package:lidle/services/token_service.dart';
import 'package:permission_handler/permission_handler.dart';

/// Запись телефонной книги: кто это и есть ли он в Лидле.
class ZapisKnigi {
  final String imya;

  /// Номер так, как он записан в книге.
  final String nomer;

  /// Номер этого человека в Лидле. Пусто, если его у нас нет.
  final int? userId;

  /// Имя и картинка так, как он записан у нас. Пусто, если его нет.
  final String? imyaVLidle;
  final String? avatar;

  const ZapisKnigi({
    required this.imya,
    required this.nomer,
    this.userId,
    this.imyaVLidle,
    this.avatar,
  });

  /// Что показывать в списке: имя из Лидле, если оно есть.
  ///
  /// В КНИГЕ ЧЕЛОВЕК ЗАПИСАН КАК УДОБНО ВЛАДЕЛЬЦУ: «Серёга шиномонтаж»,
  /// «мама». Для приглашения это и нужно, а вот рядом с перепиской лучше
  /// стоять тому имени, под которым он у нас зарегистрирован.
  String get podpis =>
      (imyaVLidle != null && imyaVLidle!.trim().isNotEmpty)
          ? imyaVLidle!.trim()
          : imya;

  bool get vLidle => userId != null;

  /// Последние десять цифр: по ним отличаем записи друг от друга.
  ///
  /// ОДИН ЧЕЛОВЕК ЗАПИСАН ПО-РАЗНОМУ. В книге лежит и «+7 925 449-95-58», и
  /// «8(925)4499558», и это один номер. Сравнивать строки целиком значит
  /// показать его дважды и дважды спросить, скрывать ли.
  static String hvost(String nomer) {
    final cifry = nomer.replaceAll(RegExp(r'\D'), '');

    return cifry.length <= 10 ? cifry : cifry.substring(cifry.length - 10);
  }

  String get klyuch => hvost(nomer);
}

/// Телефонная книга (задача 133, продолжение, 31.12.2026).
///
/// ОДНО МЕСТО НА ДВА ЭКРАНА. Книга нужна и на экране «Подключить контакты»,
/// и в списке переписок. Читать её в двух местах по-своему значит получить
/// два разных списка и два разных ответа на вопрос, есть ли доступ.
///
/// КНИГУ МЫ НЕ ХРАНИМ НИ НА СЕРВЕРЕ, НИ НА ТЕЛЕФОНЕ. Номера читаются,
/// отправляются на сверку и забываются. На сервере не оседает ничего, см.
/// `app/Services/Users/ZnakomyeVLidle.php`. Поэтому «удалить данные с
/// наших серверов» удалять нечего, и это стоит прямо сказать в оферте.
class TelefonnayaKniga {
  TelefonnayaKniga._();

  /// Ключ списка скрытых: кого человек убрал из списка приглашений.
  static const String _kluchSkrytyh = 'kniga_skrytye';

  /// Ключ отметки, что человек сам отозвал доступ.
  static const String _kluchOtozvan = 'kniga_otozvan';

  /// Есть ли у приложения доступ к книге.
  static Future<bool> estDostup() async {
    if (otozvan()) return false;

    return await Permission.contacts.isGranted;
  }

  /*
   * ОТОЗВАЛ ЛИ ЧЕЛОВЕК ДОСТУП САМ.
   *
   * Снять системное разрешение из кода нельзя, это делает только владелец
   * телефона в настройках. Но если он нажал у нас «Отозвать», книгу
   * показывать больше нельзя, даже когда разрешение осталось. Иначе
   * выходит, что кнопка соврала.
   */
  static bool otozvan() => HiveService.getSetting(_kluchOtozvan) == true;

  /// Спросить доступ. Возвращает true, если он есть.
  static Future<bool> sprosit() async {
    final status = await Permission.contacts.request();

    if (status.isGranted) {
      // Человек дал доступ заново: прежний отзыв больше не в силе.
      await HiveService.saveSetting(_kluchOtozvan, false);

      return true;
    }

    return false;
  }

  /// Отозвать доступ: забыть всё, что прочли.
  ///
  /// Сам список нигде не лежит, забывать приходится немного: ответы
  /// сервера о том, кто из знакомых есть в Лидле, и отметку о том, что
  /// доступ отозван.
  static Future<void> otozvat() async {
    ZnakomyeApi.zabyt();

    await HiveService.saveSetting(_kluchOtozvan, true);

    log.d('Телефонная книга: доступ отозван, прочитанное забыто');
  }

  /// Кого человек убрал из списка приглашений.
  static Set<String> skrytye() {
    final syroe = HiveService.getSetting(_kluchSkrytyh);

    if (syroe is! List) return <String>{};

    return syroe.map((e) => '$e').toSet();
  }

  /// Убрать человека из списка навсегда (решение Анны 31.12.2026).
  ///
  /// НАВСЕГДА НА ЭТОМ ТЕЛЕФОНЕ, а не до следующего чтения книги. Человек
  /// убрал запись потому, что не хочет её видеть, и возвращать её при
  /// каждом обновлении значит спорить с ним.
  static Future<void> skryt(String nomer) async {
    final spisok = skrytye()..add(ZapisKnigi.hvost(nomer));

    await HiveService.saveSetting(_kluchSkrytyh, spisok.toList());
  }

  /// Вернуть скрытого обратно.
  static Future<void> pokazat(String nomer) async {
    final spisok = skrytye()..remove(ZapisKnigi.hvost(nomer));

    await HiveService.saveSetting(_kluchSkrytyh, spisok.toList());
  }

  /// Прочитать книгу и сверить с Лидле.
  ///
  /// Возвращает пустой список, если доступа нет: спрашивать разрешение
  /// отсюда нельзя, это делает экран, который решил его попросить.
  static Future<List<ZapisKnigi>> prochitat({bool soSkrytymi = false}) async {
    if (!await estDostup()) return const [];

    try {
      final iz = await FlutterContacts.getContacts(
        withProperties: true,
        withPhoto: false,
      );

      final sNomerami = iz.where((c) => c.phones.isNotEmpty).toList();

      if (sNomerami.isEmpty) return const [];

      final nomera = sNomerami.map((c) => c.phones.first.number).toList();

      final vLidle = await ContactsCheckService.checkPhoneNumbers(
        nomera,
        token: TokenService.currentToken,
      );

      final spryatany = soSkrytymi ? <String>{} : skrytye();

      final itog = <ZapisKnigi>[];
      final uzheVzyali = <String>{};

      for (final c in sNomerami) {
        final nomer = c.phones.first.number;
        final klyuch = ZapisKnigi.hvost(nomer);

        // Один человек бывает записан дважды, домашним и рабочим номером.
        if (klyuch.isEmpty || !uzheVzyali.add(klyuch)) continue;

        if (spryatany.contains(klyuch)) continue;

        final nayden = vLidle[nomer];

        itog.add(
          ZapisKnigi(
            imya: c.displayName.trim().isEmpty ? nomer : c.displayName.trim(),
            nomer: nomer,
            userId: nayden?.id,
            imyaVLidle: nayden?.name,
            avatar: nayden?.avatar,
          ),
        );
      }

      /*
       * СНАЧАЛА ТЕ, КТО УЖЕ В ЛИДЛЕ (просьба Александра 31.12.2026): им
       * можно написать прямо сейчас, а остальных надо звать. Внутри
       * каждой половины по алфавиту, иначе порядок книги выглядит
       * случайным.
       */
      itog.sort((a, b) {
        if (a.vLidle != b.vLidle) return a.vLidle ? -1 : 1;

        return a.imya.toLowerCase().compareTo(b.imya.toLowerCase());
      });

      return itog;
    } catch (e) {
      log.e('Телефонная книга: не прочитали, $e');

      return const [];
    }
  }
}
