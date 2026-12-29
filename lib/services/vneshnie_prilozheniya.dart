// ============================================================
//  "Внешние приложения для отправки ссылки"
// ============================================================

import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:lidle/core/logger.dart';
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

      _spisok = itog;

      return itog;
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

      return itog ?? false;
    } catch (e) {
      log.e('Поделиться: не открыли ${kuda.paket}, $e');

      return false;
    }
  }

  /// Системное окно со всеми приложениями телефона. Кнопка «Ещё».
  ///
  /// Остаётся на месте и при полном списке: в системном окне есть то, чего
  /// в списке нет, например отправка по Bluetooth и сохранение в файл.
  static Future<void> vseOstalnye(String tekst) async {
    await Share.share(tekst);
  }

  /// Забыть список: нужен, если человек поставил новое приложение, не
  /// закрывая наше.
  static void zabyt() => _spisok = null;
}
