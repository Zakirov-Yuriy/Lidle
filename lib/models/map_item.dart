// ============================================================
//  "Точка выдачи на карте"
// ============================================================

/// Одно объявление или товар на карте выдачи (задача 71, 27.11.2026).
///
/// НАРОЧНО КОРОТКАЯ. На карте одновременно бывают сотни точек, и от каждой
/// нужны только координаты, цена и название: всё остальное человек увидит,
/// когда нажмёт на метку и провалится в карточку. Полная модель карточки
/// здесь означала бы мегабайты на каждое движение пальца.
class MapItem {
  const MapItem({
    required this.type,
    required this.id,
    required this.lat,
    required this.lon,
    required this.name,
    required this.price,
    this.image,
    this.date = '',
    this.ownerId,
    this.categoryId,
  });

  /// `advert`, `product` или `shop`: по нему экран решает, куда вести по
  /// нажатию и каким цветом рисовать метку.
  final String type;

  final int id;
  final double lat;
  final double lon;
  final String name;
  final String price;

  /// Уменьшенный снимок для карточки, которая выезжает по нажатию на
  /// метку (задача 95, 30.11.2026). Пусто, если снимка нет вовсе.
  final String? image;

  /// Когда опубликовано, строкой «30.11.2026». Пусто, если даты нет.
  final String date;

  bool get isProduct => type == 'product';

  /// Точка продаж компании (задача 102, 07.12.2026). Её метка зелёная, а
  /// нажатие ведёт в витрину магазина, а не в карточку товара.
  bool get isShop => type == 'shop';

  /// Владелец точки продаж: витрина в приложении открывается по номеру
  /// пользователя, а не по номеру самой точки.
  final int? ownerId;

  /// Раздел объявления или товара (задача 105, 08.12.2026). По нему
  /// витрина продавца открывается сразу на нужной категории.
  final int? categoryId;

  static MapItem? fromJson(dynamic raw) {
    if (raw is! Map) return null;

    final lat = (raw['lat'] as num?)?.toDouble();
    final lon = (raw['lon'] as num?)?.toDouble();

    if (lat == null || lon == null) return null;

    return MapItem(
      type: (raw['type'] as String?) ?? 'advert',
      ownerId: (raw['owner_id'] as num?)?.toInt(),
      categoryId: (raw['category_id'] as num?)?.toInt(),
      id: (raw['id'] as num?)?.toInt() ?? 0,
      lat: lat,
      lon: lon,
      name: (raw['name'] ?? '').toString(),
      price: (raw['price'] ?? '').toString(),
      image: (raw['image'] as String?)?.trim().isNotEmpty == true
          ? (raw['image'] as String).trim()
          : null,
      date: (raw['date'] ?? '').toString(),
    );
  }
}

/// Точки карты вместе с настоящим количеством (задача 100, 04.12.2026).
///
/// ЗАЧЕМ ОТДЕЛЬНЫЙ ТИП. Меток сервер отдаёт до потолка, и подпись под
/// картой «400 объявлений» означала число нарисованных меток, а не число
/// объявлений. Теперь рядом с точками едет настоящее количество, когда
/// его просят: `total` пусто, если не просили.
class MapPointsResult {
  const MapPointsResult({
    required this.items,
    this.total,
    this.company = false,
  });

  final List<MapItem> items;

  /// Сколько объявлений в этом кадре на самом деле. Пусто, если не просили.
  final int? total;

  /// Сервер отдал точки ОДНОЙ КОМПАНИИ: слово в поиске оказалось её
  /// названием либо карту открыли с её страницы (задача 103, 07.12.2026).
  /// Кадр при этом не ограничен, и камеру надо подвести к найденному.
  final bool company;
}
