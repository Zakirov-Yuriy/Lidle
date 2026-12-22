// ============================================================
// "Bloc: Управление состоянием аутентификации"
// ============================================================

import 'dart:async';
import 'dart:math';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'auth_event.dart';
import 'auth_state.dart';
import '../../services/auth_service.dart';
import '../../services/api_service.dart';
import '../../services/token_service.dart';
import '../../services/user_service.dart';
import '../../core/cache/screen_cache_manager.dart';
import 'package:lidle/pages/profile_menu/settings/privacy_settings/napominanie_parolya.dart';
import 'package:lidle/core/logger.dart';

class AuthBloc extends Bloc<AuthEvent, AuthState> {
  /// Максимальное количество попыток retry при сетевых ошибках на старте приложения
  static const int _maxRetries = 3;
  
  /// Стартовая задержка между retry попытками (экспоненциальный backoff)
  static const Duration _retryInitialDelay = Duration(milliseconds: 1500);
  
  /// Конструктор AuthBloc.
  /// Инициализирует Bloc с начальным состоянием AuthInitial.
  AuthBloc() : super(AuthInitial()) {
    on<LoginEvent>(_onLogin);
    on<SocialLoginEvent>(_onSocialLogin);
    on<YandexLoginEvent>(_onYandexLogin);
    on<RegisterEvent>(_onRegister);
    on<VerifyEmailEvent>(_onVerifyEmail);
    on<SendCodeEvent>(_onSendCode);
    on<ResetPasswordEvent>(_onResetPassword);
    on<LogoutEvent>(_onLogout);
    on<CheckAuthStatusEvent>(_onCheckAuthStatus);
    on<TokenExpiredEvent>(_onTokenExpired);
    on<TokenRefreshedEvent>(_onTokenRefreshed);
  }
  
  /// Проверяет готовность сетевого подключения.
  /// Возвращает true если есть интернет, false если нет.
  Future<bool> _isNetworkReady() async {
    try {
      final connectivity = Connectivity();
      final result = await connectivity.checkConnectivity();
      
      // Проверяем что есть хотя бы одно активное соединение
      final isConnected = result.isNotEmpty && 
          result.contains(ConnectivityResult.mobile) ||
          result.contains(ConnectivityResult.wifi) ||
          result.contains(ConnectivityResult.ethernet);
      
      log.d('🌐 AuthBloc._isNetworkReady: $isConnected (types: $result)');
      return isConnected;
    } catch (e) {
      log.w('⚠️ AuthBloc._isNetworkReady: Ошибка проверки сети: $e');
      // На ошибку считаем что сеть не готова
      return false;
    }
  }
  
