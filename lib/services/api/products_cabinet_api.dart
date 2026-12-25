// ============================================================
// Кабинет продавца: публикации товаров, группы, позиции, бренды.
// ============================================================
//
// Экраны «Добавить товар» и «Добавить позицию» (макет 09.09.2026).
//
// Главное, что стоит помнить, читая это: ПОЗИЦИЯ ЭТО ОБЫЧНЫЙ ТОВАР. Отдельной
// ручки «создать позицию» нет, всё уходит в `/me/products` — тот же адрес,
// которым кабинет пользуется с задачи 4. Публикация и группа приезжают
// вместе с товаром тремя полями.
//
// Документация: back/api/product-publications-api.md

import 'package:lidle/core/logger.dart';
import 'package:lidle/models/filter_models.dart';
import 'package:lidle/models/products/product_publication.dart';
import 'package:lidle/services/api_service.dart';

/// Что показывать в форме позиции: поля раздела и нужны ли цвет с размерами.
///
/// Цвет и размеры это не характеристики, а собственные поля товара: из них
/// делаются варианты со своим остатком. Нужны они разделу или нет, решает
/// администратор, заводя разделу характеристики «Цвет» и «Размер», а сервер
/// присылает готовый ответ (17.09.2026). До этого форма показывала их всем
/// подряд, и продавец блюда видел «Цвет» и «Выберите размер».
class PositionForm {
  final List<Attribute> fields;
  final bool hasColors;
  final bool hasSizes;

  const PositionForm({
    required this.fields,
    required this.hasColors,
    required this.hasSizes,
  });
}

class ProductsCabinetApi {
  /// Отказ сервера превратить в исключение с понятным текстом.
  ///
  /// ApiService на 422 исключение НЕ бросает, а отдаёт тело ответа: так
  /// сделано нарочно, чтобы экраны сами решали, что показать. Для кабинета
  /// товаров это выходило боком. Сервер отказывал (например, «такой
  /// штрих-код уже стоит у товара номер 1331»), ответ никто не смотрел,
  /// форма закрывалась как при удаче, а правка не сохранялась. Человек
  /// видел молчание и думал, что сохранилось.
  ///
  /// Поэтому смотрим ответ сами: пришёл отказ — бросаем его текстом, а
  /// форма этот текст уже умеет показывать.
  static void _proveritOtvet(Map<String, dynamic> otvet, String chtoDelali) {
    final otkaz = otvet['success'] == false ||
        (otvet['errors'] is Map && (otvet['errors'] as Map).isNotEmpty) ||
        (otvet['errors'] is List && (otvet['errors'] as List).isNotEmpty);

    if (!otkaz) return;

    final soobshenie = otvet['message']?.toString().trim() ?? '';

    throw Exception(soobshenie.isEmpty ? chtoDelali : soobshenie);
  }

  // ── Публикация ────────────────────────────────────────────────────

  /// Завести публикацию. Делается сразу после выбора раздела: картинки групп
  /// и позиций заливаются на сервер, а заливать их некуда, пока публикации
  /// нет.
  static Future<ProductPublication> createPublication({
    required int categoryId,
    int? brandId,
    int? shopId,
    bool isAutoRenew = false,
  }) async {
    final response = await ApiService.post('/me/product-publications', {
      'category_id': categoryId,
      if (brandId != null) 'brand_id': brandId,
      if (shopId != null) 'shop_id': shopId,
      'is_auto_renew': isAutoRenew,
    });

    return ProductPublication.fromJson(
      Map<String, dynamic>.from(response['data'] as Map),

      // Сервер честно говорит, что точку продаж он выбрать не смог: у
      // продавца их несколько. Экран должен спросить, а не молчать.
      needsShop: response['needs_shop'] == true,
    );
  }

  /// Публикация целиком: группы с обложками и позиции внутри них.
  static Future<ProductPublication> publication(int id) async {
    final response = await ApiService.get('/me/product-publications/$id');

    return ProductPublication.fromJson(
      Map<String, dynamic>.from(response['data'] as Map),
    );
  }

