// ============================================================
//  "Карта объявлений в ленте"
// ============================================================

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lidle/constants.dart';
import 'package:lidle/core/logger.dart';
import 'package:lidle/models/map_item.dart';
import 'package:lidle/services/selected_city_service.dart';
import 'package:lidle/pages/full_category_screen/map_screen.dart';
import 'package:lidle/services/api_service.dart';
import 'package:lidle/models/map_point.dart';
import 'package:lidle/services/map_service.dart';
import 'package:lidle/widgets/common/open_in_yandex_maps.dart';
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
  const MapPreviewCard({
    super.key,
    this.query,
    this.categoryId,
    this.catalogId,
    this.otkuda = 'неизвестно',
  });

  /// Откуда блок: нужен только для журнала, чтобы различать экраны.
  final String otkuda;

  /// Поисковый запрос с главного экрана. Пусто значит вся площадка.
  final String? query;

  /*
   * РАЗДЕЛ ВЫДАЧИ (задача 105, 08.12.2026).
   *
   * Тот же блок карты теперь стоит и на экране выдачи, куда человек
   * попадает из фильтров и из разделов. Там отбор не только словом: если
   * выбрана «Недвижимость», на карте должна быть она же, иначе карта
   * показывает одно, а список под ней другое.
   */
  final int? categoryId;
  final int? catalogId;

  @override
  State<MapPreviewCard> createState() => _MapPreviewCardState();
}