  /// Пытается обновить токен с retry логикой при сетевых ошибках.
  /// 
  /// Параметры:
  /// - [token] текущий access_token
  /// - [maxAttempts] максимальное количество попыток (по умолчанию 3)
  /// - [initialDelay] стартовая задержка перед первым retry (экспоненциальный backoff)
  /// 
  /// Возвращает новый токен если успешно, null если все попытки исчерпаны.
  Future<String?> _refreshTokenWithRetry(
    String token, {
    int maxAttempts = _maxRetries,
    Duration initialDelay = _retryInitialDelay,
  }) async {
    for (int attempt = 1; attempt <= maxAttempts; attempt++) {
      try {
        log.d('🔄 AuthBloc._refreshTokenWithRetry: Попытка $attempt/$maxAttempts');
        
        // Проверяем сетевое подключение перед каждой попыткой
        final isNetworkReady = await _isNetworkReady();
        if (!isNetworkReady) {
          log.w('⚠️ AuthBloc: Сеть не готова на попытке $attempt');
          
          // Если это не последняя попытка - ждем перед следующей попыткой
          if (attempt < maxAttempts) {
            final delayMs = (initialDelay.inMilliseconds * 
                pow(2, attempt - 1).toInt()).toInt(); // Экспоненциальный backoff: 1.5s, 3s, 6s
            log.d('⏳ AuthBloc: Ожидание ${delayMs}ms перед следующей попыткой...');
            await Future.delayed(Duration(milliseconds: delayMs));
            continue; // Пробуем снова
          } else {
            // Последняя попытка провалилась из-за сети
            log.e('❌ AuthBloc: Сеть не готова после всех попыток');
            return null;
          }
        }
        
        // Сеть готова - пытаемся обновить токен
        final newToken = await ApiService.refreshToken(token);
        if (newToken != null && newToken.isNotEmpty) {
          log.d('✅ AuthBloc._refreshTokenWithRetry: Успешно на попытке $attempt');
          return newToken;
        }
        
        log.w('⚠️ AuthBloc: refresh_token вернул null на попытке $attempt (возможно истёк)');
        // Если refresh вернул null - это означает что refresh_token истёк
        // или сервер отклонил запрос. Retry не поможет.
        return null;
        
      } on TimeoutException catch (e) {
        log.w('⏱️ AuthBloc._refreshTokenWithRetry: Timeout на попытке $attempt');
        
        if (attempt < maxAttempts) {
          // Timeout может быть временной проблемой - retry
          final delayMs = (initialDelay.inMilliseconds * 
              pow(2, attempt - 1).toInt()).toInt();
          log.d('⏳ AuthBloc: Ожидание ${delayMs}ms перед повтором после timeout...');
          await Future.delayed(Duration(milliseconds: delayMs));
        } else {
          log.e('❌ AuthBloc: Timeout после всех попыток');
          return null;
        }
      } catch (e) {
        log.e('❌ AuthBloc._refreshTokenWithRetry: Ошибка на попытке $attempt: $e');
        
        // Если это явная auth ошибка (401/403) - retry не поможет
        if (e.toString().contains('401') || e.toString().contains('403')) {
          log.e('🔐 AuthBloc: Auth ошибка (401/403) - refresh_token невалиден');
          return null;
        }
        
        // Для других ошибок можно попробовать еще раз
        if (attempt < maxAttempts) {
          final delayMs = (initialDelay.inMilliseconds * 
              pow(2, attempt - 1).toInt()).toInt();
          log.d('⏳ AuthBloc: Ожидание ${delayMs}ms перед повтором...');
          await Future.delayed(Duration(milliseconds: delayMs));
        } else {
          return null;
        }
      }
    }
    
    log.e('❌ AuthBloc._refreshTokenWithRetry: Все попытки исчерпаны');
    return null;
  }

  /// Обработчик события входа в систему.
  /// Выполняет аутентификацию пользователя и сохраняет токен.
  /// Соцвход: обмениваем code через бэк, сохраняем токены как при обычном
  /// логине и эмитим AuthAuthenticated (навигация срабатывает сама).
  Future<void> _onSocialLogin(SocialLoginEvent event, Emitter<AuthState> emit) async {
    emit(AuthLoading());
    try {
      final response = await AuthService.socialLogin(
        provider: event.provider,
        code: event.code,
        codeVerifier: event.codeVerifier,
        deviceId: event.deviceId,
        redirectUri: event.redirectUri,
        soglasiya: event.soglasiya,
        talonSoglasiy: event.talonSoglasiy,
      );

      /*
       * СЕРВЕР ПРОСИТ СОГЛАСИЯ (задача 127, 18.12.2026).
       *
       * Человек новый, аккаунта ещё нет и он НЕ создан. В ответе лежит
       * талон: приложение показывает окно с галочками и повторяет вход,
       * прислав талон вместо кода провайдера.
       */
      if (response['error'] == 'consents_required') {
        final talon = response['consent_ticket']?.toString() ?? '';

        if (talon.isNotEmpty) {
          emit(AuthConsentsRequired(
            provider: event.provider,
            talon: talon,
            net: (response['missing'] as List?)
                    ?.map((e) => e.toString())
                    .toList() ??
                const [],
          ));

          return;
        }
      }

      // Талон протух, пока человек читал условия: вход надо начать заново.
      if (response['error'] == 'consent_ticket_expired') {
        emit(AuthError(
          message: response['message']?.toString() ??
              'Время на подтверждение условий вышло. Войдите ещё раз.',
        ));

        return;
      }

      final token = await _saveAuthResponse(response);
      if (token != null) {
        // ВК не всегда отдаёт почту, и тогда сервер заводит служебный адрес
        // вида vk_123@social.lidle.io (16.09.2026). Признак приходил и раньше,
        // но приложение его не читало, и человек оставался без почты: письма
        // не доходят, объявление не публикуется. Запоминаем, чтобы сразу после
        // входа показать экран с просьбой указать настоящую почту.
        AuthService.needsEmail = response['needs_email'] == true;

        emit(AuthAuthenticated(token: token));
      } else {
        final serverMessage =
            response['message'] as String? ?? 'Не удалось войти через соцсеть';
        emit(AuthError(message: serverMessage));
      }
    } catch (e) {
      String errorMessage = 'Ошибка входа через соцсеть';
      if (e is Exception) {
        final s = e.toString();
        if (s.contains('Exception: ')) {
          errorMessage = s.replaceAll('Exception: ', '');
        }
      }
      emit(AuthError(message: errorMessage));
    }
  }

