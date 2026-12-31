// ============================================================
//  "Кто делился моими карточками"
// ============================================================

import 'package:lidle/core/logger.dart';
import 'package:lidle/services/api_service.dart';

/// Один репост чужого человека по моей карточке.
class ChuzhoyRepost {
  /// Когда поделились.
  final DateTime? kogda;

  /// advert или product.
  final String vid;

  final int kartochkaId;
  final String kartochka;

  /// Кто поделился. Пусто у гостя: назвать его нечем.
  final int? ktoId;
  final String? ktoImya;
  final String? ktoAvatar;

  const ChuzhoyRepost({
    this.kogda,
    required this.vid,
    required this.kartochkaId,
    required this.kartochka,
    this.ktoId,
    this.ktoImya,
    this.ktoAvatar,
  });

  bool get gost => ktoId == null;

  factory ChuzhoyRepost.izOtveta(Map<String, dynamic> m) {
    final kto = m['kto'];

    return ChuzhoyRepost(
      kogda: DateTime.tryParse('${m['kogda']}')?.toLocal(),
      vid: (m['vid'] ?? 'advert').toString(),
      kartochkaId: (m['kartochka_id'] as num?)?.toInt() ?? 0,
      kartochka: (m['kartochka'] ?? '').toString(),
      ktoId: kto is Map ? (kto['id'] as num?)?.toInt() : null,
      ktoImya: kto is Map ? kto['imya']?.toString() : null,
      ktoAvatar: kto is Map ? kto['avatar']?.toString() : null,
    );
  }
}

/// Что показывать на экране.
class MoiReposty {
  /// Есть ли у человека карточки. Пусто значит, что экран ему не нужен.
  final bool dostupno;

  final int vsego;
  final int zaNedelyu;
  final int zaMesyac;
  final int vsegoStranic;

  final List<ChuzhoyRepost> spisok;

  const MoiReposty({
    this.dostupno = false,
    this.vsego = 0,
    this.zaNedelyu = 0,
    this.zaMesyac = 0,
    this.vsegoStranic = 0,
    this.spisok = const [],
  });
}

/// Кто делился моими карточками (задача 139, 31.12.2026).
///
/// ЭКРАН МОНЕТ ПОКАЗЫВАЕТ ОБРАТНОЕ: сколько человек заработал на том, что
/// делился чужим. Продавцу интересно, кто делился его собственным.
class MoiRepostyApi {
  MoiRepostyApi._();

  static Future<MoiReposty> zagruzit({int stranica = 1}) async {
    try {
      final otvet = await ApiService.getWithQuery(
        '/me/coins/moi-reposty',
        {'page': stranica.toString()},
      );

      final d = otvet['data'];

      if (d is! Map) return const MoiReposty();

      final syroy = d['spisok'];

      return MoiReposty(
        dostupno: d['dostupno'] == true,
        vsego: (d['vsego'] as num?)?.toInt() ?? 0,
        zaNedelyu: (d['za_nedelyu'] as num?)?.toInt() ?? 0,
        zaMesyac: (d['za_mesyac'] as num?)?.toInt() ?? 0,
        vsegoStranic: (d['vsego_stranic'] as num?)?.toInt() ?? 0,
        spisok: syroy is List
            ? syroy
                .whereType<Map>()
                .map((m) => ChuzhoyRepost.izOtveta(Map<String, dynamic>.from(m)))
                .toList()
            : const [],
      );
    } catch (e) {
      log.e('Мои репосты: не загрузили, $e');

      return const MoiReposty();
    }
  }
}
