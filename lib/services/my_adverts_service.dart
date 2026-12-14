import 'package:json_annotation/json_annotation.dart';
import 'package:lidle/models/main_content_model.dart';
import 'package:lidle/services/api_service.dart';
import 'package:lidle/core/logger.dart';

part 'my_adverts_service.g.dart';

@JsonSerializable()
class Meta {
  @JsonKey(name: 'current_page')
  final int? currentPage;
  @JsonKey(name: 'per_page')
  final int? perPage;
  @JsonKey(name: 'last_page')
  final int? lastPage;
  final int? total;

  Meta({this.currentPage, this.perPage, this.lastPage, this.total});

  factory Meta.fromJson(Map<String, dynamic> json) => _$MetaFromJson(json);
  Map<String, dynamic> toJson() => _$MetaToJson(this);
}

@JsonSerializable()
class MyAdvertsResponse {
  final List<UserAdvert> data;
  final Meta? meta;
  final int? total;

  // Convenience getters
  int? get page => meta?.currentPage;
  int? get perPage => meta?.perPage;
  int? get lastPage => meta?.lastPage;

  MyAdvertsResponse({required this.data, this.meta, this.total});

  factory MyAdvertsResponse.fromJson(Map<String, dynamic> json) =>
      _$MyAdvertsResponseFromJson(json);

  Map<String, dynamic> toJson() => _$MyAdvertsResponseToJson(this);
}

@JsonSerializable()
class CreateAdvertRequest {
  @JsonKey(name: 'category_id')
  final int categoryId;
  final String title;
  final String description;
  final int price;
  final String? address;
  @JsonKey(name: 'address_id')
  final int? addressId;
  final Map<String, dynamic>? values;
  final List<String>? images;

  CreateAdvertRequest({
    required this.categoryId,
    required this.title,
    required this.description,
    required this.price,
    this.address,
    this.addressId,
    this.values,
    this.images,
  });

  factory CreateAdvertRequest.fromJson(Map<String, dynamic> json) =>
      _$CreateAdvertRequestFromJson(json);

  Map<String, dynamic> toJson() {
    final map = _$CreateAdvertRequestToJson(this);
    // Удалить null значения
    map.removeWhere((key, value) => value == null);
    return map;
  }
}

@JsonSerializable()
class UpdateAdvertRequest {
  final String? title;
  final String? description;
  final int? price;
  final String? address;
  @JsonKey(name: 'address_id')
  final int? addressId;
  final Map<String, dynamic>? values;
  final List<String>? images;

  UpdateAdvertRequest({
    this.title,
    this.description,
    this.price,
    this.address,
    this.addressId,
    this.values,
    this.images,
  });

  factory UpdateAdvertRequest.fromJson(Map<String, dynamic> json) =>
      _$UpdateAdvertRequestFromJson(json);

  Map<String, dynamic> toJson() {
    final map = _$UpdateAdvertRequestToJson(this);
    map.removeWhere((key, value) => value == null);
    return map;
  }
}

class MyAdvertsService {
  /// Получить мета-информацию объявлений (каталоги и категории с объявлениями)
  static Future<AdvertMetaResponse> getAdvertsMeta({
    required String token,
  }) async {
    try {
      final response = await ApiService.get('/me/adverts/meta', token: token);

      return AdvertMetaResponse.fromJson(response);
    } catch (e) {
      throw Exception('Ошибка при загрузке мета-информации объявлений: $e');
    }
  }