  /// Изменить публикацию: бренд, автопродление, точка продаж.
  static Future<ProductPublication> updatePublication(
    int id, {
    int? categoryId,
    int? brandId,
    int? shopId,
    bool? isAutoRenew,
    List<String>? paymentMethods,
    Map<String, PaymentSetting>? paymentSettings,
  }) async {
    final response = await ApiService.put('/me/product-publications/$id', {
      if (categoryId != null) 'category_id': categoryId,
      if (brandId != null) 'brand_id': brandId,
      if (shopId != null) 'shop_id': shopId,
      if (isAutoRenew != null) 'is_auto_renew': isAutoRenew,

      // Пустой список означает «снял все галочки», поэтому шлём его, как
      // только человек трогал оплату, а не только когда что-то выбрано.
      if (paymentMethods != null) 'payment_methods': paymentMethods,

      // Настройки способов: ключ способа → куда приходят деньги.
      if (paymentSettings != null)
        'payment_settings': paymentSettings.map(
          (key, setting) => MapEntry(key, setting.toJson()),
        ),
    });

    return ProductPublication.fromJson(
      Map<String, dynamic>.from(response['data'] as Map),
    );
  }

  /// Справочник оплаты: способы и счета, куда приходят деньги.
  static Future<PaymentDictionary> paymentMethods() async {
    final response = await ApiService.get(
      '/me/product-publications/payment-methods',
    );

    final data = response['data'];

    if (data is! Map) return const PaymentDictionary();

    List<T> list<T>(dynamic raw, T Function(Map<String, dynamic>) parse) =>
        raw is List
            ? raw.whereType<Map<String, dynamic>>().map(parse).toList()
            : <T>[];

    return PaymentDictionary(
      methods: list(data['methods'], PaymentMethod.fromJson),
      accounts: list(data['accounts'], PaymentAccount.fromJson),
    );
  }

  /// Опубликовать: публикация и все её позиции уходят на витрину разом.
  ///
  /// Отказы сервера осмысленные, и их надо показывать человеку как есть:
  /// «выберите магазин» и «нет ни одной позиции» это не ошибки связи.
  static Future<ProductPublication> publish(int id) async {
    final response = await ApiService.post(
      '/me/product-publications/$id/publish',
      const {},
    );

    return ProductPublication.fromJson(
      Map<String, dynamic>.from(response['data'] as Map),
    );
  }

  // ── Группы ────────────────────────────────────────────────────────

  static Future<ProductGroup> createGroup({
    required int publicationId,
    required String name,
    int? order,
  }) async {
    final response = await ApiService.post(
      '/me/product-publications/$publicationId/groups',
      {
        'name': name,
        if (order != null) 'order': order,
      },
    );

    return ProductGroup.fromJson(
      Map<String, dynamic>.from(response['data'] as Map),
    );
  }

  static Future<ProductGroup> renameGroup(int groupId, String name) async {
    final response = await ApiService.put(
      '/me/product-publications/groups/$groupId',
      {'name': name},
    );

    return ProductGroup.fromJson(
      Map<String, dynamic>.from(response['data'] as Map),
    );
  }

  static Future<void> deleteGroup(int groupId) async {
    await ApiService.delete('/me/product-publications/groups/$groupId');
  }

  /// Обложка группы.
  ///
  /// Обложка одна: новая заменяет старую, старый файл сервер удаляет сам.
  static Future<ProductGroup> uploadGroupImage(
    int groupId,
    String filePath,
  ) async {
    final response = await ApiService.uploadFile(
      '/me/product-publications/groups/$groupId/image',
      filePath: filePath,
      fieldName: 'image',
    );

    return ProductGroup.fromJson(
      Map<String, dynamic>.from(response['data'] as Map),
    );
  }

  // ── Позиция ───────────────────────────────────────────────────────

