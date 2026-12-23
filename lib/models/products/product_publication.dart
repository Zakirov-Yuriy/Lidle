// ============================================================
// Публикация товаров, группы и бренды (макет 09.09.2026).
// ============================================================
//
// Модели ручные, без кодогенерации: полей мало, а freezed здесь дал бы ещё
// два сгенерированных файла на каждое изменение макета, который пока
// меняется каждый день.

/// Группа позиций внутри публикации: «Куртки зима».
class ProductGroup {
  const ProductGroup({
    required this.id,
    required this.name,
    this.image,
    this.order = 0,
    this.productsCount = 0,
    this.products = const [],
  });

  final int id;
  final String name;

  /// Обложка группы. Приходит готовой ссылкой.
  final String? image;

  final int order;

  /// Сколько позиций в группе. Считает сервер: выкачивать позиции ради
  /// цифры под обложкой незачем.
  final int productsCount;

  /// Позиции. Приезжают только когда запрошена публикация целиком.
  final List<ProductPosition> products;

  factory ProductGroup.fromJson(Map<String, dynamic> data) {
    final raw = data['products'];

    return ProductGroup(
      id: _int(data['id']) ?? 0,
      name: '${data['name'] ?? ''}',
      image: data['image']?.toString(),
      order: _int(data['order']) ?? 0,
      productsCount: _int(data['products_count']) ?? 0,
      products: raw is List
          ? raw
                .whereType<Map<String, dynamic>>()
                .map(ProductPosition.fromJson)
                .toList()
          : const [],
    );
  }
}

/// Цвет из общего справочника.
///
/// У товара цвет это НЕ характеристика раздела, а своё поле: так товары
/// устроены с 2023 года. Поэтому он приезжает отдельно от `attributes` и в
/// форме позиции стоит своим полем.
class ProductColor {
  const ProductColor({required this.id, required this.name, this.code});

  final int id;
  final String name;

  /// Код цвета для квадратика, «#43A047». Может быть пустым: в справочнике
  /// его заполняли не у всех.
  final String? code;

  factory ProductColor.fromJson(Map<String, dynamic> data) => ProductColor(
    id: _int(data['id']) ?? 0,
    name: '${data['name'] ?? ''}',
    code: data['code']?.toString(),
  );
}

/// Размер из справочника: «46», «Обувь 42», «Рост 104 см».
///
/// Таблица размеров одна на всё и колонки типа у неё нет, поэтому тип написан
/// прямо в названии. Приложение ничего не разбирает и показывает как есть.
class ProductDimension {
  const ProductDimension({required this.id, required this.name});

  final int id;
  final String name;

  factory ProductDimension.fromJson(Map<String, dynamic> data) =>
      ProductDimension(
        id: _int(data['id']) ?? 0,
        name: '${data['name'] ?? ''}',
      );
}

/// Характеристика позиции: «Размер: 54», «Цвет: зелёный».
///
/// Набор характеристик у каждого раздела свой, его заводит администратор.
/// Поэтому здесь не поля «размер» и «цвет», а список: в мебели это будет
/// «Материал» и «Ширина», и карточка покажет их без единой правки.
class ProductPositionAttribute {
  const ProductPositionAttribute({
    required this.id,
    required this.title,
    required this.value,
    this.valueIds = const [],
  });

  final int id;
  final String title;
  final String value;

  /// Номера выбранных значений справочника. Пусто у характеристик, которые
  /// человек вписывает руками. Нужны, чтобы открыть правку с уже отмеченными
  /// вариантами.
  final List<int> valueIds;

  factory ProductPositionAttribute.fromJson(Map<String, dynamic> data) {
    final ids = data['values_id'];

    return ProductPositionAttribute(
      id: _int(data['id']) ?? 0,
      title: '${data['title'] ?? ''}',
      value: '${data['value'] ?? ''}',
      valueIds: ids is List
          ? ids.map(_int).whereType<int>().toList()
          : const [],
    );
  }
}

