import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:lidle/models/filter_models.dart'; // Import the new model
import 'package:lidle/models/advert_model.dart';
import 'package:lidle/models/home_models.dart' show Listing;
import 'package:lidle/models/map_item.dart';
import 'package:lidle/models/map_point.dart';
import 'package:lidle/models/catalog_model.dart' as catalog_models;
import 'package:lidle/models/create_advert_model.dart';
import 'package:lidle/hive_service.dart';
import 'package:lidle/services/product_favorites_service.dart';
import 'package:lidle/core/logger.dart';
import 'package:lidle/services/token_secure_storage.dart';
import 'package:lidle/core/config/app_config.dart';
import 'package:lidle/core/network/http_client.dart';
import 'package:lidle/core/network/token_interceptor.dart';
import 'package:lidle/services/api/attributes_api.dart';
import 'package:lidle/services/api/catalog_api.dart';
import 'package:lidle/services/api/chat_api.dart';
import 'package:lidle/services/api/geography_api.dart';
import 'package:lidle/services/api/offers_api.dart';
import 'package:lidle/services/api/responses_api.dart';
import 'package:lidle/services/api/user_api.dart';
import 'package:lidle/services/api/wishlist_api.dart';
import 'package:lidle/services/device_info_service.dart';

// Re-export exceptions for backward compatibility
export 'package:lidle/core/network/exceptions.dart';

/// Исключение для 401 ошибок (токен истёк или невалиден).
/// Используется для перехвата и автоматического refresh токена.
class TokenExpiredException implements Exception {
  final String message;
  TokenExpiredException([this.message = 'Token expired']);

  @override
  String toString() => 'TokenExpiredException: $message';
}

/// Пользовательское исключение для 429 (rate limit) ошибок
class RateLimitException implements Exception {
  final String message;
  RateLimitException(this.message);

  @override
  String toString() => 'RateLimitException: $message';
}

/// Базовый класс для работы с API.
/// Обрабатывает общие заголовки и базовый URL.
class ApiService {
  // Получаем базовый URL из конфигурации приложения (dev или prod)
  // Конфигурация загружается из .env файла при старте приложения
  static String get baseUrl => AppConfig().apiBaseUrl;
  static const int _maxRetries = 4;
  static const int _retryDelayMs =
      2000; // 🚀 ОПТИМИЗАЦИЯ: Увеличена стартовая задержка с 1000ms на 2000ms
            // Это дает серверу больше времени на восстановление между попытками
  /// Токен гостевой корзины.
  ///
  /// Ездит заголовком `X-Cart-Token` и опознаёт корзину человека, который ещё
  /// не вошёл в аккаунт. Держим его здесь, а не передаём параметром в каждый
  /// вызов: корзина это свойство установки приложения, ровно как и токен
  /// входа, и таскать его через все экраны значит однажды забыть и потерять
  /// корзину на ровном месте.
  ///
  /// Заполняется из хранилища при старте (см. `CartService.restoreToken`) и
  /// обновляется, когда сервер выдаёт новый.
  static String? cartToken;

  /// Общие заголовки запроса вместе с токеном корзины, если он есть.
  static Map<String, String> _baseHeaders() {
    // Здесь именно копия константы, а не вызов самого себя. Ровно на этом
    // месте 03.09.2026 метод стал рекурсивным: тело писалось как
    // `{...defaultHeaders}`, а следом по файлу прошла замена этой строки на
    // вызов `_baseHeaders()`, и заменила её в том числе тут. Приложение
    // падало переполнением стека на КАЖДОМ запросе.
    final headers = {...defaultHeaders};

    final token = cartToken;
    if (token != null && token.isNotEmpty) {
      headers['X-Cart-Token'] = token;
    }

    return headers;
  }

  static const Map<String, String> defaultHeaders = {
    'Accept': 'application/json',

    // ОБЯЗАТЕЛЬНЫЙ заголовок, без него прод отвечает ПУСТЫМ 404 на любой
    // ручке /v1 (18.09.2026).
    //
    // На сервере все /v1 закрыты middleware `strict`: он требует
    // `X-Requested-With: XMLHttpRequest` и `Accept: application/json`, а
    // иначе отдаёт 404 с пустым телом — намеренно, чтобы посторонний не
    // отличил закрытую ручку от несуществующей.
    //
    // На деве этого не видно: при `APP_DEBUG=true` middleware пропускает
    // всё подряд. Поэтому приложение годами работало без заголовка и
    // сломалось ровно в тот день, когда его собрали на прод: каталоги,
    // объявления и корзина разом получили «Сервер вернул не JSON (404),
    // тело пустое».
    //
    // Заголовок нужен В КАЖДОМ месте, где заголовки собираются руками, а не
    // только здесь. Отладку на проде обратно НЕ включаем: это была утечка
    // текстов ошибок наружу, а не настройка.
    'X-Requested-With': 'XMLHttpRequest',

    // Заголовки согласно официальной документации API Lidle
    'X-App-Client': 'mobile',
    'Accept-Language': 'ru-RU,ru;q=0.9,en-US;q=0.8,en;q=0.7',
    'Content-Type': 'application/json',
  };

  /// Lock для рефреша токена: если один запрос уже делает refresh,
  /// все остальные ждут его завершения вместо того чтобы запускать параллельные refresh.
  static Completer<String?>? _tokenRefreshCompleter;

  /// Возвращает true если прямо сейчас выполняется refresh токена через _retryRequest.
  /// Используется TokenService для предотвращения race condition при одновременном
  /// обновлении токена: timer-based (TokenService) и reactive (401 handler).
  static bool get isRefreshingToken => _tokenRefreshCompleter != null;

  /// Ожидает завершения текущего refresh-запроса, если он выполняется.
  ///
  /// Возвращает новый access_token если refresh успешен, иначе null.
  /// TokenService вызывает этот метод вместо запуска собственного refresh,
  /// чтобы не использовать один и тот же refresh_token дважды.
  static Future<String?> waitForPendingRefresh() async {
    final completer = _tokenRefreshCompleter;
    if (completer == null) return null;
    try {
      return await completer.future;
    } catch (_) {
      return null;
    }
  }

  //   Accept: application/json
  // X-App-Client: mobile
  // X-Client-Platform: web
  // Accept-Language: ru-RU,ru;q=0.9,en-US;q=0.8,en;q=0.7

  /// Выполняет GET запрос с автоматическим retry при 429.
  /// Если token не передан - автоматически читает из Hive.
  static Future<Map<String, dynamic>> get(
    String endpoint, {
    String? token,
  }) async {
    // Передаём null внутри замыкания, чтобы при retry после refresh токен
    // читался свежим из Hive, а не использовался захваченный устаревший
    return _retryRequest(() => _getRequest(endpoint, null), endpoint);
  }

  /// Внутренний метод для GET запроса
  static Future<Map<String, dynamic>> _getRequest(
    String endpoint,
    String? token,
  ) async {
    try {
      final headers = _baseHeaders();
      // Читаем токен из параметра или из Hive (для автоматического обновления при refresh)
      final effectiveToken =
          token ?? (HiveService.getUserData('token') as String?);
      if (effectiveToken != null) {
        headers['Authorization'] = 'Bearer $effectiveToken';
      }

      // log.d('═══════════════════════════════════════════════════════');
      // log.d('📥 GET REQUEST');
      // log.d('URL: $baseUrl$endpoint');
      // log.d('Token provided: ${effectiveToken != null}');
      if (effectiveToken != null) {
        // log.d('Token preview: ${effectiveToken.substring(0, 30)}...');
        // log.d('Token type: JWT');
      }
      // log.d('Headers:');
      headers.forEach((key, value) {
        if (key == 'Authorization') {
          // log.d('  $key: Bearer [HIDDEN]');
        } else {
          // log.d('  $key: $value');
        }
      });
      // log.d('═══════════════════════════════════════════════════════');

      final response = await http
          .get(Uri.parse('$baseUrl$endpoint'), headers: headers)
          // 🚀 ОПТИМИЗАЦИЯ #2: Timeout 5s → 30s
          // Медленное интернет соединение требует больше времени
          .timeout(const Duration(seconds: 30));

      return _handleResponse(response);
    } on TokenExpiredException {
      // Пробросить TokenExpiredException для обработки в AuthBloc
      rethrow;
    } on RateLimitException {
      // Пробросить RateLimitException для retry логики
      rethrow;
    } on http.ClientException catch (e) {
      throw Exception('Ошибка сети: ${e.message}');
    } on TimeoutException {
      throw Exception('Превышено время ожидания ответа от сервера');
    } catch (e) {
      // Текст исключения обязателен. Раньше здесь было просто «Неизвестная
      // ошибка», и настоящая причина пропадала совсем: в логах оставалась
      // строка, по которой невозможно понять, разбор ответа это, права,
      // сертификат или что-то ещё. За один день это дважды стоило нам
      // получаса гаданий.
      throw Exception('Неизвестная ошибка: $e');
    }
  }

  /// Выполняет POST запрос с автоматическим retry при 429.
  /// Если token не передан - автоматически читает из Hive.
  static Future<Map<String, dynamic>> post(
    String endpoint,
    Map<String, dynamic> body, {
    String? token,

    /// Если true — при 401 НЕ пытаемся обновить токен.
    /// Обязательно true для всех auth-эндпоинтов (login, register, etc.),
    /// иначе неверные учётные данные → 401 → 15с зависание на refresh.
    bool skipTokenRefresh = false,
  }) async {
    return _retryRequest(
      () => _postRequest(endpoint, body, token),
      endpoint,
      skipTokenRefresh: skipTokenRefresh,
    );
  }

  /// Внутренний метод для POST запроса
  static Future<Map<String, dynamic>> _postRequest(
    String endpoint,
    Map<String, dynamic> body,
    String? token,
  ) async {
    try {
      final headers = _baseHeaders();
      // Читаем токен из параметра или из Hive (для автоматического обновления при refresh)
      final effectiveToken =
          token ?? (HiveService.getUserData('token') as String?);
      if (effectiveToken != null) {
        headers['Authorization'] = 'Bearer $effectiveToken';
      }

      // log.d('═══════════════════════════════════════════════════════');
      // log.d('📤 POST REQUEST');
      // log.d('URL: $baseUrl$endpoint');
      // log.d('Token provided: ${effectiveToken != null}');
      // if (effectiveToken != null) {
      //   log.d('Token preview: ${effectiveToken.substring(0, 30)}...');
      //   log.d('Token type: JWT');
      // }
      // log.d('Headers:');
      // headers.forEach((key, value) {
      //   if (key == 'Authorization') {
      //     log.d('  $key: Bearer [HIDDEN]');
      //   } else {
      //     log.d('  $key: $value');
      //   }
      // });
      // log.d('Body: $body');
      // log.d('Body keys: ${body.keys.toList()}');
      // body.forEach((key, value) {
      //   log.d('  $key: $value (type: ${value.runtimeType})');
      // });
      // log.d('═══════════════════════════════════════════════════════');

      final response = await http
          .post(
            Uri.parse('$baseUrl$endpoint'),
            headers: headers,
            body: jsonEncode(body),
          )
          // 🚀 ОПТИМИЗАЦИЯ: Timeout 5s → 30s
          // Медленное интернет соединение требует больше времени
          .timeout(const Duration(seconds: 30));

      // log.d('📥 Response status: ${response.statusCode}');
      // log.d('📥 Response body: ${response.body}');

      return _handleResponse(response);
    } on TokenExpiredException {
      // Пробросить TokenExpiredException для обработки в AuthBloc
      rethrow;
    } on RateLimitException {
      // Пробросить RateLimitException для retry логики
      rethrow;
    } on http.ClientException catch (e) {
      throw Exception('Ошибка сети: ${e.message}');
    } on TimeoutException {
      throw Exception('Превышено время ожидания ответа от сервера');
    } catch (e) {
      // Текст исключения обязателен. Раньше здесь было просто «Неизвестная
      // ошибка», и настоящая причина пропадала совсем: в логах оставалась
      // строка, по которой невозможно понять, разбор ответа это, права,
      // сертификат или что-то ещё. За один день это дважды стоило нам
      // получаса гаданий.
      throw Exception('Неизвестная ошибка: $e');
    }
  }

  /// Выполняет GET запрос с JSON body (нестандартное использование).
  /// Используется для API endpoint-ов которые требуют GET + body параметры,
  /// например: GET /v1/users/{id}/adverts с body { sort: [], page: 1 }
  ///
  /// Если token не передан - автоматически читает из Hive.
  static Future<Map<String, dynamic>> getWithBody(
    String endpoint,
    Map<String, dynamic> body, {
    String? token,
  }) async {
    return _retryRequest(
      // Токен передавался как null, и запрос всегда брал сохранённый
      // (09.10.2026). Работало по совпадению: сохранённый обычно тот же
      // самый. Но вызовы, которые передают токен явно, рассчитывают
      // именно на него.
      () => _getWithBodyRequest(endpoint, body, token),
      endpoint,
    );
  }

  /// Внутренний метод для GET запроса с JSON body.
  /// Использует http.Request напрямую, так как http.get() не поддерживает body.
  static Future<Map<String, dynamic>> _getWithBodyRequest(
    String endpoint,
    Map<String, dynamic> body,
    String? token,
  ) async {
    try {
      final headers = _baseHeaders();
      // Читаем токен из параметра или из Hive (для автоматического обновления при refresh)
      final effectiveToken =
          token ?? (HiveService.getUserData('token') as String?);
      if (effectiveToken != null) {
        headers['Authorization'] = 'Bearer $effectiveToken';
      }

      // http.get() не поддерживает body, поэтому используем http.Request напрямую
      final request = http.Request('GET', Uri.parse('$baseUrl$endpoint'));
      request.headers.addAll(headers);
      request.body = jsonEncode(body);

      final streamedResponse = await request.send().timeout(
        const Duration(seconds: 10),
      );
      final response = await http.Response.fromStream(streamedResponse);

      return _handleResponse(response);
    } on TokenExpiredException {
      rethrow;
    } on RateLimitException {
      rethrow;
    } on http.ClientException catch (e) {
      throw Exception('Ошибка сети: ${e.message}');
    } on TimeoutException {
      throw Exception('Превышено время ожидания ответа от сервера');
    } catch (e) {
      rethrow;
    }
  }

  /// Выполняет GET запрос с query параметрами с retry при 429.
  static Future<Map<String, dynamic>> getWithQuery(
    String endpoint,
    Map<String, dynamic> queryParams, {
    String? token,
  }) async {
    return _retryRequest(
      () => _getWithQueryRequest(endpoint, queryParams, token),
      endpoint,
    );
  }

  /// Внутренний метод для GET запроса с query параметрами
  static Future<Map<String, dynamic>> _getWithQueryRequest(
    String endpoint,
    Map<String, dynamic> queryParams,
    String? token,
  ) async {
    try {
      final headers = _baseHeaders();
      // Читаем токен из параметра или из Hive (для автоматического обновления при refresh)
      final effectiveToken =
          token ?? (HiveService.getUserData('token') as String?);
      if (effectiveToken != null) {
        headers['Authorization'] = 'Bearer $effectiveToken';
      }

      // Обработка query параметров с поддержкой множественных значений с одним ключом
      // Это необходимо для фильтров типа filters[attr_6][]=value1&filters[attr_6][]=value2
      final baseUri = Uri.parse('$baseUrl$endpoint');

      // Если есть параметры, которые появляются несколько раз (массивы),
      // нужно построить query string вручную
      String? queryString;
      final queryParts = <String>[];

      queryParams.forEach((key, value) {
        final encodedKey = Uri.encodeComponent(key);

        // Обработка массивов: если value это List, добавляем несколько пар key=value
        if (value is List) {
          for (final item in value) {
            final encodedValue = Uri.encodeComponent(item.toString());
            queryParts.add('$encodedKey=$encodedValue');
          }
        } else {
          // Обычный скалярный параметр
          final encodedValue = Uri.encodeComponent(value.toString());
          queryParts.add('$encodedKey=$encodedValue');
        }
      });

      if (queryParts.isNotEmpty) {
        queryString = queryParts.join('&');
      }

      final uri = queryString != null
          ? baseUri.replace(query: queryString)
          : baseUri;

      final response = await http
          .get(uri, headers: headers)
          // 🚀 ОПТИМИЗАЦИЯ: Timeout 5s → 30s
          // Медленное интернет соединение требует больше времени
          .timeout(const Duration(seconds: 30));

      return _handleResponse(response);
    } on TokenExpiredException {
      // Пробрасываем для обработки в _retryRequest (refresh логика)
      rethrow;
    } on RateLimitException {
      rethrow;
    } on http.ClientException catch (e) {
      throw Exception('Ошибка сети: ${e.message}');
    } on TimeoutException {
      throw Exception('Превышено время ожидания ответа от сервера');
    } catch (e) {
      rethrow;
    }
  }