  /// Поля формы позиции для раздела: «Тип одежды», «С принтом», «Размер».
  ///
  /// Ручка та же по смыслу, что у объявлений, и модель `Attribute` та же —
  /// поэтому форма позиции рисуется теми же виджетами, что форма подачи
  /// объявления, и выглядит для человека одинаково.
  static Future<PositionForm> positionFields(int categoryId) async {
    final response = await ApiService.getWithQuery(
      '/me/products/attributes',
      {'category_id': categoryId},
    );

    final data = response['data'];
    final meta = response['meta'];

    // Старый сервер `meta` не присылает. Тогда показываем цвет и размеры, как
    // показывали раньше: спрятать их у всех из-за отсутствующего поля значило
    // бы сломать одежду ради еды.
    final hasColors = meta is Map ? meta['has_colors'] != false : true;
    final hasSizes = meta is Map ? meta['has_sizes'] != false : true;

    if (data is! List) {
      return PositionForm(
        fields: const [],
        hasColors: hasColors,
        hasSizes: hasSizes,
      );
    }

    final fields = <Attribute>[];

    for (final item in data) {
      if (item is Map<String, dynamic>) {
        try {
          fields.add(Attribute.fromJson(item));
        } catch (e) {
          // Одно испорченное поле не должно уносить всю форму: человек
          // заполнит остальные и сохранит товар.
          log.d('Поле характеристики не разобралось: $e');
        }
      }
    }

    return PositionForm(
      fields: fields,
      hasColors: hasColors,
      hasSizes: hasSizes,
    );
  }

  /// Должности раздела для карточки сотрудника (14.09.2026).
  ///
  /// Своя ручка, а не поиск нужного поля в характеристиках товара. Раньше
  /// список брался из `positionFields()` по слову «должность» в названии, и
  /// это выходило боком: справочник должностей висит на том же разделе, что
  /// размеры и цвета, поэтому поле «Должность» вылезало в форме заведения
  /// куртки. Теперь форма товара служебные справочники не отдаёт вовсе.
  static Future<List<String>> staffPositions(int categoryId) async {
    final response = await ApiService.getWithQuery(
      '/me/product-publications/staff-positions',
      {'category_id': categoryId},
    );

    final data = response['data'];

    if (data is! List) return const [];

    return data
        .map((item) => '$item'.trim())
        .where((item) => item.isNotEmpty)
        .toList();
  }

  /// Кластеры продавца в разделе (14.09.2026).
  ///
  /// Кластер это группа позиций — «Куртки зима», «Куртки осень-весна».
  /// Отдельная ручка, потому что здесь нужны группы ВСЕХ витрин продавца в
  /// этом разделе, а публикация отдаёт только свои: у человека в одном
  /// разделе бывает несколько витрин, по одной на бренд.
  static Future<List<ProductCluster>> clusters(int categoryId) async {
    final response = await ApiService.getWithQuery(
      '/me/product-publications/clusters',
      {'category_id': categoryId},
    );

    final data = response['data'];

    if (data is! List) return const [];

    return data
        .whereType<Map<String, dynamic>>()
        .map(ProductCluster.fromJson)
        .toList();
  }

  /// Перенести позиции в другой кластер.
  ///
  /// Можно одну, можно несколько, можно весь кластер разом: сервер принимает
  /// список. Вместе с группой позиция меняет и витрину, которой принадлежит
  /// кластер.
  /// Перенести позиции в кластер.
  ///
  /// Пустой `groupId` означает «вынуть из кластера» (15.12.2026): позиция
  /// остаётся в своей витрине сама по себе.
  static Future<void> moveToCluster({
    required int? groupId,
    required List<int> productIds,
  }) async {
    final response = await ApiService.post(
      '/me/product-publications/clusters/move',
      {'group_id': groupId, 'product_ids': productIds},
    );

    if (response['success'] != true) {
      throw Exception('${response['message'] ?? 'Не получилось перенести'}');
    }
  }

  /// Завести позицию. Это обычный товар: `/me/products`.
  /// Справочник цветов. Ведёт его администратор, один на всю площадку.
  static Future<List<ProductColor>> colors() async {
    final response = await ApiService.get('/me/products/colors');
    final data = response['data'];

    if (data is! List) return const [];

    return data
        .whereType<Map<String, dynamic>>()
        .map(ProductColor.fromJson)
        .toList();
  }

