// ============================================================
// "Сканер штрих-кода: один на всё приложение"
// ============================================================
//
// ЗАЧЕМ (задача 38, 23.12.2026). Камерой читают код в трёх местах: поле
// характеристики со сканером, поля товара при заведении и строка поиска по
// своим товарам. Экран у всех один и тот же, и держать его копии по углам
// значит однажды починить одну и забыть про остальные.
//
// Сюда же вынесено правило: код отдаём ОДИН раз. Камера читает один и тот же
// код по нескольку раз в секунду, и без этого экран закрывался бы дважды
// подряд, роняя маршрут под собой.
//
// РУЧНОЙ ВВОД (23.12.2026). Внизу экрана кнопка «Ввести код руками». Нужна
// не только для проверки на эмуляторе, где камеры нет вовсе: в жизни код на
// упаковке бывает затёрт, заклеен ценником или снят вместе с плёнкой, и
// тогда продавец читает цифры глазами и набирает их сам. Без этой кнопки
// человек упирается в камеру, которая ничего не видит, и выйти ему некуда.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// Открыть камеру и вернуть прочитанный код. Пусто означает, что человек
/// закрыл экран, ничего не отсканировав и не набрав.
Future<String?> otskanirovatKod(BuildContext context) {
  return Navigator.of(context).push<String>(
    MaterialPageRoute(builder: (_) => const EkranSkanera()),
  );
}

/// Экран сканирования: камера на весь экран, подпись, что делать, и ручной
/// ввод для случая, когда код прочитать нечем.
class EkranSkanera extends StatefulWidget {
  const EkranSkanera({super.key});

  @override
  State<EkranSkanera> createState() => _EkranSkaneraState();
}

class _EkranSkaneraState extends State<EkranSkanera> {
  /// Код отдаём ОДИН раз, см. пояснение в шапке файла.
  bool _otdali = false;

  /// Поле ручного ввода.
  ///
  /// Живёт вместе с экраном, а не с окном ввода. Так было: контроллер
  /// создавался на время окна и убирался сразу после того, как человек
  /// нажал «Найти». Но окно в этот момент ещё доигрывает закрытие и
  /// успевает нарисовать поле снова, уже с убранным контроллером, отчего
  /// на мгновение вспыхивал красный экран ошибки.
  final TextEditingController _ruchnoyKod = TextEditingController();

  @override
  void dispose() {
    _ruchnoyKod.dispose();
    super.dispose();
  }

  /// Отдать код наверх, откуда бы он ни взялся.
  void _otdat(String kod) {
    if (_otdali) return;

    final chistyy = kod.trim();

    if (chistyy.isEmpty) return;

    _otdali = true;

    Navigator.of(context).pop(chistyy);
  }

  /// Окно ручного ввода.
  ///
  /// Пробелы запрещаем прямо в поле, как и в самой форме товара: код это
  /// одно слитное число, и пробел в нём означает опечатку или случайную
  /// вставку из буфера.
  Future<void> _vvestiRukami() async {
    _ruchnoyKod.clear();

    final kod = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF1C2A3A),
        title: const Text(
          'Введите код',
          style: TextStyle(color: Colors.white, fontSize: 17),
        ),
        content: TextField(
          controller: _ruchnoyKod,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.deny(RegExp(r'\s'))],
          style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(
            hintText: 'Например, 4600051000019',
            hintStyle: TextStyle(color: Colors.white38),
          ),
          onSubmitted: (znachenie) =>
              Navigator.of(dialogContext).pop(znachenie),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Отмена',
                style: TextStyle(color: Colors.white70)),
          ),
          TextButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(_ruchnoyKod.text),
            child: const Text('Найти',
                style: TextStyle(color: Color(0xFF00B7FF))),
          ),
        ],
      ),
    );

    if (!mounted || kod == null) return;

    _otdat(kod);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Наведите на штрих-код'),
      ),
      body: Stack(
        children: [
          MobileScanner(
            onDetect: (zahvat) {
              if (_otdali) return;

              final kody = zahvat.barcodes;

              if (kody.isEmpty) return;

              _otdat(kody.first.rawValue ?? '');
            },
          ),

          // Кнопка поверх камеры, у нижнего края: так она не закрывает
          // область, куда человек наводит упаковку.
          Positioned(
            left: 24,
            right: 24,
            bottom: 32,
            child: SafeArea(
              top: false,
              child: GestureDetector(
                onTap: _vvestiRukami,
                child: Container(
                  height: 48,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.white24),
                  ),
                  child: const Text(
                    'Ввести код руками',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