  /// Выполняет PUT запрос с retry при 429.
  /// Если token не передан - автоматически читает из Hive.
  static Future<Map<String, dynamic>> put(
    String endpoint,
    Map<String, dynamic> body, {
    String? token,
  }) async {
    return _retryRequest(() => _putRequest(endpoint, body, token), endpoint);
  }

  /// Внутренний метод для PUT запроса
  static Future<Map<String, dynamic>> _putRequest(
    String endpoint,
    Map<String, dynamic> body,
    String? token,
  ) async {
    try {
      final headers = _baseHeaders();
      // Читаем токен из параметра или из Hive (для автоматического обновления при refresh)
      final effectiveToken =
          token ?? (HiveService.getUserData('token') as String?);
      if (effectiveToken != null) {
        headers['Authorization'] = 'Bearer $effectiveToken';
      }

      // log.d('═══════════════════════════════════════════════════════');
      // log.d('📤 PUT REQUEST');
      // log.d('URL: $baseUrl$endpoint');
      // log.d('Token provided: ${effectiveToken != null}');
      if (effectiveToken != null) {
        // log.d('Token preview: ${effectiveToken.substring(0, 30)}...');
        // log.d('Token type: JWT');
      }
      // log.d('Headers:');
      headers.forEach((key, value) {
        if (key == 'Authorization') {
          // log.d('  $key: Bearer [HIDDEN]');
        } else {
          // log.d('  $key: $value');
        }
      });
      // log.d('Body: $body');
      // log.d('═══════════════════════════════════════════════════════');

      final response = await http
          .put(
            Uri.parse('$baseUrl$endpoint'),
            headers: headers,
            body: jsonEncode(body),
          )
          // 🚀 ОПТИМИЗАЦИЯ: Timeout 5s → 30s
          // Медленное интернет соединение требует больше времени
          .timeout(const Duration(seconds: 30));

      return _handleResponse(response);
    } on TokenExpiredException {
      rethrow;
    } on RateLimitException {
      rethrow;
    } on http.ClientException catch (e) {
      throw Exception('Ошибка сети: ${e.message}');
    } on TimeoutException {
      throw Exception('Превышено время ожидания ответа от сервера');
    } on Exception {
      // Пробрасываем Exception дальше (включая ошибки из _handleResponse)
      rethrow;
    } catch (e) {
      throw Exception('Неизвестная ошибка: $e');
    }
  }

  /// Выполняет DELETE запрос с retry при 429 (поддерживает тело запроса).
  /// Если token не передан - автоматически читает из Hive.
  static Future<Map<String, dynamic>> delete(
    String endpoint, {
    String? token,
    Map<String, dynamic>? body,
  }) async {
    return _retryRequest(() => _deleteRequest(endpoint, token, body), endpoint);
  }

  /// Внутренний метод для DELETE запроса
  static Future<Map<String, dynamic>> _deleteRequest(
    String endpoint,
    String? token,
    Map<String, dynamic>? body,
  ) async {
    try {
      final headers = _baseHeaders();
      // Читаем токен из параметра или из Hive (для автоматического обновления при refresh)
      final effectiveToken =
          token ?? (HiveService.getUserData('token') as String?);
      if (effectiveToken != null) {
        headers['Authorization'] = 'Bearer $effectiveToken';
      }

      // log.d('═══════════════════════════════════════════════════════');
      // log.d('🗑️ DELETE REQUEST');
      // log.d('URL: $baseUrl$endpoint');
      // log.d('Token provided: ${effectiveToken != null}');
      // if (effectiveToken != null) {
      //   log.d('Token preview: ${effectiveToken.substring(0, 30)}...');
      //   log.d('Token type: JWT');
      // }
      // log.d('Headers:');
      // headers.forEach((key, value) {
      //   if (key == 'Authorization') {
      //     log.d('  $key: Bearer [HIDDEN]');
      //   } else {
      //     log.d('  $key: $value');
      //   }
      // });
      // if (body != null) {
      //   log.d('Body: $body');
      // }
      // log.d('═══════════════════════════════════════════════════════');

      final response = await http
          .delete(
            Uri.parse('$baseUrl$endpoint'),
            headers: headers,
            body: body != null ? jsonEncode(body) : null,
          )
          // 🚀 ОПТИМИЗАЦИЯ: Timeout 5s → 30s
          // Медленное интернет соединение требует больше времени
          .timeout(const Duration(seconds: 30));
      
      // log.d('📥 DELETE RESPONSE received:');
      // log.d('   Status: ${response.statusCode}');
      // log.d('   Body length: ${response.body.length}');
      // if (response.body.isNotEmpty) {
      //   log.d('   Body: ${response.body}');
      // }

      return _handleResponse(response);
    } on TokenExpiredException {
      rethrow;
    } on RateLimitException {
      rethrow;
    } on http.ClientException catch (e) {
      throw Exception('Ошибка сети: ${e.message}');
    } on TimeoutException {
      throw Exception('Превышено время ожидания ответа от сервера');
    } catch (e) {
      // Текст исключения обязателен. Раньше здесь было просто «Неизвестная
      // ошибка», и настоящая причина пропадала совсем: в логах оставалась
      // строка, по которой невозможно понять, разбор ответа это, права,
      // сертификат или что-то ещё. За один день это дважды стоило нам
      // получаса гаданий.
      throw Exception('Неизвестная ошибка: $e');
    }
  }

  /// Retry логика с exponential backoff для обработки 429 ошибок и 401 (TokenExpired).
  ///
  /// При получении TokenExpiredException:
  /// 1. Если refresh уже выполняется — ждём его завершения (Completer-lock).
  /// 2. Если нет — запускаем единственный refresh, все параллельные запросы ждут.
  /// 3. После обновления токена повторяем запрос.
  ///
  /// Автоматически повторяет запросы при 429 с задержкой: 1s, 2s, 4s, 8s.
  static Future<Map<String, dynamic>> _retryRequest(
    Future<Map<String, dynamic>> Function() request,
    String endpoint, {

    /// Если true — пропускаем попытку обновить токен при 401.
    /// Используется для auth-эндпоинтов, где 401 = неверные учётные данные.
    bool skipTokenRefresh = false,
  }) async {
    bool tokenRefreshAttempted = false;

    for (int attempt = 0; attempt < _maxRetries; attempt++) {
      try {
        return await request();
      } on TokenExpiredException {
        // Для auth-эндпоинтов (login, etc.) пропускаем refresh:
        // 401 здесь означает неверные учётные данные, а не истёкший токен.
        if (skipTokenRefresh) rethrow;
        // 401 — токен истёк. Разрешаем одну попытку refresh на запрос.
        if (tokenRefreshAttempted) {
          // Уже пробовали refresh, повторная 401 — токен реально невалиден.
          rethrow;
        }
        tokenRefreshAttempted = true;

        // Если другой запрос уже выполняет refresh — ждём его завершения.
        final existingCompleter = _tokenRefreshCompleter;
        if (existingCompleter != null) {
          try {
            // log.d('⏳ Ожидаем завершения активного refresh...');
            await existingCompleter.future;
            // Токен обновлён другим запросом, повторяем свой запрос.
            // КРИТИЧНО: Не пробуем еще один refresh - используем токен что обновил параллельный запрос
            continue;
          } catch (_) {
            // Refresh завершился ошибкой — пробрасываем как TokenExpired.
            throw TokenExpiredException(
              'Token refresh failed by parallel request',
            );
          }
        }

        // Мы первый — запускаем refresh и устанавливаем lock.
        final completer = Completer<String?>();
        _tokenRefreshCompleter = completer;

        try {
          final currentToken = HiveService.getUserData('token') as String?;
          if (currentToken == null || currentToken.isEmpty) {
            // Нет сохраненного токена - пользователь не авторизован
            // Не пробуем refresh, просто рапортуем об истечении
            log.d('🔒 ApiService: нет сохраненного токена для обновления');
            final error = TokenExpiredException('No saved token to refresh');
            completer.completeError(error);
            throw error;
          }

          final newToken = await refreshToken(currentToken);

          if (newToken != null && newToken.isNotEmpty) {
            // log.d('✅ ApiService: токен обновлён');
            // КРИТИЧНО: Проверяем что токен действительно сохранен в Hive перед тем как продолжить
            final savedToken = HiveService.getUserData('token') as String?;
            if (savedToken == newToken || (savedToken != null && savedToken.isNotEmpty)) {
              completer.complete(newToken);
              // Повторяем исходный запрос с новым токеном (из Hive).
              continue;
            } else {
              final error = TokenExpiredException(
                'Token was not properly saved to Hive after refresh',
              );
              completer.completeError(error);
              throw error;
            }
          } else {
            final error = TokenExpiredException(
              'Token refresh returned empty token',
            );
            completer.completeError(error);
            throw error;
          }
        } catch (e) {
          if (!completer.isCompleted) {
            completer.completeError(e);
          }
          rethrow;
        } finally {
          // Сбрасываем lock с небольшой задержкой, чтобы ожидающие успели получить результат.
          Future.delayed(const Duration(milliseconds: 300), () {
            if (_tokenRefreshCompleter == completer) {
              _tokenRefreshCompleter = null;
            }
          });
        }
      } on RateLimitException {
        if (attempt < _maxRetries - 1) {
          final delayMs = _retryDelayMs * (1 << attempt); // Exponential backoff
          // log.d('⏳ ApiService: rate limit - ждем ${delayMs}ms перед повтором...');
          await Future.delayed(Duration(milliseconds: delayMs));
        } else {
          // log.d('❌ Максимум попыток достигнут. Прекращаю retry.');
          rethrow;
        }
      }
    }
    throw Exception('Failed after $_maxRetries attempts');
  }

  /// Обрабатывает ответ от сервера.
  static Map<String, dynamic> _handleResponse(http.Response response) {
    // ✅ Обработка пустого ответа (204 No Content или пустое тело при 2xx)
    if (response.body.isEmpty && response.statusCode >= 200 && response.statusCode < 300) {
      log.d('✅ ApiService._handleResponse: Успешный пустой ответ (${response.statusCode})');
      return {'success': true, 'message': 'Success', 'data': null};
    }

    // Пробуем разобрать тело ответа как JSON
    // Если сервер вернул HTML (например, 404 страница), бросаем понятное исключение
    Map<String, dynamic> data;
    try {
      // 🚀 ОПТИМИЗАЦИЯ #3: JSON парсинг оптимизирован для больших ответов
      // jsonDecode уже использует внутреннюю оптимизацию для больших JSON
      data = jsonDecode(response.body) as Map<String, dynamic>;
    } catch (_) {
      // ❌ Если статус 2xx но JSON парсинг не удался - это ошибка API
      if (response.statusCode >= 200 && response.statusCode < 300) {
        log.d('⚠️ ApiService._handleResponse: Статус ${response.statusCode} но не валидный JSON');
        log.d('   Тело ответа: "${response.body}"');
        // Возвращаем успешный ответ с пустыми данными
        return {'success': true, 'message': 'Success', 'data': null};
      }
      
      throw Exception(
        'Сервер вернул не JSON ответ (статус ${response.statusCode}). Тело: "${response.body}"',
      );
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      // log.d('✅ Request successful!');
      return data;
    } else if (response.statusCode == 429) {
      // Rate limit - signal to retry
      // log.d('⚠️ 429 Too Many Requests - Rate limited');
      // log.d('Error response: ${data['message'] ?? 'Too many requests'}');
      throw RateLimitException('429 Too Many Requests');
    } else if (response.statusCode == 401) {
      // log.d('❌ 401 Unauthorized - Token might be expired or invalid');
      // log.d('Error response: ${data['message'] ?? 'Token expired'}');
      // Бросаем типизированное исключение для перехвата в _retryRequest.
      // Для auth-эндпоинтов (skipTokenRefresh: true) оно пробрасывается сразу,
      // без попытки обновить токен.
      throw TokenExpiredException(data['message'] ?? 'Неверные учетные данные');
    } else if (response.statusCode == 410) {
      // 410 = талон согласий протух. Тоже возвращаем телом, чтобы показать
      // человеку понятное сообщение, а не «неизвестная ошибка».
      return data;
    } else if (response.statusCode == 423) {
      // 423 = email не подтверждён (email_not_verified) или аккаунт заблокирован (account_locked).
      // Не бросаем исключение — возвращаем тело ответа, чтобы BLoC обработал
      // success:false и показал корректное сообщение пользователю.
      return data;
    } else if (response.statusCode == 422) {
      // Validation error - return response with errors
      // log.d('❌ 422 Validation Error');
      // log.d('Full error response: ${jsonEncode(data)}');
      if (data['errors'] is Map) {
        // log.d('\n📋 Detailed validation errors:');
        (data['errors'] as Map).forEach((key, value) {
          // log.d('  ❌ $key: $value');
          if (key == 'attributes' && value is List) {
            // log.d('     ^ ATTRIBUTES error! Check field structure');
          }
        });
      }
      // Don't throw exception, let calling code handle it
      return data;
    } else if (response.statusCode == 402) {
      // 402 = требуется оплата (payment_required). Не бросаем исключение —
      // возвращаем тело, чтобы вызывающий код показал экран оплаты.
      return data;
    } else if (response.statusCode == 409) {
      // 409 = конфликт. В бронировании это «время заняли, пока вы заполняли
      // форму»: данные верные, ругаться не на что, надо перечитать календарь
      // и дать выбрать заново. Отличить его от 422 по одному лишь тексту
      // нельзя, поэтому кладём код в тело ответа.
      //
      // Сюда же приходит просьба принять условия перед созданием аккаунта
      // (задача 127, 18.12.2026): в теле лежит `error: consents_required`
      // и талон, с которым надо повторить вход.
      return {...data, 'status_code': 409};
    } else if (response.statusCode == 500) {
      // log.d('❌ 500 Server Error');
      // log.d('Error message: ${data['message'] ?? 'Server error'}');
      throw Exception(data['message'] ?? 'Ошибка сервера');
    } else if (response.statusCode >= 400 && response.statusCode < 500) {
      // 4xx ошибки (404, 400, 403, и т.д.) - выбрасываем исключение
      // Не возвращаем data, потому что это ошибка клиента
      log.d('❌ Error with status ${response.statusCode}');
      log.d('   Message: ${data['message'] ?? 'Ошибка сервера'}');
      throw Exception('${data['message'] ?? 'Ошибка запроса'} (статус ${response.statusCode})');
    } else {
      // Остальные статусы (не обработанные выше)
      log.d('❌ Error with status ${response.statusCode}');
      log.d('   Message: ${data['message'] ?? 'Ошибка сервера'}');
      throw Exception('${data['message'] ?? 'Ошибка сервера'} (статус ${response.statusCode})');
    }
  }

  static Future<List<Attribute>> getAdvertCreationAttributes({
    required int categoryId,
    String? token,
  }) =>
      AttributesApi.getAdvertCreationAttributes(
        categoryId: categoryId,
        token: token,
      );