  /// Справочник размеров.
  ///
  /// Таблица одна на всё, поэтому тип написан прямо в названии: «Обувь 42»,
  /// «Рост 104 см». Приложение ничего не разбирает и показывает как есть.
  static Future<List<ProductDimension>> dimensions() async {
    final response = await ApiService.get('/me/products/dimensions');
    final data = response['data'];

    if (data is! List) return const [];

    return data
        .whereType<Map<String, dynamic>>()
        .map(ProductDimension.fromJson)
        .toList();
  }

  /// Варианты модели: та же карточка товара, но с вариантами внутри.
  ///
  /// Отдельной ручки списка нет намеренно: варианты приезжают вместе с
  /// моделью, и спрашивать их вторым запросом значит показать человеку
  /// карточку, которая на секунду противоречит сама себе.
  static Future<ProductPosition?> withVariants(int productId) async {
    final response = await ApiService.get('/me/products/$productId');
    final data = response['data'];

    if (data is! Map<String, dynamic>) return null;

    return ProductPosition.fromJson(data);
  }

  /*
   * НАЙТИ СВОЙ ТОВАР ПО КОДУ (задача 38, 23.12.2026).
   *
   * Ищем по ВСЕМ товарам продавца, во всех его точках продаж, а не только в
   * открытой витрине: продавец сканирует упаковку и хочет знать, заведена ли
   * она у него вообще.
   *
   * Сервер ищет той же строкой, что и обычный поиск кабинета: по названию
   * вхождением, а по артикулу, штрих-коду и внутреннему номеру точным
   * совпадением. Код это номер, и похожесть по нему вернула бы половину
   * магазина.
   *
   * Берём первое совпадение: два товара с одним кодом в одной точке продаж
   * сервер не даст завести, а по разным точкам сканеру всё равно, карточка
   * по сути одна.
   */
  static Future<Map<String, dynamic>?> naytiPoKodu(String kod) async {
    final response = await ApiService.get(
      '/me/products?search=${Uri.encodeQueryComponent(kod)}&per_page=5',
    );

    final data = response['data'];

    if (data is! List || data.isEmpty) return null;

    for (final item in data) {
      if (item is! Map) continue;

      final tovar = Map<String, dynamic>.from(item);

      // Сервер мог найти товар и по названию: оно ищется вхождением, и
      // слово «1234» в названии тоже совпадёт. Нам нужен именно код.
      final shtrih = '${tovar['barcode'] ?? ''}'.trim();
      final nomer = '${tovar['shop_code'] ?? ''}'.trim();

      if (shtrih == kod || nomer == kod) return tovar;
    }

    return null;
  }

  /// Размеры товара ОДНИМ запросом.
  ///
  /// Присылаем полный список: чего нет — сервер заведёт, снятое уберёт,
  /// остальное не тронет. По одному размеру нельзя: ограничитель пускает пять
  /// действий в минуту, а размеров у вещи бывает девять, и сохранение
  /// обрывалось на середине с «429 Too Many Requests» (14.09.2026).
  ///
  /// Возвращает номера размеров, которые сервер НЕ убрал, потому что их уже
  /// заказывали: о них надо сказать человеку, а не молчать.
  static Future<List<int>> syncSizes(
    int productId, {
    required List<int> sizes,
    int? colorId,
    num? price,
    int? stockQuantity,
  }) async {
    final response = await ApiService.post('/me/products/$productId/variants', {
      'sizes': sizes,
      if (colorId != null) 'color_id': colorId,
      if (price != null) 'price': price,
      if (stockQuantity != null) 'stock_quantity': stockQuantity,
    });

    if (response['success'] != true) {
      throw Exception('${response['message'] ?? 'Не получилось сохранить размеры'}');
    }

    final data = response['data'];
    final kept = data is Map ? data['kept_ordered'] : null;

    if (kept is! List) return const [];

    return kept.map((item) => item is int ? item : int.tryParse('$item')).whereType<int>().toList();
  }

