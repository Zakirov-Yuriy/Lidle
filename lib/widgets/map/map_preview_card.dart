// ============================================================
//  "Карта объявлений в ленте"
// ============================================================

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lidle/constants.dart';
import 'package:lidle/core/logger.dart';
import 'package:lidle/models/map_item.dart';
import 'package:lidle/pages/full_category_screen/map_screen.dart';
import 'package:lidle/services/api_service.dart';
import 'package:lidle/services/map_service.dart';
import 'package:yandex_maps_mapkit_lite/image.dart' as ymk_image;
import 'package:yandex_maps_mapkit_lite/mapkit.dart' as ymk;
import 'package:yandex_maps_mapkit_lite/yandex_map.dart';

/// Карта с объявлениями прямо в ленте главного экрана (задача 100, 03.12.2026).
///
/// ЗАЧЕМ. Человек видит выдачу списком и не понимает, где это всё находится.
/// Карта в ленте отвечает на вопрос «что рядом со мной» до того, как он
/// откроет хоть одно объявление.
///
/// КАРТА ЖИВАЯ, НО НЕ ДВИГАЕТСЯ. Нативная карта внутри ленты, которую можно
/// возить пальцем, означает ровно одно: человек пытается пролистать ленту,
/// палец попадает на карту, и лента стоит. Поэтому жесты до карты не
/// доходят вовсе, а нажатие в любом месте открывает полноэкранную карту.
///
/// ЧТО ПОКАЗЫВАЕМ. То же, что в поиске на главном экране: пустой поиск
/// значит всю площадку, а введённое слово сужает карту до него. Запрос
/// просто передаётся дальше, в ту же ручку `/v1/geo/points`, которой
/// пользуется большая карта.
class MapPreviewCard extends StatefulWidget {
  const MapPreviewCard({super.key, this.query});

  /// Поисковый запрос с главного экрана. Пусто значит вся площадка.
  final String? query;

  @override
  State<MapPreviewCard> createState() => _MapPreviewCardState();
}

class _MapPreviewCardState extends State<MapPreviewCard> {
  /// Высота карты в ленте: примерно как фотография карточки объявления.
  static const double _height = 180;

  /// Больше на такой карте всё равно не разглядеть, а запрос тяжелеет.
  static const int _limit = 200;

  ymk.Map? _map;
  ymk.ClusterizedPlacemarkCollection? _points;

  /// Слушателя групп карта держит слабой ссылкой, поэтому он живёт полем.
  late final _PreviewClusters _clusters = _PreviewClusters(_flagIcon, () => _scale);

  double _scale = 1;

  /// Сколько объявлений нашли. Ноль значит, что подпись не показываем:
  /// пустая карта с надписью «0 объявлений» выглядит как поломка.
  int _found = 0;

  bool _loading = false;

  /// Запрос, по которому карта нарисована сейчас. По нему понимаем, что
  /// человек изменил поиск и карту надо перерисовать.
  String _drawnFor = '';

  /*
   * ВИДЖЕТ КАРТЫ СОБИРАЕТСЯ ОДИН РАЗ.
   *
   * Та же причина, что на большом экране карты: перестройка ленты
   * пересобирала бы нативную карту вместе с её распознавателем жестов, а
   * этот путь нам уже стоил зависаний.
   */
  late final Widget _mapView = YandexMap(onMapCreated: _onMapCreated);

  @override
  void initState() {
    super.initState();
    MapService.mapShown();
  }

  /*
   * ПАУЗА ПОСЛЕ НАБОРА.
   *
   * Поиск на главном экране отдаёт запрос на КАЖДЫЙ символ, и без паузы
   * слово «квартира» означало бы восемь перерисовок карты подряд. Ждём,
   * пока человек допишет.
   */
  Timer? _debounce;

  @override
  void didUpdateWidget(covariant MapPreviewCard oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (_query == _drawnFor) return;

    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 700), () {
      if (mounted && _query != _drawnFor) _load();
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    MapService.mapHidden();
    super.dispose();
  }

  String get _query => (widget.query ?? '').trim();

