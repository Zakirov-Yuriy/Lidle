// ============================================================
// "Что сейчас открыто: стопка экранов"
// ============================================================
//
// ЗАЧЕМ ЭТО НУЖНО (16.12.2026).
//
// Нижнее меню открывало каждый экран ЗАНОВО, поверх предыдущего. Человек идёт
// с главной в сообщения и обратно на главную, и в стопке лежат уже три
// экрана, причём вторая главная создана с нуля: лента грузится заново и
// прыгает наверх, хотя человек листал её пять минут.
//
// Дальше хуже. За несколько минут в стопке набирается два десятка живых
// экранов, у каждого свои подписки, таймеры и картинки в памяти. Телефон
// перестаёт справляться: приложение замирает на десяток секунд, а потом
// Android показывает «Приложение не отвечает» и закрывает его.
//
// Лечится это тем, что меню должно НЕ открывать копию, а возвращаться к уже
// открытому экрану. Чтобы так сделать, надо знать, что сейчас в стопке, а у
// Flutter спросить об этом напрямую нельзя: `Navigator` не отдаёт список
// своих маршрутов. Поэтому ведём его сами, слушая переходы.
//
// ПОЧЕМУ НЕ RouteObserver, КОТОРЫЙ УЖЕ ЕСТЬ. Тот отвечает на вопрос «мой
// экран сейчас сверху или нет» и рассылает это подписчикам. Вопрос «лежит ли
// где-то в стопке экран сообщений» он не решает.

import 'package:flutter/widgets.dart';
import 'package:lidle/core/logger.dart';

/// Наблюдатель, который помнит имена открытых экранов по порядку.
class StekMarshrutov extends NavigatorObserver {
  StekMarshrutov._();

  static final StekMarshrutov instance = StekMarshrutov._();

  /// Имена экранов снизу вверх. Безымянные тоже попадают, как пустая строка:
  /// важен сам факт, что в стопке что-то лежит.
  static final List<String> _imena = <String>[];

  static String _imya(Route<dynamic>? route) => route?.settings.name ?? '';

  /// Есть ли такой экран в стопке.
  static bool soderzhit(String routeName) => _imena.contains(routeName);

  /// Сколько экранов открыто. Нужно для отладки и для проверок.
  static int get glubina => _imena.length;

  /// Снимок стопки, для журнала.
  static List<String> get snimok => List<String>.unmodifiable(_imena);

  /*
   * ВРЕМЕННАЯ МЕТКА (16.12.2026): кто открывает экраны.
   *
   * Главная создаётся дважды, и по коду виновник не ищется. Здесь виден и
   * сам переход, и вся цепочка вызовов, которая его сделала. Стек печатаем
   * кусками по четыре строки: длинную запись Android обрезает.
   *
   * Уберу сразу после починки.
   */
  static void _otkuda(String zagolovok) {
    log.i('🧭 $zagolovok');

    final stroki = StackTrace.current.toString().split('\n');

    for (var i = 1; i < stroki.length && i < 25; i += 4) {
      log.i('🧭 ${stroki.skip(i).take(4).join('\n🧭 ')}');
    }
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _imena.add(_imya(route));
    _otkuda(
      'Открыт: "${_imya(route)}", было "${_imya(previousRoute)}", '
      'в стопке ${_imena.length}: ${_imena.join(" | ")}',
    );
    super.didPush(route, previousRoute);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _ubrat(_imya(route));
    log.i(
      '🧭 Закрыт: "${_imya(route)}", в стопке ${_imena.length}: '
      '${_imena.join(" | ")}',
    );
    super.didPop(route, previousRoute);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _ubrat(_imya(route));
    log.i(
      '🧭 Убран: "${_imya(route)}", в стопке ${_imena.length}: '
      '${_imena.join(" | ")}',
    );
    super.didRemove(route, previousRoute);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final staroe = _imya(oldRoute);
    final index = _imena.lastIndexOf(staroe);

    if (index != -1) {
      _imena[index] = _imya(newRoute);
    } else {
      _imena.add(_imya(newRoute));
    }

    _otkuda(
      'Подменён: "$staroe" на "${_imya(newRoute)}", '
      'в стопке ${_imena.length}: ${_imena.join(" | ")}',
    );

    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
  }

  /// Убрать ПОСЛЕДНЕЕ вхождение имени, а не первое.
  ///
  /// Одинаковых имён в стопке может оказаться несколько (например, карточка
  /// товара, открытая из карточки товара). Закрывается при этом верхняя, и
  /// убирать надо её, иначе список разойдётся с действительностью.
  static void _ubrat(String imya) {
    final index = _imena.lastIndexOf(imya);

    if (index != -1) {
      _imena.removeAt(index);
    }
  }
}
