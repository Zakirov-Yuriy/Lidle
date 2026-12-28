// ============================================================
//  "Кнопка: Открыть в Картах"
// ============================================================

import 'package:flutter/material.dart';
import 'package:lidle/core/logger.dart';
import 'package:lidle/models/map_point.dart';
import 'package:url_launcher/url_launcher.dart';

/// Кнопка «Открыть в Картах» (задача 135, 28.12.2026).
///
/// ЗАЧЕМ. Этого требует лицензия MapKit, и требование не наше желание, а
/// условие, без которого картами пользоваться нельзя. Поддержка Яндекса
/// ответила дословно: кнопка обязательна и в мобильном приложении, не
/// только на сайте, и её запрещено двигать, скрывать, видоизменять или
/// перекрывать другими элементами интерфейса.
///
/// ЭТО НЕ НАША КАРТА. Нажатие по самой карте открывает наш полноэкранный
/// экран, человек остаётся в приложении. Эта кнопка делает другое: уводит
/// в Яндекс Карты на ту же точку, где можно построить маршрут и посмотреть
/// панорамы. В этом и смысл требования: карты нам отдают бесплатно, а
/// взамен получают переходы к себе.
///
/// КУДА ВЕДЁТ. Сначала пробуем приложение Яндекс Карт, если оно стоит на
/// телефоне. Не вышло, открываем сайт в браузере: кнопка обязана работать
/// у всех, а не только у тех, кто поставил приложение.
class OpenInYandexMaps extends StatelessWidget {
  const OpenInYandexMaps({
    super.key,
    this.point,
    this.onTap,
    this.compact = true,
    this.uzkaya = false,
  }) : assert(point != null || onTap != null, 'нужна точка или обработчик');

  /// Кнопка стоит на узкой полосе карты, высотой в шестьдесят точек.
  ///
  /// Там она соседствует с логотипом Яндекса у самого низа, и обычные
  /// отступы делают её выше логотипа: получается не пара, а две разные
  /// надписи. Здесь отступы меньше, чтобы обе стояли на одной линии.
  final bool uzkaya;

  /// Куда вести. Пусто, когда точка меняется на ходу: тогда её считает
  /// сам экран и передаёт через [onTap].
  final MapPoint? point;

  /// Своё нажатие вместо обычного. Нужно экрану выбора точки: там место
  /// это середина кадра, и она едет вместе с картой.
  final VoidCallback? onTap;

  /// Значок с короткой подписью вместо широкой кнопки. Нужен в маленьком
  /// блоке карты на карточке объявления, где места почти нет.
  final bool compact;

  /// Открыть точку в Яндекс Картах.
  static Future<void> otkryt(MapPoint point) async {
    final koordinaty = '${point.lon},${point.lat}';

    /*
     * СНАЧАЛА ПРИЛОЖЕНИЕ, потом сайт.
     *
     * Своя схема `yandexmaps://` открывает приложение Яндекс Карт сразу,
     * без промежуточной страницы. Если приложения нет, система ответит
     * отказом, и тогда идём на сайт.
     */
    final vPrilozhenii = Uri.parse(
      'yandexmaps://maps.yandex.ru/?pt=$koordinaty&z=${point.zoom.round()}',
    );

    final vBrauzere = Uri.parse(
      'https://yandex.ru/maps/?pt=$koordinaty&z=${point.zoom.round()}&l=map',
    );

    try {
      if (await canLaunchUrl(vPrilozhenii)) {
        final otkrylos = await launchUrl(
          vPrilozhenii,
          mode: LaunchMode.externalApplication,
        );

        if (otkrylos) return;
      }

      await launchUrl(vBrauzere, mode: LaunchMode.externalApplication);
    } catch (e) {
      log.e('Карты: не удалось открыть Яндекс Карты: $e');
    }
  }

  void _nazhatie() {
    final svoyo = onTap;

    if (svoyo != null) {
      svoyo();

      return;
    }

    final tochka = point;

    if (tochka != null) otkryt(tochka);
  }

  @override
  Widget build(BuildContext context) {
    if (compact) {
      return GestureDetector(
        onTap: _nazhatie,
        child: Container(
          padding: uzkaya
              ? const EdgeInsets.symmetric(horizontal: 6, vertical: 3)
              : const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(8),
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.map_outlined, size: 14, color: Colors.white),
              SizedBox(width: 4),
              Text(
                'В Картах',
                style: TextStyle(color: Colors.white, fontSize: 11),
              ),
            ],
          ),
        ),
      );
    }

    return GestureDetector(
      onTap: _nazhatie,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(10),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.map_outlined, size: 16, color: Colors.white),
            SizedBox(width: 6),
            Text(
              'Открыть в Картах',
              style: TextStyle(color: Colors.white, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}
