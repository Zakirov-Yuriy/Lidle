import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lidle/constants.dart';
import 'package:lidle/widgets/components/custom_error_snackbar.dart';
import 'package:lidle/widgets/components/header.dart';
import 'package:lidle/blocs/auth/auth_bloc.dart';
import 'package:lidle/blocs/auth/auth_state.dart';
import 'package:lidle/blocs/auth/auth_event.dart';
import 'package:lidle/services/auth_service.dart';
import 'sign_in_screen.dart';
import '../home_page.dart';

// ============================================================
// "Экран верификации email при регистрации"
// ============================================================
class RegisterVerifyScreen extends StatefulWidget {
  static const routeName = '/register-verify';

  final String? email;

  const RegisterVerifyScreen({super.key, this.email});

  @override
  State<RegisterVerifyScreen> createState() => _RegisterVerifyScreenState();
}

// ============================================================
// "Состояние экрана верификации с таймерами"
// ============================================================
class _RegisterVerifyScreenState extends State<RegisterVerifyScreen> {
  final _formKey = GlobalKey<FormState>();

  final _codeCtrl = TextEditingController();

  late String _email = '';

  static const _cooldown = Duration(seconds: 40);

  Timer? _resendTimer;

  Duration _resendLeft = Duration.zero;

  bool _canResendCode = false;

  /// Разобрались ли уже с почтой и кодом: делаем это один раз.
  bool _nachali = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    if (_nachali) return;

    _nachali = true;

    final args =
        ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;

    // Получаем email из конструктора или из параметров маршрута.
    if (widget.email != null && widget.email!.isNotEmpty) {
      _email = widget.email!;
    } else {
      _email = args?['email'] ?? '';
    }

    /*
     * НЕ ЗАТИРАЕМ ЖИВОЙ КОД (22.12.2026, просьба Александра).
     *
     * Экран отправлял новый код КАЖДЫЙ раз при открытии. Человек
     * зарегистрировался, у него что-то оборвалось, он заходит снова, и
     * письмо, которое уже лежит у него в ящике, в этот момент становится
     * недействительным: код затёрт новым. Он вводит код из первого письма и
     * получает отказ, хотя всё сделал правильно.
     *
     * Теперь сервер при входе говорит, действует ли ещё прежний код
     * (`kod_do`). Действует, значит ничего не шлём, а пишем человеку, что
     * письмо уже отправлено и сколько код ещё годен. Не действует, шлём, как
     * и раньше.
     *
     * Разбор переехал из `initState` сюда: параметры маршрута читаются через
     * наследуемые виджеты, а в `initState` они ещё недоступны.
     */
    final srok = DateTime.tryParse(args?['kod_do']?.toString() ?? '');

    if (srok != null && srok.isAfter(DateTime.now())) {
      _kodDo = srok;
      _zapustitSrokKoda();

      return;
    }