/// Кластер: группа позиций глазами экрана кластеров (14.09.2026).
///
/// Та же сущность, что `ProductGroup`, но собранная по всему разделу, а не по
/// одной витрине: у продавца в разделе бывает несколько витрин, по одной на
/// бренд, и экран кластеров показывает их группы вместе. Поэтому у кластера
/// есть `brandName` — два кластера «Куртки» из разных витрин иначе не
/// отличить.
class ProductCluster {
  const ProductCluster({
    required this.id,
    required this.name,
    required this.publicationId,
    this.image,
    this.brandName,
    this.productsCount = 0,
    this.products = const [],
  });

  final int id;
  final String name;
  final int publicationId;
  final String? image;
  final String? brandName;
  final int productsCount;
  final List<ProductPosition> products;

  factory ProductCluster.fromJson(Map<String, dynamic> data) {
    final products = data['products'];

    return ProductCluster(
      id: _int(data['id']) ?? 0,
      name: '${data['name'] ?? ''}',
      publicationId: _int(data['publication_id']) ?? 0,
      image: data['image']?.toString().isNotEmpty == true
          ? data['image'].toString()
          : null,
      brandName: data['brand_name']?.toString().isNotEmpty == true
          ? data['brand_name'].toString()
          : null,
      productsCount: _int(data['products_count']) ?? 0,
      products: products is List
          ? products
                .whereType<Map<String, dynamic>>()
                .map(ProductPosition.fromJson)
                .toList()
          : const [],
    );
  }
}

/// Позиция: тот же товар, что лежит на витрине.
///
/// Здесь то, что показывает карточка позиции в кабинете и что нужно, чтобы
/// открыть её на правку. Полная карточка товара для покупателя живёт в
/// `ProductItem`.
class ProductPosition {
  const ProductPosition({
    required this.id,
    required this.name,
    required this.price,
    this.image,
    this.images = const [],
    this.position,
    this.description = '',
    this.groupId,
    this.brandId,
    this.stockQuantity = 0,
    this.isPublished = true,
    this.attributes = const [],
    this.color,
    this.dimension,
    this.parentId,
    this.variantLabel,
    this.variants = const [],
    this.variantsCount = 0,
    this.deliveryProviders = const [],
    this.barcode = '',
    this.shopCode = '',
  });

  final int id;
  final String name;
  final num price;
  final String? image;

  /// Все картинки позиции ссылками.
  final List<String> images;

  /// «Номер позиции» с макета.
  final int? position;

  final String description;
  final int? groupId;
  final int? brandId;
  final int stockQuantity;

  /// Видит ли позицию покупатель.
  ///
  /// Позиция заводится неопубликованной и ждёт кнопки «Опубликовать»
  /// (14.09.2026). По умолчанию true: старые сборки сервера признака не
  /// присылают, и красить там нечего.
  final bool isPublished;

  /// Характеристики раздела, заполненные при заведении.
  final List<ProductPositionAttribute> attributes;

  /// Цвет из справочника. Своё поле товара, а не характеристика раздела.
  final ProductColor? color;

  /// Размер из справочника. Вместе с цветом отличает вариант от варианта.
  final ProductDimension? dimension;

  /// Модель, вариантом которой позиция является. Пусто у самой модели.
  final int? parentId;

  /// «красный, 46». Пусто, если позиция не вариант.
  final String? variantLabel;

  /// Варианты этой модели. Приезжают только там, где их запросили.
  final List<ProductPosition> variants;

  /// Сколько вариантов у модели.
  ///
  /// Отдельно от списка: строке «Вариантов: 4» массив не нужен, а ответ без
  /// него легче. Если сервер прислал сам список, число берём из него.
  final int variantsCount;

  /// Службы доставки, отмеченные у позиции (задача 119, 14.12.2026):
  /// `cdek`, `yandex`, `ozon`, `dellin`.
  ///
  /// Пустой список значит, что службами позицию не возят вовсе. Это не то
  /// же самое, что «везём чем угодно»: покупателю доставка службой тогда не
  /// предлагается.
  final List<String> deliveryProviders;

