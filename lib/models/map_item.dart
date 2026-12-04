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
  });

  /// `advert` или `product`: по нему экран решает, куда вести по нажатию.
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

  static MapItem? fromJson(dynamic raw) {
    if (raw is! Map) return null;

    final lat = (raw['lat'] as num?)?.toDouble();
    final lon = (raw['lon'] as num?)?.toDouble();

    if (lat == null || lon == null) return null;

    return MapItem(
      type: (raw['type'] as String?) ?? 'advert',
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
  const MapPointsResult({required this.items, this.total});

  final List<MapItem> items;

  /// Сколько объявлений в этом кадре на самом деле. Пусто, если не просили.
  final int? total;
}
