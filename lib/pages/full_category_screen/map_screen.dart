// ============================================================
//  "Экран карты выдачи"
// ============================================================

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show Factory;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:lidle/constants.dart';
import 'package:lidle/core/logger.dart';
import 'package:lidle/models/catalog_model.dart' as catalog_models show Catalog, CatalogsResponse;
import 'package:lidle/models/home_models.dart' as home;
import 'package:lidle/models/map_item.dart';
import 'package:lidle/models/map_point.dart';
import 'package:lidle/widgets/map/price_flag.dart';
import 'package:lidle/pages/full_category_screen/mini_property_details_screen.dart';
import 'package:lidle/pages/full_category_screen/real_estate_listings_screen.dart';
import 'package:lidle/pages/full_category_screen/seller_profile_screen.dart';
import 'package:lidle/pages/products/product_details_screen.dart';
import 'package:lidle/services/api_service.dart';
import 'package:lidle/services/api/map_quota_api.dart';
import 'package:lidle/widgets/common/open_in_yandex_maps.dart';
import 'package:lidle/services/map_service.dart';
import 'package:lidle/services/selected_city_service.dart';
import 'package:yandex_maps_mapkit_lite/image.dart' as ymk_image;
import 'package:yandex_maps_mapkit_lite/mapkit.dart' as ymk;
import 'package:yandex_maps_mapkit_lite/yandex_map.dart';

/// Карта со всеми объявлениями и товарами (задача 71, 27.11.2026).
///
/// ЧТО БЫЛО ДО. На этом месте лежал снимок карты картинкой, `map.png`, два
/// мегабайта. Нажатие на него открывало одно и то же объявление, заведённое
/// в коде. Заглушка стояла с тех времён, когда координат в системе не было
/// вовсе.
///
/// ГРУЗИМ ТОЛЬКО ТО, ЧТО ВИДНО. Карта спрашивает точки по прямоугольнику
/// кадра и делает это, когда движение закончилось: на каждом кадре это
/// означало бы десятки запросов на одно движение пальца.
///
/// МЕТКИ СЛИПАЮТСЯ В ГРУППЫ. В городе в кадр попадают сотни объявлений, и
/// без этого карта превращается в сплошное пятно из меток. Группа
/// показывает, сколько внутри, и разваливается при приближении.
class MapScreen extends StatefulWidget {
  static const String routeName = '/map';

  const MapScreen({
    super.key,
    this.categoryId,
    this.catalogId,
    this.query,
    this.kind = 'all',
    this.seller,
    this.sort,
    this.title = 'На карте',
    this.ownerId,
    this.focus,
  });

  /// Та же категория, что в выдаче, если на карту пришли из неё.
  final int? categoryId;

  /// Каталог целиком: на экране разделов в руках именно он, а номера
  /// категории там нет. Без этого на карту уходила вся площадка.
  final int? catalogId;

  /// Тот же поисковый запрос, что в выдаче.
  final String? query;

  /// `adverts`, `products` или `all`.
  final String kind;

  /// Кто продаёт: `private` или `business`. Пусто значит без разницы.
  ///
  /// Приходит с экрана фильтров. У нас это не поле пользователя, а
  /// характеристика объявления «Частное лицо / Бизнес», отбор делает
  /// сервер.
  final String? seller;

  /// Порядок выборки: `newest`, `oldest`, `price_desc`, `price_asc`.
  ///
  /// На карте он решает не вид списка, а КАКИЕ объявления попадут в кадр,
  /// когда их больше потолка.
  final String? sort;

  final String title;

  /*
   * КАРТА ОДНОЙ КОМПАНИИ (задача 103, 07.12.2026).
   *
   * Номер ВЛАДЕЛЬЦА точки продаж. Приходит, когда карту открыли со
   * страницы компании или из её объявления: тогда на карте только её
   * точки и только её объявления. Крестик в строке поиска это снимает.
   */
  final int? ownerId;

  /*
   * МЕСТО, К КОТОРОМУ НАДО ПОДЪЕХАТЬ (задача 103, 07.12.2026).
   *
   * Карту открыли из объявления обычного человека: компании у него нет,
   * показывать «всё от этого продавца» незачем, но подвести камеру к
   * самому объявлению надо, иначе он попадёт на свой город вообще.
   */
  final MapPoint? focus;

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  ymk.Map? _map;
  ymk.ClusterizedPlacemarkCollection? _points;

  /// Слушатели карта держит слабыми ссылками, поэтому они живут полями.
  late final _MapWatch _watch = _MapWatch(_onCameraStopped);

  /*
   * ОДИН СЛУШАТЕЛЬ НАЖАТИЯ НА ВСЕ МЕТКИ.
   *
   * Я менял это на свой слушатель для каждой метки, когда искал причину
   * зависания, и зря: так было и в той версии, где нажатие работало.
   * Возвращаю как было, лишних отличий от рабочего состояния быть не
   * должно.
   */
  late final _ItemTap _itemTap = _ItemTap(_openItem);

  late final _Clusters _clusters = _Clusters(
    (text) => _flagFor(text),
    _onClusterTap,
    () => _scale,
    (n) => n > 99 ? '99+' : '$n',
  );

  /// Во сколько раз уменьшать картинку флажка. Она нарисована под экран с
  /// тройной плотностью, то есть ширина плашки там 120 точек.
  double _scale = 1.0;

  Timer? _debounce;
  bool _loading = false;

  /*
   * ПОИСК И РАЗДЕЛЫ ПРЯМО НА КАРТЕ (задача 100, 04.12.2026).
   *
   * Раньше карта показывала ровно то, с чем её открыли, и поменять это
   * можно было только вернувшись назад. Теперь запрос и раздел живут в
   * состоянии экрана: строка поиска и полоса разделов сверху меняют их,
   * и карта перерисовывается на месте.
   */
  late String? _query = widget.query;
  late int? _catalogId = widget.catalogId;

  /// Компания, которой ограничена карта. Снимается крестиком в поиске.
  late int? _ownerId = widget.ownerId;

  /// Последний ответ сервера пришёл по компании: тогда камеру подводим к
  /// тому, что нашлось, а не к выбранному городу. Компания вполне может
  /// стоять в другом городе, и там человека ждала бы пустая карта.
  bool _poKompanii = false;

  late final TextEditingController _search =
      TextEditingController(text: widget.query ?? '');

  /// Разделы для полосы переключателей. Пусто, пока не приехали.
  List<catalog_models.Catalog> _catalogs = const [];

  /// Первая загрузка на этом экране: после неё камера один раз подъезжает
  /// к найденным объявлениям.
  bool _firstLoad = true;

  /// Сколько точек нашлось в последний раз. По нему показываем, что здесь
  /// пусто, вместо молчаливой карты.
  int _found = 0;

  /// Сколько меток реально нарисовано. Их не больше потолка, а объявлений
  /// в кадре может быть во много раз больше: по этой паре чисел надпись и
  /// объясняет человеку, что он видит.
  int _narisovano = 0;

