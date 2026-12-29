// ============================================================
//  "Знакомые из телефонной книги"
// ============================================================

import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:lidle/core/logger.dart';
import 'package:lidle/services/api_service.dart';
import 'package:permission_handler/permission_handler.dart';

/// Человек из телефонной книги, у которого есть Лидле.
class ZnakomyyVLidle {
  final int id;
  final String imya;
  final String nomer;
  final String? avatar;

  /// Как он записан в телефонной книге у самого человека. Пусто, если
  /// книгу не читали.
  final String? izKnigi;

  const ZnakomyyVLidle({
    required this.id,
    required this.imya,
    required this.nomer,
    this.avatar,
    this.izKnigi,
  });

  /// Что показать под аватаркой.
  ///
  /// ЗАПИСЬ ИЗ КНИГИ ВАЖНЕЕ ИМЕНИ В ЛИДЛЕ. Человек узнаёт знакомого по
  /// тому, как сам его записал: «Петя шиномонтаж», а не «Пётр Сергеевич».
  String get podpis {
    final svoyo = (izKnigi ?? '').trim();

    if (svoyo.isNotEmpty) return svoyo;

    return imya.trim().isEmpty ? nomer : imya;
  }

  factory ZnakomyyVLidle.izOtveta(Map<String, dynamic> m, {String? izKnigi}) {
    return ZnakomyyVLidle(
      id: (m['id'] as num?)?.toInt() ?? 0,
      imya: (m['name'] ?? '').toString(),
      nomer: (m['phone'] ?? '').toString(),
      avatar: m['avatar']?.toString(),
      izKnigi: izKnigi,
    );
  }
}

/// Кто из телефонной книги есть в Лидле (задача 133, 29.12.2026).
///
/// ЗАЧЕМ. Окно «Поделиться ссылкой» ставит знакомых первой строкой, чтобы
/// отправить карточку одним нажатием. Экран «Пригласить друзей» делает то
/// же самое, только с другой стороны: показывает, кого ещё можно позвать.
///
/// КНИГУ НА СЕРВЕР НЕ ОТПРАВЛЯЕМ ЦЕЛИКОМ, и сервер её не хранит: он ищет по
/// присланным номерам и отвечает, кто нашёлся. Имена из книги остаются в
/// телефоне, наружу уходят только номера.
class ZnakomyeApi {
  ZnakomyeApi._();

  /// Сколько номеров сервер принимает за раз.
  static const int _zaRaz = 500;

  /*
   * ПОМНИМ ОТВЕТ, пока приложение открыто.
   *
   * Чтение книги это долгая операция, на телефоне с тремя тысячами
   * контактов она занимает секунды. Открывать окно «Поделиться» с такой
   * задержкой нельзя, а книга за время сеанса почти не меняется.
   */
  static List<ZnakomyyVLidle>? _zapomneno;

  /// Есть ли у нас разрешение читать книгу. Спрашивать его здесь нарочно
  /// не будем: окно «Поделиться» не место для такого вопроса.
  static Future<bool> razresheno() async {
    final status = await Permission.contacts.status;

    return status.isGranted;
  }

  /// Спросить разрешение. Вызывается с экрана, где человек сам попросил
  /// найти знакомых.
  static Future<bool> sprositRazreshenie() async {
    final status = await Permission.contacts.request();

    return status.isGranted;
  }

  /// Найти знакомых. Пусто, если разрешения нет или никто не нашёлся.
  static Future<List<ZnakomyyVLidle>> najti({bool zanovo = false}) async {
    if (!zanovo && _zapomneno != null) return _zapomneno!;

    if (!await razresheno()) return const [];

    try {
      final kontakty = await FlutterContacts.getContacts(
        withProperties: true,
        // Фотографии не берём: нам нужны только номера и имена, а
        // картинки из книги замедляют чтение в разы.
        withPhoto: false,
      );

      /*
       * СОБИРАЕМ НОМЕР К ИМЕНИ ИЗ КНИГИ. Сервер вернёт нам номера, и по
       * ним надо будет понять, как этот человек записан у хозяина
       * телефона. Ключ приводим к цифрам: в книге один и тот же номер
       * записан то со скобками, то через восьмёрку.
       */
      final poNomeru = <String, String>{};

      for (final k in kontakty) {
        for (final t in k.phones) {
          final cifry = t.number.replaceAll(RegExp(r'\D'), '');

          if (cifry.length < 10) continue;

          poNomeru[_hvost(cifry)] = k.displayName;
        }
      }

      if (poNomeru.isEmpty) return const [];

      final najdennye = <ZnakomyyVLidle>[];

      // Шлём частями: книга бывает и на три тысячи номеров.
      final vse = poNomeru.keys.toList();

      for (var i = 0; i < vse.length; i += _zaRaz) {
        final chast = vse.sublist(i, (i + _zaRaz).clamp(0, vse.length));

        final otvet = await ApiService.post('/contacts/check', {
          'phone_numbers': chast,
        });

        final data = otvet['data'];

        if (data is! List) continue;

        for (final row in data.whereType<Map>()) {
          final m = Map<String, dynamic>.from(row);
          final cifry = (m['phone'] ?? '').toString().replaceAll(RegExp(r'\D'), '');

          najdennye.add(
            ZnakomyyVLidle.izOtveta(m, izKnigi: poNomeru[_hvost(cifry)]),
          );
        }
      }

      _zapomneno = najdennye;

      return najdennye;
    } catch (e) {
      log.e('Знакомые: не нашли, $e');

      return const [];
    }
  }

  /// Забыть запомненное: при смене человека в приложении.
  static void zabyt() => _zapomneno = null;

  /*
   * СРАВНИВАЕМ ПО ПОСЛЕДНИМ ДЕСЯТИ ЦИФРАМ.
   *
   * Один и тот же номер в книге записан как 8 988..., +7 988..., а то и с
   * кодом страны от другого оператора. Последние десять цифр у всех этих
   * записей одинаковы, и только по ним номера сходятся надёжно.
   */
  static String _hvost(String cifry) {
    return cifry.length <= 10 ? cifry : cifry.substring(cifry.length - 10);
  }
}
