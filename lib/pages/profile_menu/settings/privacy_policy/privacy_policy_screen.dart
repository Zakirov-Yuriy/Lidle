// ============================================================
// "Виджет: Экран политики конфиденциальности"
// ============================================================

import 'package:flutter/material.dart';
import 'package:lidle/widgets/components/header.dart';
import 'package:lidle/core/config/app_config.dart';
import 'package:url_launcher/url_launcher.dart';

class PrivacyPolicyScreen extends StatelessWidget {
  static const routeName = '/privacy_policy';

  const PrivacyPolicyScreen({super.key});

  static const bgColor = Color(0xFF243241);
  static const dividerColor = Colors.white24;
  static const textPrimary = Colors.white;
  static const textSecondary = Colors.white70;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: bgColor,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ───── Header ─────
            Padding(
              padding: const EdgeInsets.only(bottom: 20, right: 23),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [const Header()],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 25),
              child: Row(
                children: [
                  GestureDetector(
                    onTap: () => Navigator.pop(context),
                    // Нажатие на всю строку, а не только на стрелку: попасть пальцем
                    // в иконку шириной 16 точек трудно, а заголовок рядом читается
                    // как часть той же кнопки «назад».
                    behavior: HitTestBehavior.opaque,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.arrow_back_ios,
                          color: Color.fromARGB(255, 255, 255, 255),
                          size: 16,
                        ),
                        const SizedBox(width: 8),
                        const Text(
                          'Документы',
                          style: TextStyle(
                            color: Color.fromARGB(255, 255, 255, 255),
                            fontSize: 18,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  )
                ],
              ),
            ),

            const SizedBox(height: 16),
            const Divider(color: dividerColor, height: 0),

            // ───── Content (menu list like on the screenshot) ─────
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 25,
                  vertical: 0,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // local builder for menu item
                    Builder(
                      builder: (context) {
                        Widget menuItem(String title, {String? url}) {
                          return InkWell(
                            onTap: () async {
                              if (url != null) {
                                final uri = Uri.parse(url);
                                try {
                                  await launchUrl(
                                    uri,
                                    mode: LaunchMode.externalApplication,
                                  );
                                } catch (_) {}
                              }
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: 16.0,
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      title,
                                      style: const TextStyle(
                                        color: textPrimary,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                  const Icon(
                                    Icons.chevron_right,
                                    color: textPrimary,
                                    size: 25,
                                  ),
                                ],
                              ),
                            ),
                          );
                        }

                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            menuItem(
                              'Пользовательское соглашение',
                              url: AppConfig().userAgreementUrl,
                            ),
                            const Divider(color: dividerColor, height: 0),
                            menuItem(
                              'Оферта',
                              url: AppConfig().publicOfferUrl,
                            ),
                            const Divider(color: dividerColor, height: 0),
                            menuItem(
                              'Согласие на обработку персональных данных',
                              url: AppConfig().consentUrl,
                            ),
                            const Divider(color: dividerColor, height: 0),
                            menuItem(
                              'Политика конфиденциальности',
                              url: AppConfig().privacyPolicyUrl,
                            ),
                            const Divider(color: dividerColor, height: 0),
                            menuItem(
                              'Согласие получение сообщений рекламного и информационного характера',
                              url: AppConfig().mailingUrl,
                            ),
                            const Divider(color: dividerColor, height: 0),
                            /*
                             * ТРЕБОВАНИЕ ЛИЦЕНЗИИ КАРТ (задача 135,
                             * 28.12.2026).
                             *
                             * Поддержка Яндекса ответила дословно: в
                             * разделе «О программе» или подобном должна
                             * стоять гиперссылка на условия, и текст
                             * ссылки должен быть именно такой, слово в
                             * слово. Это не наша формулировка, менять её
                             * нельзя.
                             */
                            menuItem(
                              'Условия использования сервиса Яндекс Карты',
                              url: 'https://yandex.ru/legal/maps_termsofuse',
                            ),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
