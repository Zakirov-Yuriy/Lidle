// ============================================================
// "Виджет: Экран настроек конфиденциальности"
// ============================================================

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lidle/blocs/connectivity/connectivity_bloc.dart';
import 'package:lidle/blocs/connectivity/connectivity_event.dart';
import 'package:lidle/hive_service.dart';
import 'package:lidle/pages/profile_menu/settings/privacy_settings/blok_bezopasnosti.dart';
import 'package:lidle/widgets/components/header.dart';
import 'package:lidle/pages/profile_menu/settings/privacy_settings/blok_telefonnoy_knigi.dart';

class PrivacySettingsScreen extends StatefulWidget {
  static const routeName = '/privacy_settings';

  const PrivacySettingsScreen({super.key});

  @override
  State<PrivacySettingsScreen> createState() =>
      _PrivacySettingsScreenState();
}

class _PrivacySettingsScreenState extends State<PrivacySettingsScreen> {
  static const bgColor = Color(0xFF243241);
  static const fieldColor = Color(0xFF1F2C3A);
  static const accentColor = Color(0xFF00B7FF);
  static const cardColor = Color(0xFF1F2C3A);

  late String _selectedConnection;

  @override
  void initState() {
    super.initState();
    // Загружаем сохраненное предпочтение из HiveService
    _selectedConnection = HiveService.getSetting('network_preference', defaultValue: 'any') ?? 'any';
  }

  String _getConnectionText(String value) {
    switch (value) {
      case 'wifi':
        return 'Только Wi-Fi';
      case 'mobile':
        return 'Мобильный интернет';
      case 'any':
        return 'Wi-Fi - Мобильный интернет';
      default:
        return 'Выберите';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: bgColor,
      // Прокрутка (21.12.2026): под соединением появился блок безопасности,
      // и на невысоких экранах содержимое перестало помещаться.
      body: SafeArea(
        child: SingleChildScrollView(
          child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ───── Header ─────
            Padding(
              padding: const EdgeInsets.only(bottom: 20, right: 23),
              child: Row(
                children: const [Header()],
              ),
            ),

            // ───── Back row ─────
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
                          color: Colors.white,
                          size: 16,
                        ),
                        const SizedBox(width: 8),
                        const Text(
                          'Конфиденциальность',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text(
                      'Назад',
                      style: TextStyle(
                        color: accentColor,
                        fontSize: 16,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            // ───── Description ─────
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 25),
              child: Text(
                'На этой странице вы можете провести\nнастройки вашего аккаунта',
                style: TextStyle(
                  color: Colors.white54,
                  fontSize: 16,
                  height: 1.4,
                ),
              ),
            ),

            const SizedBox(height: 24),

            // ───── Internet connection label ─────
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 25),
              child: Text(
                'Интернет соединение',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w400,
                ),
              ),
            ),

            const SizedBox(height: 8),

            // ───── Connection selector ─────
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 25),
              child: GestureDetector(
                onTap: _showConnectionDialog,
                child: Container(
                  height: 48,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: fieldColor,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        _getConnectionText(_selectedConnection),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                        ),
                      ),
                      const Icon(
                        Icons.keyboard_arrow_down,
                        color: Colors.white,
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Телефонная книга (просьба Александра 31.12.2026): доступ,
            // отзыв и прямой ответ на вопрос, храним ли мы её у себя.
            const BlokTelefonnoyKnigi(),

            // Безопасность аккаунта (21.12.2026): как заведён, есть ли свой
            // пароль, смена, восстановление и удаление аккаунта.
            const BlokBezopasnosti(),

            const SizedBox(height: 32),
          ],
        ),
        ),
      ),
    );
  }

  void _showConnectionDialog() {
    String selectedConnection = _selectedConnection;

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return Dialog(
              backgroundColor: cardColor,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 16,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        GestureDetector(
                          onTap: () => Navigator.pop(context),
                          child: const Icon(
                            Icons.close,
                            color: Colors.white,
                            size: 24,
                          ),
                        ),
                      ],
                    ),
                    const Center(
                      child: Text(
                        'Интернет соединение',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    _connectionOption(
                      'Wi-Fi',
                      selectedConnection == 'wifi',
                      () => setDialogState(() => selectedConnection = 'wifi'),
                    ),
                    const SizedBox(height: 16),
                    _connectionOption(
                      'Мобильный интернет',
                      selectedConnection == 'mobile',
                      () => setDialogState(() => selectedConnection = 'mobile'),
                    ),
                    const SizedBox(height: 16),
                    _connectionOption(
                      'Wi-Fi - Мобильный интернет',
                      selectedConnection == 'any',
                      () => setDialogState(() => selectedConnection = 'any'),
                    ),
                    const SizedBox(height: 32),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text(
                            'Отмена',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              decoration: TextDecoration.underline,
                            ),
                          ),
                        ),
                        const SizedBox(width: 16),
                        SizedBox(
                          width: 127,
                          height: 35,
                          child: ElevatedButton(
                            onPressed: () {
                              setState(() => _selectedConnection = selectedConnection);
                              
                              // 🔔 Отправляем событие в ConnectivityBloc для обновления статуса
                              context.read<ConnectivityBloc>().add(
                                SetNetworkPreferenceEvent(selectedConnection),
                              );
                              
                              Navigator.pop(context);
                            },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.transparent,
                              shadowColor: Colors.transparent,
                              side: const BorderSide(color: accentColor),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                              padding: EdgeInsets.zero,
                            ),
                            child: const Text(
                              'Готово',
                              style: TextStyle(
                                color: accentColor,
                                fontSize: 16,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _connectionOption(String label, bool isSelected, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(color: Colors.white, fontSize: 16),
          ),
          Container(
            width: 20,
            height: 20,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: Colors.white54,
                width: 1.5,
              ),
            ),
            child: isSelected
                ? Center(
                    child: Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: accentColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                  )
                : null,
          ),
        ],
      ),
    );
  }
}
