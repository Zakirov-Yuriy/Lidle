import 'package:lidle/services/api_service.dart';

/// Один показатель сводки: сколько всего и сколько прибавилось за вчера.
class PokazatelDnya {
  final String klyuch;
  final String podpis;
  final int vsego;
  final int vchera;

  const PokazatelDnya({
    required this.klyuch,
    required this.podpis,
    required this.vsego,
    required this.vchera,
  });

  factory PokazatelDnya.izOtveta(Map<String, dynamic> m) {
    return PokazatelDnya(
      klyuch: (m['key'] ?? '').toString(),
      podpis: (m['label'] ?? '').toString(),
      vsego: (m['total'] as num?)?.toInt() ?? 0,
      vchera: (m['yesterday'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Сводка продавца за вчерашний день.
class SvodkaZaDen {
  /// Дата того дня, за который посчитано, в виде ГГГГ-ММ-ДД.
  final String data;

  /// Сколько у человека карточек всего: объявления плюс товары.
  final int kartochek;

  final List<PokazatelDnya> pokazateli;

  const SvodkaZaDen({
    required this.data,
    required this.kartochek,
    required this.pokazateli,
  });

  /// Было ли вчера хоть какое-то движение.
  bool get pustaya => pokazateli.every((p) => p.vchera == 0);
}

/// Статистика кабинета (25.12.2026).
///
/// Отдельный сервис, а не метод в кабинете товаров: сводка считается и по
/// объявлениям, и по товарам сразу, и не относится ни к тем, ни к другим.
class StatsApi {
  /// Сводка за вчерашний день.
  ///
  /// Возвращает null, если не достали: окно тогда скажет об этом словами, а
  /// не покажет нули, которых на самом деле не было.
  static Future<SvodkaZaDen?> zaVchera() async {
    try {
      final otvet = await ApiService.get('/me/stats/daily');

      final data = otvet['data'];

      if (data is! Map) return null;

      final spisok = data['metrics'];

      return SvodkaZaDen(
        data: (data['date'] ?? '').toString(),
        kartochek: (data['cards'] as num?)?.toInt() ?? 0,
        pokazateli: spisok is List
            ? spisok
                  .whereType<Map>()
                  .map(
                    (m) => PokazatelDnya.izOtveta(Map<String, dynamic>.from(m)),
                  )
                  .toList()
            : const [],
      );
    } catch (_) {
      return null;
    }
  }
}
