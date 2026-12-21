// ============================================================
// "Виджет: Экран удаления аккаунта"
// ============================================================

import 'package:flutter/material.dart';
import 'package:lidle/constants.dart';
import 'package:lidle/widgets/components/header.dart';
import 'package:lidle/services/user_service.dart';
import 'package:lidle/services/bezopasnost_service.dart';
import 'package:lidle/services/token_service.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lidle/blocs/auth/auth_bloc.dart';
import 'package:lidle/blocs/auth/auth_event.dart';
import 'package:lidle/blocs/profile/profile_bloc.dart';
import 'package:lidle/blocs/profile/profile_event.dart';

class DeleteAccountScreen extends StatefulWidget {
  static const routeName = '/delete_account';

  const DeleteAccountScreen({super.key});

  @override
  State<DeleteAccountScreen> createState() => _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends State<DeleteAccountScreen> {
  static const bgColor = Color(0xFF243241);
  static const accentColor = Color(0xFF00B7FF);
  static const textSecondary = Colors.white70;

  late TextEditingController _passwordController;
  late TextEditingController _kodController;
  bool _isLoading = false;

  /// Подтверждаем паролем или кодом с почты (21.12.2026).
  ///
  /// У вошедшего через соцсеть своего пароля нет: сервер записал за него
  /// случайную строку. Такой человек не мог удалить аккаунт вовсе, экран
  /// просил пароль, которого не существует. Теперь ему уходит код на почту.
  bool _poParolyu = true;
  bool _kodOtpravlen = false;

  @override
  void initState() {
    super.initState();
    _passwordController = TextEditingController();
    _kodController = TextEditingController();
    _uznatSposob();
  }

  Future<void> _uznatSposob() async {
    try {
      final svedeniya = await BezopasnostService.svedeniya();

      if (!mounted || svedeniya == null) return;

      setState(() => _poParolyu = svedeniya.estParol);
    } catch (_) {
      // Не узнали, остаёмся на пароле: так было всегда.
    }
  }

  Future<void> _vyslatKod() async {
    setState(() => _isLoading = true);

    try {
      final otvet = await BezopasnostService.kodNaUdalenie();

      if (!mounted) return;

      final poluchilos = otvet['success'] == true;

      setState(() => _kodOtpravlen = poluchilos);

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            otvet['message']?.toString() ??
                (poluchilos ? 'Код отправлен на вашу почту.' : 'Не получилось отправить код.'),
          ),
          backgroundColor: poluchilos ? Colors.green : Colors.red,
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Не получилось отправить код. Попробуйте ещё раз.'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  void dispose() {
    _passwordController.dispose();
    _kodController.dispose();
    super.dispose();
  }

  Future<void> _deleteAccount() async {
    final password = _passwordController.text.trim();
    final kod = _kodController.text.trim();

    if (_poParolyu && (password.isEmpty || password.length < 8)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Введите пароль (не менее 8 символов) для подтверждения',
          ),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    if (!_poParolyu && kod.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Введите код из письма'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    setState(() {
      _isLoading = true;
    });

    try {
      final token = TokenService.currentToken;
      if (token == null) {
        throw Exception('Токен не найден');
      }

      // Выполняем удаление через UserService — включает удаление на сервере и очистку локальных данных
      await UserService.deleteAccount(
        token: token,
        password: _poParolyu ? password : '',
        code: _poParolyu ? '' : kod,
      );

      if (mounted) {
        // Обновляем глобальное состояние: пометим, что пользователь вышел
        try {
          context.read<AuthBloc>().add(LogoutEvent());
        } catch (_) {}
        try {
          context.read<ProfileBloc>().add(LogoutProfileEvent());
        } catch (_) {}

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Аккаунт успешно удален'),
            backgroundColor: Colors.green,
          ),
        );

        // Перенаправляем на экран входа
        await Future.delayed(const Duration(seconds: 1));
        if (mounted) {
          Navigator.of(
            context,
          ).pushNamedAndRemoveUntil('/sign_in', (route) => false);
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Ошибка удаления аккаунта: ${e.toString()}'),
            backgroundColor: Colors.red,
          ),
        );
      }
      setState(() {
        _isLoading = false;
      });
    }
  }

  // static const bgColor = Color(0xFF243241);
  // static const cardColor = Color(0xFF1F2C3A);
  // static const accentColor = Color(0xFF00B7FF);
  // static const textSecondary = Colors.white70;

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
                          'Удаление аккаунта',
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

            const SizedBox(height: 24),

            // ───── Description ─────
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 25),
              child: Text(
                'Вы перешли на страницу удаления вашего аккаунта в LIDLE. '
                'Дальнейшие действия удалят ваш аккаунт навсегда.',
                style: TextStyle(
                  color: textSecondary,
                  fontSize: 16,
                  height: 1.5,
                ),
              ),
            ),

            const SizedBox(height: 13),
            const Divider(color: Colors.white24),

            const SizedBox(height: 13),

            // ───── Instruction ─────
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 25),
              child: Text(
                _poParolyu
                    ? 'Введите пароль для подтверждения удаления аккаунта'
                    : 'У вас нет своего пароля, вход через соцсеть. Вышлем код '
                        'на вашу почту, им и подтвердим удаление.',
                style: const TextStyle(color: Colors.white, fontSize: 16),
              ),
            ),

            const SizedBox(height: 16),

            // ───── Password Input ─────
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 25),
              child: Container(
                height: 48,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: formBackground,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: TextField(
                  controller: _poParolyu ? _passwordController : _kodController,
                  enabled: !_isLoading,
                  obscureText: _poParolyu,
                  keyboardType:
                      _poParolyu ? TextInputType.text : TextInputType.number,
                  style: const TextStyle(color: Colors.white),
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    hintText: _poParolyu ? 'Пароль' : 'Код из письма',
                    hintStyle: const TextStyle(color: Colors.white54),
                  ),
                ),
              ),
            ),

            const SizedBox(height: 14),

            // Кнопка высылки кода: только когда своего пароля нет.
            if (!_poParolyu)
              Padding(
                padding: const EdgeInsets.fromLTRB(25, 0, 25, 14),
                child: SizedBox(
                  width: double.infinity,
                  height: 47,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: accentColor,
                      side: const BorderSide(color: accentColor),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(5),
                      ),
                    ),
                    onPressed: _isLoading ? null : _vyslatKod,
                    child: Text(
                      _kodOtpravlen ? 'Выслать код ещё раз' : 'Выслать код на почту',
                    ),
                  ),
                ),
              ),

            // ───── Confirm button ─────
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 25),
              child: SizedBox(
                width: double.infinity,
                height: 47,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: accentColor,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(5),
                    ),
                  ),
                  onPressed: _isLoading ? null : _deleteAccount,
                  child: _isLoading
                      ? const SizedBox(
                          height: 24,
                          width: 24,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              Colors.white,
                            ),
                          ),
                        )
                      : const Text(
                          'Подтвердить',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                ),
              ),
            ),

            const Spacer(),
          ],
        ),
      ),
    );
  }
}