  /// Получить список объявлений.
  /// Лента главного экрана (задача 70).
  ///
  /// Сервер сам отбирает до двухсот свежих объявлений за сутки и раскладывает
  /// их равномерно по разделам, поэтому ходить по каталогам и склеивать их у
  /// себя больше не нужно.
  ///
  /// **Порядок в ответе трогать нельзя.** Он специально чередует разделы,
  /// чтобы первый экран не занимала одна недвижимость. Сортировка по дате на
  /// клиенте вернёт ровно ту картину, из-за которой задачу и завели.
  static Future<HomeFeedPage> getHomeFeed({
    String? token,
    int page = 1,
    int perPage = 12,

    /// Просить у сервера ТОВАРЫ вместе с объявлениями (09.09.2026).
    ///
    /// Флагом, а не всегда: сервер без него отдаёт прежний ответ, и старые
    /// сборки приложения продолжают работать. Здесь мы новая сборка и
    /// просим смешанную ленту.
    bool withProducts = true,

    /// Показать ленту без городского приоритета (24.09.2026): человек нажал
    /// «Сбросить» под подписью «Сначала показываем ваш город».
    bool allCities = false,
  }) async {
    final response = await get(
      '/adverts/feed?page=$page&per_page=$perPage'
          '${withProducts ? '&with_products=1' : ''}'
          '${allCities ? '&all_cities=1' : ''}',
      token: token,
    );

    // Город, по которому лента получила приоритет, сервер кладёт в
    // `meta.feed`. Забираем его здесь, чтобы главная могла показать подпись
    // и кнопку сброса, не выпрашивая профиль отдельным запросом.
    final meta = response['meta'];
    final feed = meta is Map ? meta['feed'] : null;

    // Разбираем смешанную ленту в один список карточек, СОХРАНЯЯ ПОРЯДОК.
    //
    // Порядок здесь не косметика: сервер чередует разделы и ведёт список от
    // свежих к старым. Разложить объявления и товары по двум спискам и
    // склеить их потом значит выбросить всю работу ленты.
    final raw = response['data'];
    final listings = <Listing>[];
    final adverts = <Map<String, dynamic>>[];

    if (raw is List) {
      for (final item in raw) {
        if (item is! Map<String, dynamic>) continue;

        // Тип карточки лежит в `kind`, а не в `type`: у объявления поле
        // `type` занято его собственным типом каталога.
        if (item['kind'] == 'product') {
          listings.add(_productListing(item));

          continue;
        }

        adverts.add(item);
        listings.add(Advert.fromJson(item).toListing());
      }
    }

    return HomeFeedPage(
      // В `response` кладём только объявления: он ездит дальше в местах, где
      // ждут именно их, и товар там оказался бы неопознанным.
      response: AdvertsResponse.fromJson({
        ...response,
        'data': adverts,
      }),
      listings: listings,
      cityId: feed is Map ? feed['city_id'] as int? : null,
      cityName: feed is Map ? feed['city_name'] as String? : null,
    );
  }

  /// Карточка товара для ленты главной.
  ///
  /// Номер делаем составным (`product:20`): номера объявлений и товаров
  /// совпадают сплошь и рядом, а лента убирает повторы по номеру — без
  /// приставки товар исчез бы как «уже показанное объявление».
  static Listing _productListing(Map<String, dynamic> item) {
    final price = item['price'];

    final productId = item['id'] is int
        ? item['id'] as int
        : int.tryParse('${item['id']}');

    if (productId != null) {
      ProductFavoritesService.remember(
        productId,
        item['is_wishlisted'] == true,
        item['wishlist_id'] is int
            ? item['wishlist_id'] as int
            : int.tryParse('${item['wishlist_id'] ?? ''}'),
      );
    }

    return Listing(
      id: 'product:${item['id']}',
      productId: item['id'] is int
          ? item['id'] as int
          : int.tryParse('${item['id']}'),
      isProduct: true,
      // Значок видео в ленте (19.10.2026, задача 10): у товара признак
      // приходит так же, как у объявления.
      //
      // Смотрим три места, а не одно. Признак `has_video` считает сервер, но
      // в старых ответах его нет вовсе, зато бывает само видео: разобранное
      // (`video_review`) или просто ссылкой в карточке (`video`). Любого из
      // трёх достаточно, чтобы поставить значок.
      hasVideo: item['has_video'] == true ||
          item['video_review'] is Map ||
          '${item['video'] ?? ''}'.trim().isNotEmpty,
      imagePath: '${item['image'] ?? ''}',

      // Весь набор фотографий: карточка в ленте листается пальцем
      // (15.09.2026). Пусто у старого сервера — тогда показывается одна.
      images: item['images'] is List
          ? (item['images'] as List)
                .map((e) => '$e')
                .where((e) => e.isNotEmpty)
                .toList()
          : const [],
      title: '${item['name'] ?? ''}',

      // Цена товара приходит строкой («10.00»), у объявления числом.
      // Приводим к виду, к которому привыкла карточка, здесь: разбирать два
      // формата в вёрстке значит однажды показать «10.00 ₽».
      price: price is num
          ? price.toString()
          : '${num.tryParse('$price')?.toString() ?? price ?? ''}',
      location: '${(item['shop'] is Map ? item['shop']['name'] : '') ?? ''}',

      // Избранное товара (15.09.2026). Признак и номер записи приходят с
      // карточкой; храним их в своём состоянии, потому что номера товаров и
      // объявлений совпадают, и общее хранилище зажигало бы сердечко не на
      // той карточке. Подробности — в ProductFavoritesService.
      isFavorited: item['is_wishlisted'] == true,
      wishlistId: item['wishlist_id'] is int
          ? item['wishlist_id'] as int
          : int.tryParse('${item['wishlist_id'] ?? ''}'),

      // Дата появления товара на витрине (15.09.2026). Приходит готовой
      // строкой «дд.мм.гггг», как у объявления: в ленте они стоят
      // вперемешку, и два разных формата даты человек читает как ошибку.
      // Старый сервер поля не присылает — тогда подписи просто нет.
      date: '${item['date'] ?? ''}',
      canOrder: item['can_order'] == true,
      inStock: item['in_stock'] != false,

      // Оценка и число отзывов: карточка товара на главной показывает их
      // строкой под названием, как на любой знакомой человеку витрине.
      rating: item['rating'] == null
          ? null
          : double.tryParse('${item['rating']}'),
      reviewsCount: item['reviews_count'] is int
          ? item['reviews_count'] as int
          : int.tryParse('${item['reviews_count'] ?? 0}') ?? 0,

      // Показатели под фотографией (задача 94, 25.11.2026). У товара они
      // приходят теми же ключами, что у объявления: карточка в ленте одна
      // на оба вида, и разбирать два набора имён пришлось бы дважды.
      viewsCount: _int(item['views_count']),
      clickCount: _int(item['click_count']),
      commentsCount: _int(item['comments_count']),
      favoritesCount: _int(item['favorites_count']),
      shareCount: _int(item['share_count']),

      // Точка товара на карте это точка его магазина (задача 71,
      // 27.11.2026). Сервер кладёт её в ленту там, где магазин подгружен.
      point: MapPoint.fromJson(item['point']),
    );
  }

  /// Целое из ответа, каким бы оно ни пришло: числом, строкой или пусто.
  static int _int(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();

    return int.tryParse('${value ?? ''}') ?? 0;
  }

  /// Товары раздела: витрина категории или каталога (14.09.2026).
  ///
  /// Зачем отдельным запросом. Список раздела ходит в ручку ОБЪЯВЛЕНИЙ, а
  /// товары лежат в своей таблице и в её выдачу не попадают. Из-за этого
  /// раздел с товарами показывал «Пока объявлений нет», хотя товары в нём
  /// есть: Саша нашёл это 14.09.2026 на экране раздела.
  ///
  /// Сервер сам разворачивает раздел до всех вложенных, поэтому номер
  /// категории передаём как есть, без обхода дерева на клиенте.
  ///
  /// Ошибку не поднимаем: товары это добавка к списку объявлений, и если
  /// ручка недоступна, раздел должен открыться прежним образом, а не пустым
  /// экраном с ошибкой.
  /// Страница товаров ВМЕСТЕ со счётом найденного (14.12.2026).
  ///
  /// `getCategoryProducts` отдаёт только карточки, и сколько всего нашлось,
  /// по ним не узнать. Поиску на главном экране это понадобилось: он
  /// показывает человеку строку «Найдено столько-то» и обязан считать
  /// товары наравне с объявлениями, иначе по слову «стеллаж» в строке
  /// стояло бы тридцать при девяти сотнях на площадке.
  static Future<ProductsPage> getCategoryProductsPage({
    int? categoryId,
    int? catalogId,
    String? sort,
    String? search,
    int page = 1,
    int perPage = 60,
    String? token,
    int? priceMin,
    int? priceMax,
  }) async {
    final params = <String>['page=$page', 'per_page=$perPage'];

    if (categoryId != null) {
      params.add('category_id=$categoryId');
    } else if (catalogId != null) {
      params.add('catalog_id=$catalogId');
    }

    if (sort != null && sort.isNotEmpty) {
      params.add('sort=$sort');
    }

    if (search != null && search.trim().isNotEmpty) {
      params.add('search=${Uri.encodeQueryComponent(search.trim())}');
    }

    /*
     * ЦЕНА ОТ И ДО (задача 109, 14.12.2026).
     *
     * У товаров отбор по цене СВОИ параметры: плоские `price_min` и
     * `price_max`, а не `filters[price][min]`, как у объявлений. Это две
     * разные ручки с разной историей, и сводить их сейчас не станем.
     *
     * Без этого выходила путаница: человек задавал цену, объявления
     * отбирались, а товары подмешивались все подряд. На экране это
     * выглядело как «фильтр не работает»: по запросу от 900 до 1500 в
     * выдаче стояли стеллажи за 2990. Нашла Анна 14.12.2026.
     */
    if (priceMin != null) params.add('price_min=$priceMin');
    if (priceMax != null) params.add('price_max=$priceMax');

    try {
      final response = await get('/products?${params.join('&')}', token: token);
      final raw = response['data'];

      if (raw is! List) return const ProductsPage();

      final items = raw
          .whereType<Map<String, dynamic>>()
          .map(_productListing)
          .toList();

      // Счёт лежит в `meta`. Если его нет, берём длину страницы: лучше
      // показать честное «столько-то на экране», чем ноль.
      final meta = response['meta'];
      final int total = meta is Map ? _kolichestvo(meta['total']) : 0;
      final int lastPage = meta is Map ? _kolichestvo(meta['last_page']) : 0;

      return ProductsPage(
        items: items,
        total: total > 0 ? total : items.length,
        lastPage: lastPage > 0 ? lastPage : 1,
      );
    } catch (e) {
      log.d('Товары раздела не загрузились: $e');

      return const ProductsPage();
    }
  }

  static int _kolichestvo(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();

    return int.tryParse('${value ?? ''}') ?? 0;
  }

  static Future<List<Listing>> getCategoryProducts({
    int? categoryId,
    int? catalogId,
    String? sort,
    int? priceMin,
    int? priceMax,
    /*
     * ПОИСК ПО ТОВАРАМ (задача 105, 08.12.2026).
     *
     * Поиск на главной ходил только в ручку объявлений, и товары по слову
     * не находились вовсе: человек искал «стеллажи», а они у нас товары,
     * и выдача была пустой. Ручка товаров искать умеет давно, по
     * названию, описанию, бренду и названию точки продаж.
     */
    String? search,
    int page = 1,
    int perPage = 60,
    String? token,
  }) async {
    // Оба номера сразу сервер не ждёт: каталог шире категории, и прислав
    // оба, мы получили бы раздел шире запрошенного.
    final params = <String>['page=$page', 'per_page=$perPage'];

    if (categoryId != null) {
      params.add('category_id=$categoryId');
    } else if (catalogId != null) {
      params.add('catalog_id=$catalogId');
    }

    if (sort != null && sort.isNotEmpty) {
      params.add('sort=$sort');
    }

    if (search != null && search.trim().isNotEmpty) {
      params.add('search=${Uri.encodeQueryComponent(search.trim())}');
    }

    // Цена от и до (задача 109): у товаров свои параметры, см. пояснение
    // в `getCategoryProductsPage`.
    if (priceMin != null) params.add('price_min=$priceMin');
    if (priceMax != null) params.add('price_max=$priceMax');

    try {
      final response = await get('/products?${params.join('&')}', token: token);
      final raw = response['data'];

      if (raw is! List) return const [];

      return raw
          .whereType<Map<String, dynamic>>()
          .map(_productListing)
          .toList();
    } catch (e) {
      log.d('Товары раздела не загрузились: $e');

      return const [];
    }
  }

  /// Товары ПРОДАВЦА для его страницы (15.09.2026).
  ///
  /// Зачем отдельным запросом. Страница продавца ходит в ручку ОБЪЯВЛЕНИЙ
  /// (`/users/{id}/adverts`), а товары лежат в своей таблице и в её выдачу не
  /// попадают. Из-за этого продавец с полной витриной выглядел человеком без
  /// единого товара.
  ///
  /// Спрашиваем по номеру ЧЕЛОВЕКА, а не точки: точек у продавца может быть
  /// несколько, и собирать их список на клиенте значит знать о его хозяйстве
  /// больше, чем покупателю нужно. Сервер сам разбирается, какие точки его.
  ///
  /// Ошибку не поднимаем: товары это добавка к объявлениям, и если ручка
  /// недоступна, страница должна открыться прежним образом, а не пустым
  /// экраном с ошибкой.
  static Future<List<Listing>> getSellerProducts({
    required String userId,
    int page = 1,
    int perPage = 60,
    String? token,
    String? search,
    String filterQuery = '',
  }) async {
    final id = int.tryParse(userId.trim());

    if (id == null) return const [];

    try {
      // Поиск по витрине продавца (17.09.2026). Сервер отбирает сам: на
      // странице лежит только первая сотня товаров, и отбор на клиенте
      // означал бы «нашлось» по тому, что успело приехать.
      final query = (search ?? '').trim();
      final searchPart =
          query.length >= 2 ? '&search=${Uri.encodeQueryComponent(query)}' : '';

      // Фильтр витрины: точки, раздел, бренды, цена, характеристики, оценка и
      // доставка. Строку собирает сам фильтр, здесь только подставляем.
      final response = await get(
        '/products?user_id=$id&page=$page&per_page=$perPage$searchPart$filterQuery',
        token: token,
      );

      final raw = response['data'];

      if (raw is! List) return const [];

      return raw
          .whereType<Map<String, dynamic>>()
          .map(_productListing)
          .toList();
    } catch (e) {
      log.d('Товары продавца не загрузились: $e');

      return const [];
    }
  }

