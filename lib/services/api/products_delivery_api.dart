// ============================================================
// Доставка публикации: группы и способы (макет 10.09.2026).
// ============================================================
//
// Ручки повторяют товарные один в один — те же действия в том же порядке,
// потому что и экран доставки повторяет экран групп товара.
//
// Документация: back/api/product-publications-api.md

import 'package:lidle/models/products/product_delivery.dart';
import 'package:lidle/services/api_service.dart';

class ProductsDeliveryApi {
  /// Вся доставка публикации: группы с их способами и способы вне групп.
  static Future<PublicationDelivery> load(int publicationId) async {
    final response = await ApiService.get(
      '/me/product-publications/$publicationId/deliveries',
    );

    return PublicationDelivery.fromJson(
      Map<String, dynamic>.from(response['data'] as Map),
    );
  }

  // ── Группы ────────────────────────────────────────────────────────

  static Future<DeliveryGroup> createGroup({
    required int publicationId,
    required String name,
    int? order,
  }) async {
    final response = await ApiService.post(
      '/me/product-publications/$publicationId/delivery-groups',
      {
        'name': name,
        if (order != null) 'order': order,
      },
    );

    return DeliveryGroup.fromJson(
      Map<String, dynamic>.from(response['data'] as Map),
    );
  }

  static Future<void> renameGroup(int groupId, String name) async {
    await ApiService.put(
      '/me/product-publications/delivery-groups/$groupId',
      {'name': name},
    );
  }

  static Future<void> deleteGroup(int groupId) async {
    await ApiService.delete('/me/product-publications/delivery-groups/$groupId');
  }

  /// Обложка группы. Одна: новая заменяет старую.
  static Future<void> uploadGroupImage(int groupId, String filePath) async {
    await ApiService.uploadFile(
      '/me/product-publications/delivery-groups/$groupId/image',
      filePath: filePath,
      fieldName: 'image',
    );
  }

  // ── Способы ───────────────────────────────────────────────────────

  static Future<DeliveryOption> createOption({
    required int publicationId,
    required String name,
    String? description,
    num? priceFrom,
    int? groupId,
    int? order,
  }) async {
    final response = await ApiService.post(
      '/me/product-publications/$publicationId/delivery-options',
      {
        'name': name,
        if (description != null) 'description': description,
        if (priceFrom != null) 'price_from': priceFrom,
        if (groupId != null) 'group_id': groupId,
        if (order != null) 'order': order,
      },
    );

    return DeliveryOption.fromJson(
      Map<String, dynamic>.from(response['data'] as Map),
    );
  }

  /// Изменить способ. Группу можно снять, прислав `groupId` = 0.
  ///
  /// Цену передаём всегда, когда её трогали: `null` здесь означает «убрать
  /// цену», а не «не менять», и различить это можно только флагом.
  static Future<void> updateOption(
    int optionId, {
    int? publicationId,
    String? name,
    String? description,
    num? priceFrom,
    bool touchPrice = false,
    int? groupId,
    int? order,
  }) async {
    await ApiService.put(
      '/me/product-publications/delivery-options/$optionId',
      {
        // Справочник доставки общий у человека (23.09.2026), а цена своя у
        // каждого места: без публикации сервер не знает, чью цену менять.
        if (publicationId != null) 'publication_id': publicationId,
        if (name != null) 'name': name,
        if (description != null) 'description': description,
        if (touchPrice) 'price_from': priceFrom,
        if (groupId != null) 'group_id': groupId,
        if (order != null) 'order': order,
      },
    );
  }

  static Future<void> deleteOption(int optionId) async {
    await ApiService.delete(
      '/me/product-publications/delivery-options/$optionId',
    );
  }

  static Future<void> uploadOptionImage(int optionId, String filePath) async {
    await ApiService.uploadFile(
      '/me/product-publications/delivery-options/$optionId/image',
      filePath: filePath,
      fieldName: 'image',
    );
  }

  // ── Службы доставки у позиций (задача 119, 14.12.2026) ────────────
  //
  // Продавец отмечает, какими службами возится каждый товар. Пустой набор
  // значит, что службами его не возят вовсе: покупателю доставка службой
  // предложена не будет.

  /// Позиции витрины со службами и список самих служб.
  static Future<DeliveryProvidersPage> providers(int publicationId) async {
    final response = await ApiService.get(
      '/me/product-publications/$publicationId/delivery-providers',
    );

    return DeliveryProvidersPage.fromJson(
      Map<String, dynamic>.from(response['data'] as Map),
    );
  }

  /// Отметить одну службу сразу у выбранных позиций.
  ///
  /// Присланный список ЗАМЕЩАЕТ прежний по этой службе: у позиций из списка
  /// она ставится, у остальных позиций витрины снимается.
  static Future<void> setProvider({
    required int publicationId,
    required String provider,
    required List<int> productIds,
  }) async {
    await ApiService.put(
      '/me/product-publications/$publicationId/delivery-providers',
      {
        'provider': provider,
        'product_ids': productIds,
      },
    );
  }
}

/// Служба доставки в списке выбора (задача 119).
class DeliveryProviderChoice {
  const DeliveryProviderChoice({
    required this.key,
    required this.title,
    this.connected = false,
    this.ready = false,
  });

  factory DeliveryProviderChoice.fromJson(Map<String, dynamic> json) {
    return DeliveryProviderChoice(
      key: (json['key'] as String?) ?? '',
      title: (json['title'] as String?) ?? '',
      connected: json['connected'] == true,
      ready: json['ready'] == true,
    );
  }

  final String key;
  final String title;

  /// Подключение заведено, пусть даже недозаполнено.
  final bool connected;

  /// Все ключи на месте, служба готова считать.
  final bool ready;
}

/// Позиция витрины со своими службами (задача 119).
class DeliveryProviderProduct {
  const DeliveryProviderProduct({
    required this.id,
    required this.name,
    this.image,
    this.price,
    this.providers = const [],
  });

  factory DeliveryProviderProduct.fromJson(Map<String, dynamic> json) {
    final providers = json['delivery_providers'];

    return DeliveryProviderProduct(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: (json['name'] as String?) ?? '',
      image: json['image'] as String?,
      price: json['price']?.toString(),
      providers: providers is List
          ? providers.map((e) => e.toString()).toList()
          : const [],
    );
  }

  final int id;
  final String name;
  final String? image;
  final String? price;
  final List<String> providers;
}

/// Ответ ручки: службы и позиции разом.
class DeliveryProvidersPage {
  const DeliveryProvidersPage({
    this.providers = const [],
    this.products = const [],
  });

  factory DeliveryProvidersPage.fromJson(Map<String, dynamic> json) {
    final providers = json['providers'];
    final products = json['products'];

    return DeliveryProvidersPage(
      providers: providers is List
          ? providers
              .whereType<Map>()
              .map((e) => DeliveryProviderChoice.fromJson(
                    Map<String, dynamic>.from(e),
                  ))
              .toList()
          : const [],
      products: products is List
          ? products
              .whereType<Map>()
              .map((e) => DeliveryProviderProduct.fromJson(
                    Map<String, dynamic>.from(e),
                  ))
              .toList()
          : const [],
    );
  }

  final List<DeliveryProviderChoice> providers;
  final List<DeliveryProviderProduct> products;
}