  /*
   * ЗАДАЧА 38 (23.12.2026): коды товара.
   *
   * `barcode` это код с упаковки, для сканера. `shopCode` это внутренний
   * номер товара в учётной системе магазина, он же напечатан на ценнике.
   * Пустая строка значит, что код не указан, и это нормально.
   *
   * Покупателю они не приходят вовсе: сервер отдаёт их только владельцу.
   */
  final String barcode;
  final String shopCode;

  bool get isVariant => parentId != null;
  bool get hasVariants => variants.isNotEmpty || variantsCount > 0;

  factory ProductPosition.fromJson(Map<String, dynamic> data) {
    final images = data['images'];
    final attributes = data['attributes'];

    return ProductPosition(
      id: _int(data['id']) ?? 0,
      name: '${data['name'] ?? ''}',
      price: _num(data['price']) ?? 0,
      image: data['image']?.toString().isNotEmpty == true
          ? data['image'].toString()
          : (images is List && images.isNotEmpty ? '${images.first}' : null),
      images: images is List
          ? images.map((item) => '$item').where((item) => item.isNotEmpty).toList()
          : const [],
      position: _int(data['position']),
      description: '${data['description'] ?? ''}',
      groupId: _int(data['group_id']),
      brandId: _int(data['brand_id']),
      stockQuantity: _int(data['stock_quantity']) ?? 0,

      // Признака нет — считаем опубликованной: так ведут себя товары,
      // заведённые до 14.09.2026, и подсвечивать их незачем.
      isPublished: data['is_published'] == null
          ? true
          : data['is_published'] == true,

      // Характеристики приезжают только с полной публикацией: в списке
      // товаров сервер их не считает.
      attributes: attributes is List
          ? attributes
                .whereType<Map<String, dynamic>>()
                .map(ProductPositionAttribute.fromJson)
                .toList()
          : const [],
      color: data['color'] is Map
          ? ProductColor.fromJson(
              Map<String, dynamic>.from(data['color'] as Map),
            )
          : null,
      dimension: data['dimension'] is Map
          ? ProductDimension.fromJson(
              Map<String, dynamic>.from(data['dimension'] as Map),
            )
          : null,
      parentId: _int(data['parent_id']),
      variantLabel: data['variant_label']?.toString().isNotEmpty == true
          ? data['variant_label'].toString()
          : null,
      variants: data['variants'] is List
          ? (data['variants'] as List)
                .whereType<Map<String, dynamic>>()
                .map(ProductPosition.fromJson)
                .toList()
          : const [],
      variantsCount: _int(data['variants_count']) ??
          (data['variants'] is List ? (data['variants'] as List).length : 0),
      deliveryProviders: data['delivery_providers'] is List
          ? (data['delivery_providers'] as List)
                .map((item) => '$item')
                .where((item) => item.isNotEmpty)
                .toList()
          : const [],

      // Коды товара (задача 38, 23.12.2026). Сервер отдаёт их только
      // владельцу, покупателю приходит пусто.
      barcode: '${data['barcode'] ?? ''}'.trim(),
      shopCode: '${data['shop_code'] ?? ''}'.trim(),
    );
  }
}

/// Публикация: экран «Добавить товар» целиком.
class ProductPublication {
  const ProductPublication({
    required this.id,
    required this.categoryId,
    this.categoryName = '',
    this.categoryPath = '',
    this.brandId,
    this.brandName,
    this.shopId,
    this.shopName,
    this.isAutoRenew = false,
    this.isPublished = false,
    this.unpublishedCount = 0,
    this.paymentMethods = const [],
    this.paymentSettings = const {},
    this.groups = const [],
    this.ungrouped = const [],
    this.needsShop = false,
  });

  final int id;

  final int categoryId;
  final String categoryName;

  /// «Одежда / Верхняя / Куртки» — строка под названием раздела.
  final String categoryPath;

  final int? brandId;
  final String? brandName;

  /// Точка продаж. Пусто означает, что выбрать её придётся до публикации:
  /// заказы приходят в точку.
  final int? shopId;
  final String? shopName;

  final bool isAutoRenew;
  final bool isPublished;

