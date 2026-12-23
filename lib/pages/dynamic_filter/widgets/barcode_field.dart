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
import 'package:lidle/models/filter_models.dart';
import 'package:lidle/widgets/scanner/skaner_koda.dart';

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
    // Экран сканера общий на всё приложение (задача 38, 23.12.2026): он же
    // открывается из формы товара и из поиска по своим товарам.
    final kod = await otskanirovatKod(context);

    if (kod == null || kod.isEmpty) return;

    controller.text = kod;
    onChanged?.call(kod);
  }
}
