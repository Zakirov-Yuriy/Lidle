// ============================================================
// "Напоминание придумать пароль"
// ============================================================
//
// ЗАЧЕМ (21.12.2026, просьба Александра). Человек вошёл через ВК или Яндекс и
// живёт спокойно, пока не сядет за компьютер, где этой соцсети нет. Почту он
// знает, а пароля у него нет: его придумал за него сервер. Войти он не может,
// восстанавливать нечего, удалить аккаунт тоже нельзя.
//
// ПОЧЕМУ НЕ СРАЗУ ПОСЛЕ ВХОДА. Соцвход затем и нужен, чтобы войти в два
// касания. Просьба придумать пароль первым же экраном сводит на нет весь
// смысл. Сервер отмечает, что пора, когда аккаунту исполнилось три дня.
//
// ПОКАЗЫВАЕМ ПРИ КАЖДОМ ВХОДЕ, пока пароля нет. Решение Анны от 21.12.2026:
// человек, нажавший «Позже», увидит окно снова при следующем запуске. Пока
// пароля нет, он не войдёт с компьютера и не вернёт доступ, а молчать об
// этом значит оставить его в этом положении навсегда.
//
// В ОДНОМ ЗАПУСКЕ ПРИЛОЖЕНИЯ ОКНО ОДНО. Проверка вызывается и после входа, и
// после подтверждения почты, и при каждом возвращении в приложение; без
// этого ограничения окно моргало бы по два раза подряд.

import 'package:flutter/material.dart';

import 'package:lidle/pages/profile_menu/settings/privacy_settings/ekran_parolya.dart';
import 'package:lidle/services/bezopasnost_service.dart';

class NapominanieParolya {
  /// Показывали ли уже в этом запуске приложения.
  static bool _pokazano = false;

  /// Забыть, что окно уже показывали: вызывается при выходе, чтобы
  /// следующий человек на этом телефоне увидел напоминание.
  static void zabyt() {
    _pokazano = false;
  }

  /// Спросить сервер и, если пора, показать окно. Тихо выходит, если
  /// напоминание уже показывали, человек не вошёл или сервер не ответил.
  static Future<void> proverit(BuildContext context) async {
    try {
      final svedeniya = await BezopasnostService.svedeniya();

      if (svedeniya == null || !svedeniya.poraNapomnit) return;

      if (_pokazano) return;

      _pokazano = true;

      if (!context.mounted) return;

      await _pokazat(context, svedeniya);
    } catch (_) {
      // Напоминание это забота, а не часть работы приложения: не вышло, и ладно.
    }
  }

  static Future<void> _pokazat(
    BuildContext context,
    SvedeniyaBezopasnosti svedeniya,
  ) {
    return showDialog<void>(
      context: context,
      builder: (okno) => AlertDialog(
        backgroundColor: const Color(0xFF1F2C3A),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: const Text(
          'Придумайте пароль',
          style: TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        content: Text(
          'Вы входите через ${svedeniya.sposobNazvanie}, и пароля у вас нет. '
          'Без него не получится войти с компьютера и восстановить доступ, '
          'если соцсеть окажется недоступна. Вход через '
          '${svedeniya.sposobNazvanie} при этом останется.',
          style: const TextStyle(
            color: Colors.white70,
            fontSize: 15,
            height: 1.35,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(okno).pop(),
            child: const Text(
              'Позже',
              style: TextStyle(color: Colors.white54, fontSize: 15),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF00B7FF),
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed: () {
              Navigator.of(okno).pop();

              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const EkranParolya(estParol: false),
                ),
              );
            },
            child: const Text('Придумать'),
          ),
        ],
      ),
    );
  }
}