  /// Список объявлений.
  ///
  /// [place] это выбранное место выдачи (01.10.2026, задача 24): номер города
  /// или региона уходит на сервер в `filters[address]`, и отбор делает он.
  /// Пустая карта и `null` значат «все регионы»: место в запрос не попадает
  /// вовсе. Пустые значения внутрь не кладём, сервер по непустому блоку
  /// адреса раньше терял объявления без адресной записи.
  static Future<AdvertsResponse> getAdverts({
    int? categoryId,
    int? catalogId,
    String? sort,
    String? search,
    /*
     * Частное лицо или бизнес (задача 105, 08.12.2026). У нас это не поле
     * пользователя, а характеристика объявления, отбор делает сервер.
     */
    String? seller,
    Map<String, dynamic>? filters,
    Map<String, int>? place,
    int? page,
    int? limit,
    String? token,
    bool withAttributes = false,
  }) async {
    try {
      final queryParams = <String, dynamic>{};
      
      // 🔴 ВАЖНО: API НЕ ПРИНИМАЕТ ОБА ПАРАМЕТРА ОДНОВРЕМЕННО!
      // Если передан catalogId - используем его и игнорируем categoryId
      // Если передан только categoryId - используем его
      if (catalogId != null) {
        queryParams['catalog_id'] = catalogId;
        // log.d('📦 API getAdverts - Using CATALOG_ID mode (catalogId=$catalogId)');
      } else if (categoryId != null) {
        queryParams['category_id'] = categoryId;
        // log.d('📦 API getAdverts - Using CATEGORY_ID mode (categoryId=$categoryId)');
      } else if (search == null || search.trim().isEmpty) {
        log.w('⚠️  API getAdverts: Neither catalogId nor categoryId provided!');
      }

      // Глобальный поиск по заголовкам (работает без категории).
      if (search != null && search.trim().isNotEmpty) {
        queryParams['search'] = search.trim();
      }
      
      if (seller != null && seller.isNotEmpty) queryParams['seller'] = seller;

      if (sort != null) queryParams['sort'] = sort;
      if (page != null) queryParams['page'] = page;
      if (limit != null) queryParams['limit'] = limit;

      // Место выдачи: город или регион. Раньше город на сервер не уходил
      // вовсе, и выдача фильтровалась в приложении сравнением названия города
      // со строкой адреса объявления.
      if (place != null) {
        place.forEach((key, value) {
          if (value > 0) {
            queryParams['filters[address][$key]'] = value;
          }
        });
      }

      // Добавляем фильтры
      if (filters != null && filters.isNotEmpty) {
        // log.d('📦 API getAdverts - Processing filters:');
        filters.forEach((key, value) {
          // Выбранные в фильтре варианты.
          //
          // Каждый вариант уходит своей парой в квадратных скобках:
          // filters[value_selected][2751][]=40&filters[value_selected][2751][]=41
          //
          // Скобки обязательны (28.09.2026). Без них одинаковые ключи в строке
          // запроса затирают друг друга, и до сервера доезжал только последний
          // выбранный вариант: человек отмечал подвал и мансарду, а искалось
          // по мансарде.
          if (key == 'value_selected' && value is Map<String, dynamic>) {
            log.d('   📍 Processing value_selected:');
            value.forEach((attrId, attrValue) {
              final paramKey = 'filters[value_selected][$attrId][]';

              if (attrValue is Set) {
                final listValue = attrValue.map((v) => v.toString()).toList();
                queryParams[paramKey] = listValue;
                log.d('      ✅ $paramKey = $listValue');
              } else if (attrValue is List) {
                final listValue = attrValue.map((v) => v.toString()).toList();
                queryParams[paramKey] = listValue;
                log.d('      ✅ $paramKey = $listValue');
              } else {
                queryParams[paramKey] = [attrValue.toString()];
                log.d('      ✅ $paramKey = ${attrValue.toString()}');
              }
            });
          } else if (key == 'values' && value is Map<String, dynamic>) {
            // 🟢 СПЕЦИАЛЬНАЯ ОБРАБОТКА для filters[values] (требуется API структура для диапазонов, ID >= 1000)
            // filters[values][attr_id][min], filters[values][attr_id][max] и т.д.
            value.forEach((attrId, attrValue) {
              if (attrValue is Map<String, dynamic>) {
                // Диапазоны: {min: 1, max: 5} - отправляем только если не пусто
                attrValue.forEach((rangeKey, rangeValue) {
                  // Строгая проверка: не отправляем пустые строки или null
                  if (rangeValue != null &&
                      rangeValue.toString().isNotEmpty &&
                      rangeValue.toString().trim().isNotEmpty) {
                    final paramKey = 'filters[values][$attrId][$rangeKey]';
                    queryParams[paramKey] = rangeValue.toString();
                    // log.d('  ✅ $paramKey = ${rangeValue.toString()}');
                  }
                });
              } else if (attrValue is Set) {
                // Множественный выбор
                final setList = attrValue.toList();
                if (setList.isNotEmpty) {
                  for (int i = 0; i < setList.length; i++) {
                    final paramKey = 'filters[values][$attrId][$i]';
                    queryParams[paramKey] = setList[i].toString();
                    // log.d('  ✅ $paramKey = ${setList[i].toString()}');
                  }
                }
              } else if (attrValue is List) {
                // Список значений
                if (attrValue.isNotEmpty) {
                  for (int i = 0; i < attrValue.length; i++) {
                    final paramKey = 'filters[values][$attrId][$i]';
                    queryParams[paramKey] = attrValue[i].toString();
                    // log.d('  ✅ $paramKey = ${attrValue[i].toString()}');
                  }
                }
              } else {
                // Простое значение (boolean и другие)
                final paramKey = 'filters[values][$attrId]';
                queryParams[paramKey] = attrValue.toString();
                // log.d('  ✅ $paramKey = ${attrValue.toString()}');
              }
            });
          } else if (value is Map<String, dynamic>) {
            // Вложенные Map (например {min: 1, max: 5}) - обработка для остальных структур
            value.forEach((subKey, subValue) {
              final paramKey = 'filters[$key][$subKey]';
              queryParams[paramKey] = subValue.toString();
              // log.d('  ✅ $paramKey = ${subValue.toString()}');
            });
          } else if (value is Set) {
            // Множественный выбор (Set<String>)
            // ⚠️ ВАЖНО: создаём РАЗНЫЕ ключи для каждого элемента!
            final setList = value.toList();
            if (setList.isNotEmpty) {
              for (int i = 0; i < setList.length; i++) {
                final paramKey = 'filters[$key][$i]';
                queryParams[paramKey] = setList[i].toString();
                // log.d('  ✅ $paramKey = ${setList[i].toString()}');
              }
            }
          } else if (value is List) {
            // Список значений
            // ⚠️ ВАЖНО: создаём РАЗНЫЕ ключи для каждого элемента!
            if (value.isNotEmpty) {
              for (int i = 0; i < value.length; i++) {
                final paramKey = 'filters[$key][$i]';
                queryParams[paramKey] = value[i].toString();
                // log.d('  ✅ $paramKey = ${value[i].toString()}');
              }
            }
          } else {
            // Простые значения (строки, числа)
            final paramKey = 'filters[$key]';
            queryParams[paramKey] = value.toString();
            // log.d('  ✅ $paramKey = ${value.toString()}');
          }
        });
      }

      // log.d('📋 Query Parameters:');
      queryParams.forEach((key, value) {
        // log.d('  📋 $key: $value');
      });

      // 🟢 ТЕСТИРОВАНИЕ: Сначала пытаемся БЕЗ параметра with=attributes
      // так как он может блокировать фильтры
      // queryParams['with'] = 'attributes';

      // 🟢 Добавляем параметр для получения атрибутов если нужно
      // (используется в fallback режиме для client-side фильтрации)
      if (withAttributes) {
        // Попробуем оба варианта параметра получения атрибутов
        queryParams['include'] = 'attributes'; // Вариант 1: include
        // queryParams['with'] = 'attributes'; // Вариант 2: with
      }

      // log.d('\n🔗 FULL REQUEST URL:');
      // log.d(
      //   '   GET /adverts?${queryParams.entries.map((e) => '${e.key}=${Uri.encodeComponent(e.value.toString())}').join('&')}',
      // );
      // log.d('');

      final response = await getWithQuery(
        '/adverts',
        queryParams,
        token: token,
      );

      // DEBUG: Show filters being sent to server
      if (filters != null && filters.isNotEmpty) {
        // log.d('DEBUG: Filters sent = ' + filters.toString());
      }

      // 🔍 DEBUG: Логируем ответ для диагностики
      // log.i('📋 API getAdverts() response keys: ${response.keys.toList()}');
      if (response.containsKey('data')) {
        // log.i('   - data type: ${response['data'].runtimeType}');
        if (response['data'] is List) {
          // log.i('   - data length: ${(response['data'] as List).length}');
        }
      } else {
        log.w('⚠️  ВНИМАНИЕ: API response для adverts НЕ содержит поле "data"!');
        log.w('   - Полный ответ: $response');
      }

      // DEBUG: Check how many results came back
      if (response is Map && response['data'] is List) {
        final count = (response['data'] as List).length;
        // log.d('DEBUG: API returned ' + count.toString() + ' listings');
      }

      return AdvertsResponse.fromJson(response);
    } catch (e, stackTrace) {
      log.e(
        '❌ ОШИБКА при загрузке объявлений: $e\n'
        '   - catalogId: $catalogId\n'
        '   - page: $page\n'
        '   - limit: $limit',
        error: e,
        stackTrace: stackTrace,
      );
      throw Exception('Failed to load adverts: $e');
    }
  }

  /// Получить одно объявление по ID.
  static Future<Advert> getAdvert(int id, {String? token}) async {
    try {
      // Пытаемся получить полный ответ с атрибутами и всеми полями
      final response = await getWithQuery('/adverts/$id', {
        'with': 'attributes,user', // Запрашиваем полные данные с атрибутами и пользователем
      }, token: token);
      final data = response['data'];
      
      // 🔍 DEBUG: Логируем ВСЕ данные из API
      log.d('\n═══════════════════════════════════════════════════════');
      log.d('🔔 API getAdvert($id) ПОЛНЫЙ ОТВЕТ:');
      if (data is Map<String, dynamic>) {
        log.d('📌 Тип: MAP');
        log.d('   - id: ${data['id']}');
        log.d('   - name: ${data['name'] ?? "EMPTY"}');
        log.d('   - price: ${data['price'] ?? "EMPTY"}');
        log.d('   - is_bargain: ${data['is_bargain'] ?? false}');
        log.d('   - description: ${(data['description'] as String?)?.isNotEmpty ?? false ? "✅" : "❌ EMPTY"}');
        log.d('   - address: ${data['address'] ?? "EMPTY"}');
        
        // Проверяем характеристики
        final attrs = data['attributes'];
        if (attrs is Map || attrs is List) {
          log.d('   - attributes: type=${attrs.runtimeType}, items=${attrs is Map ? attrs.length : (attrs as List).length}');
        } else {
          log.d('   - attributes: ${attrs ?? "NULL"}');
        }
        
        // Проверяем информацию о пользователе
        final user = data['user'] as Map<String, dynamic>?;
        if (user != null) {
          log.d('   - user.id: ${user['id'] ?? "EMPTY"}');
          log.d('   - user.name: ${user['name'] ?? "EMPTY"}');
          log.d('   - user.avatar: ${user['avatar'] ?? "EMPTY"}');
          log.d('   - user.created_at: ${user['created_at'] ?? "EMPTY"}');
        } else {
          log.d('   - user: ❌ NULL');
        }
      } else if (data is List && data.isNotEmpty) {
        final firstItem = data[0] as Map<String, dynamic>;
        log.d('📌 Тип: LIST[0]');
        log.d('   - id: ${firstItem['id']}');
        log.d('   - name: ${firstItem['name'] ?? "EMPTY"}');
        log.d('   - description: ${(firstItem['description'] as String?)?.isNotEmpty ?? false ? "✅" : "❌ EMPTY"}');
        final user = firstItem['user'] as Map<String, dynamic>?;
        if (user != null) {
          log.d('   - user.name: ${user['name'] ?? "EMPTY"}');
        } else {
          log.d('   - user: ❌ NULL');
        }
      } else {
        log.d('⚠️  STATUS: UNKNOWN TYPE or EMPTY');
      }
      log.d('═══════════════════════════════════════════════════════\n');
      
      if (data is List) {
        return Advert.fromJson(data[0] as Map<String, dynamic>);
      } else {
        return Advert.fromJson(data as Map<String, dynamic>);
      }
    } catch (e) {
      log.e('❌ getAdvert($id) ERROR: $e');
      throw Exception('Failed to load advert: $e');
    }
  }

  /// Получить атрибуты объявления (нужно запросить отдельно, т.к. API не включает их в список)
  static Future<Advert?> getAdvertWithAttributes(
    int id, {
    String? token,
  }) async {
    try {
      final response = await getWithQuery('/adverts/$id', {
        'with': 'attributes',
      }, token: token);
      final data = response['data'];
      if (data is List && data.isNotEmpty) {
        return Advert.fromJson(data[0] as Map<String, dynamic>);
      } else if (data is Map<String, dynamic>) {
        return Advert.fromJson(data);
      }
      return null;
    } catch (e) {
      // На ошибку просто возвращаем null и объявление останется БЕЗ атрибутов
      log.d('⚠️  Failed to load attributes for advert $id: $e');
      return null;
    }
  }

  /// Загрузить атрибуты для нескольких объявлений параллельно
  static Future<Map<int, Advert>> getAdvertsWithAttributes(
    List<int> advertIds, {
    String? token,
  }) async {
    final results = <int, Advert>{};

    // Загружаем максимум 5 одновременно, чтобы не перегружать API
    const batchSize = 5;
    for (int i = 0; i < advertIds.length; i += batchSize) {
      final batch = advertIds.sublist(
        i,
        (i + batchSize > advertIds.length) ? advertIds.length : i + batchSize,
      );

      final futures = batch.map(
        (id) => getAdvertWithAttributes(id, token: token),
      );
      final adverts = await Future.wait(futures);

      for (int j = 0; j < batch.length; j++) {
        final id = batch[j];
        final advert = adverts[j];
        if (advert != null) {
          results[id] = advert;
        }
      }
    }

    return results;
  }

  /// Получить все каталоги.
  static Future<catalog_models.CatalogsResponse> getCatalogs({String? token}) =>
      CatalogApi.getCatalogs(token: token);

  /// Получить каталог с категориями по ID.
  static Future<catalog_models.CatalogWithCategories> getCatalog(
    int catalogId, {
    String? token,
  }) =>
      CatalogApi.getCatalog(catalogId, token: token);

  /// Получить категорию по ID.
  static Future<catalog_models.Category> getCategory(
    int categoryId, {
    String? token,
  }) =>
      CatalogApi.getCategory(categoryId, token: token);

  /// Поиск категорий.
  static Future<catalog_models.CategoriesResponse> searchCategories({
    required int catalogId,
    required String query,
    String? token,
  }) =>
      CatalogApi.searchCategories(
        catalogId: catalogId,
        query: query,
        token: token,
      );

  /// Получить фильтры для категории.
  static Future<MetaFiltersResponse> getMetaFilters({
    int? categoryId,
    int? catalogId,
    String? token,
  }) =>
      AttributesApi.getMetaFilters(
        categoryId: categoryId,
        catalogId: catalogId,
        token: token,
      );

  /// Создать объявление.
  static Future<Map<String, dynamic>> createAdvert(
    CreateAdvertRequest request, {
    String? token,
  }) async {
    try {
      final json = request.toJson();
      // log.d('\n🚀 SENDING TO API: POST /adverts');
      // log.d('Full JSON:');
      // log.d(json);
      if (json['attributes'] != null) {
        // log.d('\nAttributes structure:');
        // log.d('  - value_selected: ${json['attributes']['value_selected']}');
        // log.d('  - values keys: ${json['attributes']['values']?.keys.toList()}');
        if (json['attributes']['values'] != null) {
          // log.d('  - values[1048]: ${json['attributes']['values']['1048']} (Type: ${json['attributes']['values']['1048'].runtimeType})');
          // log.d('  - values[1127]: ${json['attributes']['values']['1127']}');
          // log.d('  - values[1040]: ${json['attributes']['values']['1040']}');
        }
      }

      final response = await post('/adverts', json, token: token);
      return response;
    } catch (e) {
      if (e.toString().contains('Token expired') && token != null) {
        // Попытка обновить токен и повторить запрос
        final newToken = await refreshToken(token);
        if (newToken != null) {
          return createAdvert(request, token: newToken);
        }
      }
      throw Exception('Failed to create advert: $e');
    }
  }

  /// Обновить объявление.
  static Future<Map<String, dynamic>> updateAdvert(
    int advertId,
    CreateAdvertRequest request, {
    String? token,
  }) async {
    try {
      final json = request.toJson();
      // log.d('\n🔄 SENDING TO API: PUT /adverts/$advertId');
      // log.d('Full JSON:');
      // log.d(json);
      if (json['attributes'] != null) {
        // log.d('\nAttributes structure:');
        // log.d('  - value_selected: ${json['attributes']['value_selected']}');
        // log.d('  - values keys: ${json['attributes']['values']?.keys.toList()}');
      }

      final response = await put('/adverts/$advertId', json, token: token);
      return response;
    } catch (e) {
      if (e.toString().contains('Token expired') && token != null) {
        // Попытка обновить токен и повторить запрос
        final newToken = await refreshToken(token);
        if (newToken != null) {
          return updateAdvert(advertId, request, token: newToken);
        }
      }
      throw Exception('Failed to update advert: $e');
    }
  }