  /// Вход через Яндекс (задача 63, 10.12.2026).
  ///
  /// Шаг последний: талон уже на руках, меняем его на токены. Дальше всё
  /// как после соцвхода, включая просьбу указать настоящую почту, если
  /// человек скрыл её у Яндекса.
  Future<void> _onYandexLogin(
    YandexLoginEvent event,
    Emitter<AuthState> emit,
  ) async {
    emit(AuthLoading());
    try {
      final response = await AuthService.yandexLogin(ticket: event.ticket);

      final token = await _saveAuthResponse(response);
      if (token != null) {
        AuthService.needsEmail = response['needs_email'] == true;

        emit(AuthAuthenticated(token: token));
      } else {
        final serverMessage =
            response['message'] as String? ?? 'Не удалось войти через Яндекс';
        emit(AuthError(message: serverMessage));
      }
    } catch (e) {
      String errorMessage = 'Ошибка входа через Яндекс';
      if (e is Exception) {
        final s = e.toString();
        if (s.contains('Exception: ')) {
          errorMessage = s.replaceAll('Exception: ', '');
        }
      }
      emit(AuthError(message: errorMessage));
    }
  }

  Future<void> _onLogin(LoginEvent event, Emitter<AuthState> emit) async {
    emit(AuthLoading());
    try {
      final response = await AuthService.login(
        email: event.email,
        password: event.password,
      );

      // API v1.3.3+: ответ содержит access_token и refresh_token
      final token = await _saveAuthResponse(response);
      if (token != null) {

        emit(AuthAuthenticated(token: token));
      } else {
        // 📧 Проверяем если это ошибка неверифицированного email (423)
        if (response['error'] == 'email_not_verified' ||
            response['error_code'] == 'email_not_verified') {
          // email не верифицирован — перенаправляем на экран верификации.
          // Сервер заодно говорит, действует ли ещё код, который человеку
          // уже отправляли: экран напишет об этом (22.12.2026).
          emit(AuthEmailNotVerified(
            email: event.email,
            kodDo: DateTime.tryParse(response['kod_do']?.toString() ?? ''),
          ));
        } else {
          // success: false — используем сообщение сервера
          final serverMessage =
              response['message'] as String? ?? 'Неверные учетные данные';
          emit(AuthError(message: serverMessage));
        }
      }
    } catch (e) {
      // Специальная обработка TokenExpiredException для неправильных учетных данных
      if (e is TokenExpiredException) {
        emit(AuthError(message: e.message));
      } else {
        // Для других ошибок извлекаем понятное сообщение
        String errorMessage = 'Ошибка при входе в систему';

        if (e is Exception) {
          final errorStr = e.toString();
          // Парсим сообщение из Exception
          if (errorStr.contains('Exception: ')) {
            errorMessage = errorStr.replaceAll('Exception: ', '');
          } else {
            errorMessage = errorStr;
          }
        }

        emit(AuthError(message: errorMessage));
      }
    }
  }

