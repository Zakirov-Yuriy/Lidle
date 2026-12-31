// ============================================================
//  "Поиск товара по штрих-коду"
// ============================================================

import 'package:lidle/core/logger.dart';
import 'package:lidle/services/api_service.dart';

/// Найденный по коду товар.
class TovarPoKodu {
  final int id;
  final String nazvanie;
  final String cena;
  final String? kartinka;

  /// У кого он лежит: человек выбирает не товар, а магазин.
  final int? shopId;
  final String? magazin;
  final String? adres;

  /// Сколько осталось. Ноль означает, что заказать нельзя.
  final int ostatok;

  const TovarPoKodu({
    required this.id,
    required this.nazvanie,
    required this.cena,
    this.kartinka,
    this.shopId,
    this.magazin,
    this.adres,
    this.ostatok = 0,
  });

  bool get estVNalichii => ostatok > 0;

  factory TovarPoKodu.izOtveta(Map<String, dynamic> m) {
    final shop = m['shop'];

    return TovarPoKodu(
      id: (m['id'] as num?)?.toInt() ?? 0,
      nazvanie: (m['name'] ?? '').toString(),
      cena: (m['price'] ?? '').toString(),
      kartinka: m['image']?.toString(),
      shopId: shop is Map ? (shop['id'] as num?)?.toInt() : null,
      magazin: shop is Map ? shop['name']?.toString() : null,
      adres: shop is Map ? shop['address']?.toString() : null,
      ostatok: (m['in_stock'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Товар по штрих-коду (просьба Александра 31.12.2026).
///
/// ОДИН КОД ЧАСТО ПРИНАДЛЕЖИТ НЕСКОЛЬКИМ ТОВАРАМ: штрих-код печатает
/// производитель, и одна и та же пачка кофе лежит в разных магазинах.
/// Поэтому ответ это всегда список, даже когда в нём один товар.
class TovarPoKoduApi {
  TovarPoKoduApi._();

  static Future<List<TovarPoKodu>> najti(String kod) async {
    final chistyy = kod.trim();

    if (chistyy.isEmpty) return const [];

    try {
      final otvet = await ApiService.getWithQuery(
        '/products/by-barcode',
        {'code': chistyy},
      );

      final data = otvet['data'];

      if (data is! List) return const [];

      return data
          .whereType<Map>()
          .map((m) => TovarPoKodu.izOtveta(Map<String, dynamic>.from(m)))
          .where((t) => t.id > 0)
          .toList();
    } catch (e) {
      log.e('Штрих-код: не нашли товар, $e');

      return const [];
    }
  }
}