  /// Сколько позиций ждут кнопки «Опубликовать».
  ///
  /// Отдельно от `isPublished`, потому что это РАЗНЫЕ вещи: витрина может
  /// быть опубликована ещё на прошлой неделе, а добавленная сегодня позиция
  /// покупателю не видна. По одному `isPublished` приложение говорило бы
  /// продавцу, что всё в продаже.
  final int unpublishedCount;

  /// Есть что публиковать: витрина не опубликована или в ней ждут позиции.
  bool get hasUnpublished => !isPublished || unpublishedCount > 0;

  /// Ключи способов оплаты, которые принимает продавец. Пусто означает, что
  /// он ещё не выбирал, а не «не принимает ничего».
  final List<String> paymentMethods;

  /// Настройки способов: ключ способа → его настройка. Пусто у тех, кого
  /// ещё не настраивали.
  final Map<String, PaymentSetting> paymentSettings;

  final List<ProductGroup> groups;

  /// Позиции витрины БЕЗ ГРУППЫ (15.12.2026).
  ///
  /// Кластер нужен не всем: человек с одним товаром заводит его и на этом
  /// заканчивает. Внутри групп таких позиций нет по определению, поэтому
  /// сервер отдаёт их отдельным списком.
  final List<ProductPosition> ungrouped;

  /// Сервер не смог выбрать точку сам: у продавца их несколько.
  final bool needsShop;

  factory ProductPublication.fromJson(
    Map<String, dynamic> data, {
    bool needsShop = false,
  }) {
    final category = data['category'];
    final brand = data['brand'];
    final shop = data['shop'];
    final groups = data['groups'];

    return ProductPublication(
      id: _int(data['id']) ?? 0,
      categoryId: category is Map ? (_int(category['id']) ?? 0) : 0,
      categoryName: category is Map ? '${category['name'] ?? ''}' : '',
      categoryPath: category is Map ? '${category['path'] ?? ''}' : '',
      brandId: brand is Map ? _int(brand['id']) : null,
      brandName: brand is Map ? '${brand['name'] ?? ''}' : null,
      shopId: shop is Map ? _int(shop['id']) : null,
      shopName: shop is Map ? '${shop['name'] ?? ''}' : null,
      isAutoRenew: data['is_auto_renew'] == true,
      isPublished: data['is_published'] == true,
      unpublishedCount: _int(data['unpublished_count']) ?? 0,
      paymentMethods: data['payment_methods'] is List
          ? (data['payment_methods'] as List)
                .map((item) => '$item')
                .where((item) => item.isNotEmpty)
                .toList()
          : const [],
      paymentSettings: paymentSettingsFromJson(data['payment_settings']),
      ungrouped: data['ungrouped'] is List
          ? (data['ungrouped'] as List)
                .whereType<Map<String, dynamic>>()
                .map(ProductPosition.fromJson)
                .toList()
          : const [],
      groups: groups is List
          ? groups
                .whereType<Map<String, dynamic>>()
                .map(ProductGroup.fromJson)
                .toList()
          : const [],
      needsShop: needsShop,
    );
  }

  ProductPublication copyWith({
    int? brandId,
    String? brandName,
    bool? isAutoRenew,
    List<String>? paymentMethods,
    Map<String, PaymentSetting>? paymentSettings,
    List<ProductGroup>? groups,
    List<ProductPosition>? ungrouped,
  }) {
    return ProductPublication(
      id: id,
      categoryId: categoryId,
      categoryName: categoryName,
      categoryPath: categoryPath,
      brandId: brandId ?? this.brandId,
      brandName: brandName ?? this.brandName,
      shopId: shopId,
      shopName: shopName,
      isAutoRenew: isAutoRenew ?? this.isAutoRenew,
      isPublished: isPublished,
      unpublishedCount: unpublishedCount,
      paymentMethods: paymentMethods ?? this.paymentMethods,
      paymentSettings: paymentSettings ?? this.paymentSettings,
      groups: groups ?? this.groups,
      ungrouped: ungrouped ?? this.ungrouped,
      needsShop: needsShop,
    );
  }
}