class _MapPreviewCardState extends State<MapPreviewCard>
    with AutomaticKeepAliveClientMixin {
  /*
   * БЛОК КАРТЫ НЕ ВЫГРУЖАЕТСЯ ИЗ ЛЕНТЫ (16.12.2026).
   *
   * Лента выбрасывает из дерева всё, что уехало достаточно далеко за край
   * экрана, и строит заново, когда человек возвращается. Для карточки
   * объявления это правильно и дёшево. Для нативной карты это беда: вместе
   * с блоком уничтожается и поднимается заново сама карта, а её подъём
   * занимает сотни миллисекунд в главном потоке.
   *
   * Так и получалось в журнале: «Поднимаю карту в ленте» появлялось второй
   * раз ровно после того, как человек пролистал ленту вниз и вернулся.
   *
   * Здесь мы просим ленту оставить блок в живых. Он один на экран, и его
   * вес несравним с ценой повторного подъёма карты.
   */
  @override
  bool get wantKeepAlive => true;

  /*
   * ВЫСОТА КАРТЫ В ЛЕНТЕ (правка 08.12.2026, задача 105).
   *
   * Было 180, примерно как фотография карточки объявления. По просьбе
   * заказчика треть от этого: карта в ленте отвечает на вопрос «что есть
   * рядом», а не заменяет собой большую карту, и полэкрана под неё
   * отдавать незачем. Кто захочет разглядывать, нажмёт и откроет её во
   * весь экран.
   */
  static const double _height = 60;

  /// Больше на такой карте всё равно не разглядеть, а запрос тяжелеет.
  static const int _limit = 200;

  ymk.Map? _map;
  ymk.ClusterizedPlacemarkCollection? _points;

  /// Слушателя групп карта держит слабой ссылкой, поэтому он живёт полем.
  late final _PreviewClusters _clusters = _PreviewClusters(_flagFor, () => _scale);

  double _scale = 1;

  /// Точки ещё ни разу не приезжали: на месте карты стоит скелетон.
  bool _pervayaZagruzka = true;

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
  Widget? _mapView;

  /*
   * КАРТА РОЖДАЕТСЯ ОДИН РАЗ, И ТОЛЬКО КОГДА БЛОК ПОКАЗАЛСЯ НА ЭКРАНЕ
   * (16.12.2026, уточнено после проверки).
   *
   * ЧТО БЫЛО. Нативная карта создавалась вместе с лентой, даже если блок
   * лежал далеко внизу и человек до него не долистал. В журнале это видно
   * как «Hosting view in view hierarchy for platform view» и разбор стилей
   * карты по триста-семьсот миллисекунд В ГЛАВНОМ ПОТОКЕ, рядом со
   * «Skipped 172 frames». Лент у нас две, главная и выдача, и каждая
   * держала свою карту всё время жизни экрана.
   *
   * ПЕРВАЯ ПОПЫТКА БЫЛА НЕВЕРНОЙ. Я не только откладывал создание, но и
   * УБИРАЛ карту, когда блок уезжал далеко. Выглядело это плохо: человек
   * возвращался к блоку и снова видел серый прямоугольник, пока карта
   * поднимается заново. Пересоздание нативной карты и есть самое дорогое
   * действие, ради избавления от которого всё затевалось.
   *
   * КАК СЕЙЧАС. Карта создаётся при первом появлении блока на экране и
   * дальше живёт, пока жив экран. Старт приложения её больше не ждёт, а
   * повторных подъёмов не происходит вовсе.
   */
  bool _kartaSozdana = false;

  ScrollPosition? _lenta;

  /// Страховка на случай, если к первому кадру размеры ещё не устоялись.
  Timer? _pervayaProverka;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _podpisatsya();

      // Блок может оказаться видимым сразу, без единой прокрутки: тогда
      // слушателя никто не дёрнет, и проверить надо самим. Повторяем
      // несколько раз, пока лента раскладывается.
      _pervayaProverka = Timer.periodic(
        const Duration(milliseconds: 300),
        (t) {
          if (!mounted || _kartaSozdana) {
            t.cancel();

            return;
          }

          if (t.tick > 20) t.cancel();

          _podpisatsya();
          _proverit();
        },
      );
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _podpisatsya();
  }

  /// Подписаться на прокрутку той ленты, внутри которой стоит блок.
  void _podpisatsya() {
    if (!mounted || _kartaSozdana) return;

    final position = Scrollable.maybeOf(context)?.position;

    if (position == null) {
      // Ленты нет вовсе: блок стоит сам по себе, показываем карту сразу.
      _sozdatKartu();

      return;
    }

    if (identical(position, _lenta)) {
      _proverit();

      return;
    }

    _lenta?.removeListener(_proverit);
    _lenta = position;
    _lenta!.addListener(_proverit);

    _proverit();
  }

  /// Виден ли блок сейчас, с запасом в пол-экрана снизу.
  void _proverit() {
    if (!mounted || _kartaSozdana) return;

    final box = context.findRenderObject() as RenderBox?;

    if (box == null || !box.hasSize) return;

    final verh = box.localToGlobal(Offset.zero).dy;
    final niz = verh + box.size.height;
    final ekran = MediaQuery.of(context).size.height;

    // Создаём, когда блок подошёл на пол-экрана снизу или уже виден.
    if (niz > -ekran * 0.5 && verh < ekran * 1.5) _sozdatKartu();
  }

  void _sozdatKartu() {
    if (_kartaSozdana || !mounted) return;

    _pervayaProverka?.cancel();
    _lenta?.removeListener(_proverit);
    _lenta = null;

    setState(() {
      _kartaSozdana = true;
      MapService.mapShown();
      _mapView = YandexMap(onMapCreated: _onMapCreated);
    });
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

    if (_otbor == _drawnFor) return;

    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 700), () {
      if (mounted && _otbor != _drawnFor) _load();
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _pervayaProverka?.cancel();
    _lenta?.removeListener(_proverit);

    // Говорим «карта ушла» только если она действительно была создана:
    // счётчик карт в службе иначе уйдёт в минус.
    if (_kartaSozdana) MapService.mapHidden();

    super.dispose();
  }

  String get _query => (widget.query ?? '').trim();

  /// Весь отбор одной строкой: по ней понимаем, что карту надо
  /// перерисовать. Раньше здесь было одно только слово.
  String get _otbor => '$_query|${widget.categoryId}|${widget.catalogId}';

  @override
  Widget build(BuildContext context) {
    // Обязателен для сохранения блока в ленте, см. wantKeepAlive выше.
    super.build(context);

    // Ключа карт в сборке нет: блок просто не показываем, как и везде.
    if (!MapService.ready) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        /*
         * ОТСТУПЫ СВЕРХУ И СНИЗУ ОДИНАКОВЫЕ (правка 04.12.2026).
         *
         * Блок стоит между каруселью разделов и «Самым новым», и выглядеть
         * должен одинаково с обеих сторон. Карусель заканчивается своими
         * пятью точками, поэтому сверху мы не добавляем ничего, а снизу
         * ставим такие же пять: иначе сверху зазор вдвое больше, что и
         * бросалось в глаза.
         */
        const Padding(
          padding: EdgeInsets.fromLTRB(12, 0, 12, 5),
          child: Text(
            'Объявления на карте',
            style: TextStyle(
              color: textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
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
                    if (_mapView != null)
                      Positioned.fill(child: IgnorePointer(child: _mapView!)),

                    /*
                     * СКЕЛЕТОН, ПОКА ТОЧКИ НЕ ПРИЕХАЛИ (правка 04.12.2026).
                     *
                     * Лента на обновлении вся уходит в скелетон, и только
                     * карта оставалась живой: сначала пустой серой, потом
                     * рывком с метками. Теперь место карты ведёт себя как
                     * остальные блоки.
                     */
                    // Пока карта не создана или точки не приехали, на её
                    // месте та же серая подложка: лента не должна прыгать.
                    if (_pervayaZagruzka || _mapView == null)
                      Positioned.fill(
                        child: Container(color: secondaryBackground),
                      ),

                    /*
                     * «В КАРТАХ» ВМЕСТО «СМОТРЕТЬ НА КАРТЕ» (правка
                     * заказчика 28.12.2026).
                     *
                     * Синяя кнопка вела на нашу же карту, туда же, куда и
                     * нажатие по самой полосе, то есть делала то, что и
                     * так делается. А место занимала.
                     *
                     * ВМЕСТО НЕЁ КНОПКА В ЯНДЕКС КАРТЫ, и она здесь не по
                     * вкусу, а по лицензии MapKit: на карте всегда должна
                     * быть видна кнопка перехода в Яндекс Карты.
                     *
                     * СЛЕВА, А НЕ СПРАВА, как стояла синяя: справа внизу
                     * логотип Яндекса, и прежняя кнопка его закрывала,
                     * чего то же условие не разрешает.
                     */
                    if (!_pervayaZagruzka && _mapView != null)
                      Positioned(
                        /*
                         * ПРИЖАТА К НИЗУ, В ОДНУ СТРОКУ С ЛОГОТИПОМ
                         * ЯНДЕКСА (правка заказчика 28.12.2026).
                         *
                         * Полоса высотой шестьдесят точек, и кнопка с
                         * прежними отступами висела посреди неё, будто
                         * сама по себе. Логотип Яндекса карта рисует у
                         * самого низа, и кнопка должна стоять на той же
                         * линии, иначе их двое и они не в паре.
                         */
                        left: 4,
                        bottom: 3,
                        child: OpenInYandexMaps(
                          onTap: _otkrytVKartah,
                          uzkaya: true,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),

        // Столько же, сколько карусель оставляет сверху.
        const SizedBox(height: 5),
      ],
    );
  }

  /// Открыть в Яндекс Картах то место, что сейчас в середине полосы.
  void _otkrytVKartah() {
    final at = _map?.cameraPosition.target;

    if (at == null) return;

    OpenInYandexMaps.otkryt(
      MapPoint(
        lat: at.latitude,
        lon: at.longitude,
        precision: 'building',
        radius: 0,
      ),
    );
  }

  /// Открыть большую карту с тем же запросом.
  void _open() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MapScreen(
          query: _query.isEmpty ? null : _query,
          categoryId: widget.categoryId,
          catalogId: widget.catalogId,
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

    /*
     * КАДР БЕРЁМ ПО ВЫБРАННОМУ МЕСТУ (правка 04.12.2026).
     *
     * Раньше точки спрашивались по всему шару, и карта в ленте у человека
     * с выбранными Кузьминками открывалась на Мариуполе: объявлений там
     * больше всего, и в потолок попадали именно они. Теперь, как и на
     * большой карте, сначала смотрим, что человек выбрал.
     *
     * Сброшенный город значит «покажи всё»: тогда шар и остаётся.
     */
    final ramka = await _ramka();

    if (!mounted || myId != _loadId) return;

    MapPointsResult result;

    try {
      result = await ApiService.mapPointsResult(
        north: ramka.north,
        south: ramka.south,
        east: ramka.east,
        west: ramka.west,
        kind: 'all',
        query: query.isEmpty ? null : query,
        categoryId: widget.categoryId,
        catalogId: widget.catalogId,
        limit: _limit,
      );
    } catch (e) {
      log.e('Карта в ленте: точки не пришли: $e');

      if (!mounted || myId != _loadId) return;

      // Скелетон снимаем и при неудаче: иначе на его месте навсегда
      // остался бы серый прямоугольник.
      setState(() => _pervayaZagruzka = false);

      return;
    }

    if (!mounted || myId != _loadId) return;

    final items = result.items;

    _scale = MediaQuery.of(context).devicePixelRatio / 3;

    points.clear();

    /*
     * ОДИНОЧНАЯ МЕТКА ЭТО КАПЛЯ (задача 104, 07.12.2026).
     *
     * Подписи на маленькой карте мы не пишем, а рисовали широкую плашку
     * под цену: по карте стояли пустые красные заплатки, за которыми не
     * видно самой карты. Плашка остаётся только у групп, где в ней есть
     * число.
     */
    final pin = _pinIcon();

    for (final item in items) {
      final mark = points.addPlacemarkWithImage(
        ymk.Point(latitude: item.lat, longitude: item.lon),
        pin,
      );

      mark.setIconStyle(
        ymk.IconStyle(anchor: const math.Point(0.5, 1.0), scale: _scale),
      );
    }

    // Без этого вызова ни метки, ни группы не нарисуются.
    // Те же настройки, что на большой карте (задача 104, 07.12.2026):
    // группы вплоть до масштаба улицы, иначе город превращается в
    // сплошное красное пятно из налезающих меток.
    // Группы на всех масштабах, как на большой карте: иначе объявления
    // из одной точки лягут друг на друга.
    points.clusterPlacemarks(clusterRadius: 72, minZoom: 21);

    _fit(map, items, ramka);

    setState(() {
      _pervayaZagruzka = false;
      _drawnFor = _otbor;
    });
  }

  /// Кадр, по которому спрашиваем точки: вокруг выбранного места или весь шар.
  Future<_Ramka> _ramka() async {
    final place = SelectedCityService();

    /*
     * Та же развилка, что на большом экране карты: `cityId` это город,
     * выбранный в шапке, `mapCityId` это город из профиля, когда человек
     * ничего не выбирал. Нажал «Сбросить» значит города нет совсем.
     */
    final cityId = place.isAllRegions || place.feedAllRegions
        ? place.cityId
        : place.mapCityId;

    if (cityId != null) {
      final city = await ApiService.geoResolve(cityId: cityId);

      if (city != null) {
        // Примерно шестьдесят километров в каждую сторону: город с
        // ближними окрестностями.
        return _Ramka.vokrug(city.lat, city.lon, 0.6, 1.0);
      }
    }

    final regionId = place.regionId;

    if (regionId != null) {
      final region = await ApiService.geoResolve(regionId: regionId);

      if (region != null) {
        return _Ramka.vokrug(region.lat, region.lon, 2.2, 3.4);
      }
    }

    return const _Ramka(north: 85, south: -85, east: 180, west: -180);
  }

  /// Подводит камеру так, чтобы точки попали в кадр.
  ///
  /// Считаем по основной массе: одно объявление на другом конце страны
  /// иначе уводит камеру в космос, и человек видит глобус вместо города.
  void _fit(ymk.Map map, List<MapItem> items, _Ramka ramka) {
    /*
     * ПУСТО, НО МЕСТО ИЗВЕСТНО. Человек выбрал город, а объявлений там
     * нет: показываем сам город, иначе в ленте остался бы глобус и
     * выглядело бы это как поломка карты.
     */
    if (items.isEmpty) {
      final lat = ramka.centerLat;
      final lon = ramka.centerLon;

      if (lat != null && lon != null) {
        map.move(
          ymk.CameraPosition(
            ymk.Point(latitude: lat, longitude: lon),
            zoom: 10.5,
            azimuth: 0.0,
            tilt: 0.0,
          ),
        );
      }

      return;
    }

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

  /*
   * Картинки меток берутся ФАЙЛАМИ, а не рисуются в коде. Собранные в
   * памяти картинки уже вешали приложение намертво, см. map_screen.dart.
   */
  final Map<String, ymk_image.ImageProvider> _ikonki = {};

  ymk_image.ImageProvider _asset(String name) {
    return _ikonki[name] ??= ymk_image.ImageProvider.fromImageProvider(
      AssetImage('assets/home_page/$name'),
    );
  }

  /// Капля: метка без подписи.
  ymk_image.ImageProvider _pinIcon() => _asset('map_pin.png');

  /// Плашка под длину числа в группе.
  ///
  /// Чисел тут немного, «2», «37», «99+», поэтому меряем проще, чем на
  /// большой карте: до трёх знаков узкая, дальше следующая.
  ymk_image.ImageProvider _flagFor(String text) {
    if (text.length <= 3) return _asset('map_flag_w44.png');

    return _asset('map_flag_w64.png');
  }
}

/// Оформление групп на маленькой карте: кружок с числом.
class _PreviewClusters extends ymk.ClusterListener {
  _PreviewClusters(this.icon, this.scale);

  /// Плашка под длину числа: «2» не должно занимать столько же места,
  /// сколько «99+».
  final ymk_image.ImageProvider Function(String text) icon;

  /// Функцией, а не числом: плотность экрана известна позже, чем
  /// создаётся слушатель.
  final double Function() scale;

  @override
  void onClusterAdded(ymk.Cluster cluster) {
    final text = cluster.size > 99 ? '99+' : '${cluster.size}';

    cluster.appearance.setIconWithStyle(
      icon(text),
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
      text: text,
    );
  }
}

/// Прямоугольник, по которому спрашиваем точки.
class _Ramka {
  const _Ramka({
    required this.north,
    required this.south,
    required this.east,
    required this.west,
    this.centerLat,
    this.centerLon,
  });

  /// Кадр вокруг точки с запасом в градусах по широте и долготе.
  factory _Ramka.vokrug(double lat, double lon, double latSpan, double lonSpan) {
    return _Ramka(
      north: (lat + latSpan).clamp(-85.0, 85.0),
      south: (lat - latSpan).clamp(-85.0, 85.0),
      east: (lon + lonSpan).clamp(-180.0, 180.0),
      west: (lon - lonSpan).clamp(-180.0, 180.0),
      centerLat: lat,
      centerLon: lon,
    );
  }

  final double north;
  final double south;
  final double east;
  final double west;

  /// Середина выбранного места. Пусто, когда кадр это весь шар.
  final double? centerLat;
  final double? centerLon;
}