  /// Обработчик события регистрации.
  /// Регистрирует нового пользователя.
  Future<void> _onRegister(RegisterEvent event, Emitter<AuthState> emit) async {
    emit(AuthLoading());
    try {
      final response = await AuthService.register(
        name: event.name,
        lastName: event.lastName,
        email: event.email,
        phone: event.phone,
        password: event.password,
        passwordConfirmation: event.passwordConfirmation,
        soglasiya: event.soglasiya,
      );

      // API v1.3.3+: регистрация больше не возвращает токен —
      // ответ: { "success": true, "message": "...Подтвердите е-майл" }
      final success = response['success'] == true;
      if (success) {
        // 🔒 Сохраняем email и пароль для автоматического логина после верификации
        await UserService.saveLocal('tempRegEmail', event.email);
        await UserService.saveLocal('tempRegPassword', event.password);
        // Сохраняем флаг: email ещё не подтверждён
        await UserService.saveLocal('isEmailVerified', 'false');
        emit(AuthRegistered(email: event.email));
      } else {
        final message =
            response['message'] as String? ?? 'Ошибка при регистрации';
        emit(AuthError(message: message));
      }
    } catch (e) {
      // Специальная обработка TokenExpiredException
      if (e is TokenExpiredException) {
        emit(AuthError(message: e.message));
      } else {
        // Для других ошибок извлекаем понятное сообщение
        String errorMessage = 'Ошибка при регистрации';

        if (e is Exception) {
          final errorStr = e.toString();
          if (errorStr.contains('Exception: ')) {
            errorMessage = errorStr.replaceAll('Exception: ', '');
          } else {
            errorMessage = errorStr;
          }
        }

        emit(AuthError(message: errorMessage));
      }
    }
  }

  /// Обработчик события верификации email.
  /// Верифицирует email пользователя с помощью кода и автоматически логирует его.
  Future<void> _onVerifyEmail(
    VerifyEmailEvent event,
    Emitter<AuthState> emit,
  ) async {
    emit(AuthLoading());
    try {
      log.d('🔍 AuthBloc._onVerifyEmail: Начало верификации email для ${event.email}');
      
      // ✅ Подтверждаем email
      await AuthService.verify(email: event.email, code: event.code);
      log.d('✅ AuthBloc: Email успешно верифицирован');

      // 🔐 Получаем сохраненные учетные данные для автоматического логина
      final tempEmail = await UserService.getLocal('tempRegEmail');
      final tempPassword = await UserService.getLocal('tempRegPassword');
      
      log.d('🔐 AuthBloc: tempEmail=$tempEmail, tempPassword=${tempPassword != null ? '***' : 'null'}');

      if (tempEmail != null && tempPassword != null) {
        log.d('🚀 AuthBloc: Запускаем автоматический логин с $tempEmail');
        
        // 🚀 Автоматически логируем пользователя
        final loginResponse = await AuthService.login(
          email: tempEmail,
          password: tempPassword,
        );
        
        log.d('📦 AuthBloc: Ответ от сервера: access_token=${loginResponse['access_token'] != null ? '***' : 'null'}, refresh_token=${loginResponse['refresh_token'] != null ? '***' : 'null'}');

        if (loginResponse['access_token'] != null) {
          final token = await _saveAuthResponse(loginResponse);
          if (token == null) {
            log.e('❌ AuthBloc: ошибка сохранения токенов после верификации');
            emit(AuthError(message: 'Ошибка при автоматическом входе'));
            return;
          }

          log.d('🔐 AuthBloc: Очищены старые данные профиля');
          log.d('✅ AuthBloc: Все токены и данные пользователя сохранены');

          // 🎉 Сохраняем флаг верификации и удаляем временные данные
          await UserService.saveLocal('isEmailVerified', 'true');
          await UserService.deleteLocal('tempRegEmail');
          await UserService.deleteLocal('tempRegPassword');
          log.d('✅ AuthBloc: Все временные данные удалены, флаг верификации установлен');

          // 🏠 Отправляем на главный экран как авторизованный пользователь
          log.d('🎉 AuthBloc: Эмитируем AuthAuthenticated(token=***)');
          emit(AuthAuthenticated(token: token));
        } else {
          log.e('❌ AuthBloc: access_token не найден в ответе после логина');
          emit(AuthError(message: 'Ошибка при автоматическом входе'));
        }
      } else {
        // Если временные данные потеряны, просто подтверждаем верификацию
        log.w('⚠️ AuthBloc: Временные учетные данные не найдены, отправляем на экран входа');
        emit(AuthEmailVerified());
      }
    } catch (e) {
      log.e('❌ AuthBloc._onVerifyEmail: Ошибка: $e');
      
      // Специальная обработка TokenExpiredException
      if (e is TokenExpiredException) {
        emit(AuthError(message: e.message));
      } else {
        String errorMessage = 'Ошибка при верификации email';

        if (e is Exception) {
          final errorStr = e.toString();
          if (errorStr.contains('Exception: ')) {
            errorMessage = errorStr.replaceAll('Exception: ', '');
          } else {
            errorMessage = errorStr;
          }
        }

        emit(AuthError(message: errorMessage));
      }
    }
  }