  /// Завести вариант модели: цвет плюс размер.
  ///
  /// Это тот же товар, что и позиция, только с родителем. Раздел, витрину и
  /// папку сервер берёт у модели — присылать их незачем.
  static Future<int> createVariant({
    required int parentId,
    required int categoryId,
    required String name,
    required num price,
    required int stockQuantity,
    int? colorId,
    int? dimensionId,
    String? sku,
  }) async {
    final response = await ApiService.post('/me/products', {
      'parent_id': parentId,
      'category_id': categoryId,
      'name': name,
      'price': price,
      'stock_quantity': stockQuantity,
      if (colorId != null) 'color_id': colorId,
      if (dimensionId != null) 'dimension_id': dimensionId,
      if (sku != null && sku.isNotEmpty) 'sku': sku,
    });

    if (response['success'] != true) {
      throw Exception('${response['message'] ?? 'Не получилось сохранить вариант'}');
    }

    final data = response['data'];

    return data is Map && data['id'] is int ? data['id'] as int : 0;
  }

  static Future<int> createPosition({
    required int publicationId,
    required int categoryId,
    required String name,
    required num price,
    required int stockQuantity,
    int? groupId,
    int? position,
    int? brandId,
    int? colorId,
    String? description,
    Map<String, dynamic>? attributes,

    /// Взять фотографии у этого своего товара (14.09.2026).
    ///
    /// Нужно кнопке «Сохранить как новый товар»: вторая куртка того же
    /// фасона другого цвета обходится теми же снимками, пока продавец не
    /// загрузит свои. Копируются имена файлов, а не сами файлы.
    int? copyImagesFrom,

    /// Службы доставки позиции (задача 119, 14.12.2026): `cdek`, `yandex`,
    /// `ozon`, `dellin`. Пустой список значит, что службами эту позицию не
    /// возят. null означает «не трогать набор».
    List<String>? deliveryProviders,

    /// Коды товара (задача 38, 23.12.2026): штрих-код с упаковки и
    /// внутренний номер товара в магазине. Пустые не шлём вовсе: у
    /// большинства товаров их нет.
    String? barcode,
    String? shopCode,
  }) async {
    final response = await ApiService.post('/me/products', {
      'publication_id': publicationId,
      if (copyImagesFrom != null) 'copy_images_from': copyImagesFrom,
      if (groupId != null) 'group_id': groupId,
      if (position != null) 'position': position,
      'category_id': categoryId,
      'name': name,
      if (description != null && description.isNotEmpty)
        'description': description,
      'price': price,
      'stock_quantity': stockQuantity,
      if (brandId != null) 'brand_id': brandId,
      if (colorId != null) 'color_id': colorId,
      if (attributes != null) 'attributes': attributes,
      if (deliveryProviders != null) 'delivery_providers': deliveryProviders,
      if (barcode != null && barcode.isNotEmpty) 'barcode': barcode,
      if (shopCode != null && shopCode.isNotEmpty) 'shop_code': shopCode,
    });

    _proveritOtvet(response, 'Не получилось завести позицию');

    final data = response['data'];

    return data is Map && data['id'] is int ? data['id'] as int : 0;
  }

  /// Картинки позиции. Ручка та же, что у товаров кабинета с задачи 4.
  ///
  /// Сервер заменяет набор целиком, поэтому уже сохранённые картинки, если их
  /// надо оставить, приезжают именами в том же запросе.
  static Future<void> uploadPositionImages(
    int productId,
    List<String> filePaths, {
    List<String> keep = const [],
  }) async {
    if (filePaths.isEmpty && keep.isEmpty) return;

    await ApiService.uploadImages(
      '/me/products/$productId/images',
      filePaths: filePaths,
      existingImages: keep,
    );
  }

