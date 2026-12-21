// ============================================================
// "Поле штрих-кода со сканером"
// ============================================================
//
// ЗАЧЕМ (задача 38, 21.12.2026). Александр: чтобы в товарах появилось поле
// штрих-кода и внутреннего номера магазина, и чтобы код можно было не
// набирать, а отсканировать.
//
// ПОЛЕ ЗАВОДИТ АДМИН, а не мы в коде. Это обычная характеристика раздела, у
// неё просто новый вид значения, `barcode`. Админ добавляет её в нужный
// раздел, и поле появляется у всех товаров этого раздела.
//
// ДВА СПОСОБА ВВОДА, и оба обязаны работать.
//
// Камерой: кнопка справа открывает сканер, прочитанный код подставляется в
// поле. Библиотека та же, что читает QR-код при привязке устройства.
//
// Внешним сканером: он подключается по проводу или блютузу и для телефона
// выглядит КЛАВИАТУРОЙ, то есть печатает цифры и жмёт ввод. Особого кода для
// него не нужно, нужно лишь не мешать: поле принимает ввод целиком, не
// подставляет заглавные буквы и не правит набранное.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'package:lidle/models/filter_models.dart';

class BarcodeField extends StatelessWidget {
  final Attribute attribute;
  final TextEditingController controller;
  final ValueChanged<String>? onChanged;

  const BarcodeField({
    super.key,
    required this.attribute,
    required this.controller,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          attribute.title,
          style: const TextStyle(color: Colors.white, fontSize: 15),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: controller,
          onChanged: onChanged,
          // Коды бывают и с буквами (Code128), поэтому клавиатура обычная.
          // Заглавные буквы и подсказки отключены: сканер шлёт строку как
          // есть, и «умная» правка портит её молча.
          keyboardType: TextInputType.text,
          textCapitalization: TextCapitalization.none,
          autocorrect: false,
          enableSuggestions: false,
          inputFormatters: [
            // Пробелы и переносы в штрих-коде не значат ничего, а внешний
            // сканер иногда дописывает перевод строки.
            FilteringTextInputFormatter.deny(RegExp(r'\s')),
          ],
          style: const TextStyle(color: Colors.white, fontSize: 16),
          decoration: InputDecoration(
            filled: true,
            fillColor: const Color(0xFF1F2C3A),
            hintText: 'Отсканируйте или введите код',
            hintStyle: const TextStyle(color: Colors.white38, fontSize: 15),
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: BorderSide.none,
            ),
            suffixIcon: IconButton(
              tooltip: 'Отсканировать',
              icon: const Icon(Icons.qr_code_scanner, color: Color(0xFF00B7FF)),
              onPressed: () => _skanirovat(context),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _skanirovat(BuildContext context) async {
    final kod = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const _EkranSkanera()),
    );

    if (kod == null || kod.isEmpty) return;

    controller.text = kod;
    onChanged?.call(kod);
  }
}

/// Экран сканирования: камера на весь экран и подпись, что делать.
class _EkranSkanera extends StatefulWidget {
  const _EkranSkanera();

  @override
  State<_EkranSkanera> createState() => _EkranSkaneraState();
}

class _EkranSkaneraState extends State<_EkranSkanera> {
  /// Код отдаём ОДИН раз. Камера читает один и тот же код по нескольку раз в
  /// секунду, и без этого экран закрывался бы дважды подряд.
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