  /// Обработчик события отправки кода подтверждения.
  /// Отправляет код подтверждения на email.
  Future<void> _onSendCode(SendCodeEvent event, Emitter<AuthState> emit) async {
    emit(AuthLoading());
    try {
      await AuthService.sendCode(email: event.email);
      emit(AuthCodeSent());
    } catch (e) {
      emit(AuthError(message: e.toString()));
    }
  }

  /// Обработчик события сброса пароля.
  /// Сбрасывает пароль пользователя.
  Future<void> _onResetPassword(
    ResetPasswordEvent event,
    Emitter<AuthState> emit,
  ) async {
    emit(AuthLoading());
    try {
      await AuthService.resetPassword(
        email: event.email,
        password: event.password,
        passwordConfirmation: event.passwordConfirmation,
        token: event.token,
      );
      emit(AuthPasswordReset());
    } catch (e) {
      emit(AuthError(message: e.toString()));
    }
  }

  /// Обработчик события выхода из системы.
  /// Выполняет выход пользователя и очищает токен.
  Future<void> _onLogout(LogoutEvent event, Emitter<AuthState> emit) async {
    emit(AuthLoading());
    try {
      ScreenCacheManager.clearAll();

      // Следующий человек на этом телефоне должен увидеть напоминание про
      // пароль заново (21.12.2026).
      NapominanieParolya.zabyt();

      await AuthService.logout();
      await UserService.clearLocalProfileData();
      emit(AuthLoggedOut());
    } catch (e) {
      ScreenCacheManager.clearAll();

      await UserService.deleteLocal('token');
      await UserService.deleteLocal('refresh_token');
      await UserService.clearLocalProfileData();
      emit(AuthLoggedOut());
    }
  }

