import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lidle/constants.dart';
import 'package:lidle/blocs/auth/auth_bloc.dart';
import 'package:lidle/blocs/auth/auth_event.dart';
import 'package:lidle/widgets/components/custom_error_snackbar.dart';
import 'package:lidle/core/config/social_auth_config.dart';
import 'package:lidle/blocs/auth/auth_state.dart';
import 'package:lidle/pages/auth/vkid_auth_service.dart';
import 'package:lidle/pages/auth/widgets/okno_soglasiy.dart';
import 'package:lidle/pages/auth/yandex_login_webview.dart';

/// Общий блок быстрого входа/регистрации через соцсети.
///
/// Используется и на экране входа (`sign_in_screen.dart`), и на экране
/// регистрации (`register_screen.dart`). Флоу один и тот же: ВК/ОК открывают
/// WebView авторизации, получают authorization code и отдают его в AuthBloc
/// (SocialLoginEvent) — на бэке find-or-create, поэтому один и тот же блок
/// закрывает и вход, и регистрацию. Mail.ru и QR пока показывают уведомление,
/// Google — диалог о запрете иностранных сервисов в РФ.
class SocialAuthBlock extends StatefulWidget {
  /// Подпись в разделителе («Или продолжить через» / «Или зарегистрируйтесь
  /// через»).
  final String label;

  /*
   * СОГЛАСИЯ (задача 127, 18.12.2026).
   *
   * На экране регистрации галочки уже стоят на самом экране, и до них
   * соцкнопки не работают: Александр просил подсветить блок, а не уводить
   * человека к ВК. Поэтому экран даёт сюда две свои функции.
   *
   * На экране входа галочек нет и быть не должно: большинство входящих уже
   * соглашались. Там обе функции пустые, и согласия спрашиваются окном,
   * только если сервер ответил, что человек новый.
   */

  /// Проверить галочки экрана и подсветить, чего не хватает. Возвращает
  /// true, если можно идти в соцсеть.
  final bool Function()? proverit;

  /// Текущие галочки экрана, чтобы отправить их вместе с входом.
  final Map<String, bool> Function()? soglasiya;

  const SocialAuthBlock({
    super.key,
    this.label = 'Или продолжить через',
    this.proverit,
    this.soglasiya,
  });

  @override
  State<SocialAuthBlock> createState() => _SocialAuthBlockState();
}

class _SocialAuthBlockState extends State<SocialAuthBlock> {
  @override
  Widget build(BuildContext context) {
    /*
     * ОКНО СОГЛАСИЙ ПОСЛЕ ВОЗВРАТА ИЗ СОЦСЕТИ (задача 127, 18.12.2026).
     *
     * Слушаем здесь, а не на экранах: блок один на вход и регистрацию, и
     * второй заход с талоном тоже уходит отсюда.
     */
    return BlocListener<AuthBloc, AuthState>(
      listenWhen: (_, novoe) => novoe is AuthConsentsRequired,
      listener: (context, state) => _sprositSoglasiya(state as AuthConsentsRequired),
      child: _soderzhimoe(context),
    );
  }

