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

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// Открыть камеру и вернуть прочитанный код. Пусто означает, что человек
/// закрыл экран, ничего не отсканировав.
Future<String?> otskanirovatKod(BuildContext context) {
  return Navigator.of(context).push<String>(
    MaterialPageRoute(builder: (_) => const EkranSkanera()),
  );
}

/// Экран сканирования: камера на весь экран и подпись, что делать.
class EkranSkanera extends StatefulWidget {
  const EkranSkanera({super.key});

  @override
  State<EkranSkanera> createState() => _EkranSkaneraState();
}

class _EkranSkaneraState extends State<EkranSkanera> {
  /// Код отдаём ОДИН раз, см. пояснение в шапке файла.
  bool _otdali = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Наведите на штрих-код'),
      ),
      body: MobileScanner(
        onDetect: (zahvat) {
          if (_otdali) return;

          final kody = zahvat.barcodes;

          if (kody.isEmpty) return;

          final kod = (kody.first.rawValue ?? '').trim();

          if (kod.isEmpty) return;

          _otdali = true;

          Navigator.of(context).pop(kod);
        },
      ),
    );
  }
}
