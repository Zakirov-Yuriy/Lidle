// ============================================================
// "Окно согласий перед созданием аккаунта"
// ============================================================
//
// ЗАЧЕМ (задача 127, 18.12.2026). Александр: «как бы человек ни
// регистрировался, он должен дать согласие». На экране регистрации галочки
// есть, а на экране входа их нет и быть не должно: большинство входящих
// уже соглашались, дёргать их незачем.
//
// Поэтому на входе мы спрашиваем ТОЛЬКО нового человека, и только после
// того, как он вернулся из соцсети: до этого мы не знаем, новый он или нет.
// Сервер отвечает «нужны согласия» и талоном, и вот тогда появляется это
// окно. Решение Анны от 18.12.2026: аккаунт при этом не создаётся вовсе,
// незачем забивать базу теми, кто не согласился.

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:lidle/constants.dart';
import 'package:lidle/core/config/app_config.dart';
import 'package:lidle/widgets/components/custom_checkbox.dart';

/// Показать окно согласий. Возвращает отмеченное или пусто, если человек
/// закрыл окно.
Future<Map<String, bool>?> pokazatSoglasiya(BuildContext context) {
  return showDialog<Map<String, bool>>(
    context: context,
    // Мимо окна не закрываем: человек должен ответить, а не промахнуться.
    barrierDismissible: false,
    builder: (_) => const _OknoSoglasiy(),
  );
}

class _OknoSoglasiy extends StatefulWidget {
  const _OknoSoglasiy();

  @override
  State<_OknoSoglasiy> createState() => _OknoSoglasiyState();
}

class _OknoSoglasiyState extends State<_OknoSoglasiy> {
  bool _dannye = false;
  bool _usloviya = false;
  bool _rassylka = false;

  bool _pokazatOshibku = false;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: secondaryBackground,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      title: const Text(
        'Примите условия',
        style: TextStyle(
          color: textPrimary,
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Чтобы завести аккаунт, нужно согласие. Без него мы ничего '
              'о вас не сохраняем.',
              style: TextStyle(color: textMuted, fontSize: 14, height: 1.35),
            ),
            const SizedBox(height: 14),
            _stroka(
              znachenie: _dannye,
              naZhatie: (v) => setState(() {
                _dannye = v;
                if (v) _pokazatOshibku = false;
              }),
              tekst: 'Я даю согласие на обработку моих персональных данных',
              ssylka: 'Политика конфиденциальности',
              adres: AppConfig().privacyPolicyUrl,
            ),
            const SizedBox(height: 10),
            _stroka(
              znachenie: _usloviya,
              naZhatie: (v) => setState(() {
                _usloviya = v;
                if (v) _pokazatOshibku = false;
              }),
              tekst: 'Я принимаю условия пользовательского соглашения и оферты',
              ssylka: 'Пользовательское соглашение',
              adres: AppConfig().userAgreementUrl,
            ),
            const SizedBox(height: 10),
            _stroka(
              znachenie: _rassylka,
              naZhatie: (v) => setState(() => _rassylka = v),
              tekst: 'Я соглашаюсь получать рекламную и информационную '
                  'рассылку (необязательно)',
            ),
            if (_pokazatOshibku) ...[
              const SizedBox(height: 12),
              const Text(
                'Отметьте первые две галочки, без них аккаунт не создаётся.',
                style: TextStyle(color: Color(0xFFFF6B6B), fontSize: 13),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(
            'Отмена',
            style: TextStyle(color: textMuted, fontSize: 15),
          ),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: activeIconColor,
            foregroundColor: Colors.white,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          onPressed: () {
            if (!_dannye || !_usloviya) {
              setState(() => _pokazatOshibku = true);

              return;
            }

            Navigator.of(context).pop(<String, bool>{
              'personal_data': true,
              'terms': true,
              'marketing': _rassylka,
            });
          },
          child: const Text('Принять и продолжить'),
        ),
      ],
    );
  }

  Widget _stroka({
    required bool znachenie,
    required ValueChanged<bool> naZhatie,
    required String tekst,
    String? ssylka,
    String? adres,
  }) {
    return InkWell(
      onTap: () => naZhatie(!znachenie),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Наша галочка, та же, что на экране регистрации (21.12.2026).
          // Стояла обычная из материала: в тёмной теме она выглядела чужой
          // и не совпадала с галочками на соседнем экране.
          CustomCheckbox(
            value: znachenie,
            onChanged: (v) => naZhatie(v),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tekst,
                  style: const TextStyle(
                    color: textPrimary,
                    fontSize: 13.5,
                    height: 1.3,
                  ),
                ),
                if (ssylka != null && adres != null)
                  GestureDetector(
                    onTap: () => _otkryt(adres),
                    child: Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        ssylka,
                        style: const TextStyle(
                          color: activeIconColor,
                          fontSize: 13,
                          decoration: TextDecoration.underline,
                          decorationColor: activeIconColor,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _otkryt(String adres) async {
    final ssylka = Uri.tryParse(adres);

    if (ssylka == null) return;

    await launchUrl(ssylka, mode: LaunchMode.externalApplication);
  }
}