  static Future<void> updatePosition(
    int productId, {
    String? name,
    num? price,
    int? stockQuantity,
    int? groupId,
    int? position,
    int? brandId,
    int? colorId,
    String? description,
    Map<String, dynamic>? attributes,

    /// Службы доставки позиции (задача 119, 14.12.2026). null значит «не
    /// трогать», пустой список — «службами не возим».
    List<String>? deliveryProviders,

    /// Вынуть позицию из кластера (15.12.2026).
    ///
    /// Отдельным признаком, потому что «не трогать группу» и «убрать из
    /// группы» это разные вещи, а пустой `groupId` означает первое.
    bool sbrositGruppu = false,

    /// Коды товара (задача 38, 23.12.2026): штрих-код с упаковки и
    /// внутренний номер в магазине.
    ///
    /// Здесь, в отличие от заведения, ПУСТАЯ строка осмысленна: она значит
    /// «стереть код». Поэтому шлём всё, что не `null`, включая пустое.
    String? barcode,
    String? shopCode,

    /// Код маркировки «Честный знак» (25.12.2026). Пустая строка так же
    /// значит «стереть код».
    String? markingCode,

    /// Состояние товара: 1 в продаже, 2 снят, 3 в архиве.
    ///
    /// Нужен, чтобы вернуть карточку из архива: кончившийся маркированный
    /// товар уходит туда сам, а обратно его выводит продавец, указав новый
    /// остаток.
    int? status,
  }) async {
    final otvet = await ApiService.put('/me/products/$productId', {
      if (name != null) 'name': name,
      if (description != null) 'description': description,
      if (price != null) 'price': price,
      if (stockQuantity != null) 'stock_quantity': stockQuantity,
      if (groupId != null)
        'group_id': groupId
      else if (sbrositGruppu)
        'group_id': null,
      if (position != null) 'position': position,
      if (brandId != null) 'brand_id': brandId,
      if (colorId != null) 'color_id': colorId,
      if (attributes != null) 'attributes': attributes,
      if (deliveryProviders != null) 'delivery_providers': deliveryProviders,
      if (barcode != null) 'barcode': barcode,
      if (shopCode != null) 'shop_code': shopCode,
      if (markingCode != null) 'marking_code': markingCode,
      if (status != null) 'status': status,
    });

    _proveritOtvet(otvet, 'Не получилось сохранить позицию');
  }

  /// Удалить позицию. Это обычный товар: `/me/products/{id}`.
  ///
  /// Заказанный товар сервер удалять отказывается и отвечает понятным
  /// текстом: в заказе покупателя лежит ссылка на него.
  /// Поправить вариант: цена, остаток, цвет, размер.
  ///
  /// Отдельно от `updatePosition`, чтобы не тащить в форму варианта поля
  /// модели: название и описание у вариантов общие, они живут в модели.
  static Future<void> updateVariant(
    int productId, {
    num? price,
    int? stockQuantity,
    int? colorId,
    int? dimensionId,
  }) async {
    final response = await ApiService.put('/me/products/$productId', {
      if (price != null) 'price': price,
      if (stockQuantity != null) 'stock_quantity': stockQuantity,
      if (colorId != null) 'color_id': colorId,
      if (dimensionId != null) 'dimension_id': dimensionId,
    });

    if (response['success'] != true) {
      throw Exception('${response['message'] ?? 'Не получилось сохранить вариант'}');
    }
  }

  static Future<void> deletePosition(int productId) async {
    await ApiService.delete('/me/products/$productId');
  }

  // ── Бренды ────────────────────────────────────────────────────────

  /// Поиск по мере ввода.
  static Future<List<ProductBrand>> brands({String? search}) async {
    final response = await ApiService.getWithQuery('/me/brands', {
      if (search != null && search.isNotEmpty) 'search': search,
    });

    final data = response['data'];

    if (data is! List) return const [];

    return data
        .whereType<Map<String, dynamic>>()
        .map(ProductBrand.fromJson)
        .toList();
  }

  /// Мои бренды В ЭТОМ РАЗДЕЛЕ, с числом товаров в каждом.
  ///
  /// У продавца бывает несколько брендов, и в каждом свои товары (решение
  /// заказчика от 09.09.2026). Выбор бренда на экране публикации переключает
  /// витрину: открывается то, что под этим брендом уже заведено.
  ///
  /// Раздел обязателен. Без него, зайдя в «Мужскую одежду», продавец видел
  /// бренды своих автозапчастей — так и было 10.09.2026.
  static Future<List<ProductBrand>> myBrands({required int categoryId}) async {
    final response = await ApiService.getWithQuery('/me/brands/mine', {
      'category_id': '$categoryId',
    });

    final data = response['data'];

    if (data is! List) return const [];

    return data
        .whereType<Map<String, dynamic>>()
        .map(ProductBrand.fromJson)
        .toList();
  }