  @override
  Widget build(BuildContext context) {
    // Ключа карт в сборке нет: блок просто не показываем, как и везде.
    if (!MapService.ready) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, 10),
          child: Text(
            'Объявления на карте',
            style: TextStyle(
              color: Colors.white,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _open,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: SizedBox(
                height: _height,
                width: double.infinity,
                child: Stack(
                  children: [
                    /*
                     * ЖЕСТЫ ДО КАРТЫ НЕ ДОХОДЯТ. Без этого лента перестаёт
                     * листаться, как только палец попадает на карту.
                     */
                    Positioned.fill(child: IgnorePointer(child: _mapView)),

                    if (_podpis != null)
                      Positioned(
                        left: 10,
                        bottom: 10,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.6),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            _podpis!,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ),

                    Positioned(
                      right: 10,
                      bottom: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: activeIconColor,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Text(
                          'Смотреть на карте',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Подпись в углу карты: что на ней сейчас.
  String? get _podpis {
    if (_loading) return 'Ищем, что рядом...';

    if (_found <= 0) return null;

    return _query.isEmpty
        ? '$_found объявлений рядом'
        : '$_query: $_found объявлений';
  }

  /// Открыть большую карту с тем же запросом.
  void _open() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MapScreen(
          query: _query.isEmpty ? null : _query,
          title: _query.isEmpty ? 'Объявления на карте' : _query,
        ),
      ),
    );
  }

  void _onMapCreated(ymk.MapWindow window) {
    final map = window.map;

    _map = map;
    map.nightModeEnabled = true;

    _points = map.mapObjects.addClusterizedPlacemarkCollection(_clusters);

    _load();
  }

  /*
   * ОДНА ЗАГРУЗКА, БЕЗ СЛУШАТЕЛЯ КАМЕРЫ.
   *
   * Карту здесь никто не двигает, значит и догружать по новому кадру
   * нечего. Точки берём по всему шару, а потом подводим камеру к тому
   * месту, где они на самом деле есть.
   */
  int _loadId = 0;

  Future<void> _load() async {
    final map = _map;
    final points = _points;

    if (map == null || points == null || !mounted) return;

    final myId = ++_loadId;
    final query = _query;

    setState(() => _loading = true);

    List<MapItem> items;

    try {
      items = await ApiService.mapPoints(
        north: 85,
        south: -85,
        east: 180,
        west: -180,
        kind: 'all',
        query: query.isEmpty ? null : query,
        limit: _limit,
      );
    } catch (e) {
      log.e('Карта в ленте: точки не пришли: $e');

      if (!mounted || myId != _loadId) return;

      setState(() => _loading = false);

      return;
    }

    if (!mounted || myId != _loadId) return;

    _scale = MediaQuery.of(context).devicePixelRatio / 3;

    points.clear();

    final flag = _flagIcon();

    for (final item in items) {
      final mark = points.addPlacemarkWithImage(
        ymk.Point(latitude: item.lat, longitude: item.lon),
        flag,
      );

      mark.setIconStyle(
        ymk.IconStyle(anchor: const math.Point(0.5, 1.0), scale: _scale),
      );
    }

    // Без этого вызова ни метки, ни группы не нарисуются.
    points.clusterPlacemarks(clusterRadius: 58, minZoom: 12);

    _fit(map, items);

    setState(() {
      _loading = false;
      _found = items.length;
      _drawnFor = query;
    });
  }

  /// Подводит камеру так, чтобы точки попали в кадр.
  ///
  /// Считаем по основной массе: одно объявление на другом конце страны
  /// иначе уводит камеру в космос, и человек видит глобус вместо города.
  void _fit(ymk.Map map, List<MapItem> items) {
    if (items.isEmpty) return;

    final core = _core(items);

    final lats = core.map((i) => i.lat).toList();
    final lons = core.map((i) => i.lon).toList();

    final north = lats.reduce(math.max);
    final south = lats.reduce(math.min);
    final east = lons.reduce(math.max);
    final west = lons.reduce(math.min);

    /*
     * Блок в ленте шире, чем выше, поэтому по вертикали в него влезает
     * МЕНЬШЕ градусов, чем на полном экране: высоту приводим к ширине с
     * обратным множителем.
     */
    final span = math.max(east - west, (north - south) * 2.1);

    final zoom = span <= 0.004
        ? 14.5
        : (math.log(360 / (span * 1.5)) / math.ln2).clamp(3.0, 15.0);

    map.move(
      ymk.CameraPosition(
        ymk.Point(
          latitude: (north + south) / 2,
          longitude: (east + west) / 2,
        ),
        zoom: zoom.toDouble(),
        azimuth: 0.0,
        tilt: 0.0,
      ),
    );
  }

  /// Основная масса точек: по десятой части с каждого края отбрасываем.
  List<MapItem> _core(List<MapItem> items) {
    if (items.length < 10) return items;

    final lats = items.map((i) => i.lat).toList()..sort();
    final lons = items.map((i) => i.lon).toList()..sort();

    double at(List<double> values, double share) =>
        values[(values.length * share).floor().clamp(0, values.length - 1)];

    final south = at(lats, 0.1);
    final north = at(lats, 0.9);
    final west = at(lons, 0.1);
    final east = at(lons, 0.9);

    final core = items
        .where((i) =>
            i.lat >= south && i.lat <= north && i.lon >= west && i.lon <= east)
        .toList();

    return core.isEmpty ? items : core;
  }

  /// Флажок: одна картинка на все метки и на группы.
  ///
  /// Картинка берётся ФАЙЛОМ, а не рисуется в коде. Собранные в памяти
  /// картинки меток уже вешали приложение намертво, см. map_screen.dart.
  ymk_image.ImageProvider? _flagImage;

  ymk_image.ImageProvider _flagIcon() {
    return _flagImage ??= ymk_image.ImageProvider.fromImageProvider(
      const AssetImage('assets/home_page/map_flag.png'),
    );
  }
}

/// Оформление групп на маленькой карте: кружок с числом.
class _PreviewClusters extends ymk.ClusterListener {
  _PreviewClusters(this.icon, this.scale);

  final ymk_image.ImageProvider Function() icon;

  /// Функцией, а не числом: плотность экрана известна позже, чем
  /// создаётся слушатель.
  final double Function() scale;

  @override
  void onClusterAdded(ymk.Cluster cluster) {
    cluster.appearance.setIconWithStyle(
      icon(),
      ymk.IconStyle(anchor: const math.Point(0.5, 1.0), scale: scale()),
    );

    cluster.appearance.setTextWithStyle(
      const ymk.TextStyle(
        size: 12,
        color: Color(0xFFFFFFFF),
        outlineColor: Color(0x66000000),
        outlineWidth: 1,
        placement: ymk.TextStylePlacement.Center,
      ),
      text: cluster.size > 99 ? '99+' : '${cluster.size}',
    );
  }
}