  /// Обработчик события проверки статуса аутентификации.
  /// Обработчик события проверки статуса авторизации при запуске приложения.
  ///
  /// При запуске приложения проверяет наличие токена в локальном хранилище.
  /// 🚀 ОПТИМИЗАЦИЯ: Проверяет TTL токена перед профилактическим refresh.
  /// Если токен еще действителен более чем на 5 минут, refresh пропускается.
  /// Если токен истекает в ближайшие 5 минут - выполняется условный refresh.
  /// Если токен полностью истек - отправляем на авторизацию.
  ///
  /// Это критично для пользователей, закрывших приложение на ночь:
  /// токен мог истечь за ночь, и мы должны это узнать ДО того как начнут
  /// загружаться данные (ListingsBloc, ProfileBloc, etc.).
  Future<void> _onCheckAuthStatus(
    CheckAuthStatusEvent event,
    Emitter<AuthState> emit,
  ) async {
    emit(AuthLoading());
    try {
      final token = TokenService.currentToken;
      log.d('🔍 AuthBloc._onCheckAuthStatus: Проверка авторизации, token=${token != null ? '***' : 'null'}');
      
      if (token != null && token.isNotEmpty) {
        log.d('✅ AuthBloc: Найден сохранённый token, проверяем валидность');
        
        // 🚀 ОПТИМИЗАЦИЯ: Проверяем TTL перед обновлением
        // Если токен еще валиден более чем на 5 минут - не обновляем
        final tokenExpiresAtData = await UserService.getLocal('token_expires_at');
        final refreshThresholdMs = 5 * 60 * 1000; // 5 минут в миллисекундах
        
        bool shouldRefresh = true; // По умолчанию обновляем
        
        if (tokenExpiresAtData != null) {
          try {
            // Обрабатываем оба типа: int (новый формат) и String (старый формат)
            final tokenExpiresAtMs = tokenExpiresAtData is int
                ? tokenExpiresAtData
                : int.parse(tokenExpiresAtData.toString());
            final nowMs = DateTime.now().millisecondsSinceEpoch;
            final timeUntilExpiryMs = tokenExpiresAtMs - nowMs;
            
            log.d('⏱️ AuthBloc: token истекает через ${timeUntilExpiryMs ~/ 1000} сек');
            
            if (timeUntilExpiryMs > refreshThresholdMs) {
              // Токен еще действителен более чем на 5 минут - не обновляем
              shouldRefresh = false;
              final minutesRemaining = timeUntilExpiryMs ~/ (60 * 1000);
              log.d('✅ AuthBloc: токен еще действителен, обновление пропущено ($minutesRemaining мин осталось)');
            } else if (timeUntilExpiryMs > 0) {
              // Токен истекает в ближайшие 5 минут - обновляем профилактически
              log.d('⚠️ AuthBloc: токен истекает скоро, выполняем профилактический refresh');
              shouldRefresh = true;
            } else {
              // Токен полностью истек - обновляем обязательно
              log.d('❌ AuthBloc: токен полностью истек');
              shouldRefresh = true;
            }
          } catch (_) {
            // Ошибка парсинга - по умолчанию обновляем
            log.w('⚠️ AuthBloc: Ошибка парсинга token_expires_at');
            shouldRefresh = true;
          }
        }

        // Если обновление требуется
        if (shouldRefresh) {
          log.d('🔄 AuthBloc: Требуется обновление токена');
          
          // ИСПРАВЛЕНИЕ: Передаем refresh_token вместо access_token для обновления.
          // ApiService.refreshToken() использует refresh_token из Hive, но мы проверяем его первым.
          final refreshToken = await UserService.getLocal('refresh_token') as String?;
          log.d('🔐 AuthBloc: refresh_token=${refreshToken != null ? '***' : 'null'}');
          
          if (refreshToken == null || refreshToken.isEmpty) {
            log.w('⚠️ AuthBloc: refresh_token не найден');
            // ИСПРАВЛЕНИЕ: Если это первый запуск после регистрации (token есть, но refresh_token нет),
            // не отправляем на авторизацию, просто используем текущий token.
            // Токен будет обновлён при следующем использовании ApiService.
            log.d('ℹ️ AuthBloc: Используем текущий token без обновления (первый запуск после регистрации?)');
            emit(AuthAuthenticated(token: token));
            return;
          }

          // 🆕 ИСПРАВЛЕНИЕ #1: Используем retry механизм с экспоненциальным backoff
          // Это решает проблему VPN: когда сеть не готова при старте приложения,
          // вместо сразу отправки на логин пробуем несколько раз
          log.d('🔄 AuthBloc: Запускаем refresh с retry механизмом...');
          final newToken = await _refreshTokenWithRetry(token);
          log.d('📥 AuthBloc: Результат refresh с retry: newToken=${newToken != null ? '***' : 'null'}');
          
          if (newToken != null && newToken.isNotEmpty) {
            // Успешно обновили токен — эмитируем AuthAuthenticated
            // Это запустит TokenService.init() в BlocListener, который будет
            // периодически обновлять токен согласно его таймеру.
            log.d('✅ AuthBloc: токен успешно обновлен при запуске приложения');
            emit(AuthAuthenticated(token: newToken));
          } else {
            // Refresh не сработал (401/403 на сервере) — refresh_token истёк
            // или невалиден. Отправляем пользователя на авторизацию.
            log.e('❌ AuthBloc: refresh токена не сработал после retry, отправляем на авторизацию');
            await AuthService.logout();
            await UserService.deleteLocal('token');
            await UserService.deleteLocal('refresh_token');
            await UserService.clearLocalProfileData();
            emit(AuthTokenExpired());
          }
        } else {
          // Токен еще валиден - продолжаем работу
          log.d('✅ AuthBloc: Токен валиден, авторизуем пользователя');
          emit(AuthAuthenticated(token: token));
        }
      } else {
        // Нет сохраненного токена — первый запуск или logout
        log.d('ℹ️ AuthBloc: Токен не найден, отправляем на авторизацию (первый запуск)');
        emit(AuthInitial());
      }
    } catch (e) {
      log.e('❌ AuthBloc._onCheckAuthStatus: Ошибка: $e');
      
      // 🆕 ИСПРАВЛЕНИЕ #3: Улучшенная обработка ошибок при старте приложения
      // Отличаем сетевые ошибки от auth ошибок
      
      final isNetworkError = e.toString().contains('SocketException') ||
          e.toString().contains('TimeoutException') ||
          e.toString().contains('ClientException') ||
          e.toString().contains('Ошибка сети');
      
      final isAuthError = e.toString().contains('401') ||
          e.toString().contains('403') ||
          e.toString().contains('TokenExpiredException');
      
      final token = TokenService.currentToken;
      
      if (isAuthError && (token == null || token.isEmpty)) {
        // Auth ошибка и нет токена - отправляем на логин
        log.e('🔐 AuthBloc: Auth ошибка, отправляем на авторизацию');
        await UserService.deleteLocal('token');
        await UserService.deleteLocal('refresh_token');
        emit(AuthTokenExpired());
      } else if (isNetworkError && token != null && token.isNotEmpty) {
        // Сетевая ошибка при наличии токена - продолжаем работу
        // TokenService.init() будет пытаться обновить токен при возвращении в foreground
        log.w('⚠️ AuthBloc: Сетевая ошибка при старте, продолжаем работу с существующим токеном');
        log.d('💡 AuthBloc: TokenService обновит токен при возвращении в foreground');
        emit(AuthAuthenticated(token: token));
      } else if (token != null && token.isNotEmpty) {
        // Неизвестная ошибка но есть токен - оптимистично продолжаем
        log.w('⚠️ AuthBloc: Неизвестная ошибка при refresh, продолжаем работу с токеном');
        emit(AuthAuthenticated(token: token));
      } else {
        // Нет токена и есть ошибка - отправляем на логин
        log.e('❌ AuthBloc: Ошибка и токена нет, отправляем на авторизацию');
        emit(AuthError(message: e.toString()));
      }
    }
  }

