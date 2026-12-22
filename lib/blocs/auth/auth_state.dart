/// Состояния аутентификации.
/// Определяют различные состояния, в которых может находиться процесс аутентификации.
abstract class AuthState {}

/// Начальное состояние аутентификации.
/// Используется при инициализации Bloc.
class AuthInitial extends AuthState {}

/// Состояние загрузки.
/// Показывает, что выполняется асинхронная операция аутентификации.
class AuthLoading extends AuthState {}

/// Состояние успешной аутентификации.
/// Содержит токен доступа пользователя.
class AuthAuthenticated extends AuthState {
  final String token;

  AuthAuthenticated({required this.token});
}

/// Состояние ошибки аутентификации.
/// Содержит сообщение об ошибке.
class AuthError extends AuthState {
  final String message;

  AuthError({required this.message});
}

/// Состояние успешной регистрации.
/// Показывает, что регистрация прошла успешно, но требуется верификация.
class AuthRegistered extends AuthState {
  final String email;

  AuthRegistered({required this.email});
}

/// Состояние успешной верификации email.
/// Показывает, что email был успешно верифицирован.
class AuthEmailVerified extends AuthState {}

/// Состояние успешной отправки кода.
/// Показывает, что код подтверждения был отправлен на email.
class AuthCodeSent extends AuthState {}

/// Состояние успешного сброса пароля.
/// Показывает, что пароль был успешно изменен.
class AuthPasswordReset extends AuthState {}

/// Состояние выхода из системы.
/// Показывает, что пользователь вышел из аккаунта.
class AuthLoggedOut extends AuthState {}

/// Состояние истечения токена.
/// Показывает, что токен истёк и refresh не удался — нужна повторная авторизация.
class AuthTokenExpired extends AuthState {}

/// Состояние неверифицированного email.
/// Показывает, что пользователь вошел с правильными данными, но email не верифицирован.
/// Требуется перенаправление на экран верификации.
class AuthEmailNotVerified extends AuthState {
  final String email;

  /// До какого времени действует код, который уже лежит у человека в почте
  /// (22.12.2026). Пусто, если живого кода нет.
  final DateTime? kodDo;

  AuthEmailNotVerified({required this.email, this.kodDo});
}

/// Нужны согласия перед созданием аккаунта (задача 127, 18.12.2026).
///
/// Человек вошёл через соцсеть, у нас его нет, и аккаунт НЕ создан: решение
/// Анны от 18.12.2026, незачем забивать базу теми, кто не согласился.
/// Приложение показывает окно с галочками и повторяет вход, прислав талон.
class AuthConsentsRequired extends AuthState {
  final String provider;
  final String talon;

  /// Чего именно не хватает: `personal_data`, `terms`.
  final List<String> net;

  AuthConsentsRequired({
    required this.provider,
    required this.talon,
    this.net = const [],
  });
}
