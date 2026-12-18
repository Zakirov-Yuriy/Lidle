/// События для аутентификации.
/// Определяют различные действия, которые может выполнить пользователь
/// в контексте аутентификации.
abstract class AuthEvent {
  const AuthEvent();
}

/// Событие входа в систему.
/// Содержит email и пароль пользователя.
class LoginEvent extends AuthEvent {
  final String email;
  final String password;
  final bool remember;

  LoginEvent({
    required this.email,
    required this.password,
    this.remember = true,
  });
}

/// Событие входа/регистрации через соцсеть (VK, Одноклассники).
/// Содержит provider и authorization code, полученный от провайдера.
class SocialLoginEvent extends AuthEvent {
  final String provider; // 'vk' | 'ok' | 'mail_ru'
  final String code;
  final String? codeVerifier; // PKCE (VK ID)
  final String? deviceId; // VK ID
  final String? redirectUri;

  /// Согласия человека (задача 127, 18.12.2026). Пусто означает, что их ещё
  /// не спрашивали: сервер сам скажет, нужны ли они.
  final Map<String, bool>? soglasiya;

  /// Талон второго захода: человек вернулся из соцсети, оказался новым и
  /// только что отметил галочки. Кода провайдера в этом заходе нет, он
  /// одноразовый и уже потрачен.
  final String? talonSoglasiy;

  SocialLoginEvent({
    required this.provider,
    required this.code,
    this.codeVerifier,
    this.deviceId,
    this.redirectUri,
    this.soglasiya,
    this.talonSoglasiy,
  });
}

/// Вход через Яндекс (задача 63, 10.12.2026).
///
/// В отличие от соцвхода, сюда приезжает не authorization code, а наш
/// одноразовый талон: весь обмен с Яндексом делает бэкенд, приложение
/// получает готовый талон ссылкой возврата.
class YandexLoginEvent extends AuthEvent {
  final String ticket;

  YandexLoginEvent({required this.ticket});
}

/// Событие регистрации нового пользователя.
/// Содержит все необходимые данные для создания аккаунта.
class RegisterEvent extends AuthEvent {
  final String name;
  final String lastName;
  final String email;
  final String phone;
  final String password;
  final String passwordConfirmation;

  /// Галочки согласий (задача 127, 18.12.2026). До этой задачи они жили
  /// только на экране и на сервер не уходили вовсе.
  final Map<String, bool>? soglasiya;

  RegisterEvent({
    required this.name,
    required this.lastName,
    required this.email,
    required this.phone,
    required this.password,
    required this.passwordConfirmation,
    this.soglasiya,
  });
}

/// Событие верификации email.
/// Содержит email и код подтверждения.
class VerifyEmailEvent extends AuthEvent {
  final String email;
  final String code;

  VerifyEmailEvent({required this.email, required this.code});
}

/// Событие отправки кода подтверждения.
/// Содержит email для отправки кода.
class SendCodeEvent extends AuthEvent {
  final String email;

  SendCodeEvent({required this.email});
}

/// Событие сброса пароля.
/// Содержит данные для восстановления пароля.
class ResetPasswordEvent extends AuthEvent {
  final String email;
  final String password;
  final String passwordConfirmation;
  final String token;

  ResetPasswordEvent({
    required this.email,
    required this.password,
    required this.passwordConfirmation,
    required this.token,
  });
}

/// Событие выхода из системы.
class LogoutEvent extends AuthEvent {
  const LogoutEvent();
}

/// Событие проверки статуса аутентификации.
/// Используется для проверки, авторизован ли пользователь при запуске приложения.
class CheckAuthStatusEvent extends AuthEvent {
  const CheckAuthStatusEvent();
}

/// Событие истечения токена.
/// Вызывается когда refresh токена не удался — пользователь должен войти заново.
class TokenExpiredEvent extends AuthEvent {
  const TokenExpiredEvent();
}

/// Событие успешного обновления токена.
/// Вызывается когда токен был успешно обновлён в фоне.
class TokenRefreshedEvent extends AuthEvent {
  final String newToken;
  const TokenRefreshedEvent({required this.newToken});
}