  /*
   * ВИДЖЕТ КАРТЫ СОБИРАЕТСЯ ОДИН РАЗ (правка 30.11.2026).
   *
   * Перестройка экрана пересобирала и его, а вместе с ним распознаватель
   * жестов у нативной карты. Само по себе приложение от этого не вставало,
   * но трогать карту без нужды мы больше не хотим: в построении отдаётся
   * ровно тот же объект, и перестройка до неё просто не доходит.
   */
  late final Widget _mapView = YandexMap(
    gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
      Factory<OneSequenceGestureRecognizer>(() => EagerGestureRecognizer()),
    },
    onMapCreated: _onMapCreated,
  );

  /// Что сейчас показано на карте. По нажатию на метку ищем здесь.
  final Map<int, MapItem> _shown = {};

  /// Зелёные метки с числом: компании, собранные в кучу в одном доме.
  /// По нажатию на такую метку они разлетаются веером.
  final Map<int, List<MapItem>> _kuchiMagazinov = {};

  /// Последние приехавшие точки: по ним возвращаем метки, когда
  /// схлопывается веер, не дёргая сервер заново.
  List<MapItem> _poslednie = const [];

  /*
   * ВЕЕР: МЕТКИ, РАЗЛЕТЕВШИЕСЯ ИЗ ОДНОЙ ТОЧКИ (задача 104, 07.12.2026).
   *
   * Отдельной коллекцией, а не в общей: эти метки стоят не там, где
   * объявление, а вокруг него, и попадать в группировку им нельзя,
   * иначе они тут же слиплись бы обратно.
   */
  ymk.MapObjectCollection? _veer;

  /*
   * МАГАЗИНЫ ОТДЕЛЬНЫМ СЛОЕМ, И ЗЕЛЁНЫЙ ТОЛЬКО У НИХ (07.12.2026).
   *
   * Пробовал класть их в общую коллекцию и красить группу в зелёный,
   * если внутри есть компания. Так делать нельзя: зелёными становились
   * группы из одних квартир, и карта начинала врать про то, где
   * магазины. Зелёный значит компания, и ничего больше.
   *
   * Магазинов в кадре десятки, поэтому группировка им не нужна.
   */
  ymk.MapObjectCollection? _shops;

  /// Раскрыт ли сейчас веер. По нему прячем его при движении карты.
  bool _veerOtkryt = false;

  /// Карту двигаем мы сами, подводя её под раскрытый веер. Слушателю
  /// камеры на такое движение реагировать не надо.
  bool _svoyoDvizhenie = false;

  /*
   * РАЗРЕШЕНИЕ НА ПОКАЗ КАРТЫ (задача 135, 28.12.2026).
   *
   * У ключа карт Яндекса предел в тысячу запросов в сутки. Спрашиваем
   * сервер, можно ли ещё: null пока ждём ответ, дальше да или нет.
   */
  bool? _razresheno;

  @override
  void initState() {
    super.initState();
    MapService.mapShown();
    _loadCatalogs();
    _sprositRazreshenie();
  }

  Future<void> _sprositRazreshenie() async {
    final otvet = await MapQuotaApi.mozhno(ownerId: widget.ownerId);

    if (!mounted) return;

    setState(() => _razresheno = otvet);
  }

  /// Разделы для полосы переключателей.
  ///
  /// Не приехали, значит полосы просто нет: карта от этого работать не
  /// перестаёт, а пустая полоса выглядела бы поломкой.
  Future<void> _loadCatalogs() async {
    try {
      /*
       * ТОЛЬКО ТЕ РАЗДЕЛЫ, ГДЕ ЕСТЬ ОБЪЯВЛЕНИЯ (правка 04.12.2026).
       *
       * Полоса строилась по всем каталогам площадки, и в ней висели
       * «Афиша» и «Животные», где нет ни одного объявления. Человек
       * нажимает и получает пустую карту, то есть мы сами предложили ему
       * тупик.
       *
       * Сервер отдаёт номера разделов, в которых что-то есть. Не ответил,
       * значит показываем все: полоса без разделов хуже полосы с лишними.
       */
      final results = await Future.wait([
        ApiService.getCatalogs(),
        ApiService.mapCatalogs(),
      ]);

      if (!mounted) return;

      final all = (results[0] as catalog_models.CatalogsResponse).data;
      final suschestvuyut = results[1] as List<int>;

      final spisok = suschestvuyut.isEmpty
          ? all
          : all.where((c) => suschestvuyut.contains(c.id)).toList();

      setState(() => _catalogs = spisok);
    } catch (e) {
      log.d('Карта: разделы для полосы не пришли: $e');
    }
  }

  /// Поменяли запрос или раздел: перерисовываем карту и подводим камеру
  /// заново, иначе человек остаётся смотреть на пустой кадр, когда то,
  /// что он выбрал, находится в другом месте.
  void _refilter() {
    _debounce?.cancel();
    _firstLoad = true;
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    _debounce?.cancel();
    _map?.removeCameraListener(_watch);
    MapService.mapHidden();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    /*
     * ЭКРАН ЦЕЛИКОМ ЗАНЯТ КАРТОЙ, и подменить её адресом строкой, как в
     * карточке объявления, здесь нечем. Поэтому, пока ждём ответ и когда
     * отказали, показываем ту же заглушку, что и сборка без ключа карт.
     */
    if (!MapService.ready || _razresheno != true) {
      return Scaffold(
        backgroundColor: primaryBackground,
        appBar: AppBar(
          backgroundColor: formBackground,
          foregroundColor: textPrimary,
          title: Text(widget.title, style: const TextStyle(fontSize: 17)),
        ),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Карта сейчас недоступна',
              style: TextStyle(color: textSecondary, fontSize: 14),
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    /*
     * НАД КАРТОЙ ВИСИТ ТОЛЬКО ТО, ЧТО БЫЛО ТУТ С ПЕРВОГО КАДРА
     * (правка 30.11.2026, разбор задачи 95).
     *
     * Окно объявления сюда НЕ кладётся, и это не вкусовщина. Виджет,
     * который появляется над нативной картой уже после того, как она
     * нарисована, вешает приложение намертво: главный поток встаёт, и
     * через несколько секунд система убивает приложение. В журнале при
     * этом ни одной ошибки, только tombstone и обрыв связи.
     *
     * Проверено по журналу дословно: наш обработчик доходит до конца и
     * печатает, что окно открыто, а вис наступает уже на рисовании.
     *
     * Окно показываем отдельным слоем поверх всего экрана, через
     * `showModalBottomSheet`. Так было в первой версии этого экрана, и
     * так работало. Подробнее у `_showCard`.
     */
    return Scaffold(
      backgroundColor: primaryBackground,
      body: Stack(
        children: [
          Positioned.fill(child: _mapView),

          // Возврат, поиск и разделы одной полосой сверху.
          _verh(),

          // Надпись: одна на все случаи.
          _note(),

          // Кнопка «Список» в левом нижнем углу.
          _spisok(),

          // Приближение и отдаление кнопками, справа.
          _masshtab(),
          _vKartah(),
        ],
      ),
    );
  }

  /*
   * КНОПКА «СПИСОК» (задача 105, 08.12.2026).
   *
   * Александр показал, как это сделано у Авито: карта и список это два
   * взгляда на одну и ту же выдачу, и переключаться между ними человек
   * должен одним нажатием, а не возвратом на главную и повторным
   * поиском.
   *
   * ОТБОР ПЕРЕЕЗЖАЕТ ЦЕЛИКОМ: слово из строки поиска и выбранный раздел.
   * Искал «дом», значит в списке дома, и слово стоит в строке поиска
   * того экрана, чтобы человек видел, по чему собрана выдача.
   *
   * ОТБИРАЕТ ПО СЛОВУ СЕРВЕР, той же ручкой выдачи, что и главная. Это
   * важно: на карте лежит до пятисот ближайших точек, а в списке должно
   * быть всё, что нашлось, с подгрузкой страницами.
   */
  /*
   * КНОПКИ ПРИБЛИЖЕНИЯ (задача 105, 08.12.2026).
   *
   * Щипок двумя пальцами работает и без них, но одной рукой с телефоном
   * это неудобно, и на всех картах, от Авито до самих Яндекс Карт, эти
   * две кнопки есть. Человек их ищет.
   *
   * ШАГ В ЕДИНИЦУ МАСШТАБА, то есть вдвое по расстоянию: так же, как при
   * двойном нажатии по карте. Пределы те же, что у самой карты, ниже
   * второго и выше двадцать первого она не уходит.
   *
   * ДВИЖЕНИЕ ОБЫЧНОЕ, не наше служебное: пусть слушатель камеры сработает
   * и подгрузит точки нового кадра. Прятать его здесь нечего, человек
   * сам попросил сменить кадр.
   */
  /*
   * КНОПКА «ОТКРЫТЬ В КАРТАХ» (задача 135, 28.12.2026).
   *
   * Требование лицензии MapKit, подтверждённое поддержкой Яндекса для
   * мобильных приложений. Прятать и перекрывать нельзя.
   *
   * НАД КНОПКОЙ «СПИСОК» (правка заказчика 28.12.2026). Сначала стояла
   * слева по центру, посреди пустого места, и смотрелась там случайной.
   * Внизу слева она попадает в один столбик с «Списком», а это
   * единственные две кнопки экрана, которые уводят с него совсем.
   *
   * СПРАВА ВНИЗУ ЕЁ СТАВИТЬ НЕЛЬЗЯ: там логотип Яндекса, перекрывать его
   * запрещено тем же условием лицензии, что требует саму кнопку.
   *
   * ВЕДЁТ НА ТЕКУЩИЙ КАДР, а не на точку объявления: человек возит карту
   * и смотрит окрестности, и открыть он хочет то место, где сейчас
   * находится.
   */
  Widget _vKartah() {
    return SafeArea(
      child: Align(
        alignment: Alignment.bottomLeft,
        child: Padding(
          // Отступ снизу: «Список» стоит на шестнадцати и сам высотой
          // около сорока, плюс восемь между кнопками.
          padding: const EdgeInsets.only(left: 12, bottom: 64),
          child: OpenInYandexMaps(onTap: _otkrytVKartah, compact: false),
        ),
      ),
    );
  }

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

  Widget _masshtab() {
    return SafeArea(
      child: Align(
        alignment: Alignment.centerRight,
        child: Padding(
          padding: const EdgeInsets.only(right: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _knopkaMasshtaba(Icons.add, 1),
              const SizedBox(height: 8),
              _knopkaMasshtaba(Icons.remove, -1),
            ],
          ),
        ),
      ),
    );
  }

  Widget _knopkaMasshtaba(IconData znak, double shag) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _priblizit(shag),
      child: Container(
        width: 44,
        height: 44,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: formBackground,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(znak, size: 22, color: Colors.white),
      ),
    );
  }

  void _priblizit(double shag) {
    final map = _map;

    if (map == null) return;

    final seychas = map.cameraPosition;
    final novyy = (seychas.zoom + shag).clamp(2.0, 21.0);

    if (novyy == seychas.zoom) return;

    map.move(
      ymk.CameraPosition(
        seychas.target,
        zoom: novyy,
        azimuth: 0.0,
        tilt: 0.0,
      ),
    );
  }

  Widget _spisok() {
    String? razdel;

    for (final c in _catalogs) {
      if (c.id == _catalogId) {
        razdel = c.name;

        break;
      }
    }

    return SafeArea(
      child: Align(
        alignment: Alignment.bottomLeft,
        child: Padding(
          padding: const EdgeInsets.only(left: 12, bottom: 16),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => RealEstateListingsScreen(
                  catalogId: _catalogId,
                  categoryName: razdel,
                  catalogName: razdel,
                  search: (_query ?? '').trim().isEmpty ? null : _query,
                ),
              ),
            ),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: formBackground,
                borderRadius: BorderRadius.circular(22),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.format_list_bulleted,
                      size: 18, color: Colors.white),
                  SizedBox(width: 8),
                  Text(
                    'Список',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Полоса сверху: возврат, строка поиска и разделы.
  ///
  /// ЗАЧЕМ ПОИСК ПРЯМО ЗДЕСЬ. Человек приходит на карту посмотреть, что
  /// есть рядом, и первое, что он хочет, это сузить: не всё подряд, а
  /// квартиры. Возвращаться на главную ради этого он не станет.
  ///
  /// ПОИСК ПО ВВОДУ С КЛАВИАТУРЫ, А НЕ ПО КАЖДОМУ СИМВОЛУ. Карта тяжелее
  /// списка: каждая перерисовка это запрос и пересборка меток.
  Widget _verh() {
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            child: Row(
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => Navigator.of(context).maybePop(),
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.arrow_back,
                      size: 18,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Container(
                    height: 40,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.search, size: 18, color: Colors.white70),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _search,
                            textInputAction: TextInputAction.search,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                            ),
                            decoration: const InputDecoration(
                              isDense: true,
                              border: InputBorder.none,
                              hintText: 'Поиск по карте',
                              hintStyle: TextStyle(
                                color: Colors.white54,
                                fontSize: 14,
                              ),
                            ),
                            onSubmitted: (value) {
                              final text = value.trim();

                              setState(() {
                                _query = text.isEmpty ? null : text;

                                /*
                                 * НОВЫЙ ПОИСК ОТМЕНЯЕТ ПРЕЖНЮЮ КОМПАНИЮ
                                 * (задача 103). Иначе человек, пришедший
                                 * на карту Аякса и набравший «квартира»,
                                 * остался бы в квартирах одного Аякса и
                                 * не понял бы, почему их три.
                                 */
                                _ownerId = null;
                              });

                              _refilter();
                            },
                          ),
                        ),
                        if ((_query ?? '').isNotEmpty || _ownerId != null)
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              _search.clear();

                              setState(() {
                                _query = null;
                                // Крестик снимает и компанию: это и есть
                                // возврат к обычной карте.
                                _ownerId = null;
                                _poKompanii = false;
                              });

                              _refilter();
                            },
                            child: const Padding(
                              padding: EdgeInsets.only(left: 6),
                              child: Icon(
                                Icons.close,
                                size: 18,
                                color: Colors.white70,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          if (_catalogs.isNotEmpty) _razdely(),
        ],
      ),
    );
  }

  /// Полоса разделов: нажал «Недвижимость», на карте остались только она.
  ///
  /// КАТАЛОГ, А НЕ КАТЕГОРИЯ. В руках у полосы верхний уровень дерева, и
  /// ручка точек умеет отбирать по нему целиком, со всеми вложенными.
  Widget _razdely() {
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        itemCount: _catalogs.length + 1,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          if (index == 0) {
            return _chip(
              'Все объявления',
              _catalogId == null,
              () {
                if (_catalogId == null) return;

                setState(() => _catalogId = null);
                _refilter();
              },
            );
          }

          final catalog = _catalogs[index - 1];

          return _chip(
            catalog.name,
            _catalogId == catalog.id,
            () {
              if (_catalogId == catalog.id) return;

              setState(() => _catalogId = catalog.id);
              _refilter();
            },
          );
        },
      ),
    );
  }

  Widget _chip(String text, bool selected, VoidCallback onTap) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: selected
              ? activeIconColor.withValues(alpha: 0.9)
              : Colors.black.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          text,
          style: TextStyle(
            color: Colors.white,
            fontSize: 12,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }

  /// Надпись сверху по середине: что сейчас с картой.
  ///
  /// Все три состояния одной надписью: пока их было три отдельных слоя,
  /// появление любой из них перетряхивало порядок слоёв над картой.
  Widget _note() {
    /*
     * ЧЕСТНАЯ НАДПИСЬ (задача 104, 07.12.2026).
     *
     * Когда объявлений больше, чем меток, так и говорим: в области
     * столько-то, показаны ближайшие. Иначе человек видит «200» на
     * городе, где их две тысячи, и считает, что у нас пусто.
     */
    /*
     * НА КАРТЕ КОМПАНИИ НАДПИСЬ ПРО КОМПАНИЮ (задача 103, 07.12.2026).
     *
     * «В этой области» там врёт дважды: область тут ни при чём, кадр не
     * ограничен вовсе, и считаем мы не всё подряд, а объявления одной
     * компании.
     */
    final text = _loading
        ? 'Ищем, что рядом...'
        : _found == 0
            ? (_poKompanii
                ? 'У этой компании объявлений нет'
                : 'Здесь объявлений нет, подвиньте карту')
            : _poKompanii
                ? 'Объявлений компании: $_found'
                : _narisovano < _found
                    ? 'В этой области: $_found, показаны $_narisovano ближайших'
                    : 'В этой области: $_found';

    return SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: Container(
          /*
           * Под полосой поиска и разделов (правка 04.12.2026): раньше
           * надпись стояла у самого верха, а теперь там строка поиска, и
           * они налезали друг на друга.
           */
          margin: EdgeInsets.only(top: _catalogs.isEmpty ? 68 : 112),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            text,
            style: const TextStyle(color: Colors.white, fontSize: 12),
          ),
        ),
      ),
    );
  }

  void _onMapCreated(ymk.MapWindow window) {
    final map = window.map;
    _map = map;

    map.nightModeEnabled = true;

    // Коллекция, которая умеет слипать метки в группы.
    _points = map.mapObjects.addClusterizedPlacemarkCollection(_clusters);

    // Магазины и веер добавляем ПОСЛЕ, чтобы они рисовались поверх
    // обычных меток.
    _shops = map.mapObjects.addCollection();
    _veer = map.mapObjects.addCollection();

    map.addCameraListener(_watch);

    // Первая загрузка: камера уже где-то стоит, слушатель сработает не
    // сразу, а показать что-то надо.
    _load();
  }

  void _onCameraStopped() {
    // Карту подвинули мы сами, чтобы показать веер целиком: трогать
    // ничего не надо, иначе схлопнем то, что только что раскрыли.
    if (_svoyoDvizhenie) {
      _svoyoDvizhenie = false;

      return;
    }

    // Поехали дальше: веер больше не к месту, его метки стоят не там,
    // где объявления.
    _zakrytVeer();

    // Ждём, пока человек перестанет возить пальцем. Без этой паузы одно
    // движение карты даёт десяток запросов подряд.
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), _load);
  }

  /*
   * НОМЕР ЗАГРУЗКИ (правка 30.11.2026).
   *
   * Человек водит карту пальцем, и каждая остановка запускает запрос. Пока
   * он идёт, приходит следующий, и два обработчика начинают одновременно
   * чистить и заполнять одну и ту же коллекцию меток. Нативная часть карты
   * такого не прощает: приложение встаёт колом и его убивает система, без
   * единой ошибки в журнале.
   *
   * Поэтому у каждой загрузки свой номер. Пока она ждала ответ сервера,
   * мог начаться новый заход, и тогда старая тихо уходит: её точки уже
   * никому не нужны.
   */
  int _loadId = 0;

  Future<void> _load() async {
    final map = _map;
    final points = _points;

    if (map == null || points == null || !mounted) return;

    final myId = ++_loadId;

    final region = map.visibleRegion;

    final lats = [
      region.topLeft.latitude,
      region.topRight.latitude,
      region.bottomLeft.latitude,
      region.bottomRight.latitude,
    ];
    final lons = [
      region.topLeft.longitude,
      region.topRight.longitude,
      region.bottomLeft.longitude,
      region.bottomRight.longitude,
    ];

    setState(() => _loading = true);

    /*
     * ЗАЖИМАЕМ ГРАНИЦЫ. На самом дальнем масштабе в кадр попадает весь шар,
     * и карта честно отдаёт широты и долготы за пределами возможного:
     * например, долготу 200 или широту 90 с хвостиком. Сервер такие числа
     * не принимает и отвечает отказом, а человек видит пустую карту и не
     * понимает, почему.
     */
    final north = lats.reduce(math.max).clamp(-85.0, 85.0);
    final south = lats.reduce(math.min).clamp(-85.0, 85.0);
    final east = lons.reduce(math.max).clamp(-180.0, 180.0);
    final west = lons.reduce(math.min).clamp(-180.0, 180.0);

    /*
     * СПРАШИВАЕМ НАСТОЯЩЕЕ КОЛИЧЕСТВО (задача 104, 07.12.2026).
     *
     * Александр с прода: в надписи всегда «В этой области: 200», хотя в
     * одном Мариуполе объявлений пара тысяч. Двести это был не счёт
     * объявлений, а потолок меток: сколько нарисовали, столько и
     * написали. Теперь сервер считает отдельно, и надпись говорит про
     * объявления, а метки остаются ограниченными потолком.
     */
    final result = await ApiService.mapPointsResult(
      north: north,
      south: south,
      east: east,
      west: west,
      kind: widget.kind,
      categoryId: widget.categoryId,
      catalogId: _catalogId,
      query: _query,
      seller: widget.seller,
      sort: widget.sort,
      withTotal: true,
      ownerId: _ownerId,
    );

    if (!mounted || myId != _loadId) return;

    final items = result.items;
    final total = result.total ?? items.length;

    _poKompanii = result.company;

    /*
     * ПЕРВОЕ ОТКРЫТИЕ: ПОДЪЕЗЖАЕМ ТУДА, ГДЕ ЕСТЬ ОБЪЯВЛЕНИЯ.
     *
     * Карта открывается на весь шар, и объявления на ней выглядят как
     * ничего: Мариуполь с такого расстояния меньше точки. Поэтому в первый
     * раз сами подводим камеру так, чтобы в кадр попали все найденные
     * объявления. Дальше человек двигает карту сам, и больше мы в это не
     * вмешиваемся.
     */
    if (_firstLoad) {
      _firstLoad = false;

      await _startView(map, items);

      /*
       * Повторную загрузку НЕ зовём руками. Камера доезжает не мгновенно, и
       * сразу после движения карта ещё отдаёт прежнюю видимую область:
       * запрос уходил бы по старому кадру и привозил не то. Движение
       * камеры само разбудит слушателя, и точки подгрузятся по новому
       * кадру.
       */
      return;
    }

    _zakrytVeer(vernut: false);
    _narisovatMetki(items);

    setState(() {
      _loading = false;
      _found = total;
      _narisovano = items.length;
    });
  }




  /*
   * ОТРИСОВКА МЕТОК ОТДЕЛЬНЫМ МЕТОДОМ (правка 07.12.2026).
   *
   * Нужна не только после загрузки: когда схлопывается веер, метки надо
   * вернуть на место, и ходить за ними на сервер ради этого незачем.
   */
  void _narisovatMetki(List<MapItem> items) {
    final points = _points;

    if (points == null || !mounted) return;

    _poslednie = items;

    points.clear();
    _shops?.clear();
    _shown.clear();
    _kuchiMagazinov.clear();


    /*
     * ФЛАЖКИ С ЦЕНОЙ (задача 95, 30.11.2026).
     *
     * ПОДЛОЖКА ОДНА НА ВСЕ МЕТКИ, а цену поверх пишет сама карта.
     *
     * Сначала под каждую цену рисовалась своя картинка. Выглядело хорошо,
     * но приложение намертво вставало при первом же нажатии на метку:
     * карта просит картинку в момент нажатия и ждёт её на главном потоке,
     * а собранных в памяти картинок были десятки. В журнале при этом ни
     * одной ошибки, просто обрыв связи с устройством и tombstone.
     *
     * Теперь так же, как с числом в группе, где всё работало с самого
     * начала. Заодно карта с пятьюстами метками стала заметно легче.
     */
    /*
     * КАРТИНКА ФЛАЖКА ЛЕЖИТ ФАЙЛОМ, А НЕ РИСУЕТСЯ В КОДЕ
     * (правка 30.11.2026, после трёх заходов).
     *
     * Сначала плашка собиралась прямо в приложении, чтобы ширина точно
     * совпадала с ценой. Вид был лучше, но приложение намертво вставало
     * при нажатии на метку: карта в этот момент перечитывает её картинку,
     * и на собранной в памяти она клинит. В журнале при этом НИ ОДНОЙ
     * ошибки, только обрыв связи и tombstone, то есть систему приложение
     * перестало отвечать и было убито.
     *
     * Распознали это по меткам в журнале: все загрузки точек доходили до
     * конца, а вис наступал уже после, при нажатии.
     *
     * Теперь флажок это обычный файл из ассетов, как капля до него. Цену
     * поверх пишет сама карта.
     */
    _scale = MediaQuery.of(context).devicePixelRatio / 3;

    /*
     * ЦЕНА ЕСТЬ У КАЖДОЙ ОДИНОЧНОЙ МЕТКИ (правка 07.12.2026, второй заход).
     *
     * Утром здесь стоял порог: цену пишем, пока меток не больше сорока.
     * Он был нужен, пока метки переставали склеиваться уже на городском
     * масштабе и четыре сотни плашек налезали друг на друга.
     *
     * Теперь группы живут почти до самого близкого масштаба, и одиночной
     * метка остаётся только там, где рядом действительно никого нет.
     * Значит и прятать цену больше не от чего, а прятали мы её зря: на
     * карте стояли красные капли, под каждой из которых обычное
     * объявление с ценой. Александр на это и указал.
     *
     * Если карта начнёт задыхаться на подписях, порог вернётся сюда же,
     * но считать его надо будет от ЧИСЛА ОДИНОЧНЫХ МЕТОК, а не от числа
     * загруженных точек: это разные величины, и вчера я их спутал.
     */

    /*
     * МАГАЗИН ВСТАЁТ НАД ОБЪЯВЛЕНИЯМИ, КОГДА АДРЕС ОДИН
     * (задача 102, 07.12.2026, третий заход).
     *
     * Самый частый случай на карте: в том же доме, где стоит компания,
     * висит полсотни квартир. Зелёная плашка магазина и красная группа
     * «99+» оказываются в одной точке и наезжают друг на друга, причём
     * нечитаемыми становятся обе.
     */
    _narisovatMagaziny(items);

    for (final item in items) {
      // Магазины нарисованы выше, своим слоем и со своими этажами.
      if (item.isShop) continue;

      /*
       * БЕЗ ЦЕНЫ СТАВИМ КАПЛЮ, А НЕ ПУСТУЮ ПЛАШКУ (задача 104, 07.12.2026).
       *
       * Александр прислал экран, где по городу стоят пустые красные
       * плашки: нажимаешь, а там обычное объявление с ценой. Так и было:
       * когда меток много, цену мы не пишем, а плашку всё равно рисовали,
       * и выходила широкая красная заплатка ни о чём.
       *
       * Теперь без цены метка это узкая капля, та же, что была здесь до
       * плашек с ценой.
       */
      final podpis = PriceFlag.short(item.price);

      final cena = podpis == 'Без цены' ? null : podpis;

      final tochka = ymk.Point(latitude: item.lat, longitude: item.lon);

      final kartinka = cena == null ? _pinIcon() : _flagFor(cena);

      final mark = points.addPlacemarkWithImage(tochka, kartinka);

      mark.setIconStyle(
        ymk.IconStyle(
          anchor: const math.Point(0.5, 1.0),
          // Картинка нарисована под плотный экран: уменьшаем или
          // увеличиваем её под плотность этого.
          scale: _scale,
        ),
      );

      /*
       * ПОДПИСЬ РАСКЛАДЫВАЕТ САМА КАРТА, следя, чтобы соседние не
       * налезали друг на друга. Метки, попавшие в группу, подписей не
       * показывают вовсе, поэтому на городском масштабе это ничего не
       * стоит: там почти всё склеено.
       */
      if (cena != null) {
        mark.setTextWithStyle(
          ymk.TextStyle(
            size: 13.0,
            color: const Color(0xFFFFFFFF),
            outlineWidth: 0,
            placement: ymk.TextStylePlacement.Center,
          ),
          text: cena,
        );
      }

      // Чем метка является, храним у себя по её коду: класть сюда саму
      // карточку нельзя, карта держит объекты по-своему.
      _shown[identityHashCode(mark)] = item;
      mark.userData = identityHashCode(mark);
      mark.addTapListener(_itemTap);
    }

    // Без этого вызова ни метки, ни группы не нарисуются: так устроена
    // коллекция с группировкой.
    /*
     * СКЛЕИВАЕМ ПОСКУПЕЕ (правка 27.11.2026).
     *
     * Было 60 и 15, и на городском масштабе восемь объявлений с разных
     * улиц Аксая превращались в один синий кружок: понять по такой карте
     * ничего нельзя. Теперь метки слипаются, только если стоят почти
     * вплотную, и начиная с масштаба города каждая стоит сама по себе.
     *
     * Группы остаются там, где они по делу: несколько квартир в одном
     * доме или десяток товаров одного магазина.
     */
    /*
     * СКЛЕИВАЕМ ЧУТЬ ЩЕДРЕЕ, ЧЕМ РАНЬШЕ (задача 95, 30.11.2026).
     *
     * Было 24, под узкую каплю. Флажок с ценой втрое шире, и на прежнем
     * радиусе соседние плашки налезали друг на друга и перекрывали цены.
     */
    /*
     * ГРУППИРУЕМ ПОЧТИ ДО САМОГО БЛИЗКОГО МАСШТАБА (задача 104, 07.12.2026).
     *
     * Было 58 и 12, то есть начиная с масштаба города каждая метка стояла
     * сама по себе. На прод завезли тысячи объявлений, и Мариуполь при
     * приближении стал сплошным красным пятном из налезающих друг на
     * друга плашек.
     *
     * Теперь метки собираются в группы вплоть до масштаба улицы, и на
     * любом приближении видно числа, а не кашу. Отдельные плашки с ценой
     * появляются там, где объявления действительно стоят порознь.
     */
    /*
     * ГРУППИРУЕМ НА ВСЕХ МАСШТАБАХ (правка 07.12.2026).
     *
     * Было minZoom 17, и на самом близком приближении группировка
     * отключалась. Объявления, стоящие в ОДНОЙ точке, переставали быть
     * группой и просто ложились друг на друга: Анна прислала экран, где
     * из семи плашек получилась одна нечитаемая каша.
     *
     * Теперь группа остаётся группой на любом масштабе, а чтобы её
     * раскрыть, по ней надо нажать: объявления разлетятся веером.
     */
    points.clusterPlacemarks(clusterRadius: 72, minZoom: 21);




  }

  /// Куда смотреть при открытии карты.
  ///
  /// ПРАВИЛО ПРОСТОЕ, и оно же то, о чём просил заказчик 27.11.2026:
  ///
  /// - город у человека выбран: показываем ЕГО ГОРОД ЦЕЛИКОМ, со всеми
  ///   объявлениями, которые в нём есть;
  /// - выбран регион: показываем объявления этого региона;
  /// - не выбрано ничего («все регионы»): показываем ВСЁ, что нашлось, от
  ///   края до края.
  ///
  /// ПОЧЕМУ НЕ ПРОСТО «КАМЕРА В ЦЕНТР ГОРОДА». Так и было, и в кадр
  /// попадала половина: в Мариуполе одиннадцать объявлений недвижимости, а
  /// на экране оставалось шесть, остальные за краем. Масштаб нельзя
  /// задавать наугад, его надо считать по самим объявлениям.
  Future<void> _startView(ymk.Map map, List<MapItem> items) async {
    /*
     * КАРТА КОМПАНИИ ЕДЕТ К КОМПАНИИ (задача 103, 07.12.2026).
     *
     * Выбранный город тут только помешает: человек ищет Аякс, а Аякс
     * стоит в соседнем городе, и карта открылась бы на своём, пустой.
     * Поэтому кадр собираем по тому, что нашлось.
     */
    if (_poKompanii) {
      if (items.isNotEmpty) _fit(map, _core(items));

      return;
    }

    /*
     * ОБЪЯВЛЕНИЕ ОБЫЧНОГО ЧЕЛОВЕКА (задача 103, 07.12.2026).
     *
     * Компании у него нет, прятать остальную площадку незачем, но карту
     * он открыл из конкретного объявления и ждёт увидеть именно его дом,
     * а не свой город целиком.
     */
    final focus = widget.focus;

    if (focus != null) {
      map.move(
        ymk.CameraPosition(
          ymk.Point(latitude: focus.lat, longitude: focus.lon),
          zoom: 16.0,
          azimuth: 0.0,
          tilt: 0.0,
        ),
      );

      return;
    }

    final place = SelectedCityService();

    /*
     * ГОРОД БЕРЁМ И ИЗ ПРОФИЛЯ ТОЖЕ (правка 27.11.2026).
     *
     * `cityId` это город, ВЫБРАННЫЙ человеком в шапке. Если он ничего не
     * выбирал, тут пусто, но город у него всё равно есть: он записан в
     * профиле, и лента главной приходит по нему, с подписью «Сначала
     * показываем ваш город». Карта должна открываться там же.
     *
     * Именно на этом всё и спотыкалось: в журнале было «выбран город null»
     * при Москве на главной, и карта честно показывала место с самым
     * большим скоплением объявлений, то есть Мариуполь.
     *
     * Человек нажал «Сбросить» на главной, значит города у него нет совсем,
     * и тогда снова показываем всю площадку.
     */
    final cityId = place.isAllRegions || place.feedAllRegions
        ? place.cityId
        : place.mapCityId;

    final regionId = place.regionId;

    /*
     * ГОРОД ЧЕЛОВЕКА ГЛАВНЕЕ ВСЕГО ОСТАЛЬНОГО (правка заказчика 27.11.2026).
     *
     * Раньше камера ехала на город только если его объявления нашлись в
     * первой выдаче. А первая выдача приходит по кадру, в котором виден
     * весь шар, и сервер отдаёт оттуда пятьсот точек, ближайших к середине
     * кадра. Москва в эту пятьсот не попадала, Мариуполь попадал, и карта
     * с выбранной Москвой открывалась на Мариуполе.
     *
     * Теперь проще и надёжнее: есть выбранный город, едем в него сразу, не
     * заглядывая в то, что приехало. А масштаб подгоняем вторым шагом,
     * когда придут объявления уже этого города.
     */
    if (cityId != null) {
      final city = await ApiService.geoResolve(cityId: cityId);

      if (city != null && mounted) {
        await _showAround(map, city, 0.6, 1.0, 11.0);

        return;
      }
    }

    /*
     * ВЫБРАН РЕГИОН, А НЕ ГОРОД.
     *
     * Такой выбор у нас тоже есть: «Ростовская область» целиком. Границы
     * области мы не храним, поэтому берём объявления в пределах примерно
     * двухсот километров от её середины: для области это весь её размер с
     * запасом, и соседний район на карте не мешает.
     */
    if (regionId != null) {
      final region = await ApiService.geoResolve(regionId: regionId);

      if (region != null && mounted) {
        await _showAround(map, region, 2.2, 3.4, 7.5);

        return;
      }
    }

    /*
     * НЕ ВЫБРАНО НИЧЕГО: ПОКАЗЫВАЕМ ВСЁ (правка заказчика 27.11.2026).
     *
     * Человек нажал «Сбросить» на главном экране, то есть сказал «покажи
     * мне всю площадку». Значит и карта должна открыться на всей площадке,
     * а не на одном городе.
     *
     * До этой правки здесь искалось самое большое скопление объявлений, и
     * карта всё равно открывалась на Мариуполе: объявлений там больше
     * всего. Со стороны это выглядело так, будто сброшенный город никуда
     * не делся.
     *
     * Сколько объявлений попадёт в такой кадр, решает потолок ручки: она
     * отдаёт пятьсот ближайших к середине кадра. На дальнем масштабе они
     * слипаются в группы, и это правильно: разглядеть пятьсот отдельных
     * меток на карте страны всё равно нельзя.
     *
     * Кадр считаем по основной массе, а не по всем до единого: одно
     * объявление в Сибири и два в Карелии отводили камеру так далеко, что
     * на экране появлялась Африка, а вся настоящая выдача сжималась в три
     * точки посередине (27.11.2026).
     */
    if (items.isEmpty) {
      return;
    }

    _fit(map, _core(items));
  }

  /// Показать всё, что есть вокруг места.
  ///
  /// ЗАЧЕМ ОТДЕЛЬНЫЙ ЗАПРОС. Первая выдача приходит по кадру, в котором
  /// виден весь шар, и в неё попадает пятьсот точек, ближайших к середине
  /// этого кадра. Объявлений нужного города там может не быть вовсе.
  ///
  /// Поэтому спрашиваем ещё раз, прямоугольником вокруг самого места. Для
  /// города это примерно шестьдесят километров в каждую сторону: Москва с
  /// ближним Подмосковьем, Мариуполь с окрестными сёлами. Дальше кадр
  /// подгоняется под то, что нашлось, и человек видит ВСЕ объявления
  /// своего города, а не только те, что рядом с его районом.
  ///
  /// Это стоит одного лишнего запроса на открытие карты, и он того стоит:
  /// без него при выбранных Кузьминках в кадре было одно объявление из
  /// двенадцати московских.
  Future<void> _showAround(
    ymk.Map map,
    MapPoint place,
    double latSpan,
    double lonSpan,
    double fallbackZoom,
  ) async {
    final around = await ApiService.mapPoints(
      north: (place.lat + latSpan).clamp(-85.0, 85.0),
      south: (place.lat - latSpan).clamp(-85.0, 85.0),
      east: (place.lon + lonSpan).clamp(-180.0, 180.0),
      west: (place.lon - lonSpan).clamp(-180.0, 180.0),
      kind: widget.kind,
      categoryId: widget.categoryId,
      catalogId: _catalogId,
      query: _query,
      seller: widget.seller,
      sort: widget.sort,
    );

    if (!mounted) return;

    if (around.length > 1) {
      _fit(map, _core(around), fallback: ymk.Point(latitude: place.lat, longitude: place.lon));

      return;
    }

    // В городе пусто или ровно одно объявление: показываем сам город, и
    // пусть человек видит, что здесь ничего нет, а не гадает.
    map.move(
      ymk.CameraPosition(
        ymk.Point(latitude: place.lat, longitude: place.lon),
        zoom: fallbackZoom,
        azimuth: 0.0,
        tilt: 0.0,
      ),
    );
  }

  /// Основная масса точек: края отбрасываем.
  ///
  /// ЗАЧЕМ. Масштаб считается по самой далёкой паре объявлений, и одного
  /// одинокого объявления на другом конце страны достаточно, чтобы увести
  /// камеру в космос. Человеку нужно видеть там, где объявления есть, а
  /// одиночки он найдёт, отодвинув карту рукой.
  ///
  /// Отбрасываем по десятой части с каждого края отдельно по широте и по
  /// долготе, то есть в кадре остаётся не меньше четырёх пятых всего. При
  /// небольшом числе точек не трогаем ничего: там каждая на счету.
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

  /// Подводит камеру так, чтобы все переданные объявления попали в кадр.
  ///
  /// Масштаб считаем из ширины и высоты их облака: на весь мир приходится
  /// 360 градусов долготы, и каждое удвоение масштаба делит их пополам.
  /// Запас в полградуса даёт поля по краям, чтобы метки не липли к рамке.
  void _fit(ymk.Map map, List<MapItem> items, {ymk.Point? fallback}) {
    if (items.isEmpty) {
      if (fallback != null) {
        map.move(
          ymk.CameraPosition(fallback, zoom: 11.5, azimuth: 0.0, tilt: 0.0),
        );
      }

      return;
    }

    final lats = items.map((i) => i.lat).toList();
    final lons = items.map((i) => i.lon).toList();

    final north = lats.reduce(math.max);
    final south = lats.reduce(math.min);
    final east = lons.reduce(math.max);
    final west = lons.reduce(math.min);

    // Высоту переводим в доли ширины: экран телефона вытянут, и по
    // вертикали в него влезает примерно вдвое больше градусов.
    final span = math.max(east - west, (north - south) / 1.8);

    /*
     * Нижняя граница 3.5, а не 4 (правка 27.11.2026): когда город сброшен,
     * в кадр должна влезть европейская часть страны целиком. Опускать её
     * ещё ниже пробовали и откатили: на масштабе 2 в кадр попадала Африка,
     * а вся выдача сжималась в три точки посередине.
     */
    final zoom = span <= 0.004
        ? 15.5
        : (math.log(360 / (span * 1.6)) / math.ln2).clamp(3.5, 16.0);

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

  /// Нажали на группу.
  ///
  /// ПОЧЕМУ НЕ ПРОСТО ПРИБЛИЗИТЬ. Обычно группа при приближении распадается
  /// на отдельные метки, и этого достаточно. Но бывает, что объявления
  /// стоят ровно в одной точке и не разъедутся никогда: у тринадцати
  /// аксайских объявлений в адресе нет улицы либо стоит гаражный
  /// кооператив, которого на карте нет, поэтому все они получили середину
  /// города. Приближать такую группу бессмысленно, человек будет жать и
  /// злиться. Ей показываем список.
  void _onClusterTap(ymk.Cluster cluster) {
    if (!mounted) return;

    final items = cluster.placemarks
        .map((p) => p.userData is int ? _shown[p.userData as int] : null)
        .whereType<MapItem>()
        .toList();

    if (items.isEmpty) return;

    final lats = items.map((i) => i.lat);
    final lons = items.map((i) => i.lon);

    final spread = (lats.reduce(math.max) - lats.reduce(math.min)).abs() +
        (lons.reduce(math.max) - lons.reduce(math.min)).abs();

    /*
     * ГРУППА МАГАЗИНОВ ВЕДЁТ СЕБЯ КАК ЛЮБАЯ ДРУГАЯ (правка 07.12.2026).
     *
     * Пробовал раскрывать её веером всегда, и вышло хуже: веер прячет
     * остальные метки, а человек, нажимая на зелёную двойку посреди
     * города, ждёт того же, что от красной, то есть приближения, при
     * котором видно и всё остальное.
     */
    // Примерно сто метров. Меньше этого считаем «в одной точке».
    if (spread > 0.001) {
      /*
       * Двигать карту изнутри её же обработчика нажатия нельзя: приложение
       * виснет и его убивает система. Отдаём движение в очередь, чтобы
       * оно случилось, когда нативный вызов уже завершился. Откладывание
       * «на следующий кадр» для этого не годится: кадр рисуется в том же
       * стеке.
       */
      Future<void>.delayed(Duration.zero, () {
        if (!mounted) return;

        final map = _map;

        if (map == null) return;

        map.move(
          ymk.CameraPosition(
            ymk.Point(
              latitude: lats.reduce((a, b) => a + b) / items.length,
              longitude: lons.reduce((a, b) => a + b) / items.length,
            ),
            zoom: map.cameraPosition.zoom + 2,
            azimuth: 0.0,
            tilt: 0.0,
          ),
        );
      });

      return;
    }

    /*
     * ВЕЕР ВМЕСТО СПИСКА (задача 104, 07.12.2026, просьба Анны).
     *
     * Объявления в одной точке раньше показывались списком снизу. Так
     * понятнее, чем ничего, но человек теряет карту из виду. У Авито
     * метки просто разлетаются по кругу, и это читается сразу.
     *
     * СПИСОК ОСТАЁТСЯ ДЛЯ БОЛЬШИХ КУЧ. Разлёт сотни ценников в круг это
     * та же каша, от которой мы уходили: до дюжины веер, дальше список.
     */
    if (items.length <= 12) {
      _raskrytVeer(items);

      return;
    }

    _showList(items);
  }

  /// Разложить объявления из одной точки по кругу вокруг неё.
  ///
  /// РАДИУС СЧИТАЕМ В ЭКРАННЫХ ТОЧКАХ, а не в метрах: веер должен
  /// выглядеть одинаково на любом масштабе. Отсюда перевод через размер
  /// одного пикселя в градусах, он зависит от приближения.
  void _raskrytVeer(List<MapItem> items) {
    /*
     * Трогать объекты карты изнутри её же обработчика нажатия нельзя:
     * приложение виснет и его убивает система. Та же причина, что у
     * движения камеры выше, и то же лечение: отдаём в очередь.
     */
    Future<void>.delayed(Duration.zero, () {
      if (!mounted) return;

      final map = _map;
      final veer = _veer;

      if (map == null || veer == null) return;

      veer.clear();

      /*
       * НА ВРЕМЯ ВЕЕРА УБИРАЕМ ОСТАЛЬНЫЕ МЕТКИ (правка 07.12.2026).
       *
       * Веер развёл свои плашки между собой, но вокруг стоят метки
       * соседних объявлений, и разлетевшаяся цена ложилась прямо на
       * чужую: Анна прислала экран, где «2,6 млн ₽» наехало на
       * «3,3 млн ₽». Разводить веер ещё шире бессмысленно, рядом всегда
       * может оказаться чужая метка.
       *
       * Поэтому на время разлёта на карте остаётся только то, что человек
       * раскрыл. Так же делает Авито. Метки возвращаются, как только он
       * двинет карту или раскроет другую группу.
       */
      _points?.clear();
      _shops?.clear();
      _kuchiMagazinov.clear();

      final lat = items.map((i) => i.lat).reduce((a, b) => a + b) / items.length;
      final lon = items.map((i) => i.lon).reduce((a, b) => a + b) / items.length;

      final zoom = map.cameraPosition.zoom;

      // Сколько градусов долготы приходится на экранную точку при этом
      // приближении. Плитка карты 256 точек, и каждый шаг масштаба делит
      // мир пополам.
      final naTochku = 360 / (256 * math.pow(2, zoom));

      final podpisi = items
          .map((i) => i.isShop
              ? _imyaMagazina(i.name)
              : PriceFlag.short(i.price))
          .map((p) => p == 'Без цены' ? null : p)
          .toList();

      /*
       * МЕСТО ПОД САМУЮ ШИРОКУЮ ПЛАШКУ (правка 07.12.2026).
       *
       * Сначала радиус был взят числом, 78 точек, и у семи объявлений
       * соседние плашки сошлись вплотную: «700 тыс ₽» и «900 тыс ₽»
       * читались как одна. Радиус надо считать от ШИРИНЫ плашек, а не
       * брать на глаз.
       *
       * Шаг по окружности это ширина самой широкой плашки плюс зазор.
       * Сколько таких шагов влезает в кольцо, столько меток на нём и
       * стоит, остальные уходят на следующее кольцо: иначе при дюжине
       * объявлений веер раздулся бы на весь экран.
       */
      final shirina = podpisi
          .map((p) => p == null ? 40 : _shirinaPlashki(p))
          .reduce(math.max)
          .toDouble();

      final shag = shirina + 8;

      /*
       * ВЕЕР ЭЛЛИПСОМ, А НЕ КРУГОМ (правка 07.12.2026, третий заход).
       *
       * Семь плашек по 108 точек в круг на ширину телефона не влезают:
       * круг нужного радиуса шире экрана, и крайние плашки уезжают за
       * край. Зато по вертикали места вдвое больше, и его никто не
       * использовал.
       *
       * Поэтому круг растянут: по горизонтали ровно столько, сколько
       * позволяет экран, по вертикали в полтора раза шире. Соседние
       * плашки при этом расходятся не хуже, а веер помещается целиком.
       */
      final ekran = MediaQuery.of(context).size;

      // Сколько можно отойти вбок, чтобы плашка осталась на экране.
      final predelX = math.max(64.0, (ekran.width - shirina - 16) / 2);

      final n = items.length;

      // Радиус, при котором все помещаются в одно кольцо впритык:
      // половина шага это половина хорды, отсюда синус.
      final nuzhno = n <= 2
          ? 72.0
          : math.max(72.0, shag / (2 * math.sin(math.pi / n)));

      final kolca = <_Kolco>[];

      if (nuzhno <= predelX) {
        kolca.add(_Kolco(radiusX: nuzhno, skolko: n));
      } else {
        /*
         * В одно кольцо не влезли: делим пополам. Внутреннее кольцо
         * считаем так же, внешнее отодвигаем на высоту пары плашек.
         */
        final vnutri = (n / 2).ceil();

        final rVnutri = math.min(
          predelX,
          math.max(72.0, shag / (2 * math.sin(math.pi / vnutri))),
        );

        kolca.add(_Kolco(radiusX: rVnutri, skolko: vnutri));
        kolca.add(_Kolco(radiusX: rVnutri + 66.0, skolko: n - vnutri));
      }

      var nomerMetki = 0;

      for (final kolco in kolca) {
        for (var k = 0; k < kolco.skolko; k++) {
          final i = nomerMetki++;
          final item = items[i];

          final radius = kolco.radiusX * naTochku;

          // По вертикали отходим дальше: экран вытянут, и места там
          // больше. Множитель подобран так, чтобы плашки не сходились.
          final radiusLat =
              kolco.radiusX * 1.45 * naTochku * math.cos(lat * math.pi / 180);

          // Первую метку кольца ставим наверх, дальше по часовой стрелке.
          final ugol = 2 * math.pi * k / kolco.skolko - math.pi / 2;

          final point = ymk.Point(
            latitude: lat + radiusLat * -math.sin(ugol),
            longitude: lon + radius * math.cos(ugol),
          );

          final cena = podpisi[i];

          final mark = veer.addPlacemarkWithImage(
            point,
            cena == null
                ? _pinIcon()
                : _flagFor(cena, magazin: item.isShop),
          );

          mark.setIconStyle(
            ymk.IconStyle(anchor: const math.Point(0.5, 1.0), scale: _scale),
          );

          if (cena != null) {
            mark.setTextWithStyle(
              const ymk.TextStyle(
                size: 13,
                color: Color(0xFFFFFFFF),
                outlineWidth: 0,
                placement: ymk.TextStylePlacement.Center,
              ),
              text: cena,
            );
          }

          _shown[identityHashCode(mark)] = item;
          mark.userData = identityHashCode(mark);
          mark.addTapListener(_itemTap);
        }
      }

      _veerOtkryt = true;

      /*
       * ПОДВОДИМ КАРТУ ПОД ВЕЕР (правка 07.12.2026).
       *
       * Группа могла стоять у самого края или под строкой поиска, и
       * половина разлетевшихся плашек оказывалась за экраном. Двигаем
       * карту так, чтобы середина веера попала в середину СВОБОДНОЙ
       * части экрана, то есть ниже шапки с поиском и разделами.
       */
      final sverhu = _catalogs.isEmpty ? 130.0 : 174.0;

      /*
       * Отметку ставим ДО движения, а не после: слушатель камеры может
       * сработать прямо внутри `move`, и тогда он схлопнул бы веер,
       * который мы только что раскрыли.
       */
      _svoyoDvizhenie = true;

      map.move(
        ymk.CameraPosition(
          ymk.Point(
            latitude: lat + (sverhu / 2) * naTochku * math.cos(lat * math.pi / 180),
            longitude: lon,
          ),
          zoom: zoom,
          azimuth: 0.0,
          tilt: 0.0,
        ),
      );

      // Если движение не состоится (сдвигать некуда), отметку надо
      // снять самим, иначе следующее настоящее движение пройдёт мимо.
      Future<void>.delayed(const Duration(milliseconds: 1500), () {
        _svoyoDvizhenie = false;
      });
    });
  }

  /// Схлопнуть веер: человек поехал дальше, и метки не у своих домов
  /// только мешают.
  ///
  /// `vernut` ставит на место обычные метки, которые мы убирали на время
  /// разлёта. Перед новой загрузкой он не нужен: там метки всё равно
  /// перерисуются свежим списком.
  void _zakrytVeer({bool vernut = true}) {
    if (!_veerOtkryt) return;

    _veer?.clear();
    _veerOtkryt = false;

    if (vernut && _poslednie.isNotEmpty) _narisovatMetki(_poslednie);
  }

  /// Сколько строк показываем в окне кучи. Остальное за «Смотреть все».
  static const int _vOkne = 5;

  /*
   * КУДА ВЕДЁТ «СМОТРЕТЬ ВСЕ» (задача 105, 08.12.2026).
   *
   * Всё в точке от одного продавца, значит в его витрину, сразу на
   * разделе этих товаров: человек искал стеллажи и ждёт стеллажи, а не
   * весь магазин. Раздел берём самый частый среди того, что в куче.
   *
   * Продавцы разные, значит в обычную выдачу с тем же словом и разделом:
   * одну витрину из нескольких тут не выберешь.
   */
  void _smotretVse(List<MapItem> items) {
    final hozyain = items.first.ownerId;

    final odin = hozyain != null &&
        items.every((i) => i.ownerId != null && i.ownerId == hozyain);

    if (!odin) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => RealEstateListingsScreen(
            catalogId: _catalogId,
            search: (_query ?? '').trim().isEmpty ? null : _query,
          ),
        ),
      );

      return;
    }

    // Самый частый раздел в куче.
    final skolko = <int, int>{};

    for (final i in items) {
      final c = i.categoryId;

      if (c != null) skolko[c] = (skolko[c] ?? 0) + 1;
    }

    int? razdel;
    var luchshe = 0;

    skolko.forEach((c, n) {
      if (n > luchshe) {
        luchshe = n;
        razdel = c;
      }
    });

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SellerProfileScreen(
          sellerName: '',
          sellerAvatar:
              const AssetImage('assets/profile_dashboard/default-photo.svg'),
          userId: '$hozyain',
          categoryId: razdel,
        ),
      ),
    );
  }

  /// Список объявлений, стоящих в одной точке.
  void _showList(List<MapItem> items) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: formBackground,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Здесь объявлений: ${items.length}',
                      style: const TextStyle(color: textPrimary, fontSize: 16),
                    ),
                  ),

                  /*
                   * «СМОТРЕТЬ ВСЕ» (задача 105, 08.12.2026).
                   *
                   * В окне показываем пять штук, а не двести: листать
                   * двести строк в окошке снизу никто не станет, и само
                   * окно от этого разрастается на весь экран.
                   *
                   * Куда ведёт. Если всё в этой точке от ОДНОГО
                   * продавца, а так чаще всего и есть, ведём в его
                   * витрину и сразу открываем нужный раздел. Продавцы
                   * разные, значит в обычный список выдачи с тем же
                   * словом и разделом: чужую витрину тут не выберешь.
                   */
                  if (items.length > _vOkne)
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        Navigator.of(sheetContext).pop();
                        _smotretVse(items);
                      },
                      child: const Padding(
                        padding: EdgeInsets.only(left: 12),
                        child: Text(
                          'Смотреть все',
                          style: TextStyle(
                            color: activeIconColor,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: Text(
                'Точный адрес у них не указан, поэтому все стоят в середине '
                'населённого пункта',
                style: TextStyle(color: textMuted, fontSize: 12),
              ),
            ),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                padding: const EdgeInsets.only(bottom: 12),
                itemCount: items.length > _vOkne ? _vOkne : items.length,
                separatorBuilder: (_, __) => const Divider(
                  height: 1,
                  color: Colors.white12,
                ),
                itemBuilder: (_, i) {
                  final item = items[i];

                  return ListTile(
                    title: Text(
                      item.name.isEmpty ? 'Без названия' : item.name,
                      style: const TextStyle(color: textPrimary, fontSize: 14),
                    ),
                    subtitle: Text(
                      item.price.isEmpty ? '' : '${item.price} ₽',
                      style: const TextStyle(color: textSecondary, fontSize: 13),
                    ),
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      _goTo(item);
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Нажали на метку: показываем, что это, и предлагаем открыть.
  bool _openItem(Object? userData) {
    if (userData is! int || !mounted) return false;

    /*
     * ЗЕЛЁНАЯ МЕТКА С ЧИСЛОМ: несколько компаний в одном доме. Ведёт себя
     * как группа объявлений, то есть разлетается веером. Сам веер всё
     * делает отложенно, поэтому звать его отсюда безопасно, в отличие от
     * прямых просьб к карте.
     */
    final kucha = _kuchiMagazinov[userData];

    if (kucha != null) {
      _raskrytVeer(kucha);

      return true;
    }

    final item = _shown[userData];

    if (item == null) return false;

    /*
     * КАРТУ ОТСЮДА НЕ ТРОГАЕМ ВООБЩЕ (правка 30.11.2026).
     *
     * Этот метод зовёт сама карта, изнутри обработки нажатия по метке.
     * Любая просьба к ней в этот момент, даже отложенная на следующий
     * кадр, вешает приложение намертво: в журнале нет никакой ошибки,
     * просто обрывается связь с устройством, а система пишет tombstone.
     *
     * Поэтому обработчик делает ровно одно: открывает окно. Ни камеры, ни
     * меток, ни перестройки экрана с картой.
     */
    _showCard(item);

    return true;
  }

  /// Окно с объявлением: снимок, заголовок, цена.
  ///
  /// ПОЧЕМУ ОТДЕЛЬНЫМ СЛОЕМ, А НЕ ВИДЖЕТОМ НА ЭКРАНЕ КАРТЫ
  /// (разбор задачи 95, 30.11.2026).
  ///
  /// Виджет, который появляется над нативной картой после того, как она
  /// уже нарисована, вешает приложение: главный поток встаёт, и система
  /// убивает приложение. Ошибки в журнале нет, только tombstone. Мы на
  /// это наступили трижды, пока не сверились с первой версией экрана: там
  /// окно открывалось именно так, отдельным слоем, и работало.
  ///
  /// `showModalBottomSheet` здесь не плашка снизу: подложка прозрачная,
  /// занимает нижние две трети экрана, а окно стоит у её верхнего края,
  /// то есть чуть выше середины. Снаружи окна нажатие его закрывает.
  void _showCard(MapItem item) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      elevation: 0,

      // Карта под окном должна остаться видимой, поэтому затемнения нет.
      barrierColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetContext) => SizedBox(
        height: MediaQuery.of(sheetContext).size.height * 0.62,
        child: Align(
          alignment: Alignment.topCenter,
          child: _card(item, sheetContext),
        ),
      ),
    );
  }

  /// Само окно.
  ///
  /// Крестика нет нарочно (правка заказчика 30.11.2026): окно закрывается
  /// нажатием по карте мимо него, и лишний значок поверх снимка не нужен.
  Widget _card(MapItem item, BuildContext sheetContext) {
    void open() {
      Navigator.of(sheetContext).pop();
      _goTo(item);
    }

    return Material(
      color: Colors.transparent,
      child: SizedBox(
        width: 230,
        child: GestureDetector(
          onTap: open,
          child: Container(
            decoration: BoxDecoration(
              color: formBackground,
              borderRadius: BorderRadius.circular(12),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x66000000),
                  blurRadius: 12,
                  offset: Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (item.image != null)
                  ClipRRect(
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(12),
                    ),
                    child: _Photo(item.image!),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.name.isEmpty ? 'Без названия' : item.name,
                        style: const TextStyle(
                          color: textPrimary,
                          fontSize: 14,
                          height: 1.3,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 6),

                      // У магазина цены нет: вместо неё говорим, что это
                      // компания, иначе в карточке стояло бы «Без цены».
                      Text(
                        item.isShop
                            ? 'Магазин компании'
                            : PriceFlag.short(item.price),
                        style: TextStyle(
                          color: item.isShop ? inCartGreen : textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (item.date.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          item.date,
                          style: const TextStyle(
                            color: textMuted,
                            fontSize: 12,
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),

                      // Кнопка тем же голубым, что и остальные кнопки
                      // приложения (правка заказчика 30.11.2026).
                      SizedBox(
                        width: double.infinity,
                        height: 40,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: activeIconColor,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: EdgeInsets.zero,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          onPressed: open,
                          child: Text(
                            item.isShop
                                ? 'Открыть магазин'
                                : item.isProduct
                                    ? 'Открыть товар'
                                    : 'Открыть объявление',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _goTo(MapItem item) {
    /*
     * МАГАЗИН ВЕДЁТ В ВИТРИНУ (задача 102, 07.12.2026).
     *
     * Та же витрина, что открывается по компании в поиске: ассортимент
     * и данные компании. Открывается по ВЛАДЕЛЬЦУ точки продаж, экран
     * работает с номером пользователя.
     */
    if (item.isShop) {
      final owner = item.ownerId;

      if (owner == null) return;

      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => SellerProfileScreen(
            sellerName: item.name,
            sellerAvatar: const AssetImage(
              'assets/profile_dashboard/default-photo.svg',
            ),
            sellerAvatarUrl: item.image,
            userId: '$owner',
          ),
        ),
      );

      return;
    }

    /*
     * СЧИТАЕМ ПРОСМОТР (задача 102, 07.12.2026).
     *
     * Александр спросил, попадают ли открытия с карты в статистику.
     * Не попадали: счётчик стоит в карточке ленты, а карта открывает
     * экраны напрямую, минуя её. Считаем здесь, тем же способом, с той
     * же защитой от повторов.
     */
    if (item.isProduct) {
      ApiService.saveProductViewOnce(item.id);
    } else {
      ApiService.saveAdvertViewOnce(item.id);
    }

    /*
     * Открываем теми же экранами, что и выдача. Товар принимает номер, а
     * объявление требует карточку: тогда отдаём ему заготовку с номером,
     * названием и ценой, а остальное экран дочитает с сервера сам. Так же
     * сделано в чате, когда объявление открывают из переписки.
     */
    if (item.isProduct) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ProductDetailsScreen(productId: item.id),
        ),
      );

      return;
    }

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => MiniPropertyDetailsScreen(
          listing: home.Listing(
            id: item.id.toString(),
            imagePath: '',
            images: const [],
            title: item.name,
            price: item.price,
            location: '',
            date: '',
          ),
        ),
      ),
    );
  }

  /*
   * ПЛАШКА ПОД ДЛИНУ ПОДПИСИ (задача 104, 07.12.2026).
   *
   * Плашка была одна на всё, шириной под «450 тыс ₽», и число 2 в группе
   * занимало на карте столько же места, сколько цена: по городу стояли
   * широкие красные заплатки, за которыми не видно самой карты.
   *
   * Ширин теперь три, и все они ЛЕЖАТ ФАЙЛАМИ. Собирать картинку в
   * памяти под точную ширину мы уже пробовали, и это кончилось висом
   * приложения намертво: карта просит картинку в момент нажатия и ждёт
   * её на главном потоке. Подробности выше по файлу, повторять не надо.
   */
  final Map<String, ymk_image.ImageProvider> _ikonki = {};

  ymk_image.ImageProvider _asset(String name) {
    return _ikonki[name] ??= ymk_image.ImageProvider.fromImageProvider(
      AssetImage('assets/home_page/$name'),
    );
  }

  /// Ширины плашек в логических точках. Файлы нарисованы втрое крупнее.
  static const List<int> _shiriny = [44, 64, 84, 108, 132];

  /// Поля по краям плашки, чтобы подпись не липла к её границе.
  static const double _polya = 26;

  /// Плашка, в которую подпись влезает, но не болтается.
  ///
  /// ШИРИНУ ПОДПИСИ ИЗМЕРЯЕМ, А НЕ СЧИТАЕМ ЗНАКИ (правка 07.12.2026).
  ///
  /// Сначала ширина выбиралась по числу знаков, и «4 млн ₽» выглядело
  /// хорошо, а «3,4 млн ₽» вылезало за края: запятая узкая, цифра
  /// широкая, буква посередине, и девять знаков бывают разной длины.
  /// Теперь подпись меряется так же, как её нарисует карта, и плашка
  /// берётся первая, в которую она помещается с полями.
  ymk_image.ImageProvider _flagFor(String text, {bool magazin = false}) => _asset(
        'map_${magazin ? 'shop' : 'flag'}_w${_shirinaPlashki(text, magazin: magazin)}.png',
      );

  /// Подпись на метке магазина мельче, чем цена: имя длиннее числа, а
  /// плашка шире 132 точек не бывает.
  static const double _razmerImeni = 11;

  /// Короткое имя магазина для метки.
  ///
  /// Длинное название превращает плашку в простыню поперёк всей карты,
  /// а полное имя человек увидит в карточке по нажатию.
  String _imyaMagazina(String name) {
    final chistoe = name.trim();

    if (chistoe.isEmpty) return 'Магазин';

    return chistoe.length <= 14 ? chistoe : '${chistoe.substring(0, 13)}…';
  }

  /// Какая плашка возьмётся под эту подпись, в логических точках.
  ///
  /// ЗАПАС ДЕСЯТЬ ПРОЦЕНТОВ. Меряем мы шрифтом приложения, а рисует
  /// подпись сама карта, своим: буквы у неё выходят чуть шире, и без
  /// запаса «Проверочная точ…» вылезало за края плашки.
  int _shirinaPlashki(String text, {bool magazin = false}) {
    final razmer = magazin ? _razmerImeni : 13.0;
    final nuzhno = _shirinaTeksta(text, razmer) * 1.1 + _polya;

    for (final w in _shiriny) {
      if (nuzhno <= w) return w;
    }

    return _shiriny.last;
  }

  /// Ширина подписи в логических точках.
  ///
  /// Меряем один раз на текст и запоминаем: подписей на карте сотни, а
  /// разных среди них десятки.
  final Map<String, double> _shirinyTeksta = {};

  double _shirinaTeksta(String text, double razmer) {
    return _shirinyTeksta['$razmer|$text'] ??= (() {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(fontSize: razmer, fontWeight: FontWeight.w500),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

      return painter.width;
    })();
  }

  /// Капля: метка без подписи.
  ymk_image.ImageProvider _pinIcon() => _asset('map_pin.png');

  /// Зелёная капля: магазин, пока его имя не показываем.
  ymk_image.ImageProvider _shopPinIcon() => _asset('map_pin_shop.png');

  /// Карта приближена настолько, что подписи магазинов читаются и не
  /// мешают друг другу.
  bool get _blizko => (_map?.cameraPosition.zoom ?? 0) >= 14;

  /*
   * РАЗМЕРЫ МЕТОК, в экранных точках. Картинки нарисованы под тройную
   * плотность, поэтому высота в точках это высота файла, делённая на три:
   * плашка 114 на 38, капля 96 на 32.
   */
  static const double _vysotaPlashki = 38;
  static const double _vysotaKapli = 32;

  /// На сколько поднимается каждый следующий этаж: высота плашки и зазор.
  static const double _stupen = 44;

  /// Сколько компаний из одного дома показываем столбиком. Больше этого
  /// собираем в одну зелёную метку с числом.
  static const int _etazhey = 3;

  /*
   * МАГАЗИНЫ РИСУЕМ ОТДЕЛЬНО ОТ ОБЪЯВЛЕНИЙ (задача 102, 07.12.2026).
   *
   * Они лежат своим слоем, без группировки, и только поэтому их метки
   * можно двигать: за метки объявлений всё решает карта, они собраны
   * в группы и подчиняются ей.
   *
   * КТО НАД КЕМ СТОИТ В ОДНОЙ ТОЧКЕ. Внизу всегда объявления. Есть рядом
   * с компанией хоть одно, значит компания встаёт этажом выше, прямо над
   * ценником или над числом группы. Вторая компания того же дома идёт на
   * третий этаж, третья на четвёртый. Компания, у которой соседей нет,
   * остаётся внизу обычной меткой: поднимать её не от кого, а остриё
   * должно показывать на дом.
   *
   * СТОЛБИК НЕ ВЫШЕ ТРЁХ ЭТАЖЕЙ. В бизнес-центре компаний может быть
   * десяток, и столбик из десяти плашек уедет за край экрана. Поэтому
   * начиная с четвёртой они собираются в одну зелёную метку с числом, а
   * по нажатию разлетаются веером, тем же, что у объявлений.
   */
  void _narisovatMagaziny(List<MapItem> items) {
    final shops = _shops;

    if (shops == null) return;

    for (final mesto in _razlozhitMagaziny(items)) {
      final kucha = mesto.items.length > 1;

      /*
       * ЧИСЛО ПИШЕМ ВСЕГДА, А ИМЯ ТОЛЬКО ВБЛИЗИ. На масштабе города
       * зелёная плашка с названием шире любого ценника и накрывает
       * собой соседние метки, а польза от неё там нулевая: человек ещё
       * не выбирает компанию, он смотрит, где вообще что есть. Число же
       * коротко и нужно на любом масштабе.
       */
      final podpis = kucha
          ? '${mesto.items.length}'
          : (_blizko ? _imyaMagazina(mesto.items.first.name) : null);

      final mark = shops.addPlacemarkWithImage(
        ymk.Point(latitude: mesto.lat, longitude: mesto.lon),
        podpis == null ? _shopPinIcon() : _flagFor(podpis, magazin: true),
      );

      /*
       * ПОДЪЁМ СЧИТАЕТСЯ В ДОЛЯХ КАРТИНКИ, а не в точках: карта ставит
       * метку так, чтобы на географической точке оказалась указанная
       * доля её картинки. Единица это низ картинки, то есть обычная
       * метка; двойка поднимет её ровно на свою высоту.
       *
       * Высоты у плашки и у капли разные, поэтому одну и ту же ступень
       * в точках надо делить на свою высоту.
       */
      final vysota = podpis == null ? _vysotaKapli : _vysotaPlashki;

      mark.setIconStyle(
        ymk.IconStyle(
          anchor: math.Point(0.5, 1.0 + mesto.uroven * _stupen / vysota),
          scale: _scale,
        ),
      );

      if (podpis != null) {
        mark.setTextWithStyle(
          ymk.TextStyle(
            // У имени подпись мельче: оно длиннее числа.
            size: kucha ? 13.0 : _razmerImeni,
            color: const Color(0xFFFFFFFF),
            outlineWidth: 0,
            placement: ymk.TextStylePlacement.Center,
          ),
          text: podpis,
        );
      }

      final kod = identityHashCode(mark);

      if (kucha) {
        _kuchiMagazinov[kod] = mesto.items;
      } else {
        _shown[kod] = mesto.items.first;
      }

      mark.userData = kod;
      mark.addTapListener(_itemTap);
    }
  }

  /*
   * КУДА И НА КАКОЙ ЭТАЖ ВСТАЁТ КАЖДАЯ КОМПАНИЯ.
   *
   * СЧИТАЕМ В ЭКРАННЫХ ТОЧКАХ, А НЕ В МЕТРАХ. Налезают плашки друг на
   * друга или нет, зависит от приближения: на масштабе города сто метров
   * это один пиксель, а на масштабе двора полэкрана. Поэтому расстояние
   * переводим в точки по текущему масштабу, как в веере.
   */
  List<_MestoMagazina> _razlozhitMagaziny(List<MapItem> items) {
    final magaziny = items.where((i) => i.isShop).toList();

    if (magaziny.isEmpty) return const [];

    final zoom = _map?.cameraPosition.zoom ?? 12;

    // Сколько градусов долготы приходится на экранную точку.
    final naTochku = 360 / (256 * math.pow(2, zoom));

    bool ryadom(double lat, double lon, MapItem b) {
      final poShirote = naTochku * math.cos(lat * math.pi / 180);

      if (naTochku == 0 || poShirote == 0) return false;

      final dx = (lon - b.lon).abs() / naTochku;
      final dy = (lat - b.lat).abs() / poShirote;

      // Половина самой широкой плашки и высота этажа.
      return dx < 70 && dy < _stupen;
    }

    // Кучи: компании, стоящие вплотную друг к другу.
    final kuchi = <List<MapItem>>[];

    for (final shop in magaziny) {
      final svoya = kuchi.firstWhere(
        (k) => k.any((d) => ryadom(shop.lat, shop.lon, d)),
        orElse: () => <MapItem>[],
      );

      if (svoya.isEmpty) {
        kuchi.add(<MapItem>[shop]);
      } else {
        svoya.add(shop);
      }
    }

    final mesta = <_MestoMagazina>[];

    for (final kucha in kuchi) {
      final lat = kucha.map((i) => i.lat).reduce((a, b) => a + b) / kucha.length;
      final lon = kucha.map((i) => i.lon).reduce((a, b) => a + b) / kucha.length;

      // Нижний этаж занят объявлениями, если они в этом же доме есть.
      final nizhniy =
          items.any((i) => !i.isShop && ryadom(lat, lon, i)) ? 1 : 0;

      if (kucha.length > _etazhey) {
        mesta.add(_MestoMagazina(List<MapItem>.of(kucha), lat, lon, nizhniy));

        continue;
      }

      var uroven = nizhniy;

      for (final shop in kucha) {
        mesta.add(_MestoMagazina(<MapItem>[shop], shop.lat, shop.lon, uroven));

        uroven++;
      }
    }

    return mesta;
  }


}

/// Снимок в окне объявления, который появляется не сразу.
///
/// ЗАЧЕМ ЗАДЕРЖКА. Окно встаёт поверх нативной карты, и снимок означает
/// новую картинку в тот же миг, когда окно рисуется. Мы на этом экране уже
/// получили несколько зависаний на ровном месте, поэтому снимок приходит
/// следом за окном, отдельным шагом. Заодно окно открывается мгновенно, не
/// дожидаясь снимка.
class _Photo extends StatefulWidget {
  const _Photo(this.url);

  final String url;

  @override
  State<_Photo> createState() => _PhotoState();
}

class _PhotoState extends State<_Photo> {
  bool _show = false;

  @override
  void initState() {
    super.initState();

    Future<void>.delayed(const Duration(milliseconds: 300), () {
      if (!mounted) return;

      setState(() => _show = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_show) {
      return const SizedBox(width: 230, height: 140);
    }

    return Image.network(
      widget.url,
      width: 230,
      height: 140,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => const SizedBox(width: 230, height: 140),
    );
  }
}

/// Кольцо веера: сколько меток на нём стоит и на каком удалении.
class _Kolco {
  const _Kolco({required this.radiusX, required this.skolko});

  /// Радиус поперёк экрана, в экранных точках: веер должен выглядеть
  /// одинаково на любом масштабе, поэтому не в метрах. Вдоль экрана
  /// радиус больше, там места свободнее.
  final double radiusX;

  final int skolko;
}

/// Слушатель движения камеры: нас интересует только остановка.
class _MapWatch extends ymk.MapCameraListener {
  _MapWatch(this.onStopped);

  final VoidCallback onStopped;

  @override
  void onCameraPositionChanged(
    ymk.Map map,
    ymk.CameraPosition cameraPosition,
    ymk.CameraUpdateReason cameraUpdateReason,
    bool finished,
  ) {
    if (finished) onStopped();
  }
}

/// Оформление групп: кружок с числом вместо кучи меток.
class _Clusters extends ymk.ClusterListener {
  _Clusters(this.icon, this.onTap, this.scale, this.podpis);

  /// Что написать на группе: число или «99+».
  final String Function(int size) podpis;

  /// Плашка под длину подписи: число 2 не должно занимать столько же
  /// места, сколько «450 тыс ₽».
  final ymk_image.ImageProvider Function(String text) icon;

  /// Во сколько раз уменьшать картинку флажка. Функцией, а не числом:
  /// плотность экрана становится известна позже, чем создаётся слушатель.
  final double Function() scale;

  final void Function(ymk.Cluster cluster) onTap;

  /// Слушатели нажатия карта держит слабыми ссылками, поэтому храним их
  /// сами: без этого группа через мгновение перестаёт нажиматься.
  final List<_ClusterTap> _taps = [];

  @override
  void onClusterAdded(ymk.Cluster cluster) {
    final text = podpis(cluster.size);

    cluster.appearance.setIconWithStyle(
      icon(text),
      // Остриё плашки стоит на месте, как у одиночной метки.
      ymk.IconStyle(anchor: const math.Point(0.5, 1.0), scale: scale()),
    );

    /*
     * Сколько объявлений внутри, прямо в головке капли.
     *
     * Подпись по умолчанию ставится в середину картинки, а картинка
     * нарисована так, что её середина приходится на головку. Обводка
     * тёмная: белые цифры на красном без неё читаются хуже.
     */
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

    final tap = _ClusterTap(onTap);

    _taps.add(tap);
    cluster.addClusterTapListener(tap);
  }
}

/// Нажатие по группе.
class _ClusterTap extends ymk.ClusterTapListener {
  _ClusterTap(this.onTap);

  final void Function(ymk.Cluster cluster) onTap;

  @override
  bool onClusterTap(ymk.Cluster cluster) {
    onTap(cluster);

    return true;
  }
}

/// Нажатие по метке.
class _ItemTap extends ymk.MapObjectTapListener {
  _ItemTap(this.onTap);

  final bool Function(Object? userData) onTap;

  @override
  bool onMapObjectTap(ymk.MapObject mapObject, ymk.Point point) {
    return onTap(mapObject.userData);
  }
}

/// Куда встаёт метка компании: сама точка, этаж над ней и кто под меткой.
///
/// В списке обычно одна компания. Несколько их тогда, когда в доме их
/// больше трёх: такую кучу показывает одна зелёная метка с числом.
class _MestoMagazina {
  const _MestoMagazina(this.items, this.lat, this.lon, this.uroven);

  final List<MapItem> items;
  final double lat;
  final double lon;

  /// Ноль это обычная метка остриём в точку, единица на высоту плашки
  /// выше, и так далее.
  final int uroven;
}
