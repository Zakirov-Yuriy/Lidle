// ============================================================
//  "Внешние приложения для отправки ссылки"
// ============================================================

import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:lidle/core/logger.dart';
import 'package:lidle/hive_service.dart';
import 'package:share_plus/share_plus.dart';

/// Приложение, которое умеет принять от нас текст.
class VneshneePrilozhenie {
  /// Имя пакета: по нему система находит приложение.
  final String paket;

  /// Экран, принимающий текст. У большого приложения их бывает несколько.
  final String klass;

  /// Имя так, как его показывает система.
  final String podpis;

  /// Настоящая иконка приложения. Пусто, если нарисовать не вышло.
  final Uint8List? znachok;

  const VneshneePrilozhenie({
    required this.paket,
    required this.klass,
    required this.podpis,
    this.znachok,
  });
}

/// Отправка ссылки во внешние приложения (задача 133, 29.12.2026).
///
/// ПОЧЕМУ НЕ СИСТЕМНОЕ ОКНО ЦЕЛИКОМ. Системное окно рисует сама Android: в
/// нём нельзя ни поменять заголовок, ни поставить сверху наших людей.
/// Заказчик просил окно как в Инстаграме, значит окно должно быть своё.
///
/// НО СПИСОК БЕРЁМ У СИСТЕМЫ (правка заказчика 29.12.2026). Сначала он был
/// жёстким: четыре приложения, нарисованные нами значки. Выглядело это
/// бедно и неправдиво. У человека на телефоне стоят Max, Zoom, почта,
/// заметки, и всё это умеет принять ссылку, а в наше окно не попадало.
///
/// Теперь список спрашиваем у Android: он знает, кто принимает текст, и
/// отдаёт настоящие имена и настоящие иконки. Порядок тоже системный, он
/// учитывает, чем человек пользуется чаще.
class VneshniePrilozheniya {
  VneshniePrilozheniya._();

  static const MethodChannel _kanal = MethodChannel('com.lidle.app/share');

  /*
   * ПОМНИМ СПИСОК, пока приложение открыто. Запрос у системы это разбор
   * десятков иконок, а окно «Поделиться» открывается часто. За время
   * сеанса приложения не ставят и не удаляют.
   */
  static List<VneshneePrilozhenie>? _spisok;

  /// Ключ, под которым лежит счётчик отправок по каждому приложению.
  static const String _kluchChastoty = 'podelitsya_chastota';

  /*
   * ЧЕМ ЧАЩЕ ОТПРАВЛЯЛИ, ТЕМ ВЫШЕ СТОИТ (просьба Александра 30.12.2026).
   *
   * Системный порядок учитывает телефон целиком, а не наше окно: человек
   * переписывается в Telegram, но ссылки из Лидле шлёт жене в WhatsApp,
   * и в системном списке Telegram всё равно будет выше. Считаем своё.
   */
  static Map<String, int> _chastota() {
    final syroe = HiveService.getSetting(_kluchChastoty);

    if (syroe is! Map) return {};

    final itog = <String, int>{};

    syroe.forEach((k, v) {
      final n = v is int ? v : int.tryParse('$v') ?? 0;

      if (n > 0) itog['$k'] = n;
    });

    return itog;
  }

  /// Запомнить, что отправляли через это приложение.
  static Future<void> zapomnit(String paket) async {
    if (paket.isEmpty) return;

    final chastota = _chastota();

    chastota[paket] = (chastota[paket] ?? 0) + 1;

    await HiveService.saveSetting(_kluchChastoty, chastota);

    // Пересобираем порядок, чтобы в следующий раз окно открылось уже с
    // новым: иначе человек увидит прежнюю расстановку.
    _spisok = _poPoryadku(_spisok ?? const []);
  }

  /// Расставить: сначала те, через кого отправляли чаще.
  ///
  /// РАВНЫЕ ОСТАЮТСЯ В СИСТЕМНОМ ПОРЯДКЕ. Пока человек ничем не делился,
  /// список выглядит ровно так, как его отдала система, и это разумное
  /// первое приближение: она знает, чем он пользуется вообще.
  static List<VneshneePrilozhenie> _poPoryadku(
    List<VneshneePrilozhenie> ishodnyy,
  ) {
    if (ishodnyy.isEmpty) return ishodnyy;

    final chastota = _chastota();

    if (chastota.isEmpty) return ishodnyy;

    final itog = [...ishodnyy];

    // Устойчивая сортировка: при равных числах порядок не меняется.
    itog.sort((a, b) {
      final na = chastota[a.paket] ?? 0;
      final nb = chastota[b.paket] ?? 0;

      if (na == nb) {
        return ishodnyy.indexOf(a).compareTo(ishodnyy.indexOf(b));
      }

      return nb.compareTo(na);
    });

    return itog;
  }

  /// Кто на этом телефоне принимает текст.
  static Future<List<VneshneePrilozhenie>> ustanovlennye() async {
    if (_spisok != null) return _spisok!;

    try {
      final otvet = await _kanal.invokeMethod<List<dynamic>>('spisok');

      final itog = <VneshneePrilozhenie>[];

      for (final row in (otvet ?? const []).whereType<Map>()) {
        final m = Map<String, dynamic>.from(row);

        final paket = (m['paket'] ?? '').toString();

        if (paket.isEmpty) continue;

        itog.add(
          VneshneePrilozhenie(
            paket: paket,
            klass: (m['klass'] ?? '').toString(),
            podpis: (m['podpis'] ?? paket).toString(),
            znachok: m['znachok'] as Uint8List?,
          ),
        );
      }

      _spisok = _poPoryadku(itog);

      return _spisok!;
    } catch (e) {
      /*
       * НЕ СПРОСИЛИ У СИСТЕМЫ: на iOS этого канала нет вовсе, а на
       * Android мог отказать разбор иконок. Список будет пустым, и в окне
       * останется кнопка «Ещё», которая открывает системное окно. Человек
       * не остаётся ни с чем.
       */
      log.e('Поделиться: не достали список приложений, $e');

      return const [];
    }
  }

  /// Открыть приложение с готовым текстом.
  ///
  /// Возвращает false, если не получилось: окно тогда предложит общий
  /// способ отправки, чтобы человек не остался ни с чем.
  static Future<bool> otpravit(VneshneePrilozhenie kuda, String tekst) async {
    try {
      final itog = await _kanal.invokeMethod<bool>('otpravit', {
        'paket': kuda.paket,
        'klass': kuda.klass,
        'tekst': tekst,
      });

      if (itog == true) {
        await zapomnit(kuda.paket);
      }

      return itog ?? false;
    } catch (e) {
      log.e('Поделиться: не открыли ${kuda.paket}, $e');

      return false;
    }
  }

  /// Системное окно со всеми приложениями телефона.
  ///
  /// ПО КНОПКЕ «ЕЩЁ» БОЛЬШЕ НЕ ОТКРЫВАЕТСЯ (просьба Александра
  /// 30.12.2026): там показывается своё окно со всем списком. Системное
  /// осталось запасным выходом на случай, когда список пуст или выбранное
  /// приложение не открылось, чтобы человек не остался ни с чем.
  static Future<void> vseOstalnye(String tekst) async {
    await Share.share(tekst);
  }

  /// Забыть список: нужен, если человек поставил новое приложение, не
  /// закрывая наше.
  static void zabyt() => _spisok = null;
}