  /// Кнопка «Создать» у бренда.
  ///
  /// Бренд с таким же названием сервер не заводит второй раз, а возвращает
  /// существующий. Для экрана разницы нет: в обоих случаях приходит бренд,
  /// который надо подставить в поле.
  static Future<ProductBrand> createBrand(String name) async {
    final response = await ApiService.post('/me/brands', {'name': name});

    return ProductBrand.fromJson(
      Map<String, dynamic>.from(response['data'] as Map),
    );
  }

  // ── Товары одной загрузки (23.12.2026) ─────────────────────────────
  //
  // Товары, приехавшие прайсом, не принадлежат ни одной витрине: импорт
  // кладёт их прямо в общий список продавца, минуя публикации с кластерами.
  // Поэтому и понадобился отбор по номеру загрузки: иначе показать их в
  // приложении было нечем.

  /// Товары, которые привезла загрузка и которые ещё ждут публикации.
  ///
  /// ТОЛЬКО НЕОПУБЛИКОВАННЫЕ (решение заказчика, 25.12.2026). Экран
  /// устроен как у объявлений из фида: человек смотрит, что приехало,
  /// отмечает нужное и публикует, а опубликованное с экрана исчезает. Их
  /// место дальше в общем списке товаров продавца.
  ///
  /// [vse] показывает всё, что привезла загрузка, включая опубликованное:
  /// пригодится, если понадобится полный состав.
  static Future<List<Map<String, dynamic>>> tovaryZagruzki(
    int feedId, {
    bool tolkoZhdushchie = true,
  }) async {
    final List<Map<String, dynamic>> vse = [];
    int stranica = 1;

    // Статус 0 это «ждёт публикации», тот самый, с которым товары приезжают
    // из прайса.
    final otbor = tolkoZhdushchie ? '&status=0' : '';

    while (true) {
      final otvet = await ApiService.get(
        '/me/products?feed_id=$feedId$otbor&per_page=100&page=$stranica',
      );

      final data = otvet['data'];

      if (data is! List || data.isEmpty) break;

      vse.addAll(data.whereType<Map>().map(Map<String, dynamic>.from));

      // Предохранитель от бесконечного круга: сервер мог не прислать
      // разметку страниц, и тогда конец определяем по короткой странице.
      if (data.length < 100 || stranica >= 100) break;

      stranica++;
    }

    return vse;
  }

  /// Свои товары по состоянию: 0 ждёт публикации, 1 в продаже, 2 снят.
  ///
  /// Нужен экрану «Мои объявления»: заказчик попросил показывать там и
  /// товары, вперемешку с объявлениями (25.12.2026).
  ///
  /// ОТБОР ПО РАЗДЕЛУ ОБЯЗАТЕЛЕН (правка 25.12.2026). Сначала товары
  /// показывались все, какой бы раздел ни был выбран, и человек, открыв
  /// недвижимость, видел под гаражами свои футболки. Теперь раздел
  /// передаётся, и в чужом разделе товаров просто нет.
  static Future<SpisokTovarov> moiTovary(
    int? status, {
    int skolko = 50,
    int? razdel,
    bool tolkoIzZagruzok = false,

    /// Какую страницу просим. Список кабинета подгружает товары по мере
    /// прокрутки, как и объявления (25.12.2026).
    int stranica = 1,
  }) async {
    try {
      // Раздел тот же, что у объявлений: справочник один, просто у товаров
      // в нём свои ветки. Выбрана недвижимость, значит товаров не будет
      // вовсе, и это правильно.
      final poRazdelu = razdel == null ? '' : '&category_id=$razdel';

      // Вкладка «CRM»: то, что приехало загрузкой, а не заведено руками.
      final izZagruzok = tolkoIzZagruzok ? '&only_feed=1' : '';

      // Состояние может быть не задано: вкладка «CRM» показывает всё
      // пришедшее загрузкой, и в продаже, и ждущее публикации, и снятое.
      final poSostoyaniyu = status == null ? '' : '&status=$status';

      final otvet = await ApiService.get(
        '/me/products?per_page=$skolko&page=$stranica'
        '$poSostoyaniyu$poRazdelu$izZagruzok',
      );

      final data = otvet['data'];

      if (data is! List) return const SpisokTovarov([], 0);

      final spisok = data
          .whereType<Map>()
          .map(Map<String, dynamic>.from)
          .toList();

      // Сколько ВСЕГО таких товаров, а не сколько влезло на страницу.
      // Подпись вкладки обещает общее число, и складывать её из длины
      // списка нельзя: страница отдаёт пятьдесят позиций, а их может быть
      // пятьсот. Поймали 25.12.2026.
      final meta = otvet['meta'];
      final vsego = meta is Map && meta['total'] is int
          ? meta['total'] as int
          : spisok.length;

      return SpisokTovarov(spisok, vsego);
    } catch (_) {
      // Экран построен вокруг объявлений, и ронять его из-за товаров
      // нельзя: не достали, значит показываем без них.
      return const SpisokTovarov([], 0);
    }
  }