  /// Получить список мои объявлений текущего пользователя
  static Future<MyAdvertsResponse> getMyAdverts({
    int? page,
    int? statusId,
    int? catalogId,
    int? categoryId,
    int? limit,
    bool manualOnly = false,
    required String token,
  }) async {
    try {
      final params = <String, dynamic>{};
      if (page != null) {
        params['page'] = page;
      }
      if (statusId != null) {
        params['advert_status_id'] = statusId;
      }
      if (catalogId != null) {
        params['catalog_id'] = catalogId;
      }
      if (categoryId != null) {
        params['category_id'] = categoryId;
      }
      if (limit != null) {
        params['per_page'] = limit;
      }
      // Вкладка «Все»: только созданные вручную (фидовые исключаются на бэке).
      if (manualOnly) {
        params['manual_only'] = 1;
      }

      final response = await ApiService.getWithQuery(
        '/me/adverts',
        params,
        token: token,
      );

      /*
       * ОТВЕТ БЕЗ `data` НЕ РОНЯЕМ (14.12.2026).
       *
       * Разбор ждёт список и падает приведением типа, если `data` нет
       * вовсе: «type Null is not a subtype of type List». Так случается,
       * когда вместо выдачи приходит что-то другое, например ответ про
       * непройденную проверку входа.
       *
       * Видно это было на каждом запуске приложения: проверка «есть ли у
       * человека магазин» спрашивает эту же ручку первым делом, ещё до
       * того как подтвердится токен, и писала в лог ошибку.
       *
       * Считаем такой ответ пустой выдачей, а ключи пишем в лог: по ним
       * будет понятно, что именно пришло вместо объявлений.
       */
      if (response['data'] is! List) {
        log.d(
          'Мои объявления: в ответе нет data, ключи ${response.keys.toList()}',
        );

        return MyAdvertsResponse(data: const [], total: 0);
      }

      return MyAdvertsResponse.fromJson(response);
    } catch (e) {
      throw Exception('Ошибка при загрузке объявлений: $e');
    }
  }

  /// Получить ОПУБЛИКОВАННЫЕ объявления, пришедшие из фида CRM (вкладка CRM).
  /// Это активные объявления пользователя, у которых есть связь с фидом.
  static Future<MyAdvertsResponse> getCrmPublishedList({
    int? page,
    int? limit,
    int? catalogId,
    int? categoryId,
    required String token,
  }) async {
    try {
      final params = <String, dynamic>{};
      if (page != null) {
        params['page'] = page;
      }
      if (limit != null) {
        params['per_page'] = limit;
      }
      // Фильтр по каталогу/категории, чтобы вкладка «CRM» тоже сужалась
      // по выбранному чипсу.
      if (catalogId != null) {
        params['catalog_id'] = catalogId;
      }
      if (categoryId != null) {
        params['category_id'] = categoryId;
      }

      final response = await ApiService.getWithQuery(
        '/me/adverts/crm',
        params,
        token: token,
      );

      return MyAdvertsResponse.fromJson(response);
    } catch (e) {
      throw Exception('Ошибка при загрузке CRM-объявлений: $e');
    }
  }

  /// Создать новое объявление
  static Future<MainAdvert> createAdvert({
    required int categoryId,
    required String title,
    required String description,
    required int price,
    String? address,
    int? addressId,
    Map<String, dynamic>? values,
    List<String>? images,
    required String token,
  }) async {
    try {
      final request = CreateAdvertRequest(
        categoryId: categoryId,
        title: title,
        description: description,
        price: price,
        address: address,
        addressId: addressId,
        values: values,
        images: images,
      );

      final response = await ApiService.post(
        '/me/adverts',
        request.toJson(),
        token: token,
      );

      // Проверить структуру ответа
      if (response.containsKey('data')) {
        return MainAdvert.fromJson(response['data'] as Map<String, dynamic>);
      } else {
        return MainAdvert.fromJson(response);
      }
    } catch (e) {
      throw Exception('Ошибка при создании объявления: $e');
    }
  }

  /// Обновить объявление
  static Future<MainAdvert> updateAdvert({
    required int advertId,
    String? title,
    String? description,
    int? price,
    String? address,
    int? addressId,
    Map<String, dynamic>? values,
    List<String>? images,
    required String token,
  }) async {
    try {
      final request = UpdateAdvertRequest(
        title: title,
        description: description,
        price: price,
        address: address,
        addressId: addressId,
        values: values,
        images: images,
      );

      final response = await ApiService.put(
        '/me/adverts/$advertId',
        request.toJson(),
        token: token,
      );

      if (response.containsKey('data')) {
        return MainAdvert.fromJson(response['data'] as Map<String, dynamic>);
      } else {
        return MainAdvert.fromJson(response);
      }
    } catch (e) {
      throw Exception('Ошибка при обновлении объявления: $e');
    }
  }

  /// Удалить объявление
  static Future<void> deleteAdvert({
    required int advertId,
    required String token,
  }) async {
    try {
      await ApiService.delete('/adverts/$advertId', token: token);
    } catch (e) {
      throw Exception('Ошибка при удалении объявления: $e');
    }
  }

