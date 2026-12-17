// ============================================================
// "От себя или от компании: чем подписан комментарий"
// ============================================================
//
// ЗАЧЕМ ЭТО НУЖНО (17.12.2026).
//
// Просьба Александра. У нас человек и компания это одна учётная запись:
// сначала человек регистрируется, потом заводит магазин, и с этого момента он
// сразу и человек, и компания. А отзыв он до сих пор мог оставить только от
// себя. Выходило, что компания компании написать не может, хотя на деле пишет
// именно она.
//
// Теперь при отправке отзыва или ответа человек выбирает, чьим именем
// подписаться. Здесь лежит всё, что для этого нужно знать приложению:
// разрешено ли вообще подписываться компанией, как она называется и что
// человек выбрал в прошлый раз.
//
// ПРАВО РЕШАЕТ СЕРВЕР. Признак приходит в профиле (`can_post_as_company`), и
// дают его тому, у кого опубликован хотя бы один товар. Приложение только
// показывает или не показывает переключатель, а при отправке сервер всё
// равно проверяет сам: подделать поле формы ничего не стоит.

import 'package:flutter/foundation.dart';

import 'package:lidle/hive_service.dart';

class PodpisAvtora {
  PodpisAvtora._();

  /// Показывать ли переключатель. Диалоги слушают это значение.
  static final ValueNotifier<bool> mozhno = ValueNotifier<bool>(false);

  /// Название компании, которым человек подпишется.
  static String nazvanie = '';

  /// Логотип компании, если он загружен.
  static String? kartinka;

  static const String _klyuchMozhno = 'canPostAsCompany';
  static const String _klyuchNazvanie = 'companyName';
  static const String _klyuchKartinka = 'companyAvatar';
  static const String _klyuchVybor = 'commentAsCompany';

  /// Как человек подписался в прошлый раз.
  ///
  /// По умолчанию от себя. Компании, которая всегда пишет от компании, не
  /// придётся переключать каждый раз, а человеку, который переключателя не
  /// касался, ничего не поменяется.
  static bool get vybor => HiveService.getUserData(_klyuchVybor) == true;

  static Future<void> zapomnitVybor(bool otKompanii) =>
      HiveService.saveUserData(_klyuchVybor, otKompanii);

  /// Поднять сохранённое. Зовётся при запуске, до ответа сервера: иначе
  /// переключатель появлялся бы с задержкой на каждом запуске.
  static void podnyat() {
    nazvanie = (HiveService.getUserData(_klyuchNazvanie)?.toString() ?? '').trim();

    final kart = (HiveService.getUserData(_klyuchKartinka)?.toString() ?? '').trim();
    kartinka = kart.isEmpty ? null : kart;

    mozhno.value = HiveService.getUserData(_klyuchMozhno) == true && nazvanie.isNotEmpty;
  }

  /// Принять свежие данные из ответа профиля.
  static Future<void> prinyat(Map<String, dynamic>? profil) async {
    if (profil == null) return;

    final mozhet = profil['can_post_as_company'] == true;
    final imya = (profil['company_name']?.toString() ?? '').trim();
    final kart = (profil['company_avatar']?.toString() ?? '').trim();

    nazvanie = imya;
    kartinka = kart.isEmpty ? null : kart;

    // Подписываться нечем, если названия нет: подпись всё равно вернулась бы
    // к имени человека, и выбор ничего бы не менял.
    mozhno.value = mozhet && imya.isNotEmpty;

    await HiveService.saveUserData(_klyuchMozhno, mozhet);
    await HiveService.saveUserData(_klyuchNazvanie, imya);
    await HiveService.saveUserData(_klyuchKartinka, kart);
  }

  /// Своё имя для первой строки переключателя.
  static String svoyoImya() {
    final imya = (HiveService.getUserData('name')?.toString() ?? '').trim();
    final familiya = (HiveService.getUserData('lastName')?.toString() ?? '').trim();
    final polnoe = ('$imya $familiya').trim();

    return polnoe.isEmpty ? 'От себя' : polnoe;
  }

  /// Забыть всё при выходе из учётной записи: следующему человеку на этом
  /// телефоне чужая компания не нужна.
  static void sbros() {
    nazvanie = '';
    kartinka = null;
    mozhno.value = false;
  }
}
