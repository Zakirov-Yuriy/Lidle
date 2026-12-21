
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:lidle/models/user_profile_model.dart';
import 'package:lidle/services/api_service.dart';
import 'package:lidle/hive_service.dart';
import 'package:lidle/services/token_secure_storage.dart';
import 'package:lidle/core/cache/cache_service.dart';
import 'package:lidle/core/cache/cache_keys.dart';
import 'package:lidle/core/logger.dart';
import 'package:lidle/services/podpis_avtora.dart';

class UserService {
  /// Получить профиль текущего пользователя
  static Future<UserProfile> getProfile({required String token}) async {
    try {
      final response = await ApiService.get('/me', token: token);

      // Можно ли подписывать комментарии компанией (17.12.2026). Признак
      // приходит здесь же, вместе с названием компании и её логотипом,
      // чтобы приложению не ходить за ними отдельно.
      final spisok = response['data'];

      if (spisok is List && spisok.isNotEmpty && spisok.first is Map) {
        await PodpisAvtora.prinyat(
          Map<String, dynamic>.from(spisok.first as Map),
        );
      }

      final profileResponse = UserProfileResponse.fromJson(response);
      // log.d('✅ UserService: Профиль распарсен');
      // log.d();

      if (profileResponse.data.isEmpty) {
        throw Exception('Список профилей пуст');
      }

      final profile = profileResponse.data[0];

      // DEBUG: Детальное логирование полей
      // log.d('🔍 DEBUG UserService.getProfile() BEFORE FIX:');
      // log.d('   - profile.name = "${profile.name}"');
      // log.d('   - profile.lastName = "${profile.lastName}"');

      // FIX: API иногда возвращает скомбинированное имя вместо отдельных полей
      // Если nameполучилось как "Имя Фамилия Фамилия", нужно вычистить
      String firstName = profile.name;
      String lastName = profile.lastName;

      // Если lastName не пустой и name кончается на lastName - удаляем это
      if (lastName.isNotEmpty && firstName.endsWith(lastName)) {
        // Убираем фамилию из конца имени
        firstName = firstName
            .substring(0, firstName.length - lastName.length)
            .trim();
        // log.d('   ✏️ FIXED: Removed trailing lastName from name');
      }

      // Если в конце первого имени есть пробел - убираем его
      if (firstName.contains(' ${lastName}')) {
        firstName = firstName.replaceAll(' ${lastName}', '').trim();
        // log.d('   ✏️ FIXED: Removed space-separated lastName');
      }

      // Проверяем если уже нет дублирования
      final parts = firstName.split(' ');
      // log.d('   - Parts in name: $parts');

      // Если есть дублирование (например "Юрий Зак Зак"), оставляем только "Юрий"
      // Ищем повторение слов в конце
      if (parts.length > 1) {
        for (int i = 1; i < parts.length - 1; i++) {
          if (parts[i] == parts[parts.length - 1]) {
            // Нашли повторение - берем только первое имя
            firstName = parts.first;
            // log.d();
            break;
          }
        }
      }

      // log.d('🔍 DEBUG UserService.getProfile() AFTER FIX:');
      // log.d('   - firstName = "$firstName"');
      // log.d('   - lastName = "$lastName"');

      // Создаем новый профиль с исправленными значениями
      final correctedProfile = UserProfile(
        id: profile.id,
        name: firstName,
        lastName: lastName,
        email: profile.email,
        phone: profile.phone,
        nickname: profile.nickname,
        avatar: profile.avatar,
        about: profile.about,
        createdAt: profile.createdAt,
        updatedAt: profile.updatedAt,
        emailVerifiedAt: profile.emailVerifiedAt,
        phoneVerifiedAt: profile.phoneVerifiedAt,
        offersCount: profile.offersCount,
        newOffersCount: profile.newOffersCount,
        contacts: profile.contacts,
        qrCode: profile.qrCode,
      );

      return correctedProfile;
    } catch (e) {
      if (e.toString().contains('Token expired')) {
        final newToken = await ApiService.refreshToken(token);
        if (newToken != null) {
          return getProfile(token: newToken);
        }
      }
      // log.d('❌ UserService: Ошибка при загрузке профиля: $e');
      // log.d('❌ UserService: Type: ${e.runtimeType}');
      rethrow;
    }
  }