  /// Обновляет access_token используя refresh_token согласно API документации v1.4+
  ///
  /// Параметры (согласно POST /auth/refresh-token):
  /// - device_name: String (обязателен) — название устройства
  /// - app_version: String (опционален) — версия приложения из pubspec.yaml
  ///
  /// Возвращает новый access_token или null если refresh_token истёк/невалиден.
  ///
  /// Обновления (согласно последней документации):
  /// - Обрабатывает refresh_expires_in для проактивного обновления refresh_token
  /// - Сохраняет оба время истечения: token_expires_at и refresh_token_expires_at
  /// - Динамически читает device_name и app_version
  /// - 401/403 → null (нужна повторная авторизация)
  ///
  /// КРИТИЧНО: Метод ИГНОРИРУЕТ параметр currentToken и используем ТОЛЬКО refresh_token из Hive.
  /// Передача access_token вместо refresh_token приведет к 401 от сервера!
  static Future<String?> refreshToken(String currentToken) async {
    try {
      // POST /auth/refresh-token  (документация API v1.4+)
      // Authorization: Bearer {refresh_token}  ← refresh_token в заголовке
      // Body: {"device_name": "...", "app_version": "..."}
      //
      // Ответ 200: {
      //   "success": true,
      //   "access_token": "...",
      //   "refresh_token": "...",     ← ротируется при каждом refresh!
      //   "token_type": "Bearer",
      //   "expires_in": 900,           ← access_token истекает в 900 сек
      //   "refresh_expires_in": 1209600 ← refresh_token истекает в 1209600 сек (14 дней)
      // }
      // Ответ 401: "Вы не авторизованы" → нужен полный login
      // Ответ 403: "Неверный токен" → нужен полный login

      // ИСПРАВЛЕНИЕ: Используем ТОЛЬКО refresh_token из Hive, никогда не используем currentToken
      final refreshTokenValue =
          HiveService.getUserData('refresh_token') as String?;
      
      // Если refresh_token не найден - это критическая ошибка
      if (refreshTokenValue == null || refreshTokenValue.isEmpty) {
        log.d(
          '❌ refreshToken: refresh_token не найден в Hive, невозможно обновить токен',
        );
        return null;
      }

      final headers = _baseHeaders();
      // Передаём REFRESH_TOKEN (не access_token) как Bearer в Authorization
      headers['Authorization'] = 'Bearer $refreshTokenValue';

      // ОБНОВЛЕНО: Получаем device_name и app_version динамически
      final deviceName = await _getDeviceName();
      final appVersion = _getAppVersion(); // из pubspec.yaml: 1.0.0

      final response = await http
          .post(
            Uri.parse('$baseUrl/auth/refresh-token'),
            headers: headers,
            // device_name обязателен согласно API документации — API отклонит запрос без него
            // app_version опционален, но рекомендуется отправлять для аналитики сервера
            body: jsonEncode({
              'device_name': deviceName,
              'app_version': appVersion,
            }),
          )
          .timeout(const Duration(seconds: 15));

      // 401 = токен истёк, 403 = токен невалиден.
      // Оба случая означают что нужна повторная авторизация (нет автоматического рефреша).
      // TokenService._doRefresh() увидит null и вызовет _notifyTokenExpired().
      if (response.statusCode == 401 || response.statusCode == 403) {
        // log.d(
        //   '🔒 refreshToken: токен истёк/невалиден (${response.statusCode}): ${response.body}',
        // );
        return null;
      }

      if (response.statusCode < 200 || response.statusCode >= 300) {
        // log.d(
        //   '❌ refreshToken: сервер вернул ${response.statusCode}: ${response.body}',
        // );
        return null;
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;

      // Проверяем флаг success
      if (data['success'] != true) {
        // log.d('❌ refreshToken: success=false: ${data['message']}');
        return null;
      }

      // Сохраняем новый access_token
      final newAccessToken = data['access_token'] as String?;
      if (newAccessToken != null && newAccessToken.isNotEmpty) {
        await HiveService.saveUserData('token', newAccessToken);

        /*
         * И В ЗАЩИЩЁННОЕ ХРАНИЛИЩЕ ТОЖЕ (правка 30.11.2026).
         *
         * Токен лежит в двух местах: в Hive, откуда его берёт почти весь
         * ApiService, и в защищённом хранилище, откуда его берёт
         * `TokenService.getCurrentToken()`. Обновляли только Hive, и после
         * первого же продления второе место оставалось со старым ключом.
         *
         * Чем это кончалось: выдача и поиск объявлений спрашивают токен
         * через `TokenService.getCurrentToken()` и уходили на сервер с
         * мёртвым ключом. Ручка поиска публичная, отказа не возвращает,
         * поэтому приложение ничего не замечало, а человек со входом
         * записывался у нас гостем. Нашли это 30.11.2026, разбирая, почему
         * в админке авторизованный человек значился гостем.
         */
        await TokenSecureStorage().saveAccessToken(newAccessToken);
        log.d(
          '✅ refreshToken: новый access_token сохранён: ${newAccessToken.substring(0, newAccessToken.length.clamp(0, 20))}...',
        );
      } else {
        log.d('❌ refreshToken: access_token не найден или пуст в ответе: $data');
        return null;
      }

      // API v1.4+: обновлённый refresh_token ротируется при каждом refresh
      // Без сохранения следующее обновление завершится 401 (старый refresh_token истёк).
      final newRefreshToken = data['refresh_token'] as String?;
      if (newRefreshToken != null && newRefreshToken.isNotEmpty) {
        await HiveService.saveUserData('refresh_token', newRefreshToken);
        await TokenSecureStorage().saveRefreshToken(newRefreshToken);
        log.d('✅ refreshToken: новый refresh_token сохранён (ротация токена)');
      } else {
        log.d('❌ refreshToken: refresh_token не найден или пуст в ответе');
        return null;
      }

      // ОБНОВЛЕНО: Сохраняем время истечения access_token для TokenService
      // Sanctum opaque токены (формат "153|abc...") НЕ являются JWT —
      // нельзя декодировать поле exp. Используем expires_in из ответа сервера.
      final expiresIn = (data['expires_in'] as num?)?.toInt() ?? 900;
      final expiresAtMs = DateTime.now()
          .add(Duration(seconds: expiresIn))
          .millisecondsSinceEpoch;
      await HiveService.saveUserData('token_expires_at', expiresAtMs);
      await TokenSecureStorage().saveTokenExpiresAt(expiresAtMs.toString());
      log.d(
        '✅ refreshToken: access_token expires_in=$expiresIn сек, истекает в '
        '${DateTime.fromMillisecondsSinceEpoch(expiresAtMs).toLocal()}',
      );

      // ОБНОВЛЕНО: Сохраняем время истечения refresh_token для проактивного обновления
      // Если refresh_token истечет, пользователь не сможет обновить access_token
      // Поэтому обновляем refresh_token за 24 часа до его истечения (при необходимости)
      final refreshExpiresIn =
          (data['refresh_expires_in'] as num?)?.toInt() ?? 1209600;
      final refreshExpiresAtMs = DateTime.now()
          .add(Duration(seconds: refreshExpiresIn))
          .millisecondsSinceEpoch;
      await HiveService.saveUserData(
        'refresh_token_expires_at',
        refreshExpiresAtMs,
      );
      await TokenSecureStorage()
          .saveRefreshTokenExpiresAt(refreshExpiresAtMs.toString());
      log.d(
        '✅ refreshToken: refresh_token expires_in=$refreshExpiresIn сек (14 дней), '
        'истекает в ${DateTime.fromMillisecondsSinceEpoch(refreshExpiresAtMs).toLocal()}',
      );

      // КРИТИЧНО: Перед возвратом проверяем что токен действительно сохранен в Hive
      final savedToken = HiveService.getUserData('token') as String?;
      if (savedToken == null || savedToken.isEmpty) {
        log.d('❌ refreshToken: КРИТИЧЕСКАЯ ОШИБКА - токен не был сохранен в Hive!');
        return null;
      }
      
      log.d('✅ refreshToken: токен успешно сохранен и готов к возврату');
      return newAccessToken;
    } catch (e) {
      // log.d('❌ refreshToken exception: $e');
      return null;
    }
  }

  /// Получает название устройства для отправки на сервер
  /// При необходимости можно использовать device_info_plus для получения реального имени
  static Future<String> _getDeviceName() async {
    try {
      // Уникальное имя устройства: модель + стабильный id установки.
      // Гарантирует уникальную идентификацию каждого физического устройства на
      // сервере, иначе устройства одной модели вытесняют друг друга при логине.
      return await DeviceInfoService.getDeviceNameForApiAsync();
    } catch (_) {
      return DeviceInfoService.getPlatformName();
    }
  }

  /// Получает версию приложения из pubspec.yaml (формат: 1.0.0)
  static String _getAppVersion() {
    // В реальном приложении используйте package_info_plus для получения версии во время выполнения
    // Для теперь используем фиксированное значение из pubspec.yaml
    return '1.0.0'; // version: 1.0.0+1 из pubspec.yaml
  }

  /// Получить главную страницу с каталогами и объявлениями
  static Future<Map<String, dynamic>> getMainContent({String? token}) async {
    try {
      return await get('/content/main', token: token);
    } catch (e) {
      throw Exception('Failed to load main content: $e');
    }
  }

  /// Сохранить просмотр объявления
  static Future<void> saveAdvertView(int advertId, {String? token}) async {
    try {
      await post('/adverts/$advertId/view', {}, token: token);
    } catch (e) {
      // log.d('Failed to save advert view: $e');
      // Не пробрасываем ошибку, так как это некритично
    }
  }

  /// Id объявлений, по которым показ («Просмотр») уже отправлен за эту сессию
  /// приложения. Нужен, чтобы прокрутка ленты и повторные ребилды карточки не
  /// слали десятки запросов: одно объявление шлёт /view не более одного раза за
  /// запуск. Дневной дедуп на пользователя всё равно есть на бэке.
  static final Set<int> _viewedAdvertIdsThisSession = <int>{};

  /// Зарегистрировать ПОКАЗ объявления (импрессия в ленте/поиске) — «Просмотр».
  /// Вызывать при показе карточки в выдаче (главная, лента категории, фильтр,
  /// строка поиска). За сессию по одному объявлению шлётся один раз.
  static Future<void> saveAdvertViewOnce(int advertId, {String? token}) async {
    if (advertId <= 0) return;
    if (!_viewedAdvertIdsThisSession.add(advertId)) return;
    await saveAdvertView(advertId, token: token);
  }

  /// Сохранить поделиться объявлением
  static Future<void> shareAdvert(int advertId, {String? token}) async {
    try {
      await post('/adverts/$advertId/share', {}, token: token);
    } catch (e) {
      // log.d('Failed to share advert: $e');
      // Не пробрасываем ошибка
    }
  }

  /// Зарегистрировать звонок по объявлению (нажатие «Позвонить»).
  /// Некритично: ошибки глушим, чтобы не мешать самому звонку.
  static Future<void> saveAdvertCall(int advertId, {String? token}) async {
    try {
      await post('/adverts/$advertId/call', {}, token: token);
    } catch (e) {
      // log.d('Failed to save advert call: $e');
    }
  }

  /// Зарегистрировать переход по объявлению (открытие/просмотр карточки).
  /// Некритично: ошибки глушим, так как это фоновая аналитика.
  static Future<void> saveAdvertClick(int advertId, {String? token}) async {
    try {
      await post('/adverts/$advertId/click', {}, token: token);
    } catch (e) {
      // log.d('Failed to save advert click: $e');
    }
  }

  /* ------------------------------------------------------------------ */
  /* Показатели товара (задача 94, 25.11.2026)                           */
  /* ------------------------------------------------------------------ */

  /// Показы товаров, уже отправленные за эту сессию приложения.
  ///
  /// Свой набор, отдельно от объявлений: номера у них совпадают сплошь и
  /// рядом, и общий набор молча съедал бы показ товара с тем же номером.
  static final Set<int> _viewedProductIdsThisSession = <int>{};

  /// Зарегистрировать ПОКАЗ товара в ленте или выдаче.
  ///
  /// За сессию по одному товару шлётся один раз, как у объявлений: прокрутка
  /// ленты туда-сюда иначе дала бы десятки запросов. Дневной дедуп на
  /// человека всё равно есть на сервере.
  static Future<void> saveProductViewOnce(int productId, {String? token}) async {
    if (productId <= 0) return;
    if (!_viewedProductIdsThisSession.add(productId)) return;

    await saveProductView(productId, token: token);
  }

  /// Сохранить просмотр товара. Ошибки глушим: это фоновая статистика, и
  /// падать из-за неё экран не должен.
  static Future<void> saveProductView(int productId, {String? token}) async {
    try {
      await post('/products/$productId/view', {}, token: token);
    } catch (e) {
      // Некритично.
    }
  }

  /// Зарегистрировать переход по товару, то есть открытие его карточки.
  static Future<void> saveProductClick(int productId, {String? token}) async {
    try {
      await post('/products/$productId/click', {}, token: token);
    } catch (e) {
      // Некритично.
    }
  }

  /// Где находится выбранный в форме адрес (задача 71, 27.11.2026).
  ///
  /// Нужно форме подачи: объявления ещё нет, координаты по нему считать
  /// некому, а метку показать надо сразу, пока человек заполняет поля.
  /// Считает сервер, не приложение: у нас нет ни справочника, ни права
  /// ходить на карты напрямую.
  static Future<MapPoint?> geoResolve({
    int? regionId,
    int? cityId,
    int? districtId,
    int? streetId,
    int? buildingId,
    String? token,
  }) async {
    try {
      final response = await post('/geo/resolve', {
        if (regionId != null) 'region_id': regionId,
        if (cityId != null) 'city_id': cityId,
        if (districtId != null) 'district_id': districtId,
        if (streetId != null) 'street_id': streetId,
        if (buildingId != null) 'building_id': buildingId,
      }, token: token);

      return MapPoint.fromJson(response['data']);
    } catch (e) {
      // Карта не обязательна для подачи: не нашлось, значит блок не
      // покажется, а точку посчитает сервер после сохранения.
      return null;
    }
  }

  /// Точки для карты выдачи (задача 71, 27.11.2026).
  ///
  /// Спрашиваем только то, что попадает в кадр: без границ первое же
  /// открытие карты вытащило бы всю площадку разом. Сервер отдаёт
  /// урезанные точки, без картинок и характеристик.
  static Future<List<MapItem>> mapPoints({
    required double north,
    required double south,
    required double east,
    required double west,
    String kind = 'all',
    int? categoryId,
    int? catalogId,
    String? query,
    String? token,

    /*
     * Сколько точек просить (правка 30.11.2026).
     *
     * Сервер отдаёт до пятисот, но столько на экране телефона не нужно:
     * они всё равно склеиваются в группы, зато карта тратит на них силы
     * при каждом движении пальца. Две сотни рисуются легко.
     */
    int limit = 200,

    /*
     * Сколько объявлений там НА САМОМ ДЕЛЕ (задача 100, 04.12.2026).
     *
     * Точек сервер отдаёт до потолка, и подпись «400 объявлений» под
     * картой в ленте означала число нарисованных меток, а не число
     * объявлений. Просим настоящее количество отдельно: это два счётных
     * запроса на сервере, и большой карте при каждом движении пальца они
     * не нужны.
     */
    bool withTotal = false,

    /// Кто продаёт: `private` или `business`. Отбор делает сервер.
    String? seller,

    /// Порядок выборки: `newest`, `oldest`, `price_desc`, `price_asc`.
    String? sort,
  }) async {
    final result = await mapPointsResult(
      north: north,
      south: south,
      east: east,
      west: west,
      kind: kind,
      categoryId: categoryId,
      catalogId: catalogId,
      query: query,
      token: token,
      limit: limit,
      withTotal: withTotal,
      seller: seller,
      sort: sort,
    );

    return result.items;
  }

  /// Номера разделов, в которых объявления на самом деле есть.
  ///
  /// ЗАЧЕМ. Полоса переключателей над картой строилась по всем каталогам
  /// площадки, и в ней висели разделы без единого объявления: человек
  /// нажимал и получал пустую карту. Пустой список значит, что ответа нет
  /// и полосу надо строить как раньше, по всем разделам.
  static Future<List<int>> mapCatalogs({String? q, String? token}) async {
    try {
      final suffix = q != null && q.trim().isNotEmpty
          ? '?q=${Uri.encodeQueryComponent(q.trim())}'
          : '';

      final response = await get('/geo/map-catalogs$suffix', token: token);
      final data = response['data'];

      if (data is! List) return const [];

      return data.whereType<num>().map((e) => e.toInt()).toList();
    } catch (e) {
      log.w('Карта: разделы с объявлениями не пришли: $e');

      return const [];
    }
  }

  /// То же, что `mapPoints`, но вместе с настоящим количеством.
  static Future<MapPointsResult> mapPointsResult({
    required double north,
    required double south,
    required double east,
    required double west,
    String kind = 'all',
    int? categoryId,
    int? catalogId,
    String? query,
    String? token,
    int limit = 200,
    bool withTotal = false,
    String? seller,
    String? sort,
    int? ownerId,
  }) async {
    try {
      final params = <String, String>{
        if (withTotal) 'with_total': '1',
        if (seller != null && seller.isNotEmpty) 'seller': seller,
        if (sort != null && sort.isNotEmpty) 'sort': sort,
        'north': north.toString(),
        'south': south.toString(),
        'east': east.toString(),
        'west': west.toString(),
        'kind': kind,
        'limit': limit.toString(),
        if (categoryId != null) 'category_id': categoryId.toString(),
        if (catalogId != null) 'catalog_id': catalogId.toString(),
        if (query != null && query.trim().isNotEmpty) 'q': query.trim(),
        // Карта одной компании (задача 103): её точки и её объявления.
        if (ownerId != null) 'owner_id': ownerId.toString(),
      };

      final suffix = params.entries
          .map((e) => '${e.key}=${Uri.encodeQueryComponent(e.value)}')
          .join('&');

      final response = await get('/geo/points?$suffix', token: token);

      final data = response['data'];

      if (data is! List) {
        log.w('Карта: сервер ответил без списка точек: $response');

        return const MapPointsResult(items: [], total: null);
      }

      final items = data.map(MapItem.fromJson).whereType<MapItem>().toList();
      final total = response['total'];

      return MapPointsResult(
        items: items,
        total: total is num ? total.toInt() : null,
        company: response['company'] == true,
      );
    } catch (e) {
      /*
       * ОШИБКУ ПИШЕМ, А НЕ ПРЯЧЕМ. Сначала здесь стоял молчаливый возврат
       * пустого списка, и неудачный запрос выглядел на экране ровно так
       * же, как «тут ничего нет»: полдня ушло на поиски того, чего не
       * было.
       */
      log.e('Карта: запрос точек не удался: $e');

      return const MapPointsResult(items: [], total: null);
    }
  }

  /// Какой адрес в этой точке: человек подвинул метку пальцем.
  ///
  /// Возвращает разобранный адрес сервера или пусто. Строку для показа
  /// человеку берём из `display`.
  static Future<Map<String, dynamic>?> geoReverse(
    double lat,
    double lon, {
    String? token,
  }) async {
    try {
      final response = await post('/geo/reverse', {
        'lat': lat,
        'lon': lon,
      }, token: token);

      final data = response['data'];

      return data is Map<String, dynamic> ? data : null;
    } catch (e) {
      return null;
    }
  }

  /// Зарегистрировать, что товаром поделились.
  static Future<void> shareProduct(int productId, {String? token}) async {
    try {
      await post('/products/$productId/share', {}, token: token);
    } catch (e) {
      // Некритично.
    }
  }

  /// Зарегистрировать звонок по товару (нажатие на номер в окне телефонов).
  static Future<void> saveProductCall(int productId, {String? token}) async {
    try {
      await post('/products/$productId/call', {}, token: token);
    } catch (e) {
      // Некритично.
    }
  }

  /// Зарегистрировать обращение по товару.
  ///
  /// source: message, manager_link, offer, response. По умолчанию переписка.
  static Future<void> saveProductContact(
    int productId, {
    String source = 'message',
    String? token,
  }) async {
    try {
      await post('/products/$productId/contact', {'source': source}, token: token);
    } catch (e) {
      // Некритично.
    }
  }

  /// Зарегистрировать контакт по объявлению (первое сообщение по объявлению
  /// или клик по внешней ссылке менеджера в магазине).
  /// source: 'message' | 'manager_link'. Некритично: ошибки глушим.
  static Future<void> saveAdvertContact(
    int advertId, {
    String? source,
    String? token,
  }) async {
    try {
      await post(
        '/adverts/$advertId/contact',
        {if (source != null) 'source': source},
        token: token,
      );
    } catch (e) {
      // log.d('Failed to save advert contact: $e');
    }
  }

  /// Отзывы на компанию (продавца). ПУБЛИЧНЫЙ список: только положительные
  /// отзывы с оценкой 4-5 (то, что видят поисковики и ИИ). С пагинацией.
  /// GET /v1/companies/{companyId}/reviews
  /// Возвращает полный ответ (data + meta/links) для постраничной подгрузки.
  static Future<Map<String, dynamic>> getCompanyReviews(
    int companyId, {
    int page = 1,
    String? token,
  }) async {
    return getWithQuery('/companies/$companyId/reviews', {
      'page': page.toString(),
    }, token: token);
  }

  /// Биллинг фид-публикации: текущая подписка и подобранный тариф.
  /// GET /v1/me/billing/subscription → { data: { is_active, subscription, suggested_tariff } }
  static Future<Map<String, dynamic>> getBillingSubscription({String? token}) async {
    return get('/me/billing/subscription', token: token);
  }

  /// Создать платёж за фид-подписку. Возвращает { data: { confirmation_url, ... } }.
  /// Пользователя ведём на confirmation_url (страница оплаты YooKassa).
  /// POST /v1/me/billing/pay
  static Future<Map<String, dynamic>> createBillingPayment({String? token}) async {
    return post('/me/billing/pay', {}, token: token);
  }

  /// Отзывы о СВОЕЙ компании для владельца (личный кабинет): ВСЕ отзывы,
  /// оценки 1-5 (включая 1-3, которых нет на публичной странице). Компания
  /// определяется по токену, поэтому companyId в пути не передаётся.
  /// GET /v1/company/reviews
  static Future<Map<String, dynamic>> getMyCompanyReviews({
    int page = 1,
    String? token,
  }) async {
    return getWithQuery('/company/reviews', {
      'page': page.toString(),
    }, token: token);
  }

  /// Оставить отзыв на компанию (продавца). Требует авторизации.
  /// Причина отказа из тела ответа, либо null если всё хорошо.
  ///
  /// ВАЖНО: `_handleResponse` при 422 НЕ бросает исключение, а возвращает тело
  /// («Don't throw exception, let calling code handle it»). Поэтому проверять
  /// успех по отсутствию исключения нельзя — надо смотреть в само тело.
  /// Из-за этого отзывы с почтой в тексте молча «отправлялись»: бэк отвечал
  /// 422 `adverts.contact_in_text`, а приложение показывало «Спасибо за отзыв!».
  ///
  /// Сначала берём первую ошибку из `errors` (она про конкретное поле и
  /// понятнее), потом общий `message`.
  static String? _reviewError(Map<String, dynamic>? data) {
    if (data == null) return null;
    if (data['success'] != false && data['errors'] == null) return null;

    final errors = data['errors'];
    if (errors is Map && errors.isNotEmpty) {
      final first = errors.values.first;
      if (first is List && first.isNotEmpty) return first.first.toString();
      if (first is String && first.trim().isNotEmpty) return first;
    }

    final message = data['message'];
    if (message is String && message.trim().isNotEmpty) return message;

    return 'Не удалось сохранить отзыв.';
  }

  /// POST /v1/companies/{companyId}/reviews
  /// null — отзыв создан. Строка — причина отказа, её нужно показать человеку.
  static Future<String?> submitCompanyReview(
    int companyId, {
    required int rating,
    String? comment,
    String? token,
    bool otKompanii = false,
  }) async {
    try {
      // Чем подписан отзыв: собой или своей компанией (17.12.2026). Право
      // подписаться компанией проверяет сервер, см. `PodpisAvtora`.
      final body = <String, dynamic>{'rating': rating, 'as_company': otKompanii};
      if (comment != null && comment.trim().isNotEmpty) {
        body['comment'] = comment.trim();
      }
      final res = await post('/companies/$companyId/reviews', body, token: token);
      return _reviewError(res);
    } catch (e) {
      log.d('Не удалось отправить отзыв о компании: $e');
      return 'Не удалось отправить отзыв. Проверьте соединение.';
    }
  }

  /// Ответ владельца компании на отзыв. Требует авторизации; компания
  /// определяется по токену (company_id отзыва == id текущего пользователя),
  /// поэтому company_id в пути не передаётся.
  /// POST /v1/company/reviews/{reviewId}/reply  тело: { comment }
  /// Возвращает тело ответа (в т.ч. `reply`, `replied_at`) при успехе,
  /// либо null при любой ошибке.
  static Future<Map<String, dynamic>?> replyCompanyReview(
    int reviewId, {
    required String comment,
    String? token,
    bool otKompanii = false,
  }) async {
    try {
      final res = await post(
        '/company/reviews/$reviewId/reply',
        {'comment': comment.trim(), 'as_company': otKompanii},
        token: token,
      );
      return res;
    } catch (e) {
      log.d('Не удалось отправить ответ на отзыв компании: $e');
      return null;
    }
  }

  /// Оставить отзыв к объявлению (после звонка).
  /// Требует авторизации: без токена бэк вернёт 401.
  /// null — отзыв создан. Строка — причина отказа, её нужно показать человеку.
  static Future<String?> submitAdvertReview(
    int advertId, {
    required int rating,
    String? comment,
    String? token,
    bool otKompanii = false,
  }) async {
    try {
      // Чем подписан отзыв: собой или своей компанией (17.12.2026).
      final body = <String, dynamic>{'rating': rating, 'as_company': otKompanii};
      if (comment != null && comment.trim().isNotEmpty) {
        body['comment'] = comment.trim();
      }
      final res =
          await post('/advertisements/$advertId/reviews', body, token: token);
      return _reviewError(res);
    } catch (e) {
      log.d('Не удалось отправить отзыв на объявление: $e');
      return 'Не удалось отправить отзыв. Проверьте соединение.';
    }
  }

  /// Изменить СВОЙ отзыв на объявление. Править может только автор — это
  /// проверяет бэк (иначе 403).
  /// PUT /v1/reviews/{reviewId}  тело: { rating, comment }
  /// null — сохранено. Строка — причина отказа (в т.ч. 422, если в тексте
  /// нашли телефон, почту или ссылку).
  static Future<String?> updateAdvertReview(
    int reviewId, {
    required int rating,
    String? comment,
    String? token,
  }) async {
    try {
      final body = <String, dynamic>{'rating': rating};
      // Пустой комментарий шлём как null — так отзыв остаётся «только оценка».
      final text = comment?.trim() ?? '';
      body['comment'] = text.isEmpty ? null : text;

      final res = await put('/reviews/$reviewId', body, token: token);
      return _reviewError(res);
    } catch (e) {
      log.d('Не удалось изменить отзыв: $e');
      return 'Не удалось сохранить. Проверьте соединение.';
    }
  }

  /// Удалить СВОЙ отзыв о компании. Удалить может только автор (иначе 403).
  /// DELETE /v1/companies/{companyId}/reviews/{reviewId}
  static Future<bool> deleteCompanyReview({
    required int companyId,
    required int reviewId,
    String? token,
  }) async {
    try {
      await delete('/companies/$companyId/reviews/$reviewId', token: token);
      return true;
    } catch (e) {
      log.d('Не удалось удалить отзыв о компании: $e');
      return false;
    }
  }

  /// Изменить СВОЙ отзыв о компании. Править может только автор.
  /// PUT /v1/companies/{companyId}/reviews/{reviewId}  тело: { rating, comment }
  /// null — сохранено. Строка — причина отказа.
  static Future<String?> updateCompanyReview({
    required int companyId,
    required int reviewId,
    required int rating,
    String? comment,
    String? token,
  }) async {
    try {
      final text = comment?.trim() ?? '';
      final body = <String, dynamic>{
        'rating': rating,
        'comment': text.isEmpty ? null : text,
      };
      final res = await put(
        '/companies/$companyId/reviews/$reviewId',
        body,
        token: token,
      );
      return _reviewError(res);
    } catch (e) {
      log.d('Не удалось изменить отзыв о компании: $e');
      return 'Не удалось сохранить. Проверьте соединение.';
    }
  }

  /// Отзывы, которые оставил ТЕКУЩИЙ пользователь (вкладка «Мои отзывы»).
  /// GET /v1/me/reviews — требует авторизации, пагинация по 20.
  /// Возвращает полный ответ (data + meta/links) для постраничной подгрузки.
  static Future<Map<String, dynamic>> getMyReviews({
    int page = 1,
    String? token,
  }) async {
    return getWithQuery('/me/reviews', {
      'page': page.toString(),
    }, token: token);
  }

  /// Отзывы, которые оставили НА ОБЪЯВЛЕНИЯ текущего пользователя
  /// (вкладка «Мои объявления»).
  /// GET /v1/me/received-reviews — требует авторизации, пагинация по 20.
  /// [advertId] сужает выборку до одного объявления — это список для владельца
  /// на карточке его собственного объявления, где публичный эндпоинт
  /// показывает только оценки 4-5, а владельцу нужны все 1-5.
  ///
  /// С [advertId] бэк отдаёт элементы В ТОЙ ЖЕ форме, что и публичный
  /// `getAdvertReviews`: в title/thumbnail автор отзыва, а не объявление.
  /// Поэтому один и тот же экран работает с обоими списками.
  static Future<Map<String, dynamic>> getReceivedReviews({
    int page = 1,
    int? advertId,
    String? token,
  }) async {
    final query = <String, String>{'page': page.toString()};
    if (advertId != null) {
      query['advert_id'] = advertId.toString();
    }

    return getWithQuery('/me/received-reviews', query, token: token);
  }

  /// Отзывы КОНКРЕТНОГО объявления (блок отзывов на карточке объявления).
  /// GET /v1/advertisements/{advertId}/reviews — публичный, пагинация по 20.
  /// В title/thumbnail приходит автор отзыва (имя и аватар).
  static Future<Map<String, dynamic>> getAdvertReviews(
    int advertId, {
    int page = 1,
    String? token,
  }) async {
    return getWithQuery('/advertisements/$advertId/reviews', {
      'page': page.toString(),
    }, token: token);
  }

  /// Ответ владельца ОБЪЯВЛЕНИЯ на отзыв. Требует авторизации; отвечать может
  /// только владелец объявления, к которому оставлен отзыв.
  /// POST /v1/reviews/{reviewId}/reply  тело: { comment }
  /// Возвращает тело ответа (в т.ч. `reply`, `replied_at`) при успехе,
  /// либо null при любой ошибке.
  static Future<Map<String, dynamic>?> replyAdvertReview(
    int reviewId, {
    required String comment,
    String? token,
    bool otKompanii = false,
  }) async {
    try {
      final res = await post(
        '/reviews/$reviewId/reply',
        {'comment': comment.trim(), 'as_company': otKompanii},
        token: token,
      );
      return res;
    } catch (e) {
      log.d('Не удалось отправить ответ на отзыв объявления: $e');
      return null;
    }
  }

  /// POST формой: поля строками плюс файлы (21.09.2026).
  ///
  /// В отличие от `uploadFile`, берёт ОБЩИЕ заголовки, включая токен
  /// корзины `X-Cart-Token`: без него сервер не узнает корзину гостя, и
  /// обложка папки ушла бы в никуда. Content-Type из общих заголовков
  /// убираем: его собирает сам MultipartRequest вместе с границей частей.
  static Future<Map<String, dynamic>> postForm(
    String endpoint, {
    Map<String, String> fields = const {},
    Map<String, String> files = const {},
  }) async {
    try {
      final headers = _baseHeaders()..remove('Content-Type');

      final token = HiveService.getUserData('token') as String?;

      if (token != null && token.isNotEmpty) {
        headers['Authorization'] = 'Bearer $token';
      }

      final request = http.MultipartRequest(
        'POST',
        Uri.parse('$baseUrl$endpoint'),
      );

      request.headers.addAll(headers);
      request.fields.addAll(fields);

      for (final entry in files.entries) {
        request.files.add(
          await http.MultipartFile.fromPath(entry.key, entry.value),
        );
      }

      final streamed = await request.send().timeout(
        const Duration(seconds: 60),
      );

      return _handleResponse(await http.Response.fromStream(streamed));
    } on http.ClientException catch (e) {
      throw Exception('Ошибка сети: ${e.message}');
    } on TimeoutException {
      throw Exception('Превышено время ожидания ответа от сервера');
    }
  }

  /// POST формой с НЕСКОЛЬКИМИ файлами в одном поле (30.12.2026).
  ///
  /// ЗАЧЕМ ОТДЕЛЬНО ОТ `postForm`. Там файлы лежат в `Map`, то есть по
  /// одному на поле. А вложения в чат уходят пачкой: человек выбирает три
  /// фотографии разом, и все они должны прийти в поле `files[]` одного
  /// запроса, иначе сервер сделает из них три сообщения.
  static Future<Map<String, dynamic>> postFormFiles(
    String endpoint, {
    Map<String, String> fields = const {},
    String fileField = 'files',
    List<String> filePaths = const [],
  }) async {
    try {
      final headers = _baseHeaders()..remove('Content-Type');

      final token = HiveService.getUserData('token') as String?;

      if (token != null && token.isNotEmpty) {
        headers['Authorization'] = 'Bearer $token';
      }

      final request = http.MultipartRequest(
        'POST',
        Uri.parse('$baseUrl$endpoint'),
      );

      request.headers.addAll(headers);
      request.fields.addAll(fields);

      for (final path in filePaths) {
        // Квадратные скобки обязательны: без них сервер видит не список
        // файлов, а одно поле, переписанное последним значением.
        request.files.add(
          await http.MultipartFile.fromPath('$fileField[]', path),
        );
      }

      /*
       * Ждём дольше обычного: двадцать пять мегабайт по мобильной связи
       * уходят не за минуту, а обрыв на середине значит, что человек
       * отправлял зря.
       */
      final streamed = await request.send().timeout(
        const Duration(minutes: 3),
      );

      return _handleResponse(await http.Response.fromStream(streamed));
    } on http.ClientException catch (e) {
      throw Exception('Ошибка сети: ${e.message}');
    } on TimeoutException {
      throw Exception('Превышено время ожидания ответа от сервера');
    }
  }

  /// Загрузить файл через multipart/form-data
  static Future<Map<String, dynamic>> uploadFile(
    String endpoint, {
    required String filePath,
    required String fieldName,
    String? token,
    /// Обычные поля формы рядом с файлом (07.10.2026): так уходит раздел
    /// сайта при подключении фида файлом.
    Map<String, String> fields = const {},
  }) async {
    // Через общий повтор, как и загрузка картинок (07.10.2026).
    //
    // Так было: запрос уходил ОДИН раз, и на просроченном токене подключение
    // фида падало с «Не удалось загрузить файл», хотя список фидов на том же
    // экране открывался. Причина: обычные запросы при 401 обновляют токен и
    // повторяются, а этот не умел ни того, ни другого.
    //
    // Параметр token больше ни на что не влияет и оставлен ради вызывающего
    // кода: токен всегда берётся из хранилища, иначе повтор ушёл бы со
    // старым, уже недействительным.
    return _retryRequest(
      () => _uploadFileRequest(endpoint, filePath, fieldName, fields),
      endpoint,
    );
  }

  static Future<Map<String, dynamic>> _uploadFileRequest(
    String endpoint,
    String filePath,
    String fieldName,
    Map<String, String> fields,
  ) async {
    try {
      // `X-Requested-With` обязателен и здесь: без него прод отвечает пустым
      // 404 на любой ручке /v1 (18.09.2026, см. defaultHeaders выше).
      final headers = {
        'X-App-Client': 'mobile',
        'Accept': 'application/json',
        'X-Requested-With': 'XMLHttpRequest',
      };

      // Токен читаем из хранилища: после обновления он лежит именно там.
      final effectiveToken = HiveService.getUserData('token') as String?;

      if (effectiveToken != null && effectiveToken.isNotEmpty) {
        headers['Authorization'] = 'Bearer $effectiveToken';
      }

      // log.d('═══════════════════════════════════════════════════════');
      // log.d('📤 MULTIPART UPLOAD REQUEST');
      // log.d('URL: $baseUrl$endpoint');
      // log.d('Field name: $fieldName');
      // log.d('File: $filePath');
      // log.d('Token provided: ${token != null}');
      // log.d('═══════════════════════════════════════════════════════');

      final request = http.MultipartRequest(
        'POST',
        Uri.parse('$baseUrl$endpoint'),
      );

      request.headers.addAll(headers);
      request.fields.addAll(fields);
      request.files.add(await http.MultipartFile.fromPath(fieldName, filePath));

      final streamedResponse = await request.send().timeout(
        const Duration(seconds: 60),
      );
      final response = await http.Response.fromStream(streamedResponse);

      return _handleResponse(response);
    } on TokenExpiredException {
      // Пробрасываем как есть: по нему `_retryRequest` понимает, что надо
      // обновить токен и повторить. Обёрнутое в общий Exception, оно
      // выглядело бы обычной ошибкой, и повтор не сработал бы.
      rethrow;
    } on RateLimitException {
      rethrow;
    } on http.ClientException catch (e) {
      throw Exception('Ошибка сети: ${e.message}');
    } on TimeoutException {
      throw Exception('Превышено время ожидания ответа от сервера');
    } catch (e) {
      throw Exception('Ошибка загрузки файла: $e');
    }
  }

  /// Загрузить картинки multipart-ом.
  ///
  /// Общий вид для всего проекта: новые файлы уходят полями `images[0]`,
  /// `images[1]`, уже сохранённые картинки — теми же полями строками с
  /// именами файлов. Порядок массива становится порядком в карточке, поэтому
  /// existingImages идут после файлов только если так задумано вызывающим
  /// кодом.
  ///
  /// ВАЖНО: сервер заменяет набор картинок целиком. Прислать одни новые файлы
  /// значит стереть прежние, и если старые надо сохранить, их имена обязаны
  /// приехать в том же запросе.
  static Future<Map<String, dynamic>> uploadImages(
    String endpoint, {
    List<String> filePaths = const [],
    List<String> existingImages = const [],
    String field = 'images',
  }) async {
    return _retryRequest(
      () => _uploadImagesRequest(endpoint, filePaths, existingImages, field),
      endpoint,
    );
  }

  static Future<Map<String, dynamic>> _uploadImagesRequest(
    String endpoint,
    List<String> filePaths,
    List<String> existingImages,
    String field,
  ) async {
    try {
      final request = http.MultipartRequest(
        'POST',
        Uri.parse('$baseUrl$endpoint'),
      );

      final token = HiveService.getUserData('token') as String?;

      // Content-Type здесь НЕ ставим: его собирает сам MultipartRequest
      // вместе с границей частей, и подмена на application/json означала бы
      // запрос, который сервер разобрать не сможет.
      request.headers.addAll({
        'Accept': 'application/json',
        // Без него прод отвечает пустым 404 (18.09.2026).
        'X-Requested-With': 'XMLHttpRequest',
        'X-App-Client': 'mobile',
        if (token != null) 'Authorization': 'Bearer $token',
      });

      var index = 0;

      for (final path in filePaths) {
        if (!await File(path).exists()) continue;

        request.files.add(
          await http.MultipartFile.fromPath('$field[$index]', path),
        );

        index++;
      }

      for (final name in existingImages) {
        if (name.isEmpty) continue;

        request.fields['$field[$index]'] = name;
        index++;
      }

      final streamed = await request.send().timeout(
        const Duration(seconds: 60),
      );

      return _handleResponse(await http.Response.fromStream(streamed));
    } on TokenExpiredException {
      rethrow;
    } on RateLimitException {
      rethrow;
    } on http.ClientException catch (e) {
      throw Exception('Ошибка сети: ${e.message}');
    } on TimeoutException {
      throw Exception('Превышено время ожидания ответа от сервера');
    }
  }

  /// Загрузить/обновить изображения для объявления
  ///
  /// Поддерживает три операции согласно документации API:
  /// 1. Загрузка новых изображений (List<String> imagePaths)
  /// 2. Сохранение существующих изображений (List<String> existingImages)
  /// 3. Удаление изображений (List<String> deleteImages)
  ///
  /// ОГРАНИЧЕНИЯ по API:
  /// - Обязательно должен быть передан хотя бы один из параметров: imagePaths или deleteImages
  /// - НЕЛЬЗЯ одновременно загружать новые и удалять: либо images, либо delete_images
  /// - Порядок изображений сохраняется как в параметре
  /// - Существующие изображения могут быть переданы как строки (имена файлов)
  static Future<Map<String, dynamic>> uploadAdvertImages(
    int advertId,
    List<String> imagePaths, {
    required String token,
    List<String>? existingImages,
    List<String>? deleteImages,
    // Упорядоченный список изображений (главная — первой). Каждый элемент —
    // либо {'path': '<локальный путь>'} для нового файла, либо
    // {'name': '<имя на сервере>'} для уже загруженного. Когда задан, порядок
    // отправки images[N] строго соответствует этому списку (сервер хранит
    // images[0] как главную и сохраняет порядок массива).
    List<Map<String, dynamic>>? orderedImages,
    Function(int uploaded, int total)? onProgress,
  }) async {
    try {
      // Валидация: должен быть хотя бы один параметр
      final hasImagesToUpload = imagePaths.isNotEmpty ||
          (existingImages?.isNotEmpty ?? false) ||
          (orderedImages?.isNotEmpty ?? false);
      final hasImagesToDelete = deleteImages?.isNotEmpty ?? false;

      if (!hasImagesToUpload && !hasImagesToDelete) {
        throw Exception(
          'Ошибка: нужно передать хотя бы один параметр (images или delete_images)',
        );
      }

      // Валидация: нельзя одновременно загружать и удалять
      if (hasImagesToUpload && hasImagesToDelete) {
        throw Exception(
          'Ошибка: нельзя одновременно загружать и удалять изображения. '
          'Выберите либо загрузку (images), либо удаление (delete_images)',
        );
      }

      final request = http.MultipartRequest(
        'POST',
        Uri.parse('$baseUrl/adverts/$advertId/images'),
      );

      // Добавить заголовки авторизации
      request.headers.addAll({
        'Authorization': 'Bearer $token',
        ...defaultHeaders,
      });

      if (orderedImages != null && orderedImages.isNotEmpty) {
        // Отправляем строго в заданном порядке: главная фотография первой,
        // новые файлы и существующие имена вперемешку по их позиции.
        int imageIndex = 0;
        for (final item in orderedImages) {
          final path = item['path'] as String?;
          final name = item['name'] as String?;
          if (path != null) {
            final file = File(path);
            if (await file.exists()) {
              request.files.add(
                await http.MultipartFile.fromPath('images[$imageIndex]', path),
              );
              imageIndex++;
            }
          } else if (name != null && name.isNotEmpty) {
            request.fields['images[$imageIndex]'] = name;
            imageIndex++;
          }
        }
      } else {
        // Обратная совместимость: сначала новые файлы, затем существующие имена.
        int imageIndex = 0;
        for (final filePath in imagePaths) {
          final file = File(filePath);

          if (await file.exists()) {
            request.files.add(
              await http.MultipartFile.fromPath(
                'images[$imageIndex]',
                filePath,
              ),
            );
            imageIndex++;
          }
        }

        if (existingImages != null && existingImages.isNotEmpty) {
          for (int i = 0; i < existingImages.length; i++) {
            request.fields['images[${imageIndex + i}]'] = existingImages[i];
          }
        }
      }

      // Добавить изображения для удаления (если требуется)
      if (deleteImages != null && deleteImages.isNotEmpty) {
        for (int i = 0; i < deleteImages.length; i++) {
          request.fields['delete_images[$i]'] = deleteImages[i];
          // log.d('🗑️ Marking for deletion: ${deleteImages[i]}');
        }
      }

      // Логирование запроса
      // log.d('════════════════════════════════════════════════════');
      // log.d('📤 MULTIPART REQUEST to /adverts/$advertId/images');
      // log.d('   Mode: ${deleteImages != null ? 'DELETE' : 'UPLOAD'}');
      // log.d('   New files: ${imagePaths.length}');
      if (existingImages != null && existingImages.isNotEmpty) {
        // log.d('   Existing: ${existingImages.length}');
      }
      if (deleteImages != null && deleteImages.isNotEmpty) {
        // log.d('   To delete: ${deleteImages.length}');
      }
      // log.d('════════════════════════════════════════════════════');

      final streamedResponse = await request.send();
      final response = await http.Response.fromStream(streamedResponse);

      // log.d('тЬЕ API Response status: ${response.statusCode}');
      // log.d('ЁЯУЛ Response body: ${response.body}');

      if (response.statusCode == 200) {
        // log.d('✅ Images operation completed successfully!');
        return jsonDecode(response.body) as Map<String, dynamic>;
      } else if (response.statusCode == 401) {
        // Токен истёк - пытаемся обновить и повторить
        // log.d('⚠️ Token expired (401), attempting to refresh...');
        final newToken = await refreshToken(token);
        if (newToken != null) {
          // log.d('✅ Token refreshed, retrying upload...');
          return uploadAdvertImages(
            advertId,
            imagePaths,
            token: newToken,
            existingImages: existingImages,
            deleteImages: deleteImages,
            orderedImages: orderedImages,
            onProgress: onProgress,
          );
        }
        throw Exception('Токен истёк и обновление не удалось');
      } else if (response.statusCode == 404) {
        throw Exception('Объявление не найдено (ID: $advertId)');
      } else if (response.statusCode == 422) {
        // Ошибка валидации - обычно это означает попытку одновременно загружать и удалять
        final errorData = jsonDecode(response.body) as Map<String, dynamic>;
        final message = errorData['message'] ?? 'Validation error';
        throw Exception('Ошибка валидации: $message');
      } else {
        throw Exception(
          'Ошибка при операции с изображениями: ${response.statusCode} - ${response.body}',
        );
      }
    } catch (e) {
      // log.d('тЭМ Error with image operation: $e');
      rethrow;
    }
  }

  /// Получить список регионов
  /// Может работать с токеном или без (параллельно для анонимных пользователей)
  static Future<List<Map<String, dynamic>>> getRegions({String? token}) =>
      GeographyApi.getRegions(token: token);

  /// Вспомогательный метод для парсинга JSON на фоновом потоке.
  /// Используется compute() для больших ответов.
  static Map<String, dynamic> _parseJsonOnBackgroundThread(String jsonString) {
    return jsonDecode(jsonString) as Map<String, dynamic>;
  }

  /// Поиск адресов по запросу.
  /// Возвращает список результатов поиска с ID region, city, street, building.
  /// Запрос идёт обычным GET с query-параметрами (q, types[], filters[]),
  /// как это делает веб-сайт. Пустые/null фильтры не отправляются.
  static Future<List<Map<String, dynamic>>> searchAddresses(
    String query, {
    String? token,
    List<String>? types,
    Map<String, dynamic>? filters,
  }) =>
      GeographyApi.searchAddresses(
        query,
        token: token,
        types: types,
        filters: filters,
      );

  /// Получить фильтры для листинга объявлений
  static Future<Map<String, dynamic>> getListingsFilterAttributes({
    required int categoryId,
    String? token,
  }) =>
      AttributesApi.getListingsFilterAttributes(
        categoryId: categoryId,
        token: token,
      );

  // ============================================================
  // Отклики на объявления (09.10.2026, задача 15).
  // Разбор: back/api/adverts/responses-api.md
  // ============================================================

  /// Откликнуться на объявление. Сервер заодно заводит сообщение автору.
  static Future<Map<String, dynamic>> submitResponse({
    required int advertId,
    required String message,
    double? price,
    String targetType = 'advert',
    String? token,
  }) =>
      ResponsesApi.submitResponse(
        advertId: advertId,
        message: message,
        price: price,
        targetType: targetType,
        token: token,
      );

  /// Мои отклики: на что откликнулся я.
  static Future<List<Map<String, dynamic>>> getMyResponses({
    String? token,
    int page = 1,
  }) =>
      ResponsesApi.getMyResponses(token: token, page: page);

  /// Отклики мне: на мои объявления.
  static Future<List<Map<String, dynamic>>> getReceivedResponses({
    String? token,
    int page = 1,
  }) =>
      ResponsesApi.getReceivedResponses(token: token, page: page);

  /// Сколько откликов на мои объявления ждут решения.
  static Future<int> getNewResponsesCount({String? token}) =>
      ResponsesApi.getNewResponsesCount(token: token);

  /// Принять (2) или отклонить (3) отклик.
  static Future<Map<String, dynamic>> updateResponseStatus({
    required int responseId,
    required int statusId,
    String? token,
  }) =>
      ResponsesApi.updateResponseStatus(
        responseId: responseId,
        statusId: statusId,
        token: token,
      );

  /// 💰 Отправить предложение цены для объявления
  static Future<Map<String, dynamic>> submitPriceOffer({
    required int advertId,
    required double price,
    required String message,
    String? token,
  }) =>
      OffersApi.submitPriceOffer(
        advertId: advertId,
        price: price,
        message: message,
        token: token,
      );

  static Future<List<Map<String, dynamic>>> getPriceOffers({
    required int advertId,
    required String advertSlug,
    String? token,
    int page = 1,
    List<String> sort = const ['new'],
  }) =>
      OffersApi.getPriceOffers(
        advertId: advertId,
        advertSlug: advertSlug,
        token: token,
        page: page,
        sort: sort,
      );

  static Future<List<Map<String, dynamic>>> getMyOffers({
    String? token,
    int page = 1,
    List<String> sort = const ['new'],
  }) =>
      OffersApi.getMyOffers(token: token, page: page, sort: sort);

  static Future<List<Map<String, dynamic>>> getOffersReceivedList({
    String? token,
    int page = 1,
    List<String> sort = const ['new'],
  }) =>
      OffersApi.getOffersReceivedList(token: token, page: page, sort: sort);

  static Future<List<Map<String, dynamic>>> getAllReceivedOffers({
    String? token,
  }) =>
      OffersApi.getAllReceivedOffers(token: token);

  /// � Обновить статус ПОЛУЧЕННОГО предложения
  /// PUT /v1/me/offers/received/{id}
  /// statusId: 2 = Цена принята, 3 = Отказ от цены
  static Future<Map<String, dynamic>> updateReceivedOfferStatus({
    required int offerId,
    required int statusId,
    String? token,
  }) async {
    try {
      final effectiveToken =
          token ?? (HiveService.getUserData('token') as String?);
      if (effectiveToken == null) {
        throw Exception('Требуется авторизация');
      }

      final body = {'offer_status_id': statusId};

      log.d(
        '🔄 Обновляем статус полученного предложения #$offerId на $statusId',
      );

      final response = await put(
        '/me/offers/received/$offerId',
        body,
        token: effectiveToken,
      );

      log.d('✅ updateReceivedOfferStatus response: $response');
      return response;
    } catch (e) {
      log.d('❌ Ошибка updateReceivedOfferStatus: $e');
      rethrow;
    }
  }

  /// �💰 Обновить статус полученного предложения цены
  /// DELETE /v1/me/offers/{id}
  /// Обновить статус ценового предложения которое я отправил
  /// Параметры:
  /// - offerId: ID предложения
  /// - statusId: ID статуса (2=Accepted, 3=Refused)
  /// - token: Bearer токен пользователя
  static Future<Map<String, dynamic>> updateOfferStatus({
    required int offerId,
    required int statusId,
    String? token,
  }) async {
    try {
      final effectiveToken =
          token ?? (HiveService.getUserData('token') as String?);
      if (effectiveToken == null) {
        throw Exception('Требуется авторизация');
      }

      final body = {'offer_status_id': statusId};

      log.d(
        '🔄 Обновляем статус своего предложения #$offerId на статус $statusId',
      );
      log.d('   Endpoint: /me/offers/$offerId');
      log.d('   Body: $body');
      log.d('   ℹ️  Это МОЕ предложение которое я отправил');

      final response = await delete(
        '/me/offers/$offerId',
        token: effectiveToken,
        body: body,
      );

      log.d('✅ API Response received:');
      log.d('   Response type: ${response.runtimeType}');
      log.d('   Response keys: ${response.keys.toList()}');
      log.d('   Full response: $response');

      // Пытаемся получить success field - может быть во вложенной структуре
      var success = response['success'];
      var message = response['message'];
      var data = response['data'];

      log.d('   success field: $success (type: ${success.runtimeType})');
      log.d(
        '   message field: $message (type: ${message?.runtimeType ?? "null"})',
      );
      log.d('   data field: $data (type: ${data?.runtimeType ?? "null"})');

      // Проверяем успешность - success может быть true или в другой структуре
      if (success == true) {
        log.d('   ✅ Статус успешно обновлен!');
        return response;
      } else if (success == false) {
        final errMsg = message ?? 'Неизвестная ошибка';
        log.d('   ❌ API вернул success=false');
        log.d('   Message: $errMsg');
        throw Exception(errMsg);
      } else {
        // success может быть null или отсутствовать
        log.d('   ⚠️ Поле success имеет неожиданное значение: $success');
        if (message != null) {
          log.d('   Message: $message');
          throw Exception(message);
        } else {
          log.d(
            '   Предположим что операция успешна (success не присутствует)',
          );
          return response;
        }
      }
    } catch (e) {
      log.d('❌ Ошибка при обновлении статуса предложения: $e');
      rethrow; // Используем rethrow вместо throw Exception для сохранения stacktrace
    }
  }

  static Future<Map<String, dynamic>> getUserProfile({
    required int userId,
    String? token,
  }) =>
      UserApi.getUserProfile(userId: userId, token: token);

  /// 📞 Получить список телефонов пользователя по ID
  /// Извлекает поле contacts из профиля пользователя и парсит телефоны
  static Future<List<String>> getUserPhones({
    required int userId,
    String? token,
  }) async {
    try {
      log.d('📞 Getting user phones for userId: $userId');

      final userProfile = await getUserProfile(userId: userId, token: token);

      if (userProfile.isEmpty) {
        log.d('⚠️ User profile is empty');
        return [];
      }

      // Парсим contacts из профиля
      final contacts = userProfile['contacts'];
      if (contacts == null) {
        log.d('⚠️ No contacts found in user profile');
        return [];
      }

      final phoneNumbers = <String>[];

      // contacts может быть Map с разными типами контактов (phone_numbers, whatsapps, telegrams и т.д.)
      if (contacts is Map<String, dynamic>) {
        // Ищем phone_numbers поле
        final phoneField = contacts['phone_numbers'] ?? contacts['phones'];

        if (phoneField is List) {
          for (final phone in phoneField) {
            if (phone is Map<String, dynamic>) {
              // Если это объект с полями (например {id: 1, phone: "+79494565667"})
              final phoneValue =
                  phone['phone'] ?? phone['number'] ?? phone['value'];
              if (phoneValue != null && phoneValue.toString().isNotEmpty) {
                phoneNumbers.add(phoneValue.toString());
              }
            } else if (phone is String && phone.isNotEmpty) {
              // Если это просто строка с номером
              phoneNumbers.add(phone);
            }
          }
        } else if (phoneField is String && phoneField.isNotEmpty) {
          // Если это одиночный номер в виде строки
          phoneNumbers.add(phoneField);
        }

        // Если не нашли phone_numbers, пробуем другие поля contact'а
        if (phoneNumbers.isEmpty) {
          final allPhones = <String>[];
          contacts.forEach((key, value) {
            if (key.contains('phone') || key == 'phone') {
              if (value is List) {
                for (final phone in value) {
                  final phoneStr = phone is Map
                      ? (phone['phone'] ?? phone['number'] ?? phone['value'])
                      : phone;
                  if (phoneStr != null && phoneStr.toString().isNotEmpty) {
                    allPhones.add(phoneStr.toString());
                  }
                }
              } else if (value is String && value.isNotEmpty) {
                allPhones.add(value);
              }
            }
          });
          phoneNumbers.addAll(allPhones);
        }
      } else if (contacts is List) {
        // Если contacts это массив объектов с телефонами
        for (final contact in contacts) {
          if (contact is Map<String, dynamic>) {
            final phone =
                contact['phone'] ?? contact['number'] ?? contact['value'];
            if (phone != null && phone.toString().isNotEmpty) {
              phoneNumbers.add(phone.toString());
            }
          } else if (contact is String && contact.isNotEmpty) {
            phoneNumbers.add(contact);
          }
        }
      }

      // Удаляем дубликаты и пустые значения
      phoneNumbers.removeWhere((p) => p.isEmpty);
      final uniquePhones = phoneNumbers.toSet().toList();

      log.d('✅ Got ${uniquePhones.length} phone numbers for user $userId');
      uniquePhones.forEach((phone) => log.d('   📱 $phone'));

      return uniquePhones;
    } catch (e) {
      log.d('❌ Error getting user phones: $e');
      return [];
    }
  }

  static Future<int> getUnreadTotal({String? token}) =>
      ChatApi.getUnreadTotal(token: token);

  static Future<List<Map<String, dynamic>>> getChats({
    int page = 1,
    String? token,
  }) =>
      ChatApi.getChats(page: page, token: token);

  static Future<List<Map<String, dynamic>>> getChatMessages(
    int chatId, {
    int page = 1,
    String? token,
  }) =>
      ChatApi.getChatMessages(chatId, page: page, token: token);

  /// Карточка одного чата: собеседник, его статус «в сети», привязка.
  static Future<Map<String, dynamic>?> getChat(
    int chatId, {
    String? token,
  }) =>
      ChatApi.getChat(chatId, token: token);

  static Future<Map<String, dynamic>> sendMessage(
    int chatId,
    String messageText, {
    String? token,
    // Откуда написано (09.10.2026, задача 15).
    String? sourceType,
    int? sourceId,
  }) =>
      ChatApi.sendMessage(chatId, messageText,
          token: token, sourceType: sourceType, sourceId: sourceId);

  static Future<int?> startChat(
    int userId,
    String messageText, {
    String? token,
    String? sourceType,
    int? sourceId,
  }) =>
      ChatApi.startChat(userId, messageText,
          token: token, sourceType: sourceType, sourceId: sourceId);

  /// 🗑️ Удалить чат
  /// DELETE /v1/chats/{chatId}
  static Future<bool> deleteChat(
    int chatId, {
    String? token,
  }) async {
    try {
      final effectiveToken =
          token ?? (HiveService.getUserData('token') as String?);
      if (effectiveToken == null) {
        throw Exception('Требуется авторизация');
      }

      log.d('🗑️ Удаляем чат #$chatId...');

      final response = await delete(
        '/chats/$chatId',
        token: effectiveToken,
      );

      log.d('✅ Ответ удаления чата: $response');
      return response['success'] == true || response['data'] != null;
    } catch (e) {
      log.d('❌ Ошибка удаления чата: $e');
      rethrow;
    }
  }

  static Future<bool> markMessageAsRead(
    int chatId,
    int messageId, {
    String? token,
  }) =>
      ChatApi.markMessageAsRead(chatId, messageId, token: token);

  /// 🗑️ Удалить объявление из избранного
  /// DELETE /v1/me/wishlist/destroy/{advertId}
  /// Параметры:
  /// - advertId: ID объявления для удаления из избранного
  /// - token: Bearer токен пользователя
  static Future<Map<String, dynamic>> removeFromWishlist({
    required int advertId,
    String? token,
  }) async {
    try {
      final effectiveToken =
          token ?? (HiveService.getUserData('token') as String?);
      if (effectiveToken == null) {
        throw Exception('Требуется авторизация');
      }

      log.d('🗑️ Удаляем объявление #$advertId из избранного...');

      final response = await delete(
        '/me/wishlist/destroy/$advertId',
        token: effectiveToken,
      );

      log.d('✅ Ответ от API: $response');
      return response;
    } catch (e) {
      log.d('❌ Ошибка удаления из избранного: $e');
      rethrow;
    }
  }

  /// 📋 Получить список доступных типов жалоб
  /// GET /content/reports?type=users
  static Future<List<Map<String, dynamic>>> getReportTypes({
    String? token,
  }) async {
    try {
      final effectiveToken =
          token ?? (HiveService.getUserData('token') as String?);
      if (effectiveToken == null) {
        throw Exception('Требуется авторизация');
      }

      log.d('📋 Получаем типы жалоб для users...');

      final response = await getWithBody(
        '/content/reports',
        {'type': 'users'},
        token: effectiveToken,
      );

      log.d('✅ Получены типы жалоб: $response');

      // Обработка ответа - проверяем различные форматы
      if (response is List) {
        // API вернул список напрямую
        return List<Map<String, dynamic>>.from(response as List);
      } else if (response is Map<String, dynamic>) {
        // API вернул Map - ищем данные в стандартных ключах
        final data = response['data'] ?? 
                     response['items'] ?? 
                     response['reports'];
        
        if (data is List) {
          return List<Map<String, dynamic>>.from(data);
        }
      }
      
      return [];
    } catch (e) {
      log.d('❌ Ошибка получения типов жалоб: $e');
      rethrow;
    }
  }

  /// 🚨 Отправить жалобу на пользователя
  /// POST /users/{id}/report
  /// report_id должен быть получен из getReportTypes()
  static Future<Map<String, dynamic>> reportUser({
    required int userId,
    required int reportId,
    String? token,
  }) async {
    try {
      final effectiveToken =
          token ?? (HiveService.getUserData('token') as String?);
      if (effectiveToken == null) {
        throw Exception('Требуется авторизация');
      }

      final body = {'report_id': reportId};

      log.d('🚨 Отправляем жалобу на пользователя #$userId (reportId: $reportId)');

      final response = await post(
        '/users/$userId/report',
        body,
        token: effectiveToken,
      );

      log.d('✅ Жалоба успешно отправлена: $response');
      return response;
    } catch (e) {
      log.d('❌ Ошибка отправки жалобы: $e');
      rethrow;
    }
  }

  /// 📢 Отправляет жалобу на объявление
  /// Эндпоинт: POST /adverts/{id}/report
  static Future<Map<String, dynamic>> reportAdvert({
    required int advertId,
    required int reportId,
    String? token,
  }) async {
    try {
      final effectiveToken =
          token ?? (HiveService.getUserData('token') as String?);
      if (effectiveToken == null) {
        throw Exception('Требуется авторизация');
      }

      final body = {'report_id': reportId};

      log.d('📢 Отправляем жалобу на объявление #$advertId (reportId: $reportId)');

      final response = await post(
        '/adverts/$advertId/report',
        body,
        token: effectiveToken,
      );

      log.d('✅ Жалоба на объявление успешно отправлена: $response');
      return response;
    } catch (e) {
      log.d('❌ Ошибка отправки жалобы на объявление: $e');
      rethrow;
    }
  }

  /// 📢 Жалоба на товар (17.09.2026).
  /// Эндпоинт: POST /products/{id}/report, тело { report_id }.
  ///
  /// Повторяет жалобу на объявление и требует входа по той же причине:
  /// анонимная жалоба это кнопка для травли конкурента, а не повод
  /// разобраться. Сервер вторую такую же жалобу не создаёт, поэтому повторное
  /// нажатие безопасно.
  static Future<Map<String, dynamic>> reportProduct({
    required int productId,
    required int reportId,
    String? message,
    String? token,
  }) async {
    final effectiveToken =
        token ?? (HiveService.getUserData('token') as String?);

    if (effectiveToken == null) {
      throw Exception('Требуется авторизация');
    }

    return post(
      '/products/$productId/report',
      {
        'report_id': reportId,
        if (message != null && message.trim().isNotEmpty)
          'message': message.trim(),
      },
      token: effectiveToken,
    );
  }

  /// 📢 Жалоба на курьера по своему заказу (18.09.2026).
  /// Эндпоинт: POST /me/orders/{id}/courier/report, тело { report_id }.
  ///
  /// Жалоба привязана к ЗАКАЗУ, а не к человеку: «опоздал» и «привёз не то»
  /// разбираются по конкретной доставке. Жаловаться может только покупатель
  /// этого заказа, это проверяет сервер.
  static Future<Map<String, dynamic>> reportCourier({
    required int orderId,
    required int reportId,
    String? message,
    String? token,
  }) async {
    final effectiveToken =
        token ?? (HiveService.getUserData('token') as String?);

    if (effectiveToken == null) {
      throw Exception('Требуется авторизация');
    }

    return post(
      '/me/orders/$orderId/courier/report',
      {
        'report_id': reportId,
        if (message != null && message.trim().isNotEmpty)
          'message': message.trim(),
      },
      token: effectiveToken,
    );
  }

  /// Универсальная загрузка причин жалоб с сервера.
  /// GET /content/reports?type={type}. Возвращает список [{id, title}].
  /// [type] — 'adverts' | 'users' | 'advert_review' | 'company_review' и т.п.
  static Future<List<Map<String, dynamic>>> getReportReasons({
    required String type,
    String? token,
  }) async {
    try {
      final response = await getWithBody(
        '/content/reports',
        {'type': type},
        token: token,
      );
      final data = response['data'] ?? response['items'] ?? response['reports'];
      if (data is List) {
        return data
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
      return [];
    } catch (e) {
      log.d('❌ Ошибка получения причин жалоб ($type): $e');
      rethrow;
    }
  }

  /// Жалоба на отзыв к объявлению.
  /// POST /v1/reviews/{reviewId}/report  тело: { report_id }
  static Future<Map<String, dynamic>> reportAdvertReview({
    required int reviewId,
    required int reportId,
    String? token,
  }) async {
    return post(
      '/reviews/$reviewId/report',
      {'report_id': reportId},
      token: token,
    );
  }

  /// Жалоба на отзыв о компании.
  /// POST /v1/companies/{companyId}/reviews/{reviewId}/report  тело: { report_id }
  static Future<Map<String, dynamic>> reportCompanyReview({
    required int companyId,
    required int reviewId,
    required int reportId,
    String? token,
  }) async {
    return post(
      '/companies/$companyId/reviews/$reviewId/report',
      {'report_id': reportId},
      token: token,
    );
  }

  /// Удалить свой отзыв к объявлению (только автор).
  /// DELETE /v1/reviews/{reviewId}. true при успехе, false при ошибке.
  static Future<bool> deleteAdvertReview({
    required int reviewId,
    String? token,
  }) async {
    try {
      await delete('/reviews/$reviewId', token: token);
      return true;
    } catch (e) {
      log.d('❌ Не удалось удалить отзыв: $e');
      return false;
    }
  }
}

/// Страница товаров со счётом найденного (14.12.2026).
///
/// Нужна поиску на главном экране: по строке «Найдено столько-то» человек
/// понимает, всю ли выдачу он видит, а товары без этого счёта считались по
/// длине первой страницы.
class ProductsPage {
  const ProductsPage({
    this.items = const <Listing>[],
    this.total = 0,
    this.lastPage = 1,
  });

  final List<Listing> items;

  /// Сколько всего нашлось, по словам сервера.
  final int total;

  /// Сколько всего страниц. По нему поиск решает, есть ли что догружать.
  final int lastPage;
}