  Widget _soderzhimoe(BuildContext context) {
    return Column(
      children: [
        // Разделитель с подписью по центру.
        Row(
          children: [
            const Expanded(child: Divider(color: textMuted, thickness: 0.5)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                widget.label,
                style: const TextStyle(color: textMuted, fontSize: 14),
              ),
            ),
            const Expanded(child: Divider(color: textMuted, thickness: 0.5)),
          ],
        ),
        const SizedBox(height: 10),
        /*
         * Ряд иконок. ВК/ОК ведут в соцвход, Mail/QR заглушка,
         * Google уведомление о запрете иностранных сервисов, Яндекс
         * открывает наш вход (задача 63, 10.12.2026).
         *
         * ВСЕГДА ОДНА СТРОКА (задача 127, 18.12.2026).
         *
         * Было `Wrap`: на узком телефоне шесть кружков по 52 не влезали, и
         * два последних, Google и Яндекс, уезжали на вторую строку. Ряд
         * выглядел обрубленным, а экран становился ещё длиннее, хотя его
         * как раз просили укоротить.
         *
         * Теперь считаем доступную ширину и ужимаем сам кружок. Ниже 36 не
         * опускаемся: мельче значок перестаёт быть узнаваемым и в него
         * трудно попасть пальцем. Если и 36 не влезает, а это телефоны уже
         * экзотические, ряд можно прокрутить вбок.
         */
        LayoutBuilder(
          builder: (context, ogranicheniya) {
            const kolichestvo = 6;
            const promezhutok = 8.0;

            final dostupno =
                ogranicheniya.maxWidth - promezhutok * (kolichestvo - 1);

            final storona = (dostupno / kolichestvo).clamp(36.0, 48.0);

            // Значок внутри кружка уменьшается вместе с ним, иначе на
            // маленьком кружке он упирается в края.
            final znachok = storona / 2;

            final knopki = <Widget>[
              _socialCircle(
                storona: storona,
                tooltip: 'ВКонтакте',
                onTap: () => _onSocialLogin('vk'),
                child: Image.asset(
                  'assets/socials/vk.png',
                  width: znachok,
                  height: znachok,
                ),
              ),
              _socialCircle(
                storona: storona,
                tooltip: 'Одноклассники',
                onTap: () => _onSocialLogin('ok'),
                child: Image.asset(
                  'assets/socials/ok.png',
                  width: znachok,
                  height: znachok,
                ),
              ),
              _socialCircle(
                storona: storona,
                tooltip: 'Mail.ru',
                onTap: () => _onSocialLogin('mail_ru'),
                child: Image.asset(
                  'assets/socials/email.png',
                  width: znachok,
                  height: znachok,
                ),
              ),
              _socialCircle(
                storona: storona,
                tooltip: 'QR-код',
                onTap: () => _onSocialLogin('qr'),
                child: Icon(
                  Icons.qr_code_2,
                  color: textPrimary,
                  size: znachok + 2,
                ),
              ),
              _socialCircle(
                storona: storona,
                tooltip: 'Google',
                onTap: _onGoogleBlocked,
                child: Text(
                  'G',
                  style: TextStyle(
                    color: const Color(0xFFEA4335),
                    fontSize: znachok,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              // Яндекс: фирменная красная Я, как и остальные значки, без
              // подписи. Цвет взят из фирменного стиля Яндекса.
              _socialCircle(
                storona: storona,
                tooltip: 'Яндекс',
                onTap: _onYandexLogin,
                child: Text(
                  'Я',
                  style: TextStyle(
                    color: const Color(0xFFFC3F1D),
                    fontSize: znachok,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ];

            final ryad = Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: knopki,
            );

            // Совсем узкий экран: даём прокрутить, но не ломаем строку.
            if (storona * kolichestvo + promezhutok * (kolichestvo - 1) >
                ogranicheniya.maxWidth) {
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (var i = 0; i < knopki.length; i++) ...[
                      if (i > 0) const SizedBox(width: promezhutok),
                      knopki[i],
                    ],
                  ],
                ),
              );
            }

            return ryad;
          },
        ),
      ],
    );
  }

  /// Человек вернулся из соцсети, оказался новым: спрашиваем галочки и
  /// повторяем вход с талоном.
  Future<void> _sprositSoglasiya(AuthConsentsRequired state) async {
    final otmecheno = await pokazatSoglasiya(context);

    if (!mounted) return;

    // Закрыл окно: аккаунт не создаётся, и это нормальный отказ, ругаться
    // не на что.
    if (otmecheno == null) return;

    context.read<AuthBloc>().add(
      SocialLoginEvent(
        provider: state.provider,
        // Кода у нас больше нет: он одноразовый и уже потрачен. Сервер
        // узнает человека по талону.
        code: '',
        soglasiya: otmecheno,
        talonSoglasiy: state.talon,
      ),
    );
  }

  /// Можно ли идти в соцсеть. На экране регистрации тут проверяются
  /// галочки экрана, на экране входа проверять нечего.
  bool _mozhno() {
    final proverit = widget.proverit;

    if (proverit == null) return true;

    return proverit();
  }

  /// Вход через Яндекс (задача 63, 10.12.2026).
  ///
  /// Открываем свой экран с нашим же адресом входа, ждём от него
  /// одноразовый талон и отдаём талон в AuthBloc. Никаких ключей Яндекса
  /// приложение не знает: весь обмен делает бэкенд.
  Future<void> _onYandexLogin() async {
    if (!_mozhno()) return;

    final ticket = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => YandexLoginWebView(soglasiya: widget.soglasiya?.call()),
      ),
    );