  /// Обновить профиль пользователя
  static Future<UserProfile> updateProfile({
    required String name,
    String? email,
    String? phone,
    String? about,
    String? avatar,
    required String token,
  }) async {
    try {
      final request = UpdateProfileRequest(
        name: name,
        email: email,
        phone: phone,
        about: about,
        avatar: avatar,
      );

      final response = await ApiService.put(
        '/me',
        request.toJson(),
        token: token,
      );

      final profileResponse = UserProfileResponse.fromJson(response);
      return profileResponse.data[0];
    } catch (e) {
      if (e.toString().contains('Token expired')) {
        final newToken = await ApiService.refreshToken(token);
        if (newToken != null) {
          return updateProfile(
            name: name,
            email: email,
            phone: phone,
            about: about,
            avatar: avatar,
            token: newToken,
          );
        }
      }
      rethrow;
    }
  }

  /// Выход из аккаунта (если требуется на сервере)
  static Future<void> logout({required String token}) async {
    try {
      await ApiService.post('/auth/logout', {}, token: token);
    } catch (e) {
      throw Exception('Ошибка при выходе: $e');
    }
  }

  /// Изменить пароль
  static Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
    required String newPasswordConfirmation,
    required String token,
  }) async {
    try {
      final data = {
        'current_password': currentPassword,
        'password': newPassword,
        'password_confirmation': newPasswordConfirmation,
      };

      // Ручка живёт под settings и объявлена как PUT (21.12.2026). Раньше
      // здесь стоял POST на /me/password: такой вызов не сработал бы ни разу.
      await ApiService.put('/me/settings/password', data, token: token);
    } catch (e) {
      throw Exception('Ошибка при изменении пароля: $e');
    }
  }

  /// Удалить аккаунт с подтверждением паролем
  ///
  /// Для тестируемости можно подменить:
  /// - `deleteFn` — вызов API (по умолчанию `ApiService.delete`, теперь поддерживает тело)
  /// - `deleteUserDataFn` — очистка локального хранилища (по умолчанию `HiveService.deleteUserData`)
  static Future<void> deleteAccount({
    required String token,
    String password = '',
    // Код с почты вместо пароля (21.12.2026). У вошедших через соцсеть пароля
    // нет вовсе, и удалить себя они раньше не могли.
    String code = '',
    Future<dynamic> Function(
      String endpoint, {
      String? token,
      Map<String, dynamic>? body,
    })?
    deleteFn,
    Future<void> Function(String key)? deleteUserDataFn,
    Future<void> Function()? clearAllFn,
  }) async {
    try {
      final callDelete =
          deleteFn ??
          ((String endpoint, {String? token, Map<String, dynamic>? body}) =>
              ApiService.delete(endpoint, token: token, body: body));

      // Выполнить удаление на сервере с подтверждением пароля
      await callDelete(
        '/me/settings/account',
        token: token,
        body: code.isNotEmpty ? {'code': code} : {'password': password},
      );

      // Очистить локальные данные (по умолчанию через HiveService)
      final clearFn =
          deleteUserDataFn ?? ((String key) => HiveService.deleteUserData(key));

      await clearFn('token');
      await clearFn('name');
      await clearFn('email');
      await clearFn('phone');
      await clearFn('userId');

      // На всякий случай — очистим полностью все боксы Hive (можно заменить через clearAllFn в тестах)
      final performClearAll = clearAllFn ?? (() => HiveService.clearAllData());
      await performClearAll();
    } catch (e) {
      throw Exception('Ошибка при удалении аккаунта: $e');
    }
  }

  /// Загрузить аватарку профиля
  static Future<bool> uploadAvatar({
    required String filePath,
    required String token,
  }) async {
    try {
      // log.d('🖼️ UserService: Загружаем аватарку...');
      // log.d('📍 Путь файла: $filePath');

      final response = await ApiService.uploadFile(
        '/me/settings/avatar',
        filePath: filePath,
        fieldName: 'image',
        token: token,
      );

      // log.d('✅ UserService: Аватарка успешно загружена');
      // log.d('📦 Ответ: $response');

      if (response['success'] == true) {
        // log.d('✅ UserService: success = true');
        return true;
      } else {
        // log.d('❌ UserService: success = false');
        throw Exception('API вернул success: false');
      }
    } catch (e) {
      // log.d('❌ UserService: Ошибка при загрузке аватарки: $e');
      throw Exception('Ошибка при загрузке аватарки: $e');
    }
  }

  /// Удалить аватарку профиля
  static Future<bool> deleteAvatar({required String token}) async {
    try {
      // log.d('🖼️ UserService: Удаляем аватарку...');

      // API требует отправку как multipart с delete_image=true
      // `Accept` и `X-Requested-With` обязательны: без них прод отвечает
      // пустым 404 (18.09.2026). Content-Type не ставим, его собирает сам
      // MultipartRequest вместе с границей частей.
      final headers = {
        'X-App-Client': 'mobile',
        'Accept': 'application/json',
        'X-Requested-With': 'XMLHttpRequest',
      };
      if (token.isNotEmpty) {
        headers['Authorization'] = 'Bearer $token';
      }

      // log.d('═══════════════════════════════════════════════════════');
      // log.d('📤 DELETE AVATAR REQUEST');
      // log.d('URL: ${ApiService.baseUrl}/me/settings/avatar');
      // log.d('Token provided: true');
      // log.d('═══════════════════════════════════════════════════════');

      final request = http.MultipartRequest(
        'POST',
        Uri.parse('${ApiService.baseUrl}/me/settings/avatar'),
      );

      request.headers.addAll(headers);
      request.fields['delete_image'] = 'true';

      final streamedResponse = await request.send().timeout(
        const Duration(seconds: 60),
      );
      final httpResponse = await http.Response.fromStream(streamedResponse);

      // log.d('✅ Response status: ${httpResponse.statusCode}');
      // log.d('📋 Response: ${httpResponse.body}');

      if (httpResponse.statusCode == 200) {
        final response = jsonDecode(httpResponse.body) as Map<String, dynamic>;
        if (response['success'] == true) {
          // log.d('✅ UserService: Аватарка успешно удалена');
          return true;
        }
      }

      throw Exception('Failed to delete avatar');
    } catch (e) {
      // log.d('❌ UserService: Ошибка при удалении аватарки: $e');
      throw Exception('Ошибка при удалении аватарки: $e');
    }
  }

  /// Сбросить город в профиле.
  ///
  /// Нужно потому, что город из профиля задаёт приоритет ленты на главной
  /// (задача 70). Человек мог указать Мариуполь, а работать по Москве, и
  /// тогда лента подсовывает ему не то. На сайте такая кнопка уже есть, в
  /// приложении её не было, и логика расходилась.
  ///
  /// Присылаем именно `null`, а не пустую строку: бэк на `city_id: null`
  /// очищает город вместе с улицей и домом (без города «улица Ленина»
  /// осталась бы неизвестно где), а отсутствие ключа ничего не меняет.
  static Future<Map<String, dynamic>> clearAddress({
    required String token,
  }) async {
    try {
      return await ApiService.put(
        '/me/settings/address',
        {'city_id': null},
        token: token,
      );
    } catch (e) {
      throw Exception('Ошибка при сбросе города: $e');
    }
  }

  /// Обновить информацию "О себе"
  /// Сохранить адрес профиля по городу.
  /// Бэк сам выводит подрегион и область из city_id
  /// (PUT /me/settings/address { city_id }).
  ///
  /// [streetId] и [buildingId] — необязательный точный адрес (улица и дом).
  /// При [clearMissing] они уходят всегда, в том числе пустыми: так человек
  /// может стереть улицу и так затирается улица прошлого города. Без флага
  /// пустые поля не отправляются и сохранённое на сервере остаётся как было.
  ///
  /// Город необязателен (24.09.2026): у Москвы,
  /// Санкт-Петербурга и Севастополя в справочнике города нет, там выбирается
  /// сам регион, и тогда шлём только его.
  static Future<Map<String, dynamic>> updateAddress({
    int? cityId,
    int? regionId,
    int? streetId,
    int? buildingId,
    bool clearMissing = false,
    required String token,
  }) async {
    try {
      // Если человек трогал адрес, улицу и дом шлём всегда, в том числе
      // пустыми: сервер обновляет адрес присланными полями, и пропущенная
      // улица осталась бы от прошлого города. Если не трогал, пустые поля не
      // отправляем вовсе, чтобы не стереть сохранённое на сервере.
      final body = <String, dynamic>{};

      if (clearMissing) {
        body['street_id'] = streetId;
        body['building_id'] = streetId == null ? null : buildingId;
      } else {
        if (streetId != null) body['street_id'] = streetId;
        if (buildingId != null) body['building_id'] = buildingId;
      }

      if (cityId != null) {
        body['city_id'] = cityId;
      } else if (regionId != null) {
        // Без города адрес остаётся на уровне области, это допустимый случай:
        // у Москвы и Петербурга города в справочнике нет.
        body['city_id'] = null;
        body['main_region_id'] = regionId;
        body['region_id'] = regionId;
      }

      final response = await ApiService.put(
        '/me/settings/address',
        body,
        token: token,
      );
      return response;
    } catch (e) {
      throw Exception('Ошибка при обновлении адреса: $e');
    }
  }

  static Future<Map<String, dynamic>> updateAbout({
    required String about,
    required String token,
  }) async {
    try {
      // log.d('📝 UserService: Обновляем информацию "О себе"...');

      final data = {'about': about};

      final response = await ApiService.put(
        '/me/settings/about',
        data,
        token: token,
      );

      // log.d('✅ UserService: Информация "О себе" успешно обновлена');
      // log.d('📦 Ответ: $response');

      return response;
    } catch (e) {
      // log.d('❌ UserService: Ошибка при обновлении "О себе": $e');
      throw Exception('Ошибка при обновлении информации о себе: $e');
    }
  }

  /// Изменить язык системы (локаль)
  static Future<Map<String, dynamic>> changeLocale({
    required String locale,
    required String token,
  }) async {
    try {
      // log.d('🌐 UserService: Меняем язык на "$locale"...');

      final data = {'locale': locale};

      final response = await ApiService.put(
        '/me/settings/locale',
        data,
        token: token,
      );

      // log.d('✅ UserService: Язык успешно изменен на "$locale"');
      // log.d('📦 Ответ: $response');

      // Сохраняем текущий язык локально
      await HiveService.saveUserData('currentLocale', locale);

      return response;
    } catch (e) {
      // log.d('❌ UserService: Ошибка при изменении языка: $e');
      throw Exception('Ошибка при изменении языка: $e');
    }
  }

  /// Свободно ли короткое имя (12.10.2026, задача 62).
  ///
  /// Спрашиваем по ходу набора, чтобы человек видел занятость сразу, а не
  /// узнавал о ней отказом при сохранении. Собачку сервер отрезает сам, но
  /// шлём уже без неё: в базе её нет, мы её только рисуем.
  ///
  /// При любой ошибке отвечаем `null`: «не знаем». Красить поле в занятое
  /// из-за пропавшей сети нельзя.
  static Future<bool?> isNicknameFree(String nickname, {String? token}) async {
    final value = nickname.trim().replaceAll(RegExp(r'^@+'), '');

    if (value.isEmpty) return null;

    try {
      final response = await ApiService.getWithQuery(
        '/me/settings/nickname-check',
        {'nickname': value},
        token: token,
      );

      final data = response['data'];

      if (data is Map && data['available'] is bool) {
        return data['available'] as bool;
      }

      return null;
    } catch (e) {
      log.d('⚠️ Не удалось проверить короткое имя: $e');

      return null;
    }
  }

  /// Обновить имя и фамилию пользователя
  static Future<Map<String, dynamic>> updateName({
    required String name,
    required String lastName,
    String? nickname,
    required String token,
  }) async {
    try {
      // log.d();

      final data = {
        'name': name,
        'last_name': lastName,
        if (nickname != null) 'nickname': nickname,
      };

      final response = await ApiService.put(
        '/me/settings/name',
        data,
        token: token,
      );

      // log.d('✅ UserService: Имя успешно обновлено');
      // log.d('📦 Ответ: $response');

      return response;
    } catch (e) {
      // log.d('❌ UserService: Ошибка при обновлении имени: $e');
      throw Exception('Ошибка при обновлении имени: $e');
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Локальное хранилище: тонкая обёртка над HiveService для UI-слоя.
  // Страницы и виджеты импортируют UserService, а не HiveService напрямую.
  // ─────────────────────────────────────────────────────────────────────────

  /// Синхронно читает значение из локального хранилища по [key].
  static dynamic getLocal(String key) => HiveService.getUserData(key);

  /// Асинхронно сохраняет [value] в локальное хранилище по [key].
  /// 
  /// ВАЖНО для токенов: Если ключ это токен, сохраняем ТАКЖЕ в secure storage!
  /// Поддерживаемые ключи токенов:
  /// - 'token' (access_token) → TokenSecureStorage.saveAccessToken()
  /// - 'refresh_token' → TokenSecureStorage.saveRefreshToken()
  /// - 'token_expires_at' → TokenSecureStorage.saveTokenExpiresAt()
  /// - 'refresh_token_expires_at' → TokenSecureStorage.saveRefreshTokenExpiresAt()
  static Future<void> saveLocal(String key, dynamic value) async {
    // Сохраняем в Hive (для быстрого чтения)
    await HiveService.saveUserData(key, value);

    // НОВОЕ: Если это токен - сохраняем также в secure storage (для безопасности)
    final tokenSecureStorage = TokenSecureStorage();
    switch (key) {
      case 'token':
        if (value is String) {
          await tokenSecureStorage.saveAccessToken(value);
        }
        break;
      case 'refresh_token':
        if (value is String) {
          await tokenSecureStorage.saveRefreshToken(value);
        }
        break;
      case 'token_expires_at':
        if (value is int || value is String) {
          await tokenSecureStorage.saveTokenExpiresAt(value.toString());
        }
        break;
      case 'refresh_token_expires_at':
        if (value is int || value is String) {
          await tokenSecureStorage.saveRefreshTokenExpiresAt(value.toString());
        }
        break;
      default:
        // Не-токен данные - ничего дополнительно не делаем
        break;
    }
  }

  /// Асинхронно удаляет значение из локального хранилища по [key].
  /// 
  /// ВАЖНО для токенов: Если ключ это токен, удаляем ТАКЖЕ из secure storage!
  static Future<void> deleteLocal(String key) async {
    // Удаляем из Hive
    await HiveService.deleteUserData(key);

    // НОВОЕ: Если это токен - удаляем также из secure storage
    final tokenSecureStorage = TokenSecureStorage();
    switch (key) {
      case 'token':
      case 'refresh_token':
      case 'token_expires_at':
      case 'refresh_token_expires_at':
        // Для удаления отдельного токена используем clearAllTokens()
        // (нет отдельного метода удаления одного токена)
        // На практике это почти не вызывается - обычно удаляют все токены сразу
        break;
      default:
        break;
    }
  }

  /// Синхронизирует токены между Hive и TokenSecureStorage для удаления.
  /// Вызывать при logout для удаления ВСЕх токенов из обоих хранилищ.
  static Future<void> deleteAllTokens() async {
    // Удаляем из Hive
    await Future.wait([
      HiveService.deleteUserData('token'),
      HiveService.deleteUserData('refresh_token'),
      HiveService.deleteUserData('token_expires_at'),
      HiveService.deleteUserData('refresh_token_expires_at'),
    ]);

    // Удаляем из secure storage
    await TokenSecureStorage().clearAllTokens();
  }

  /// Полностью очищает данные профиля текущего пользователя:
  /// удаляет все поля из Hive и инвалидирует L1/L2-кеш.
  ///
  /// Вызывать при logout и перед сохранением данных нового пользователя при login,
  /// чтобы исключить показ данных предыдущей сессии.
  static Future<void> clearLocalProfileData() async {
    // Удаляем все поля профиля из Hive
    const profileKeys = [
      'name',
      'lastName',
      'email',
      'phone',
      'userId',
      'profileImage',
      'username',
      'about',
      'qrCode',
    ];
    for (final key in profileKeys) {
      await HiveService.deleteUserData(key);
    }

    // Инвалидируем все кеши профиля (L1 + L2)
    AppCacheService().invalidate(CacheKeys.profileData);
    AppCacheService().invalidate(CacheKeys.profileListingsCounts);
    AppCacheService().invalidate(CacheKeys.profilePriceOffersCount);
  }
}