  /// Вернуть карточку из архива в продажу (25.12.2026).
  ///
  /// Остаток обязателен: товар ушёл в архив именно потому, что кончился, и
  /// вернуть его с нулём значит тут же отправить обратно.
  static Future<void> vernutIzArhiva(int productId, int ostatok) async {
    await updatePosition(productId, stockQuantity: ostatok, status: 1);
  }

  /// Сколько у человека товаров в этом состоянии.
  ///
  /// Берём `meta.total` первой страницы и просим одну позицию: сами карточки
  /// для цифры не нужны, а выкачивать ради неё весь список незачем. Так же
  /// устроен счётчик объявлений в кабинете.
  static Future<int> skolkoTovarov(int status) async {
    try {
      final otvet = await ApiService.get(
        '/me/products?status=$status&per_page=1&page=1',
      );

      final meta = otvet['meta'];

      if (meta is Map && meta['total'] is int) {
        return meta['total'] as int;
      }

      return 0;
    } catch (_) {
      // Счётчик не повод ронять кабинет.
      return 0;
    }
  }

  /// Опубликовать или снять с продажи сразу несколько товаров.
  ///
  /// ОДНИМ запросом, а не по товару на запрос: ограничитель сервера пускает
  /// пять действий в минуту, и сотня позиций из прайса оборвалась бы на
  /// середине с «429 Too Many Requests».
  static Future<void> massovyyStatus(List<int> ids, int status) async {
    if (ids.isEmpty) return;

    final otvet = await ApiService.post(
      '/me/products/bulk-status',
      {'ids': ids, 'status': status},
    );

    _proveritOtvet(otvet, 'Не получилось изменить товары');
  }

  /// Удалить сразу несколько товаров.
  ///
  /// Сервер оставляет те, что есть в заказах покупателей: их карточки нужны
  /// в истории заказов. Сколько оставил, говорит в ответе.
  static Future<Map<String, dynamic>> massovoeUdalenie(List<int> ids) async {
    if (ids.isEmpty) return {'deleted': 0, 'kept': 0};

    final otvet = await ApiService.post('/me/products/bulk-delete', {'ids': ids});

    _proveritOtvet(otvet, 'Не получилось удалить товары');

    final data = otvet['data'];

    return data is Map
        ? Map<String, dynamic>.from(data)
        : {'deleted': 0, 'kept': 0};
  }
}

/// Страница товаров и общее их число.
///
/// Список это то, что показываем, `vsego` это то, что пишем в подписи
/// вкладки: на экране пятьдесят карточек, а товаров у человека может быть
/// в десять раз больше.
class SpisokTovarov {
  final List<Map<String, dynamic>> tovary;
  final int vsego;

  const SpisokTovarov(this.tovary, this.vsego);
}