  /// Обработчик события истечения токена.
  ///
  /// Вызывается когда TokenService не смог обновить токен.
  /// Очищает локальные данные и переводит пользователя на экран входа.
  Future<void> _onTokenExpired(
    TokenExpiredEvent event,
    Emitter<AuthState> emit,
  ) async {
    // log.d('🔐 AuthBloc: токен истёк, выполняем принудительный logout...');
    try {
      await AuthService.logout();
    } catch (_) {}
    // Очищаем токены и весь профиль из локального хранилища
    await UserService.deleteLocal('token');
    await UserService.deleteLocal('refresh_token');
    await UserService.clearLocalProfileData();
    // log.d('🔐 AuthBloc: токены удалены, переходим на экран входа');
    emit(AuthTokenExpired());
  }

  /// Обработчик события успешного обновления токена.
  ///
  /// Вызывается когда TokenService успешно обновил токен в фоне.
  /// Обновляет состояние с новым токеном без прерывания работы пользователя.
  Future<void> _onTokenRefreshed(
    TokenRefreshedEvent event,
    Emitter<AuthState> emit,
  ) async {
    emit(AuthAuthenticated(token: event.newToken));
  }

  /// Сохраняет токены и данные пользователя из ответа API авторизации.
  ///
  /// Используется в [_onLogin] и [_onVerifyEmail] — оба получают
  /// идентичную структуру ответа и выполняют одинаковые операции сохранения.
  Future<String?> _saveAuthResponse(Map<String, dynamic> response) async {
    final token =
        response['data']?['access_token'] ??
        response['data']?['token'] ??
        response['access_token'] ??
        response['token'];

    if (token == null) return null;

    await UserService.clearLocalProfileData();

    /*
     * КЕШ ЭКРАНОВ ЧИСТИМ ПРИ КАЖДОМ ВХОДЕ (21.12.2026).
     *
     * Он чистился только при выходе, а при входе под другим человеком нет.
     * Экраны профиля и настроек держат данные десять минут и после входа
     * показывали карточку ПРЕДЫДУЩЕГО аккаунта: имя, номер, контакты.
     *
     * Именно так 19.12.2026 Александр увидел чужой заполненный профиль и
     * рядом с ним просьбу заполнить контактные данные. Просьба была от
     * нового аккаунта, а карточка от старого, и выглядело это как ошибка
     * сервера, хотя сервер отвечал правильно.
     */
    ScreenCacheManager.clearAll();

    await UserService.saveLocal('token', token);

    // refresh_token
    final refreshToken =
        response['data']?['refresh_token'] ?? response['refresh_token'];
    if (refreshToken != null) {
      await UserService.saveLocal('refresh_token', refreshToken);
    }

    // access_token expiry (по умолчанию 15 мин)
    final expiresIn =
        ((response['data']?['expires_in'] ?? response['expires_in']) as num?)
            ?.toInt() ??
        900;
    await UserService.saveLocal(
      'token_expires_at',
      DateTime.now().add(Duration(seconds: expiresIn)).millisecondsSinceEpoch,
    );

    // refresh_token expiry (по умолчанию 14 дней)
    final refreshExpiresIn =
        ((response['data']?['refresh_expires_in'] ??
                response['refresh_expires_in']) as num?)
            ?.toInt() ??
        1209600;
    await UserService.saveLocal(
      'refresh_token_expires_at',
      DateTime.now()
          .add(Duration(seconds: refreshExpiresIn))
          .millisecondsSinceEpoch,
    );

    // Данные пользователя
    final data = response['data'] ?? response;
    if (data is Map<String, dynamic>) {
      final userData = data.containsKey('user') && data['user'] is Map
          ? Map<String, dynamic>.from(data['user'] as Map)
          : Map<String, dynamic>.from(data);

      final fields = {
        'name': userData['name'],
        'email': userData['email'],
        'phone': userData['phone'],
        'username': userData['username'],
      };
      for (final entry in fields.entries) {
        if (userData.containsKey(entry.key)) {
          await UserService.saveLocal(entry.key, entry.value ?? '');
        }
      }
      if (userData.containsKey('id')) {
        await UserService.saveLocal('userId', '${userData['id']}');
      }
      if (userData.containsKey('avatar')) {
        await UserService.saveLocal('profileImage', userData['avatar'] ?? '');
      }
    }

    return token as String;
  }
}