    // Отправляем код автоматически при открытии экрана
    if (_email.isNotEmpty) {
      Future.delayed(const Duration(milliseconds: 500), () {
        if (mounted) {
          context.read<AuthBloc>().add(SendCodeEvent(email: _email));
        }
      });
    }
  }

  /// До какого времени действует код, уже лежащий у человека в почте.
  DateTime? _kodDo;

  /// Сколько ему осталось: пересчитываем раз в секунду.
  Duration _kodOstalos = Duration.zero;
  Timer? _chasyKoda;

  void _zapustitSrokKoda() {
    void poschitat() {
      final srok = _kodDo;

      if (srok == null) return;

      final ostalos = srok.difference(DateTime.now());

      if (!mounted) return;

      setState(() {
        _kodOstalos = ostalos.isNegative ? Duration.zero : ostalos;
      });

      if (ostalos.isNegative) {
        _chasyKoda?.cancel();
        setState(() => _kodDo = null);
      }
    }

    poschitat();

    _chasyKoda?.cancel();
    _chasyKoda = Timer.periodic(const Duration(seconds: 1), (_) => poschitat());
  }

  @override
  void dispose() {
    _codeCtrl.dispose();
    _resendTimer?.cancel();
    _chasyKoda?.cancel();
    super.dispose();
  }

  // ============================================================
  // "Отправка кода повторно"
  // ============================================================
  void _resendCode() {
    if (_email.isEmpty) {
      SnackBarHelper.showWarning(context, 'Email не найден');
      return;
    }

    context.read<AuthBloc>().add(SendCodeEvent(email: _email));
    _startResendTimer();
  }

  // ============================================================
  // "Запуск таймера для блокировки повторной отправки"
  // ============================================================
  void _startResendTimer() {
    _resendTimer?.cancel();
    setState(() {
      _resendLeft = _cooldown;
      _canResendCode = false;
    });
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      if (_resendLeft.inSeconds <= 1) {
        t.cancel();
        setState(() {
          _resendLeft = Duration.zero;
          _canResendCode = true;
        });
      } else {
        setState(() => _resendLeft -= const Duration(seconds: 1));
      }
    });
  }

  // ============================================================
  // "Верификация введенного кода"
  // ============================================================
  void _verify() {
    final code = _codeCtrl.text.trim();
    if (code.isEmpty) {
      SnackBarHelper.showWarning(context, 'Введите код');
      return;
    }

    if (_email.isEmpty) {
      SnackBarHelper.showWarning(context, 'Email не найден');
      return;
    }

    context.read<AuthBloc>().add(VerifyEmailEvent(email: _email, code: code));
  }

  // ============================================================
  // "Исправление адреса почты" (16.09.2026)
  // ============================================================
  //
  // Раньше ссылка просто закрывала экран, и человек оказывался на входе, где
  // сделать ничего не мог: войти нельзя, пока почта не подтверждена, а письмо
  // ушло на адрес с опечаткой. Приходилось регистрироваться заново, и в базе
  // оставался мёртвый аккаунт.
  //
  // Теперь адрес меняется у ТОГО ЖЕ аккаунта, без второй регистрации. Пароль
  // спрашиваем как доказательство, что аккаунт свой: иначе любой, знающий
  // чужой неподтверждённый адрес, увёл бы регистрацию на свою почту.
  Future<void> _openChangeEmail() async {
    // Поля ввода живут ВНУТРИ окна и там же убираются (16.09.2026).
    //
    // Так было: я заводил их здесь и убирал сразу после закрытия окна. Но
    // окно закрывается с анимацией, и пока она идёт, поля ещё нарисованы и
    // обращаются к уже убранному хранилищу текста. Приложение вставало и
    // вылетало ровно в момент успеха, хотя почта на сервере уже менялась.
    final changed = await showDialog<String>(
      context: context,
      builder: (dialogContext) => _ChangeEmailDialog(currentEmail: _email),
    );

    if (changed == null || !mounted) return;

    setState(() => _email = changed);

    _startResendTimer();

    SnackBarHelper.showSuccess(context, 'Код отправлен на $changed');
  }

  // ============================================================
  // "Форматирование времени для отображения"
  // ============================================================
  String _fmt(Duration d) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '00:${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}';
  }

  /// Сколько осталось живому коду, человеческими словами: «12 минут», «40 с».
  String _skolkoOstalos() {
    final minuty = _kodOstalos.inMinutes;

    if (minuty >= 1) {
      final hvost = minuty % 10;
      final desyatki = minuty % 100;

      if (desyatki >= 11 && desyatki <= 14) return '$minuty минут';
      if (hvost == 1) return '$minuty минуту';
      if (hvost >= 2 && hvost <= 4) return '$minuty минуты';

      return '$minuty минут';
    }

    return '${_kodOstalos.inSeconds} с';
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<AuthBloc, AuthState>(
      listener: (context, state) {
        if (state is AuthCodeSent) {
          _startResendTimer();
          SnackBarHelper.showSuccess(context, 'Код отправлен');
        } else if (state is AuthAuthenticated) {
          // 🎉 Пользователь автоматически авторизован после верификации
          // Отправляем на главный экран (home page)
          Navigator.of(context).pushNamedAndRemoveUntil(
            HomePage.routeName,
            (route) => route.settings.name == '/' || route.isFirst,
          );
        } else if (state is AuthEmailVerified) {
          // Fallback если верификация прошла без автоматического логина
          Navigator.of(context).pushNamedAndRemoveUntil(
            SignInScreen.routeName,
            (route) => route.settings.name == '/' || route.isFirst,
          );
        } else if (state is AuthError) {
          // Активируем кнопку "Отправить код повторно" при ошибке
          setState(() => _canResendCode = true);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: CustomErrorSnackBar(
                message: state.message,
                onClose: () =>
                    ScaffoldMessenger.of(context).hideCurrentSnackBar(),
              ),
              backgroundColor: primaryBackground,
            ),
          );
        }
      },
      builder: (context, state) {
        return Scaffold(
          resizeToAvoidBottomInset: true,
          backgroundColor: primaryBackground,
          body: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 25),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Header(),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        InkWell(
                          onTap: () => Navigator.maybePop(context),
                          borderRadius: BorderRadius.circular(24),
                          child: const Row(
                            children: [
                              Icon(
                                Icons.chevron_left,
                                color: Color.fromARGB(255, 248, 248, 248),
                              ),
                              SizedBox(width: 0),
                              Text(
                                'Подтверждение пароля',
                                style: TextStyle(
                                  color: Color.fromARGB(255, 249, 249, 250),
                                  fontSize: 20,
                                ),
                              ),
                            ],
                          ),
                        ),
                        TextButton(
                          onPressed: () => Navigator.maybePop(context),
                          child: const Text(
                            'Отмена',
                            style: TextStyle(
                              fontSize: 16,
                              color: Color(0xFF60A5FA),
                              fontWeight: FontWeight.w400,
                            ),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 10),
                    const Text(
                      'Введите код из письма',
                      style: TextStyle(
                        color: textSecondary,
                        fontSize: 15,
                        height: 1.3,
                      ),
                    ),

                    // АДРЕС НА ЭКРАНЕ (16.09.2026).
                    //
                    // Раньше человек видел только «код отправлен» и не знал,
                    // КУДА. Опечатку в собственном адресе увидеть было негде,
                    // и выглядело это как «письма не приходят». Ровно так
                    // 15.09.2026 потерялся аккаунт с адресом, где в mail.ru
                    // затесалась лишняя буква: человек ждал письмо, которое
                    // ушло в никуда, и завёл второй аккаунт.
                    if (_email.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Отправили на $_email',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      // Письмо уже лежит в ящике, и код в нём ещё работает
                      // (22.12.2026). Пишем об этом, чтобы человек не
                      // заказывал новый код и не затирал тот, что у него есть.
                      if (_kodDo != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          'Письмо уже отправлено, код из него действует ещё '
                          '${_skolkoOstalos()}. Если писем несколько, берите '
                          'код из последнего.',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 13,
                            height: 1.35,
                          ),
                        ),
                      ],
                      const SizedBox(height: 2),
                      GestureDetector(
                        onTap: _openChangeEmail,
                        behavior: HitTestBehavior.opaque,
                        child: const Padding(
                          padding: EdgeInsets.symmetric(vertical: 6),
                          child: Text(
                            'Адрес с ошибкой? Исправить',
                            style: TextStyle(
                              color: activeIconColor,
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                    ],

                    const SizedBox(height: 9),

                    _CodeField(
                      controller: _codeCtrl,
                      canSend: _canResendCode && _resendLeft == Duration.zero,
                      onSend: _resendCode,
                    ),

                    _CooldownText(
                      visible: _resendLeft > Duration.zero,
                      text: _fmt(_resendLeft),
                    ),

                    SizedBox(
                      width: double.infinity,
                      height: 53,
                      child: ElevatedButton(
                        onPressed: _verify,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: activeIconColor,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(5),
                          ),
                        ),
                        child: const Text(
                          'Подтвердить',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 17),

                    // Про смс здесь не пишем (16.09.2026): код приходит
                    // только письмом, и обещание смс заставляло человека ждать
                    // сообщения, которого не будет.
                    const Text(
                      'Письмо может идти до минуты. Если его нет, проверьте '
                      'папку «Спам».',
                      style: TextStyle(color: textSecondary, fontSize: 14, height: 1.35),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

// ============================================================
// "Поле ввода кода верификации с кнопкой отправки повторно"
// ============================================================
class _CodeField extends StatelessWidget {
  final TextEditingController controller;

  final bool canSend;

  final VoidCallback onSend;

  const _CodeField({
    required this.controller,
    required this.canSend,
    required this.onSend,
  });

  @override
  Widget build(BuildContext context) {
    final suffix = Padding(
      padding: const EdgeInsets.only(right: 8),
      child: TextButton(
        onPressed: canSend ? onSend : null,
        style: TextButton.styleFrom(
          minimumSize: const Size(0, 0),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 0),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          foregroundColor: canSend ? activeIconColor : Colors.white38,
        ),
        child: const Text(
          'Отправить код повторно',
          style: TextStyle(fontSize: 11),
        ),
      ),
    );

    return TextField(
      controller: controller,
      keyboardType: TextInputType.number,
      style: const TextStyle(color: Colors.white),
      decoration: InputDecoration(
        hintText: 'Код с письма или смс',
        hintStyle: const TextStyle(color: textMuted),
        filled: true,
        fillColor: secondaryBackground,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 11,
          // vertical: 18,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(5),
          borderSide: BorderSide.none,
        ),
        suffixIcon: suffix,
        suffixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
      ),
    );
  }
}

// ============================================================
// "Текст отображения времени до повторной отправки"
// ============================================================
class _CooldownText extends StatelessWidget {
  final bool visible;

  final String text;

  const _CooldownText({required this.visible, required this.text});

  @override
  Widget build(BuildContext context) {
    if (!visible) return const SizedBox(height: 20);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: RichText(
        text: TextSpan(
          style: const TextStyle(fontSize: 14, color: textSecondary),
          children: [
            const TextSpan(text: 'Осталось: '),
            TextSpan(
              text: text,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================
// "Диалог исправления адреса почты" (16.09.2026)
// ============================================================
//
// Два поля: новый адрес и пароль от аккаунта. Пароль нужен как доказательство,
// что аккаунт свой; человек набирал его на предыдущем экране пару минут назад.
//
// Возвращает новый адрес, если сервер его принял, и null, если человек
// передумал.
class _ChangeEmailDialog extends StatefulWidget {
  const _ChangeEmailDialog({required this.currentEmail});

  final String currentEmail;

  @override
  State<_ChangeEmailDialog> createState() => _ChangeEmailDialogState();
}

class _ChangeEmailDialogState extends State<_ChangeEmailDialog> {
  /// Поля ввода принадлежат ОКНУ и убираются вместе с ним.
  ///
  /// Держать их снаружи и убирать сразу после закрытия нельзя: окно закрывается
  /// с анимацией, и всё это время поля ещё нарисованы. Обращение к убранному
  /// хранилищу текста роняло приложение в момент успеха (16.09.2026).
  late final TextEditingController _emailCtrl =
      TextEditingController(text: widget.currentEmail);

  final TextEditingController _passwordCtrl = TextEditingController();

  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final newEmail = _emailCtrl.text.trim();
    final password = _passwordCtrl.text;

    if (!newEmail.contains('@') || !newEmail.contains('.') || newEmail.length < 6) {
      setState(() => _error = 'Проверьте адрес почты');

      return;
    }

    if (newEmail.toLowerCase() == widget.currentEmail.toLowerCase()) {
      setState(() => _error = 'Это тот же самый адрес');

      return;
    }

    if (password.isEmpty) {
      setState(() => _error = 'Введите пароль от аккаунта');

      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      final response = await AuthService.changePendingEmail(
        email: widget.currentEmail,
        password: password,
        newEmail: newEmail,
      );

      if (!mounted) return;

      if (response['success'] == true) {
        Navigator.of(context).pop(newEmail);

        return;
      }

      setState(() {
        _busy = false;
        _error = '${response['message'] ?? 'Не получилось изменить адрес'}';
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _busy = false;
        _error = 'Не получилось связаться с сервером';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: formBackground,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      title: const Text(
        'Исправить адрес',
        style: TextStyle(color: Colors.white, fontSize: 18),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Укажите правильный адрес. Код придёт на него, а прежний перестанет '
            'действовать. Новый аккаунт при этом не заводится.',
            style: TextStyle(color: textSecondary, fontSize: 13, height: 1.35),
          ),
          const SizedBox(height: 14),
          _field(_emailCtrl, 'Новый адрес почты', TextInputType.emailAddress),
          const SizedBox(height: 10),
          _field(_passwordCtrl, 'Пароль от аккаунта', TextInputType.text,
              obscure: true),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(
              _error!,
              style: const TextStyle(color: Color(0xFFE0A63C), fontSize: 13),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Отмена', style: TextStyle(color: textMuted)),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: activeIconColor,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          onPressed: _busy ? null : _submit,
          child: const Text(
            'Сохранить и выслать код',
            style: TextStyle(color: Colors.white),
          ),
        ),
      ],
    );
  }

  Widget _field(
    TextEditingController controller,
    String hint,
    TextInputType keyboard, {
    bool obscure = false,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: secondaryBackground,
        borderRadius: BorderRadius.circular(8),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: TextField(
        controller: controller,
        keyboardType: keyboard,
        obscureText: obscure,
        style: const TextStyle(color: Colors.white, fontSize: 15),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: const TextStyle(color: textMuted, fontSize: 14),
          border: InputBorder.none,
        ),
      ),
    );
  }
}