/// Настройка одного способа оплаты.
class PaymentSetting {
  const PaymentSetting({
    required this.account,
    this.last4,
    this.legalName,
    this.shortName,
    this.receiptName,
    this.inn,
    this.kpp,
    this.ogrn,
    this.selfEmployed = false,
    this.wallet,
    this.bankName,
    this.accountNumber,
    this.bic,
    this.corrAccount,
    this.phone,
    this.paymentLink,
  });

  /// Куда приходят деньги: `cash` или `bank_account`.
  final String account;

  /// Последние четыре цифры карты.
  ///
  /// Только четыре, и это не экономия: полный номер карты нигде не
  /// хранится, ни на сервере, ни в приложении. Продавцу для узнавания своей
  /// карты хватает хвоста, а держать у себя платёжные данные значит брать
  /// на себя требования к их защите.
  final String? last4;

  /// Реквизиты организации: нужны СБП и SberPay, чтобы платёж дошёл и попал
  /// в чек.
  final String? legalName;
  final String? shortName;
  final String? receiptName;
  final String? inn;
  final String? kpp;
  final String? ogrn;

  /// Самозанятый: у него нет ни КПП, ни ОГРН.
  final bool selfEmployed;

  /// Номер кошелька ЮMoney.
  final String? wallet;

  /// Банковские реквизиты для безналичного перевода: без них платёжное
  /// поручение не заполнить.
  final String? bankName;
  final String? accountNumber;
  final String? bic;
  final String? corrAccount;

  /// Телефон для СБП (21.09.2026): покупатель переводит по номеру в своём
  /// банке. Банк получателя лежит в [bankName].
  final String? phone;

  /// Ссылка на оплату из банка продавца (21.09.2026): Сбер Бизнес,
  /// Т-Бизнес и другие выдают её продавцу. Покупатель видит кнопку
  /// «Оплатить» и QR-код, деньги идут продавцу напрямую.
  final String? paymentLink;

  /// Номер карты так, как его показывают везде: «•••• •••• •••• 2345».
  String get maskedCard => last4 == null ? '' : '•••• •••• •••• $last4';

  /// Разобрать настройку из ответа сервера (25.09.2026).
  ///
  /// Нужна экрану блока в объявлении: реквизиты приезжают там внутри
  /// содержимого блока, а не отдельным полем публикации.
  static PaymentSetting? tryFrom(Map<String, dynamic> raw) {
    final parsed = paymentSettingsFromJson({'x': raw});

    return parsed['x'];
  }

  Map<String, dynamic> toJson() => {
        'account': account,
        if (last4 != null) 'last4': last4,
        if (legalName != null) 'legal_name': legalName,
        if (shortName != null) 'short_name': shortName,
        if (receiptName != null) 'receipt_name': receiptName,
        if (inn != null) 'inn': inn,
        if (kpp != null) 'kpp': kpp,
        if (ogrn != null) 'ogrn': ogrn,
        'self_employed': selfEmployed,
        if (wallet != null) 'wallet': wallet,
        if (bankName != null) 'bank_name': bankName,
        if (accountNumber != null) 'account_number': accountNumber,
        if (bic != null) 'bic': bic,
        if (corrAccount != null) 'corr_account': corrAccount,
        if (phone != null) 'phone': phone,
        if (paymentLink != null) 'payment_link': paymentLink,
      };
}

/// Настройки способов из ответа сервера.
Map<String, PaymentSetting> paymentSettingsFromJson(dynamic raw) {
  if (raw is! Map) return const {};

  final result = <String, PaymentSetting>{};

  raw.forEach((key, value) {
    if (value is! Map) return;

    final account = value['account'];

    if (account == null) return;

    final last4 = value['last4']?.toString().trim() ?? '';

    String? text(dynamic raw) {
      final value = raw?.toString().trim() ?? '';

      return value.isEmpty ? null : value;
    }

    result['$key'] = PaymentSetting(
      account: '$account',
      last4: last4.isEmpty ? null : last4,
      legalName: text(value['legal_name']),
      shortName: text(value['short_name']),
      receiptName: text(value['receipt_name']),
      inn: text(value['inn']),
      kpp: text(value['kpp']),
      ogrn: text(value['ogrn']),
      selfEmployed: value['self_employed'] == true,
      wallet: text(value['wallet']),
      bankName: text(value['bank_name']),
      accountNumber: text(value['account_number']),
      bic: text(value['bic']),
      corrAccount: text(value['corr_account']),
      phone: text(value['phone']),
      paymentLink: text(value['payment_link']),
    );
  });

  return result;
}