  /// Обновить статус объявления
  static Future<void> updateAdvertStatus({
    required int advertId,
    required int statusId,
    required String token,
  }) async {
    try {
      await ApiService.put('/me/adverts/$advertId/update_status', {
        'advert_status_id': statusId,
      }, token: token);
    } catch (e) {
      throw Exception('Ошибка при обновлении статуса объявления: $e');
    }
  }

  /// Активировать объявление (изменение статуса на активный - 1)
  static Future<void> activateAdvert({
    required int advertId,
    required String token,
  }) async {
    try {
      await updateAdvertStatus(advertId: advertId, statusId: 1, token: token);
    } catch (e) {
      throw Exception('Ошибка при активации объявления: $e');
    }
  }

  /// Деактивировать объявление (изменение статуса на неактивный - 2)
  static Future<void> deactivateAdvert({
    required int advertId,
    required String token,
  }) async {
    try {
      await updateAdvertStatus(advertId: advertId, statusId: 2, token: token);
    } catch (e) {
      throw Exception('Ошибка при деактивации объявления: $e');
    }
  }

  // ============================================================
  // МОДЕРАЦИЯ ФИДОВЫХ ОБЪЯВЛЕНИЙ (вкладка CRM)
  // ============================================================

  /// Получить список объявлений НА МОДЕРАЦИИ (для вкладки CRM).
  /// Отдаёт объявления со сгенерированным ИИ текстом
  /// (name/description = черновик, который применится при публикации).
  static Future<MyAdvertsResponse> getModerationList({
    int? page,
    int? perPage,
    required String token,
    // Раздел сайта, выбранный перед автовыгрузкой (07.10.2026). Не задан —
    // сервер отдаёт объявления всех разделов, как раньше.
    int? catalogId,
    // Конкретный фид (07.10.2026): человек нажал на фид в списке и ждёт
    // объявления именно этого фида. Задан — раздел уже не нужен.
    int? feedId,
  }) async {
    try {
      final params = <String, dynamic>{};
      if (page != null) {
        params['page'] = page;
      }
      if (perPage != null) {
        params['per_page'] = perPage;
      }
      if (catalogId != null) {
        params['catalog_id'] = catalogId;
      }
      if (feedId != null) {
        params['feed_id'] = feedId;
      }

      final response = await ApiService.getWithQuery(
        '/me/adverts/moderation',
        params,
        token: token,
      );

      return MyAdvertsResponse.fromJson(response);
    } catch (e) {
      throw Exception('Ошибка при загрузке объявлений на модерации: $e');
    }
  }

  /// Опубликовать объявление с модерации.
  /// Применяет сгенерированный черновик и делает объявление активным.
  /// Публикация объявления. Возвращает тело ответа. Для фидовых объявлений при
  /// отсутствии оплаченной подписки бэк вернёт 402 с `payment_required: true`
  /// (исключение не бросается) — вызывающий код открывает экран оплаты.
  static Future<Map<String, dynamic>> publishAdvert({
    required int advertId,
    required String token,
  }) async {
    return ApiService.put(
      '/me/adverts/$advertId/publish',
      {},
      token: token,
    );
  }

  /// Обновить черновик объявления на модерации (редактирование текста).
  static Future<void> updateModerationDraft({
    required int advertId,
    required String name,
    required String description,
    required String token,
  }) async {
    try {
      await ApiService.put(
        '/me/adverts/$advertId/moderation',
        {'name': name, 'description': description},
        token: token,
      );
    } catch (e) {
      throw Exception('Ошибка при обновлении черновика: $e');
    }
  }

  /// Количество объявлений на модерации (для блокировки добавления фида).
  static Future<int> getModerationCount({
    // Токен НЕОБЯЗАТЕЛЕН (20.10.2026): если его не передали, `ApiService`
    // возьмёт актуальный из хранилища сам. Раньше экран доставал токен
    // руками и, не найдя его, молча выходил, не показывая ни плашку, ни
    // ошибку.
    String? token,
    // Раздел сайта (07.10.2026). Не задан — считаются все разделы.
    int? catalogId,
  }) async {
    try {
      final response = catalogId != null
          ? await ApiService.getWithQuery(
              '/me/adverts/moderation-count',
              {'catalog_id': catalogId},
              token: token,
            )
          : await ApiService.get(
              '/me/adverts/moderation-count',
              token: token,
            );
      return (response['count'] as int?) ?? 0;
    } catch (e) {
      throw Exception('Ошибка при получении счётчика модерации: $e');
    }
  }
}