    if (!mounted) return;

    // Пусто это обычный отказ: человек закрыл экран или нажал у Яндекса
    // «Отказать». Ошибкой это не считаем и ничего не показываем.
    if (ticket == null || ticket.isEmpty) return;

    context.read<AuthBloc>().add(YandexLoginEvent(ticket: ticket));
  }

  /// Круглая кнопка-иконка соцсети (единый стиль для всего ряда).
  ///
  /// Сторона приходит снаружи: её считает ряд по доступной ширине, чтобы
  /// шесть кружков всегда стояли в одну строку.
  Widget _socialCircle({
    required Widget child,
    required VoidCallback onTap,
    required double storona,
    String? tooltip,
  }) {
    final button = GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: storona,
        height: storona,
        decoration: const BoxDecoration(
          color: secondaryBackground,
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: child,
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip, child: button);
  }

  /// Соцвход через ВК/ОК: открываем WebView, получаем code, отдаём в AuthBloc.
  /// После AuthAuthenticated навигация срабатывает на том экране, где висит
  /// BlocConsumer (вход/регистрация). Mail.ru и QR пока в разработке.
  Future<void> _onSocialLogin(String provider) async {
    if (!_mozhno()) return;

    // ВК / ОК / Mail идут в единый VK ID (виджет «3 в 1»). QR пока отдельно.
    if (provider != 'vk' && provider != 'ok' && provider != 'mail_ru') {
      SnackBarHelper.showWarning(
        context,
        'Этот способ входа скоро будет доступен',
      );
      return;
    }

    if (!SocialAuthConfig.isConfigured) {
      SnackBarHelper.showWarning(
        context,
        'Вход через соцсеть ещё настраивается',
      );
      return;
    }

    // Нативный VK ID SDK (one tap / app-to-app). SDK возвращает authorization
    // code + device_id + redirect_uri; обмен на токены делает бэк по PKCE.
    final result = await VkIdAuthService.authorize(provider);

    if (result == null) {
      // Вход не удался. Отмену пользователем не показываем как ошибку, а на
      // реальную ошибку SDK выводим короткое уведомление (без тихого возврата).
      final err = VkIdAuthService.lastError ?? '';
      final cancelled =
          err.contains('AuthCancelledError') || err.contains('отмена');
      if (mounted && !cancelled) {
        SnackBarHelper.showWarning(
          context,
          'Не удалось войти через VK. Попробуйте ещё раз.',
        );
      }
      return;
    }
    if (!mounted) return;

    context.read<AuthBloc>().add(
      SocialLoginEvent(
        provider: provider,
        code: result.code,
        codeVerifier: result.codeVerifier,
        deviceId: result.deviceId,
        // ВАЖНО: redirect от SDK (vk<appid>://...), НЕ https://lidle.ru.
        // Бэк должен обменять код именно с этим redirect_uri.
        redirectUri: result.redirectUri,
        soglasiya: widget.soglasiya?.call(),
      ),
    );
  }

  /// Google: по закону РФ вход/регистрация через иностранные сервисы
  /// запрещены. Как на Авито — показываем уведомление, вход не выполняем.
  void _onGoogleBlocked() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: secondaryBackground,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        title: const Text(
          'Войти через Google в России не получится',
          style: TextStyle(
            color: textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        content: const Text(
          'По закону на LIDLE нельзя входить и регистрироваться с помощью '
          'иностранных сервисов. Используйте другой способ или восстановите '
          'доступ по телефону.',
          style: TextStyle(color: textMuted, fontSize: 15, height: 1.35),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text(
              'Понятно',
              style: TextStyle(color: activeIconColor, fontSize: 16),
            ),
          ),
        ],
      ),
    );
  }
}