/// Способ оплаты из справочника сервера: ключ и название.
///
/// Названия приходят с сервера, чтобы приложение не держало вторую копию
/// списка: пункт переименуют — переименуется везде. Так же устроены доступы
/// сотрудника.
class PaymentMethod {
  const PaymentMethod({
    required this.key,
    required this.title,
    this.hint = '',
    this.needsSetup = false,
    this.form,
    this.field,
    this.action,
    this.actionHint,
  });

  final String key;
  final String title;

  /// Что показать под названием на экране настройки.
  final String hint;

  /// Нужны ли этому способу реквизиты. Наличным не нужны: у них вместо
  /// кнопки просто объяснение.
  final bool needsSetup;

  /// Какую форму открывать: `card`, `wallet`, `company` или `bank`. Пусто —
  /// экрана ещё нет.
  ///
  /// Решает сервер, чтобы приложение не держало свой список «что чем
  /// настраивается»: он разошёлся бы с правдой в первый же день.
  final String? form;

  /// Подпись поля на экране настройки, например «Номер банковской карты».
  final String? field;

  /// Надпись на кнопке привязки, например «Привязать карту».
  final String? action;

  /// Объяснение под кнопкой привязки.
  final String? actionHint;

  /// Есть ли у способа готовый экран настройки.
  ///
  /// Узнаём по текстам с сервера: у способов, чей экран ещё не нарисован,
  /// их нет. Так приложению не приходится держать список «что уже сделано»,
  /// который разойдётся с правдой в первый же день.
  bool get hasSetupScreen => needsSetup && (form ?? '').isNotEmpty;

  factory PaymentMethod.fromJson(Map<String, dynamic> data) {
    String? text(dynamic value) {
      final result = value?.toString().trim() ?? '';

      return result.isEmpty ? null : result;
    }

    return PaymentMethod(
      key: '${data['key'] ?? ''}',
      title: '${data['title'] ?? ''}',
      hint: '${data['hint'] ?? ''}',
      needsSetup: data['needs_setup'] == true,
      form: text(data['form']),
      field: text(data['field']),
      action: text(data['action']),
      actionHint: text(data['action_hint']),
    );
  }
}

/// Куда приходят деньги по способу: касса или расчётный счёт.
class PaymentAccount {
  const PaymentAccount({required this.key, required this.title});

  final String key;
  final String title;

  factory PaymentAccount.fromJson(Map<String, dynamic> data) => PaymentAccount(
        key: '${data['key'] ?? ''}',
        title: '${data['title'] ?? ''}',
      );
}

/// Справочник оплаты целиком: способы и счета.
class PaymentDictionary {
  const PaymentDictionary({this.methods = const [], this.accounts = const []});

  final List<PaymentMethod> methods;
  final List<PaymentAccount> accounts;

  String accountTitle(String? key) {
    for (final account in accounts) {
      if (account.key == key) return account.title;
    }

    return '';
  }
}

/// Бренд из справочника.
class ProductBrand {
  const ProductBrand({
    required this.id,
    required this.name,
    this.productsCount = 0,
  });

  final int id;
  final String name;

  /// Сколько товаров продавца уже заведено под этим брендом. Считает сервер:
  /// по своим товарам, а не по всему справочнику.
  final int productsCount;

  factory ProductBrand.fromJson(Map<String, dynamic> data) => ProductBrand(
    id: _int(data['id']) ?? 0,
    name: '${data['name'] ?? ''}',
    productsCount: _int(data['products_count']) ?? 0,
  );
}

int? _int(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();

  return int.tryParse('${value ?? ''}');
}

num? _num(dynamic value) {
  if (value is num) return value;

  return num.tryParse('${value ?? ''}');
}
