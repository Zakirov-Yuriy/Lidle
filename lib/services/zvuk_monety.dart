// ============================================================
// "Звук монеты"
// ============================================================
//
// ЗАДАЧА 132 (24.12.2026). Короткий звук, когда человеку начислили монету.
// Выбор заказчика из четырёх вариантов: три восходящие ноты.
//
// ПОЧЕМУ ОТДЕЛЬНЫМ ФАЙЛОМ, А НЕ ВНУТРИ АНИМАЦИИ. Звук пригодится и в других
// местах, когда монеты начнут тратить, а держать проигрывание внутри
// картинки значит однажды искать его там, где его никто не ждёт.
//
// ЗВУК МОЖНО ВЫКЛЮЧИТЬ. Человек листает ленту в транспорте, и неожиданный
// звон из телефона это неприятно. Настройка хранится на самом телефоне:
// спрашивать о ней сервер незачем.

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import 'package:lidle/hive_service.dart';

class ZvukMonety {
  /// Ключ настройки в хранилище телефона.
  static const String _klyuch = 'zvuk_monety_vklyuchen';

  /// Один проигрыватель на всё приложение: заводить новый на каждый звук
  /// значит плодить их десятками, пока человек листает ленту.
  static final AudioPlayer _igrok = AudioPlayer();

  /// Играет ли звук. По умолчанию да.
  static bool vklyuchen() {
    final znachenie = HiveService.getUserData(_klyuch);

    return znachenie is bool ? znachenie : true;
  }

  static Future<void> pereklyuchit(bool vklyuchit) async {
    await HiveService.saveUserData(_klyuch, vklyuchit);
  }

  /// Проиграть звук монеты.
  ///
  /// Вместе с коротким откликом телефона: когда звук выключен или телефон
  /// в беззвучном, человек всё равно чувствует, что что-то произошло.
  static Future<void> igrat() async {
    HapticFeedback.lightImpact();

    if (!vklyuchen()) return;

    try {
      await _igrok.stop();
      await _igrok.play(AssetSource('zvuki/moneta.mp3'));
    } catch (_) {
      // Звук это украшение. Не нашёлся файл, занят динамик, запретила
      // система, значит просто тихо: ронять из-за этого начисление монеты
      // было бы несоразмерно.
    }
  }
}
