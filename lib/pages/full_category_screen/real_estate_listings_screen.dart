import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lidle/constants.dart';
import 'package:lidle/services/store_menu_service.dart';
import 'package:lidle/widgets/navigation/open_my_store.dart';
import 'package:lidle/widgets/navigation/nav_metrics.dart';
import 'package:lidle/widgets/components/header.dart';
import 'package:lidle/models/home_models.dart';
import 'package:lidle/models/filter_models.dart';
import 'package:lidle/widgets/dialogs/selection_dialog.dart';
import 'package:lidle/widgets/cards/listing_card.dart';
import 'package:lidle/blocs/connectivity/connectivity_bloc.dart';
import 'package:lidle/blocs/connectivity/connectivity_state.dart';
import 'package:lidle/blocs/connectivity/connectivity_event.dart';
import 'package:lidle/widgets/no_internet_screen.dart';
import 'package:lidle/widgets/components/custom_error_snackbar.dart';
import 'package:lidle/pages/full_category_screen/intermediate_filters_screen.dart';
import 'package:lidle/pages/full_category_screen/real_estate_full_filters_screen.dart';
import 'package:lidle/pages/full_category_screen/full_category_screen.dart';
import 'package:lidle/services/api_service.dart';
import 'package:lidle/widgets/map/map_preview_card.dart';
import 'package:lidle/services/selected_city_service.dart';
import 'package:lidle/models/place_filter.dart';
import 'package:lidle/services/places_service.dart';
import 'package:lidle/widgets/dialogs/place_search_dialog.dart';
import 'package:lidle/models/advert_model.dart';
import 'package:lidle/services/token_service.dart';
import 'package:lidle/pages/home_page.dart';
import 'package:lidle/pages/add_listing/category_selection_screen.dart';
import 'package:lidle/pages/my_purchases_screen.dart';
import 'package:lidle/pages/products/cart_screen.dart';
import 'package:lidle/pages/messages/messages_page.dart';
import 'package:lidle/pages/profile_dashboard/profile_dashboard.dart';
import 'package:lidle/core/logger.dart';

// ============================================================
// "Универсальный экран объявлений по категориям"
// ============================================================

const String gridIconAsset = 'assets/BottomNavigation/grid-01.png';
const String messageIconAssetLocal =
    'assets/BottomNavigation/message-circle-01.png';
const String shoppingCartAsset = 'assets/BottomNavigation/shopping-cart-01.png';

class RealEstateListingsScreen extends StatefulWidget {
  final int? categoryId; // ID категории для фильтрации (одна категория)
  final int? catalogId; // ID каталога для фильтрации
  final String? categoryName; // Имя категории для отображения в заголовке
  final String? catalogName; // 🎯 Название каталога (Недвижимость, Автомобили и т.д.)
  final bool
  isFromFullCategory; // true если переход с full_category_screen, false если с home_page
  
  /// Предварительно выбранный город при переходе с filters_screen
  final String? preSelectedCity;

  /*
   * СЛОВО ИЗ ПОИСКА (задача 105, 08.12.2026).
   *
   * Человек искал «дом» на главной, посмотрел карту и нажал «Список».
   * Он ждёт тот же самый отбор, что видел на карте, поэтому слово едет
   * сюда и уходит в запрос к серверу, а не остаётся висеть в поле.
   *
   * Отбор по слову делает СЕРВЕР, как и в выдаче: он ищет по названию,
   * описанию, разделу, характеристикам и названию компании. Местная
   * фильтрация в этом экране работает по уже загруженным карточкам и
   * для такого не годится.
   */
  final String? search;

  /*
   * ЧТО ПРИЕХАЛО С ЭКРАНА ФИЛЬТРОВ (задача 105, 08.12.2026).
   *
   * Кнопка «Показать» раньше вела на карту, теперь сюда, и всё
   * выбранное там должно доехать: тип продавца, порядок по дате и
   * порядок по цене. Выбрать можно и дату, и цену сразу, поэтому их два.
   */
  final String? seller;
  final String? sortDate;
  final String? sortPrice;

  const RealEstateListingsScreen({
    super.key,
    this.categoryId,
    this.catalogId,
    this.categoryName,
    this.isFromFullCategory = false,
    this.preSelectedCity,
    this.catalogName,
    this.search,
    this.seller,
    this.sortDate,
    this.sortPrice,
  });

  @override
  State<RealEstateListingsScreen> createState() =>
      _RealEstateListingsScreenState();
}

class _RealEstateListingsScreenState extends State<RealEstateListingsScreen> {
  static final Map<String, List<Listing>> _listingsCache = {}; // Кеш объявлений
  static final Map<String, DateTime> _cacheTimestamps =
      {}; // Время создания кеша
  static const Duration _cacheTTL = Duration(minutes: 5); // 5 минут TTL
  /*
   * ПОТОЛОК ВЫДАЧИ (14.12.2026).
   *
   * Было 75, и на этом прокрутка вставала: по городу Мариуполь объявлений
   * 190, а дальше семьдесят пятого экран не пускал. Человеку это выглядит
   * как «показали не всё», и он прав.
   *
   * Подняли до тысячи, как на главном экране. Карточки рисуются лениво,
   * списку длина не в тягость, а подпись про достигнутый предел осталась
   * на месте, просто теперь до неё ещё надо долистать.
   */
  static const int MAX_LISTINGS = 1000;

  int _selectedIndex = 0;
  List<Listing> _listings = [];
  Set<String> _selectedSortOptions = {};
  String? _currentSort =
      'new'; // Тип сортировки: 'new', 'old', 'expensive', 'cheap'
  bool _isLoading = true;
  bool _isLoadingMore = false; // Для индикатора подгрузки
  String? _errorMessage;
  Map<String, dynamic> _appliedFilters = {}; // Применённые фильтры
  /// Место выдачи (01.10.2026, задача 24).
  ///
  /// Отбор по месту делает СЕРВЕР: в запрос уходит номер города или региона.
  /// Раньше город жил здесь одной строкой, и выдача фильтровалась сравнением
  /// этой строки с адресом объявления, из-за чего объявления с иначе
  /// записанным адресом терялись.
  PlaceFilter _place = const PlaceFilter.all();

  String _selectedCityName = 'Все регионы'; // Подпись места в шапке
  String _baseCityName = 'Все регионы'; // 🌍 Базовая подпись (восстанавливается после поиска)
  List<Attribute> _attributes = []; // Атрибуты для отображения фильтров

  // Пагинация
  int _currentPage = 1;
  int _totalPages = 1;

  /// Сколько всего объявлений нашлось по текущему отбору, по словам сервера
  /// (14.12.2026). Показывается строкой над списком.
  int _totalFound = 0;

  // Поисковая функция
  late final TextEditingController _searchController;
  List<Listing> _searchResults = []; // Результаты поиска
  String _currentSearchQuery = ''; // Текущий поисковый запрос

  late final ScrollController _scrollController;

  @override
  void initState() {
    super.initState();
    _selectedSortOptions.add('Сначала новые');
    
    // Место берём из общего выбора (01.10.2026).
    //
    // Диалоги выбора города кладут выбор в SelectedCityService вместе с
    // номером, поэтому экрану не нужно знать, с какого из двух десятков
    // экранов фильтров пришёл человек.
    final previousPlace = _place;
    final service = SelectedCityService();
    final stored = service.place;

    if (stored.isNotEmpty) {
      _place = stored;
    } else if (widget.preSelectedCity != null &&
        widget.preSelectedCity!.trim().isNotEmpty) {
      // Пришло только название, без номера: отобрать по нему сервер не может,
      // поэтому показываем всю страну и честно подписываем место. Прежний код
      // в этом случае фильтровал по строке адреса и терял объявления.
      _place = const PlaceFilter.all();
      log.d('Место пришло только названием, показываем все регионы: ${widget.preSelectedCity}');
    } else {
      _place = const PlaceFilter.all();
    }

    _selectedCityName = _place.title;

    // Место поменялось: кеш собран по прежнему месту, его надо сбросить.
    if (_place != previousPlace) {
      _cacheTimestamps.clear();
      _listingsCache.clear();
    }
    
    // Подпись места до поиска: после очистки поиска вернём её.
    _baseCityName = _selectedCityName;
    
    // Слово из поиска видно в строке сразу: человек должен понимать, по
    // чему собрана выдача, и уметь стереть его крестиком.
    // Порядок и тип продавца с экрана фильтров.
    if (widget.sortDate != null && widget.sortDate!.isNotEmpty) {
      _currentSort = widget.sortDate;
      _selectedSortOptions
        ..clear()
        ..add(widget.sortDate == 'old' ? 'Сначала старые' : 'Сначала новые');
      _appliedFilters['sort_date'] = widget.sortDate;
    }

    if (widget.sortPrice != null && widget.sortPrice!.isNotEmpty) {
      _appliedFilters['sort_price'] = widget.sortPrice;
    }

    _searchController = TextEditingController(text: widget.search ?? '');
    // 🚀 ОПТИМИЗАЦИЯ: Отложить загрузку атрибутов после отрисовки UI
    // Сначала загружаем объявления, потом атрибуты в фоне
    _loadAdverts();
    _updateSelectedIndex();
    _scrollController = ScrollController();
    _scrollController.addListener(_onScroll);
    
    // 🎯 Загружаем атрибуты в фоне с задержкой
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future.delayed(const Duration(milliseconds: 500), () {
        _loadAttributes();
      });
    });
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  /*
   * ОТСЕВ ПО СЛОВУ УБРАН (14.12.2026).
   *
   * Здесь жил `_poSlovu`: он выбрасывал из пришедшей страницы всё, у чего
   * слово не стояло в заголовке и ранг был больше единицы. Заведён он был
   * 08.12.2026 по задаче 105, против засилья совпадений по описанию.
   *
   * Что не так. Страница приходит с сервера уже разложенной по
   * старшинству, а отсев работал поверх неё и резал по живому: на запросе
   * «мариуполь» с выбранным городом из двадцати пришедших оставалось
   * шесть, то есть только те, где слово стоит в названии. Остальные
   * четырнадцать это объявления, которые НАХОДЯТСЯ в Мариуполе, и выкидывать
   * их по названию бессмысленно вдвойне: город в отборе и так выбран.
   *
   * Вдобавок число найденного переставало сходиться с показанным, а
   * короткая страница не прокручивалась, и следующая не запрашивалась.
   *
   * Старшинство теперь целиком на сервере, см. `search_rank` в
   * AdvertsController: раздел, заголовок, место, и только потом описание.
   * Нашла Анна 14.12.2026.
   */

  /// Генерирует ключ кеша на основе параметров фильтрации

  String _getCacheKey({String? sort}) {
    final filters = _appliedFilters.entries
        .map((e) => '${e.key}=${e.value}')
        .join('&');
    // Место входит в ключ НОМЕРОМ, а не подписью: подпись меняется при поиске
    // («Несколько городов»), и кеш из-за этого промахивался мимо себя же.
    final place = _place.isAll
        ? 'all'
        : 'c${_place.cityId ?? 0}r${_place.regionId ?? 0}';

    // Слово входит в ключ: по «дом» и по «гараж» это разные выдачи.
    return 'listings_${widget.categoryId}_${widget.catalogId}_${widget.search ?? ''}_${widget.seller ?? ''}_${sort ?? _currentSort}_${place}_$filters';
  }

  /// Проверяет является ли кеш валидным
  bool _isCacheValid(String key) {
    if (!_cacheTimestamps.containsKey(key)) return false;
    final age = DateTime.now().difference(_cacheTimestamps[key]!);
    return age < _cacheTTL;
  }

  void _updateSelectedIndex() {
    // На этом экране всегда все иконки белые, так как это подэкран
    _selectedIndex = -1;
  }

  void _onScroll() {
    // Отключаем бесконечную прокрутку если достигнут лимит объявлений
    if (_listings.length >= MAX_LISTINGS) {
      return;
    }
    
    if (_scrollController.position.pixels >=
            _scrollController.position.maxScrollExtent - 200 &&
        !_isLoading &&
        !_isLoadingMore &&
        _currentPage < _totalPages) {
      _loadNextPage();
    }
  }

  /// Загружает атрибуты фильтров для отображения
  Future<void> _loadAttributes() async {
    try {
      if (widget.categoryId == null) return;

      final token = TokenService.currentToken;
      final response = await ApiService.getListingsFilterAttributes(
        categoryId: widget.categoryId!,
        token: token,
      );

      if (response['success'] == true && response['data'] != null) {
        final List<dynamic> attributesData = response['data'] as List<dynamic>;
        final attributes = <Attribute>[];

        for (int i = 0; i < attributesData.length; i++) {
          try {
            final attr = Attribute.fromJson(
              attributesData[i] as Map<String, dynamic>,
            );
            attributes.add(attr);
          } catch (e) {
            log.d('❌ Error parsing attribute at index $i: $e');
          }
        }

        if (mounted) {
          setState(() {
            _attributes = attributes;
            log.d('✅ Loaded ${_attributes.length} attributes for filter display');
          });
        }
      } else {
        log.d('⚠️  Failed to load attributes: ${response['message']}');
      }
    } catch (e) {
      log.d('❌ Error loading attributes: $e');
      // Не показываем ошибку пользователю, просто продолжаем
    }
  }

  /// Получает имя атрибута по его ID
  String _getAttributeName(String attributeId) {
    try {
      final attr = _attributes.firstWhere((a) => a.id.toString() == attributeId);
      return attr.title.isNotEmpty ? attr.title : 'Атрибут $attributeId';
    } catch (e) {
      // Fallback для известных атрибутов
      final nameMap = {
        '6': 'Количество комнат',
        '12': 'Бытовая техника',
        '14': 'Комфорт',
        '17': 'Инфраструктура',
        '18': 'Ландшафт',
      };
      return nameMap[attributeId] ?? 'Фильтр $attributeId';
    }
  }

  /// Получает текст значения по ID атрибута и ID значения
  String _getAttributeValueText(String attributeId, String valueId) {
    // Очищаем valueId от возможных скобок
    String cleanValueId = valueId.replaceAll(RegExp(r'[{}]'), '');
    
    try {
      final attr = _attributes.firstWhere((a) => a.id.toString() == attributeId);
      if (attr.values.isNotEmpty) {
        final value = attr.values.firstWhere(
          (v) => v.id.toString() == cleanValueId,
          orElse: () => Value(id: 0, value: ''),
        );
        if (value.id > 0 && value.value.isNotEmpty) {
          return value.value;
        }
      }
    } catch (e) {
      log.d('⚠️  Error getting attribute value for $attributeId=$cleanValueId: $e');
    }

    // Fallback для известных значений
    if (attributeId == '6') {
      final rooms = {
        '40': '1 комната',
        '41': '2 комнаты',
        '42': '3 комнаты',
        '43': '4 комнаты',
        '44': '5 комнат',
        '45': '6+ комнат',
      };
      return rooms[cleanValueId] ?? cleanValueId;
    }
    
    // Fallback для ID 18 (Ландшафт)
    if (attributeId == '18') {
      final landscape = {
        '154': 'Лес',
        '155': 'Водоём',
        '156': 'Парк',
        '157': 'Луг',
        '158': 'Горы',
        '159': 'Подгорья',
        '160': 'Равнина',
        '161': 'Холмы',
        '162': 'Дюны',
        '163': 'Степь',
        '164': 'Тундра',
        '165': 'Болото',
        '166': 'Каньон',
        '167': 'Пещеры',
        '168': 'Вулканы',
        '169': 'Ледники',
        '170': 'Острова',
        '171': 'Побережье',
        '172': 'Пляж',
        '173': 'Скалы',
      };
      return landscape[cleanValueId] ?? cleanValueId;
    }

    return cleanValueId;
  }

  Future<void> _loadAdverts({
    String? sort,
    bool isNextPage = false,
    bool forceRefresh = false,
  }) async {
    try {
      if (!isNextPage) {
        log.d('\n🔵 ═══════════════════════════════════════');
        log.d('🔵 _loadAdverts() CALLED');
        log.d('🔵 forceRefresh: $forceRefresh');
        log.d('🔵 Applied filters: ${_appliedFilters.keys.toList()}');
        _appliedFilters.forEach((key, value) {
          log.d('   ├─ $key: ${value is Map ? "Map(${(value as Map).keys.toList()})" : value}');
        });
        log.d('🔵 ═══════════════════════════════════════\n');
        
        setState(() {
          _isLoading = true;
          _errorMessage = null;
          _currentPage = 1;
        });
      } else {
        setState(() {
          _isLoadingMore = true;
        });
      }

      final token = TokenService.currentToken;

      // 💾 КЕШИРОВАНИЕ: Проверяем кеш перед API запросом (только для первой страницы)
      if (!isNextPage && !forceRefresh) {
        final cacheKey = _getCacheKey(sort: sort);
        if (_isCacheValid(cacheKey)) {
          final cachedListings = _listingsCache[cacheKey] ?? [];
          log.d('💾 CACHE HIT: Loaded ${cachedListings.length} listings from cache');
          setState(() {
            _listings = cachedListings;
            _isLoading = false;
          });
          return;
        }
      }

      // Место отбирает сервер (01.10.2026): в запрос уходит номер города или
      // региона. Пустая карта значит «все регионы».
      final filtersForApi = Map<String, dynamic>.from(_appliedFilters);
      final placeQuery = _place.toQuery();
      log.d('Место выдачи: ${_place.toString()}, в запрос уходит $placeQuery');

      // Используем переданные параметры как есть:
      // - Если catalogId передан → используем для фильтрации по каталогу
      // - Если categoryId передан (и catalogId == null) → используем для фильтрации по подкатегории
      // - Применённые фильтры ПЛЮС ГОРОД передаём в API

      log.d('\n🔶 ═══════════════════════════════════════════════════════════════');
      log.d('🔶 API REQUEST PARAMETERS:');
      log.d('   categoryId: ${widget.categoryId}');
      log.d('   catalogId: ${widget.catalogId}');
      
      
      // 🔍 Валидация: должно быть передано минимум одно из значений
      if (widget.categoryId == null && widget.catalogId == null) {
        log.d('⚠️  WARNING: Both categoryId and catalogId are null!');
        log.d('   This might result in loading all adverts from the database');
      }
      
      // 🔍 Показываем какой параметр используется
      if (widget.catalogId != null && widget.categoryId == null) {
        log.d('✅ Using CATALOG MODE (catalogId=${widget.catalogId})');
        log.d('   ℹ️  All adverts from catalog will be displayed');
      } else if (widget.categoryId != null && widget.catalogId == null) {
        log.d('✅ Using CATEGORY MODE (categoryId=${widget.categoryId})');
        log.d('   ℹ️  Only adverts from this specific category will be displayed (CORRECT!)');
      } else if (widget.catalogId != null && widget.categoryId != null) {
        log.d('⚠️  CONFLICT: Both catalogId and categoryId are set!');
        log.d('   API will only use catalogId (categoryId will be ignored)');
        log.d('   This should not happen - please check _navigateToListings() in UniversalBrowseCategoryScreen');
      } else {
        log.w('⚠️  WARNING: Neither catalogId nor categoryId is set!');
      }
      
      log.d('   sort: $sort');
      log.d('   filters: ${filtersForApi.isNotEmpty ? filtersForApi : "null"}');
      log.d('   _selectedCityName: $_selectedCityName');
      log.d('🔶 ═══════════════════════════════════════════════════════════════\n');

      var response = await ApiService.getAdverts(
        categoryId: widget.categoryId,
        catalogId: widget.catalogId,
        search: widget.search,
        seller: widget.seller,
        sort: sort,
        filters: filtersForApi.isNotEmpty ? filtersForApi : null,
        place: placeQuery.isNotEmpty ? placeQuery : null,
        page: isNextPage ? _currentPage + 1 : 1,
        limit: 20,
        token: token,
        withAttributes: filtersForApi.isNotEmpty, // 🟢 Запрашиваем атрибуты если есть фильтры для клиентской фильтрации
      );

      log.d('\n🔶 API RESPONSE:');
      log.d('   Listings received: ${response.data.length}');
      if (response.data.isNotEmpty) {
        log.d('   First 5 addresses:');
        for (int i = 0; i < response.data.take(5).length; i++) {
          final advert = response.data[i];
          log.d('      [$i] ID=${advert.id}, address="${advert.address}"');
        }
      }
      log.d('🔶 ═══════════════════════════════════════════════════════════════\n');

      // ✅ ОПТИМИЗАЦИЯ: Убрали fallback загрузку 100 объявлений!
      // Если API вернул 0 результатов - просто показываем это пользователю.
      // Это предотвращает загрузку огромного количества данных и блокировку UI.

      // Если есть примененные фильтры и нет результатов, предлагаем очистить фильтры
      if (response.data.isEmpty && _appliedFilters.isNotEmpty && !isNextPage) {
        log.d(
          'ℹ️  No results with applied filters. User should adjust filters.',
        );
      }

      // 🔍 КЛИЕНТСКАЯ ФИЛЬТРАЦИЯ
      // Преобразуем Advert в Listing
      final listingsToFilter = response.data.map((advert) {
        return advert.toListing();
      }).toList();

      // ═══════════════════════════════════════════════════════════════
      // 🔬 ДИАГНОСТИКА: Логируем структуру характеристик для первых 3 объявлений
      // ═══════════════════════════════════════════════════════════════
      log.d('\n📊 LISTINGS DATA STRUCTURE (for first 3):');
      log.d('🔍 FULL LIST OF IDs RECEIVED:');
      log.d('   Total: ${listingsToFilter.length} listings');
      log.d('   IDs: ${listingsToFilter.map((l) => l.id).toList()}');
      
      for (int i = 0; i < listingsToFilter.take(3).length; i++) {
        final listing = listingsToFilter[i];
        log.d('\n   ✓ Listing #${i + 1}: ID=${listing.id}');
        log.d('     Title: ${listing.title}');
        log.d('     Characteristics keys: ${listing.characteristics.keys.toList()}');

        // Логируем КАЖДУЮ характеристику подробно
        listing.characteristics.forEach((key, value) {
          log.d('     ├─ ID=$key:');
          if (value is Map) {
            log.d('     │  (Map with ${value.length} keys)');
            value.forEach((k, v) {
              log.d('     │  ├─ $k: $v (${v.runtimeType})');
            });
          } else if (value is List) {
            log.d('     │  (List with ${value.length} items)');
            for (int j = 0; j < value.take(2).length; j++) {
              log.d('     │  ├─ [$j]: ${value[j]} (${value[j].runtimeType})');
            }
          } else {
            log.d('     │  Value: $value (${value.runtimeType})');
          }
        });
      }
      log.d('═══════════════════════════════════════════════════════════════\n');

      // Город на клиенте больше не фильтруем: это делает сервер по номеру.
      // Прежний отбор сравнивал название города со строкой адреса и терял
      // объявления, записанные иначе.
      var sortedNewListings = _applyClientSideFiltering(
        listingsToFilter,
        Map<String, dynamic>.from(_appliedFilters),
      );

      // ТОВАРЫ РАЗДЕЛА (14.09.2026).
      //
      // Этот экран ходит в ручку объявлений, а товары лежат в своей таблице и
      // в её выдачу не попадают. Раздел с товарами показывал «Пока объявлений
      // нет», хотя товары в нём есть.
      //
      // Подмешиваем их ПОСЛЕ клиентских фильтров и ДО сортировки: фильтры
      // написаны по полям объявления (город берётся из адреса, характеристики
      // из ответа объявлений), и товар отсеялся бы как «без адреса». А вот
      // сортировка по цене и дате должна работать на общий список, иначе
      // товары всегда стояли бы отдельной кучей.
      //
      // Только первая страница: подгрузка следующей листает объявления, и
      // повторять товары на каждой странице значит показать их по разу на
      // экран.
      if (!isNextPage) {
        final products = await ApiService.getCategoryProducts(
          categoryId: widget.categoryId,
          catalogId: widget.catalogId,
          token: token,
        );

        log.d('🛒 Товаров в разделе: ${products.length}');

        if (products.isNotEmpty) {
          sortedNewListings = <Listing>[...products, ...sortedNewListings];
        }
      }

      // 🔀 КЛИЕНТСКАЯ СОРТИРОВКА

      // 🎯 Определяем типы сортировки: поддержка МУЛЬТИСОРТИРОВКИ
      String? sortByDate = _currentSort;
      String? sortByPrice = null;

      // 🔍 Проверяем фильтры сортировки: дата И цена оба одновременно
      if (_appliedFilters.containsKey('sort_date') &&
          _appliedFilters['sort_date'] != null &&
          (_appliedFilters['sort_date'] as String).isNotEmpty) {
        sortByDate = _appliedFilters['sort_date'] as String;
        log.d('🔀 SORT FROM FILTERS (DATE): $sortByDate');
      }

      if (_appliedFilters.containsKey('sort_price') &&
          _appliedFilters['sort_price'] != null &&
          (_appliedFilters['sort_price'] as String).isNotEmpty) {
        sortByPrice = _appliedFilters['sort_price'] as String;
        log.d('🔀 SORT FROM FILTERS (PRICE): $sortByPrice');
      }

      if (sortByDate != null && sortByDate.isNotEmpty) {
        log.d(
          '🔀 CLIENT-SIDE SORTING: Date=$sortByDate, Price=${sortByPrice ?? "none"}',
        );
        log.d('🔀 BEFORE sorting: ${sortedNewListings.length} listings');

        // МУЛЬТИСОРТИРОВКА: сначала по дате, потом по цене
        sortedNewListings.sort((a, b) {
          // Первичная сортировка: ПО ДАТЕ
          final dateA = _parseDate(a.date);
          final dateB = _parseDate(b.date);

          int dateComparison = 0;
          if (sortByDate == 'new') {
            dateComparison = dateB.compareTo(dateA); // Новые сначала
          } else if (sortByDate == 'old') {
            dateComparison = dateA.compareTo(dateB); // Старые сначала
          }

          // Если даты одинаковые, сортируем ПО ЦЕНЕ
          if (dateComparison == 0 &&
              sortByPrice != null &&
              sortByPrice.isNotEmpty) {
            final priceA = double.tryParse(a.price) ?? 0;
            final priceB = double.tryParse(b.price) ?? 0;

            if (sortByPrice == 'expensive') {
              return priceB.compareTo(priceA); // Дорогие сначала
            } else if (sortByPrice == 'cheap') {
              return priceA.compareTo(priceB); // Дешевые сначала
            }
          }

          return dateComparison;
        });

        log.d('🔀 AFTER sorting: ${sortedNewListings.length} listings');
      } else if (sortByPrice != null && sortByPrice.isNotEmpty) {
        // Если выбрана только сортировка ПО ЦЕНЕ (без даты)
        log.d('🔀 CLIENT-SIDE SORTING: Price only=$sortByPrice');
        log.d('🔀 BEFORE sorting: ${sortedNewListings.length} listings');

        sortedNewListings.sort((a, b) {
          final priceA = double.tryParse(a.price) ?? 0;
          final priceB = double.tryParse(b.price) ?? 0;

          if (sortByPrice == 'expensive') {
            return priceB.compareTo(priceA); // Дорогие сначала
          } else if (sortByPrice == 'cheap') {
            return priceA.compareTo(priceB); // Дешевые сначала
          }

          return 0;
        });

        log.d('🔀 AFTER sorting: ${sortedNewListings.length} listings');
      }

      // Страница идёт на экран как пришла: порядок уже посчитал сервер.
      final fullListings = sortedNewListings;

      //  КЕШИРОВАНИЕ: Сохраняем результаты в кеш (только первую страницу)
      if (!isNextPage) {
        final cacheKey = _getCacheKey(sort: sort);
        _listingsCache[cacheKey] = fullListings;
        _cacheTimestamps[cacheKey] = DateTime.now();
        log.d(
          '💾 CACHED: Saved ${fullListings.length} listings to cache (key=$cacheKey)',
        );
      }

      // 🔍 FINAL DIAGNOSTICS
      log.d('\n✅ ═══════════════════════════════════════════════════════════════');
      log.d('✅ FINAL RESULT BEFORE setState():');
      log.d('   categoryId: ${widget.categoryId}');
      log.d('   catalogId: ${widget.catalogId}');
      log.d('   categoryName: ${widget.categoryName}');
      log.d('   isFromFullCategory: ${widget.isFromFullCategory}');
      log.d('   Final listings count: ${fullListings.length}');
      if (fullListings.isNotEmpty) {
        log.d('   First 3 listings:');
        for (int i = 0; i < fullListings.take(3).length; i++) {
          final listing = fullListings[i];
          log.d('      [$i] ID=${listing.id}, Title="${listing.title}", Price="${listing.price}"');
        }
      } else {
        log.d('   ⚠️  No listings returned!');
      }
      log.d('✅ ═══════════════════════════════════════════════════════════════\n');

      setState(() {
        if (isNextPage) {
          _listings.addAll(fullListings);
        } else {
          _listings = fullListings;
        }

        _currentPage = response.meta.currentPage;
        _totalPages = response.meta.lastPage;
        _totalFound = response.meta.total;

        _isLoading = false;
        _isLoadingMore = false;
      });
    } catch (e) {
      log.d('❌ Error loading listings: $e');
      setState(() {
        _errorMessage = e.toString();
        _isLoading = false;
        _isLoadingMore = false;
      });
    }
  }

  /// Падеж при числе: 1 объявление, 2 объявления, 5 объявлений.
  /// Одиннадцать и прочие подростки идут по последнему.
  String _padezhObyavleniy(int n) {
    final sotni = n % 100;

    if (sotni >= 11 && sotni <= 14) return 'объявлений';

    switch (n % 10) {
      case 1:
        return 'объявление';
      case 2:
      case 3:
      case 4:
        return 'объявления';
      default:
        return 'объявлений';
    }
  }

  void _loadNextPage() {
    if (_currentPage < _totalPages && !_isLoadingMore) {
      _loadAdverts(isNextPage: true);
    }
  }

  ///  Сортирует объявления по выбранным критериям (локально)
  /// Поддерживает множественные критерии сортировки одновременно
  /// (например, "Сначала новые" И "Сначала дорогие")
  void _sortListings(Set<String> selectedOptions) {
    if (selectedOptions.isEmpty) {
      log.d('📊 NO SORT SELECTED - showing original order');
      return;
    }

    log.d('\n📊 ═══════════════════════════════════════════════════════════');
    log.d('📊 _sortListings() CALLED');
    log.d('📊 Selected options: ${selectedOptions.join(", ")}');
    log.d('📊 Total listings before sort: ${_listings.length}');
    
    // 🔍 DEBUG: Логируем первые несколько дат
    if (_listings.isNotEmpty) {
      log.d('📊 Sample dates from listings:');
      for (int i = 0; i < (_listings.length > 3 ? 3 : _listings.length); i++) {
        log.d('   [${i}] date="${_listings[i].date}" title="${_listings[i].title}"');
      }
    }

    // Создаём копию списка для сортировки
    List<Listing> sortedListings = List<Listing>.from(_listings);

    // Применяем сортировку по выбранным критериям
    sortedListings.sort((a, b) {
      // Приоритет 1: По дате (если выбрано "Сначала новые" или "Сначала старые")
      if (selectedOptions.contains('Сначала новые') || 
          selectedOptions.contains('Сначала старые')) {
        try {
          // 🔍 Используем продвинутый парсер для поддержки разных форматов дат
          final dateA = _parseDate(a.date);
          final dateB = _parseDate(b.date);
          
          int dateComparison;
          if (selectedOptions.contains('Сначала новые')) {
            // Новые первыми (большая дата первой)
            dateComparison = dateB.compareTo(dateA);
          } else {
            // Старые первыми (меньшая дата первой)
            dateComparison = dateA.compareTo(dateB);
          }
          
          // Если даты не равны - возвращаем результат сравнения
          if (dateComparison != 0) {
            log.d('   📅 Date sort: "${a.title}" (${a.date}) vs "${b.title}" (${b.date}) = $dateComparison');
            return dateComparison;
          }
        } catch (e) {
          log.d('❌ Error parsing dates: $e');
        }
      }

      // Приоритет 2: По цене (если выбрано "Сначала дорогие" или "Сначала дешевые")
      if (selectedOptions.contains('Сначала дорогие') || 
          selectedOptions.contains('Сначала дешевые')) {
        try {
          // Извлекаем числовую часть из строки цены
          // Пример: "1500" или "1500 ₽" или "1,500 тг"
          final priceA = _parsePriceToNumber(a.price);
          final priceB = _parsePriceToNumber(b.price);
          
          if (selectedOptions.contains('Сначала дорогие')) {
            // Дорогие первыми (большая цена первой)
            return priceB.compareTo(priceA);
          } else {
            // Дешевые первыми (меньшая цена первой)
            return priceA.compareTo(priceB);
          }
        } catch (e) {
          log.d('⚠️  Error parsing prices: $e');
        }
      }

      return 0; // Если критерии не применены или равны
    });

    log.d('📊 Sort applied successfully');
    
    // 🔍 DEBUG: Показываем первые 5 элементов после сортировки
    if (sortedListings.isNotEmpty) {
      log.d('📊 After sort (first 5 items):');
      for (int i = 0; i < (sortedListings.length > 5 ? 5 : sortedListings.length); i++) {
        log.d('   [${i+1}] "${sortedListings[i].title}" - date="${sortedListings[i].date}", price="${sortedListings[i].price}"');
      }
    }
    log.d('📊 ═══════════════════════════════════════════════════════════\n');

    // Обновляем список и перерисовываем UI
    setState(() {
      _listings = sortedListings;
    });
  }

  /// 🔢 Парсит строку цены и возвращает число для сравнения
  /// Примеры: "1500" → 1500, "1,500 ₽" → 1500, "1 500" → 1500
  double _parsePriceToNumber(String priceStr) {
    try {
      // Удаляем все нечисловые символы кроме точки (для decimal)
      String cleanPrice = priceStr
          .replaceAll(RegExp(r'[^0-9.]'), '') // Оставляем только цифры и точку
          .replaceAll(RegExp(r'^\.+'), ''); // Удаляем точки в начале
      
      if (cleanPrice.isEmpty) return 0.0;
      
      return double.parse(cleanPrice);
    } catch (e) {
      log.d('❌ Failed to parse price "$priceStr": $e');
      return 0.0;
    }
  }

  /// 📅 Парсит дату из разных форматов в DateTime
  /// Поддерживаемые форматы:
  /// - "2024-12-31" (ISO Date)
  /// - "2024-12-31T10:30:00" (ISO DateTime)
  /// - "31.12.2024" (DD.MM.YYYY) ✅ ОСНОВНОЙ ФОРМАТ
  /// - "31/12/2024" (DD/MM/YYYY)
  /// - "2024-12-31 10:30:00" (MySQL DateTime)
  /// - Timestamp (Unix seconds или milliseconds)
  DateTime _parseDate(String dateStr) {
    if (dateStr.isEmpty) return DateTime(1900);
    
    dateStr = dateStr.trim();
    
    // Попытка 1: DD.MM.YYYY или DD/MM/YYYY формат (самый частый в нашем API)
    try {
      // Проверяем если это DD.MM.YYYY
      if (dateStr.contains('.')) {
        final parts = dateStr.split('.');
        if (parts.length == 3) {
          final day = int.parse(parts[0]);
          final month = int.parse(parts[1]);
          final year = int.parse(parts[2]);
          return DateTime(year, month, day);
        }
      }
      // Проверяем если это DD/MM/YYYY
      if (dateStr.contains('/')) {
        final parts = dateStr.split('/');
        if (parts.length == 3) {
          final day = int.parse(parts[0]);
          final month = int.parse(parts[1]);
          final year = int.parse(parts[2]);
          return DateTime(year, month, day);
        }
      }
    } catch (e) {
      log.d('   ℹ️  DD.MM.YYYY parse failed for "$dateStr": $e');
    }
    
    // Попытка 2: Стандартный ISO формат DateTime.parse()
    try {
      return DateTime.parse(dateStr);
    } catch (e) {
      log.d('   ℹ️  ISO parse failed for "$dateStr"');
    }
    
    // Попытка 3: Unix timestamp (секунды или миллисекунды)
    try {
      final timestamp = int.parse(dateStr);
      if (timestamp > 100000000 && timestamp < 9999999999) {
        // Скорее всего milliseconds
        return DateTime.fromMillisecondsSinceEpoch(timestamp);
      } else if (timestamp > 1000000 && timestamp < 99999999) {
        // Скорее всего seconds
        return DateTime.fromMillisecondsSinceEpoch(timestamp * 1000);
      }
    } catch (e) {
      log.d('   ℹ️  Timestamp parse failed for "$dateStr"');
    }
    
    // Попытка 4: Кастомные форматы через нормализацию
    try {
      // Заменяем разделители на стандартные
      String normalized = dateStr
          .replaceAll('.', '-')
          .replaceAll('/', '-')
          .trim();
      
      // Если нет времени, добавляем его
      if (!normalized.contains('T') && !normalized.contains(' ')) {
        normalized += 'T00:00:00';
      }
      
      return DateTime.parse(normalized);
    } catch (e) {
      log.d('   ℹ️  Normalized parse failed for "$dateStr"');
    }
    
    // Если ничего не сработало - возвращаем дефолт
    log.d('❌ Failed to parse date "$dateStr" - using fallback DateTime(1900)');
    return DateTime(1900);
  }

  /// 🔍 Выполняет поиск по объявлениям
  void _performSearch(String query) {
    _currentSearchQuery = query.toLowerCase();
    
    log.d('\n🔍 ═══════════════════════════════════════════════════════════');
    log.d('🔍 _performSearch() CALLED');
    log.d('🔍 Query: "$query" (lowercase: "$_currentSearchQuery")');
    log.d('🔍 Total listings available: ${_listings.length}');
    log.d('🔍 ═══════════════════════════════════════════════════════════\n');
    
    if (_currentSearchQuery.isEmpty) {
      // Если поле поиска пусто - показываем все объявления и восстанавливаем базовый город
      setState(() {
        _searchResults.clear();
        _selectedCityName = _baseCityName; // 🌍 Восстанавливаем базовый город
        log.d('🔍 Search cleared');
        log.d('🌍 City restored to base: $_baseCityName');
      });
      return;
    }

    log.d('🔍 SEARCH STARTED: "$query"');
    log.d('🔍 Searching in ${_listings.length} listings...\n');

    final results = _listings.where((listing) {
      return _matchesSearchQuery(listing, _currentSearchQuery);
    }).toList();

    // 🌍 Автоматическое определение города из результатов поиска
    String displayCityName = _baseCityName; // По умолчанию используем базовый город
    
    if (results.isNotEmpty) {
      // Получаем все уникальные города из результатов
      final citiesInResults = <String>{};
      
      log.d('\n📍 COLLECTING CITIES FROM RESULTS:');
      log.d('   Total results: ${results.length}');
      
      for (int i = 0; i < results.length; i++) {
        final listing = results[i];
        log.d('\n   Result #$i:');
        log.d('      ID: ${listing.id}');
        log.d('      Title: ${listing.title}');
        log.d('      City: "${listing.city}"');
        log.d('      Location: "${listing.location}"');
        log.d('      City is empty? ${listing.city?.isEmpty ?? true}');
        log.d('      City is null? ${listing.city == null}');
        
        if (listing.city != null && listing.city!.isNotEmpty) {
          citiesInResults.add(listing.city!);
          log.d('      ✅ ADDED to cities set');
        } else {
          log.d('      ❌ SKIPPED (null or empty)');
        }
      }
      
      log.d('\n   📊 Final cities set: $citiesInResults');
      log.d('   📊 Number of unique cities: ${citiesInResults.length}');
      
      // Если все результаты из одного города - показываем этот город
      if (citiesInResults.length == 1) {
        displayCityName = citiesInResults.first;
        log.d('   ✅ SINGLE CITY FOUND: "$displayCityName"');
      } else if (citiesInResults.length > 1) {
        // Если результаты из разных городов - показываем "Несколько городов"
        displayCityName = 'Несколько городов';
        log.d('   ⚠️ MULTIPLE CITIES FOUND: $citiesInResults');
      } else {
        log.d('   ⚠️ NO CITIES FOUND IN RESULTS (using base city)');
      }
    } else {
      log.d('\n📍 NO RESULTS - using base city');
    }

    log.d('\n🔍 BEFORE setState:');
    log.d('   _selectedCityName: "$_selectedCityName"');
    log.d('   displayCityName: "$displayCityName"');
    log.d('   _searchResults.length: ${_searchResults.length}');

    setState(() {
      _searchResults = results;
      _selectedCityName = displayCityName;
      
      log.d('\n🔍 AFTER setState (inside):');
      log.d('   _selectedCityName: "$_selectedCityName"');
      log.d('   _searchResults.length: ${_searchResults.length}');
    });

    log.d('\n🔍 AFTER setState (outside):');
    log.d('   _selectedCityName: "$_selectedCityName"');
    log.d('🔍 ═══════════════════════════════════════════════════════════\n');
  }

  /// Проверяет, соответствует ли объявление поисковому запросу
  bool _matchesSearchQuery(Listing listing, String query) {
    // 🔍 Поиск в заголовке
    if (listing.title.toLowerCase().contains(query)) {
      log.d('  ✅ Match in title: ${listing.title}');
      return true;
    }

    // 🔍 Поиск в локации
    if (listing.location.toLowerCase().contains(query)) {
      log.d('  ✅ Match in location: ${listing.location}');
      return true;
    }

    // 🔍 Поиск в городе
    if (listing.city?.toLowerCase().contains(query) ?? false) {
      log.d('  ✅ Match in city: ${listing.city}');
      return true;
    }

    // 🔍 Поиск в улице
    if (listing.street?.toLowerCase().contains(query) ?? false) {
      log.d('  ✅ Match in street: ${listing.street}');
      return true;
    }

    // 🔍 Поиск в регионе
    if (listing.region?.toLowerCase().contains(query) ?? false) {
      log.d('  ✅ Match in region: ${listing.region}');
      return true;
    }

    // 🔍 Поиск в главном регионе
    if (listing.mainRegion?.toLowerCase().contains(query) ?? false) {
      log.d('  ✅ Match in mainRegion: ${listing.mainRegion}');
      return true;
    }

    // 🔍 Поиск в подрегионе
    if (listing.subRegion?.toLowerCase().contains(query) ?? false) {
      log.d('  ✅ Match in subRegion: ${listing.subRegion}');
      return true;
    }

    // 🔍 Поиск в районе
    if (listing.district?.toLowerCase().contains(query) ?? false) {
      log.d('  ✅ Match in district: ${listing.district}');
      return true;
    }

    // 🔍 Поиск в описании
    if (listing.description?.toLowerCase().contains(query) ?? false) {
      log.d('  ✅ Match in description');
      return true;
    }

    // 🔍 Поиск в характеристиках
    if (_searchInCharacteristics(listing.characteristics, query)) {
      return true;
    }

    return false;
  }

  /// Рекурсивно ищет текст в структуре характеристик
  bool _searchInCharacteristics(Map<String, dynamic> characteristics, String query) {
    if (characteristics.isEmpty) return false;

    for (final entry in characteristics.entries) {
      final key = entry.key.toLowerCase();
      final value = entry.value;

      // Ищем в ключе
      if (key.contains(query)) {
        log.d('  ✅ Match in characteristic key: $key');
        return true;
      }

      // Ищем в значении
      if (_searchInValue(value, query)) {
        log.d('  ✅ Match in characteristic value for key: $key');
        return true;
      }
    }
    return false;
  }

  /// Рекурсивно ищет текст в значении любого типа
  bool _searchInValue(dynamic value, String query) {
    if (value == null) return false;

    // Если это Map - ищем во всех значениях
    if (value is Map) {
      for (final entry in value.entries) {
        final key = entry.key.toString().toLowerCase();
        if (key.contains(query)) return true;
        if (_searchInValue(entry.value, query)) return true;
      }
      return false;
    }

    // Если это List - ищем во всех элементах
    if (value is List) {
      for (final item in value) {
        if (_searchInValue(item, query)) return true;
      }
      return false;
    }

    // Для простых типов - преобразуем в String и ищем
    final valueStr = value.toString().toLowerCase();
    return valueStr.contains(query);
  }

  // ============================================================
  //                        BUILD
  // ============================================================

  @override
  Widget build(BuildContext context) {
    log.d('\n🎨 BUILD() called - _isLoading=$_isLoading, _listings.length=${_listings.length}');
    
    return BlocListener<ConnectivityBloc, ConnectivityState>(
      listener: (context, connectivityState) {
        // Когда интернет восстановлен - перезагружаем объявления
        if (connectivityState is ConnectedState) {
          // ⏳ Добавляем задержку для стабилизации соединения
          Future.delayed(const Duration(milliseconds: 500), () {
            if (mounted) {
              _currentPage = 1;
              _loadAdverts(forceRefresh: true);
            }
          });
        }
      },
      child: BlocBuilder<ConnectivityBloc, ConnectivityState>(
        builder: (context, connectivityState) {
          // Показываем экран отсутствия интернета
          if (connectivityState is DisconnectedState) {
            return NoInternetScreen(
              onRetry: () {
                context.read<ConnectivityBloc>().add(
                  const CheckConnectivityEvent(),
                );
              },
            );
          }

          // Показываем обычный контент
          return Scaffold(
      extendBody: true,
      backgroundColor: primaryBackground,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            // ---------------- FIXED HEADER (не скроллится) ----------------
            Padding(
              padding: const EdgeInsets.only(right: 12, top: 0, bottom: 10),
              child: const Header(),
            ),
            _buildSearchField(context),
            const SizedBox(height: 10),

            _buildLocationAndFilters(),
            _buildAppliedFiltersChips(),
            // SizedBox(height: 10),

            // _buildCategoryChips(),

            // ---------------- ВСЁ НИЖЕ — СКРОЛЛИТСЯ ----------------
            Expanded(
              child: CustomScrollView(
                controller: _scrollController,
                slivers: [
                  // ---- СКРОЛЛ СТАРТУЕТ ЗДЕСЬ ----
                  SliverToBoxAdapter(child: SizedBox(height: 10)),

                  /*
                   * КАРТА НАД ВЫДАЧЕЙ (задача 105, 08.12.2026).
                   *
                   * Тот же блок, что на главной, и ведёт себя так же:
                   * стоит неподвижно, нажатие открывает большую карту.
                   * Отбор у них общий, поэтому на карте ровно те же
                   * объявления, что в списке под ней: то же слово и тот
                   * же раздел.
                   */
                  SliverToBoxAdapter(
                    child: MapPreviewCard(
                      query: widget.search,
                      categoryId: widget.categoryId,
                      catalogId: widget.catalogId,
                    ),
                  ),

                  SliverToBoxAdapter(child: _buildSectionHeader()),
                  SliverToBoxAdapter(child: SizedBox(height: 10)),

                  // ------------ CONTENT ------------
                  if (_isLoading)
                    SliverToBoxAdapter(
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (_errorMessage != null)
                    SliverToBoxAdapter(
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: 80.0,
                            horizontal: 20.0,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.inbox_outlined,
                                color: Colors.grey[500],
                                size: 60,
                              ),
                              const SizedBox(height: 16),
                              Text(
                                'Пока тут нет объявлений',
                                style: TextStyle(
                                  color: Colors.grey[400],
                                  fontSize: 16,
                                  fontWeight: FontWeight.w500,
                                ),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Попробуйте позже или измените критерии поиска',
                                style: TextStyle(
                                  color: Colors.grey[600],
                                  fontSize: 14,
                                ),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 24),
                              ElevatedButton.icon(
                                onPressed: _loadAdverts,
                                icon: const Icon(Icons.refresh),
                                label: const Text('Попробовать еще'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF8B5CF6),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 24,
                                    vertical: 12,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                  else if (_listings.isEmpty)
                    SliverToBoxAdapter(
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: 80.0,
                            horizontal: 20.0,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.search_outlined,
                                color: Colors.grey[500],
                                size: 60,
                              ),
                              const SizedBox(height: 16),
                              Text(
                                'Пока объявлений нет',
                                style: TextStyle(
                                  color: Colors.grey[400],
                                  fontSize: 16,
                                  fontWeight: FontWeight.w500,
                                ),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'В этой категории пока нет объявлений',
                                style: TextStyle(
                                  color: Colors.grey[600],
                                  fontSize: 14,
                                ),
                                textAlign: TextAlign.center,
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                  else if (_currentSearchQuery.isNotEmpty && _searchResults.isEmpty)
                    // Результатов поиска не найдено
                    SliverToBoxAdapter(
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: 80.0,
                            horizontal: 20.0,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.search_off,
                                size: 60,
                                color: Colors.grey[600],
                              ),
                              const SizedBox(height: 16),
                              Text(
                                'Поиск не дал результатов',
                                style: TextStyle(
                                  color: Colors.grey[400],
                                  fontSize: 16,
                                  fontWeight: FontWeight.w500,
                                ),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'По запросу "$_currentSearchQuery" не найдено объявлений',
                                style: TextStyle(
                                  color: Colors.grey[600],
                                  fontSize: 14,
                                ),
                                textAlign: TextAlign.center,
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                  else ...[
                    /*
                     * СКОЛЬКО ВСЕГО НАШЛОСЬ (14.12.2026).
                     *
                     * То же, что на главном экране. Анна: выдача вроде
                     * большая, но понять, всё ли показано, нельзя никак.
                     * Число приходит от сервера в каждом ответе, мы его
                     * просто не показывали.
                     *
                     * Здесь считаем только объявления: товары этот экран
                     * добирает отдельным запросом и ровно столько, сколько
                     * влезло, своего счёта у них тут нет.
                     */
                    if (_totalFound > 0)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.only(
                            left: 12,
                            right: 12,
                            bottom: 8,
                          ),
                          child: Text(
                            'Найдено $_totalFound ${_padezhObyavleniy(_totalFound)}',
                            style: TextStyle(
                              color: Colors.grey[400],
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ),
                    SliverPadding(
                      padding: const EdgeInsets.only(left: 12, right: 12, bottom: 7),
                      sliver: SliverGrid(
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 2,
                              mainAxisSpacing: 15,
                              crossAxisSpacing: 8,
                              childAspectRatio: 0.70,
                            ),
                        delegate: SliverChildBuilderDelegate(
                          (context, i) {
                            // Если есть активный поиск - показываем результаты поиска
                            final listToDisplay = _currentSearchQuery.isNotEmpty ? _searchResults : _listings;
                            final displayCount = listToDisplay.length > MAX_LISTINGS ? MAX_LISTINGS : listToDisplay.length;
                            
                            // Показываем карточки до лимита
                            if (i < displayCount) {
                              return ListingCard(
                                listing: listToDisplay[i],
                                countImpression: true,
                              );
                            }
                            
                            // Показываем надпись если достигнут лимит и есть ещё объявления
                            return const SizedBox.shrink();
                          },
                          childCount: _currentSearchQuery.isNotEmpty 
                              ? (_searchResults.length > MAX_LISTINGS ? MAX_LISTINGS : _searchResults.length)
                              : (_listings.length > MAX_LISTINGS ? MAX_LISTINGS : _listings.length),
                        ),
                      ),
                    ),
                  ],
                  // Сообщение если достигнут лимит объявлений
                  if (!_isLoading && !_currentSearchQuery.isEmpty && _listings.length >= MAX_LISTINGS)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.only( bottom: 45.0),
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12.0),
                            child: Text(
                              'Больше объявлений по точному запросу через фильтр',
                              textAlign: TextAlign.center,
                              softWrap: true,
                              style: TextStyle(
                                color: const Color(0xFF00A6FF),
                                fontSize: 14,
                                fontWeight: FontWeight.w400,
                                height: 1.4,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  
                  // Индикатор подгрузки
                  if (_isLoadingMore)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16.0),
                        child: Center(child: CircularProgressIndicator()),
                      ),
                    ),
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: bottomNavHeight + bottomNavPaddingBottom + 16,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: _buildBottomNavigation(),
    );
        },
      ),
    );
  }

  // ============================================================
  //                      WIDGETS
  // ============================================================

  Widget _buildSearchField(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          GestureDetector(
            onTap: () => Navigator.pop(context),
            child: const Icon(Icons.arrow_back_ios, color: textMuted),
          ),
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                color: const Color(0xFF1A2536),
                borderRadius: BorderRadius.circular(5),
              ),
              child: TextField(
                controller: _searchController,
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  border: InputBorder.none,
                  hintText: "Поиск",
                  hintStyle: const TextStyle(color: Colors.white54),
                  suffixIcon: _searchController.text.isNotEmpty
                      ? GestureDetector(
                          onTap: () {
                            _searchController.clear();
                            _performSearch('');
                          },
                          child: const Icon(Icons.close, color: Colors.white54, size: 20),
                        )
                      : null,
                ),
                onChanged: (query) {
                  setState(() {});
                  _performSearch(query);
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Выбрать место выдачи: город, посёлок или все регионы.
  ///
  /// Один и тот же диалог поиска, что и в фильтрах, только с пунктом «Все
  /// регионы» первой строкой. Выбор кладём в общий сервис, чтобы остальные
  /// экраны увидели то же место, и перезагружаем список: отбор делает сервер,
  /// а значит нужен новый запрос, а не фильтрация того, что уже пришло.
  Future<void> _pickPlace() async {
    final picked = await showDialog<PlaceSuggestion>(
      context: context,
      builder: (_) => PlaceSearchDialog(
        title: 'Место поиска',
        hint: 'Город или посёлок',
        promptText: 'Введите название города',
        allRegionsTitle: 'Все регионы',
        allRegionsSelected: _place.isAll,
        selectedId: _place.cityId ?? _place.regionId,
        selectedIsRegion: _place.cityId == null && _place.regionId != null,
        onSearch: (query) => PlacesService.cities(query),
      ),
    );

    if (picked == null || !mounted) return;

    final place = picked.isAll
        ? const PlaceFilter.all()
        : PlaceFilter(
            // У города-региона (Москва, Санкт-Петербург, Севастополь) в
            // справочнике нет записи города: его номер это номер региона.
            cityId: picked.isRegion ? null : picked.id,
            regionId: picked.isRegion ? picked.id : null,
            name: picked.name,
          );

    SelectedCityService().setPlace(place);

    setState(() {
      _place = place;
      _selectedCityName = place.title;
      _baseCityName = place.title;
      _listingsCache.clear();
      _cacheTimestamps.clear();
    });

    await _loadAdverts();
  }

  Widget _buildLocationAndFilters() {
    log.d('🏗️ _buildLocationAndFilters() BUILDING');
    log.d('   _selectedCityName: "$_selectedCityName"');
    log.d('   _currentSearchQuery: "$_currentSearchQuery"');
    
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          // Место нажимается (01.10.2026). Стрелка здесь была нарисована с
          // самого начала, но обработчика у неё не было: человек видел
          // подсказку «можно сменить» и ничего не мог сделать.
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _pickPlace,
            child: Row(
              children: [
                SvgPicture.asset(
                  'assets/home_page/marker-pin.svg',
                  color: textMuted,
                  width: 18,
                  height: 18,
                ),
                const SizedBox(width: 6),
                Text(
                  _selectedCityName,
                  style: TextStyle(color: textMuted, fontSize: 16),
                ),
                Icon(Icons.keyboard_arrow_down, color: textMuted),
              ],
            ),
          ),
          const Spacer(),
          GestureDetector(
            onTap: () {
              // Проверяем авторизацию перед открытием фильтров
              final token = TokenService.currentToken;
              if (token == null || token.isEmpty) {
                SnackBarHelper.showAuthRequired(
                  context,
                  'Войдите в свой профиль или создайте новый, чтобы продолжить',
                );
                return;
              }
              
              log.d('\n🟣 ════════════════════════════════════════');
              log.d('🟣 FILTERS BUTTON TAPPED on listings_screen');
              log.d('🟣 Opening IntermediateFiltersScreen');
              log.d('🟣 ════════════════════════════════════════\n');

              // Открыть IntermediateFiltersScreen
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => IntermediateFiltersScreen(
                    displayTitle: widget.categoryName ?? 'Недвижимость',
                    catalogId: widget.catalogId,
                    categoryId: widget.categoryId, // 🎯 Передаём categoryId напрямую
                    catalogName: widget.catalogName, // 🎯 Передаём название каталога
                  ),
                ),
              );
            },
            child: Row(
              children: [
                SvgPicture.asset(
                  'assets/home_page/settings.svg',
                  color: Colors.white,
                  width: 18,
                  height: 18,
                ),
                const SizedBox(width: 6),
                Text(
                  "Фильтры",
                  style: TextStyle(color: Colors.white, fontSize: 16),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Виджет для отображения применённых фильтров как чипы
  Widget _buildAppliedFiltersChips() {
    // Если нет применённых фильтров (кроме города и сортировки), не показываем ничего
    final hasValueSelectedFilters = _appliedFilters.containsKey('value_selected') &&
        (_appliedFilters['value_selected'] as Map).isNotEmpty;
    
    final hasValuesFilters = _appliedFilters.containsKey('values') &&
        (_appliedFilters['values'] as Map).isNotEmpty;
    
    if (!hasValueSelectedFilters && !hasValuesFilters) {
      return SizedBox.shrink();
    }

    final filterChips = <Widget>[];
    
    // Отображаем value_selected фильтры (дискретные значения)
    final valueSelectedMap = _appliedFilters['value_selected'] as Map<String, dynamic>?;
    if (valueSelectedMap != null) {
      valueSelectedMap.forEach((attributeId, values) {
        // Нормализуем значения в список
        List<String> valueIdList;
        if (values is List) {
          valueIdList = List<String>.from(values.cast<String>());
        } else if (values is Set) {
          valueIdList = List<String>.from((values as Set).cast<String>());
        } else {
          valueIdList = [values.toString()];
        }
        
        for (final valueId in valueIdList) {
          final attributeName = _getAttributeName(attributeId);
          final valueName = _getAttributeValueText(attributeId, valueId.toString());
          
          filterChips.add(_buildFilterChip(
            '$attributeName: $valueName',
            () {
              setState(() {
                // Удаляем конкретное значение из списка
                final updatedValues = List<String>.from(valueIdList);
                updatedValues.remove(valueId);
                
                if (updatedValues.isEmpty) {
                  // Если это был последний фильтр этого атрибута, удаляем весь ключ
                  (_appliedFilters['value_selected'] as Map).remove(attributeId);
                  
                  // Если value_selected пуста, удаляем её
                  if ((_appliedFilters['value_selected'] as Map).isEmpty) {
                    _appliedFilters.remove('value_selected');
                  }
                } else {
                  // Иначе обновляем список значений
                  (_appliedFilters['value_selected'] as Map)[attributeId] = updatedValues;
                }
                
                // Очищаем кеш и перезагружаем список
                _currentPage = 1;
                _listings.clear();
                _cacheTimestamps.clear();
                _listingsCache.clear();
                log.d('🗑️  Filter removed: $attributeName = $valueName');
              });
              _loadAdverts(forceRefresh: true);
            },
          ));
        }
      });
    }
    
    // Отображаем values фильтры (диапазоны)
    final valuesMap = _appliedFilters['values'] as Map<String, dynamic>?;
    if (valuesMap != null) {
      valuesMap.forEach((attributeId, filterValue) {
        if (filterValue is Map && (filterValue.containsKey('min') || filterValue.containsKey('max'))) {
          final min = filterValue['min'];
          final max = filterValue['max'];
          final attributeName = _getAttributeName(attributeId);
          
          String displayText = attributeName;
          if (min != null && max != null) {
            displayText = '$attributeName: $min–$max';
          } else if (min != null) {
            displayText = '$attributeName: от $min';
          } else if (max != null) {
            displayText = '$attributeName: до $max';
          }
          
          filterChips.add(_buildFilterChip(
            displayText,
            () {
              setState(() {
                // Удаляем фильтр диапазона
                (_appliedFilters['values'] as Map).remove(attributeId);
                
                // Если values пуста, удаляем её
                if ((_appliedFilters['values'] as Map).isEmpty) {
                  _appliedFilters.remove('values');
                }
                
                // Очищаем кеш и перезагружаем список
                _currentPage = 1;
                _listings.clear();
                _cacheTimestamps.clear();
                _listingsCache.clear();
                log.d('🗑️  Range filter removed: $displayText');
              });
              _loadAdverts(forceRefresh: true);
            },
          ));
        }
      });
    }

    if (filterChips.isEmpty) {
      return SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            ...filterChips,
            const SizedBox(width: 8), // Padding в конце
          ],
        ),
      ),
    );
  }

  /// Вспомогательный метод для создания чипа фильтра
  Widget _buildFilterChip(String text, VoidCallback onDelete) {
    return Padding(
      padding: const EdgeInsets.only(right: 8, bottom: 8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: Colors.white, width: 1),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              text,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: onDelete,
              child: Icon(
                Icons.close,
                color: Colors.white,
                size: 14,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Widget _buildCategoryChips() {
  //   final chipStyle = BoxDecoration(
  //     color: primaryBackground,
  //     borderRadius: BorderRadius.circular(11),
  //     border: Border.all(color: Colors.white),
  //   );

  //   Widget chip(String label, {IconData? icon}) {
  //     return Container(
  //       padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
  //       decoration: chipStyle,
  //       child: Row(
  //         children: [
  //           Text(label, style: const TextStyle(color: Colors.white)),
  //           if (icon != null) ...[
  //             const SizedBox(width: 6),
  //             Icon(icon, color: Colors.white, size: 18),
  //           ],
  //         ],
  //       ),
  //     );
  //   }

  //   return SizedBox(
  //     height: 40,
  //     child: ListView(
  //       padding: const EdgeInsets.symmetric(horizontal: 12),
  //       scrollDirection: Axis.horizontal,
  //       children: [
  //         chip("Квартиры", icon: Icons.close),
  //         const SizedBox(width: 10),
  //         chip("Новостройка", icon: Icons.keyboard_arrow_down_sharp),
  //         const SizedBox(width: 10),
  //         chip("Количество комнат", icon: Icons.apps),
  //       ],
  //     ),
  //   );
  // }

  Widget _buildSectionHeader() {
    // Форматируем заголовок из категории, удаляя переносы строк и очищая текст
    // Пришли с карты по слову, и раздел не выбран: заголовком ставим само
    // слово, иначе над выдачей по запросу «дом» стояло бы «Объявления».
    final poisk = widget.search?.trim() ?? '';

    final displayTitle = widget.categoryName?.replaceAll('\n', ' ').trim() ??
        (poisk.isEmpty ? 'Объявления' : poisk);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              displayTitle,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          // 🔄 Кнопка refresh для очистки кеша
          // IconButton(
          //   icon: const Icon(Icons.refresh, color: Colors.white),
          //   onPressed: () => _loadAdverts(forceRefresh: true),
          //   tooltip: 'Обновить',
          // ),
          _buildFilterDropdown(
            label: _selectedSortOptions.isEmpty
                ? 'Сначала'
                : _selectedSortOptions.join(', '),
            onTap: () {
              showDialog(
                context: context,
                builder: (_) => SelectionDialog(
                  title: 'Сортировать товар',
                  options: const [
                    'Сначала новые',
                    'Сначала старые',
                    'Сначала дорогие',
                    'Сначала дешевые',
                  ],
                  selectedOptions: _selectedSortOptions,
                  onSelectionChanged: (selected) {
                    setState(() {
                      _selectedSortOptions = selected;
                      _sortListings(selected);
                    });
                  },
                  allowMultipleSelection: true,
                  showSearchField: false,
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildBottomNavigation() {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, bottomNavPaddingBottom),
        child: Container(
          height: bottomNavHeight,
          decoration: BoxDecoration(
            color: bottomNavBackground,
            borderRadius: BorderRadius.circular(37.5),
          ),
          // Весь ряд слушает признак магазина: с появлением седьмого
          // значка отступы у всех пунктов должны пересчитаться разом,
          // иначе ряд не поместится по ширине.
          child: ValueListenableBuilder<bool>(
            valueListenable: StoreMenuService.hasStore,
            builder: (context, showStore, _) => Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
              _buildNavItem(homeIconAsset, 0, _selectedIndex),
              _buildNavItem(gridIconAsset, 1, _selectedIndex),
              _buildCenterAdd(2, _selectedIndex),
              // Корзина скрыта до появления раздела покупок (как в
              // общем нижнем меню). Индексы не меняем.
              // _buildNavItem(shoppingCartAsset, 3, _selectedIndex),
              _buildNavItem(messageIconAssetLocal, 4, _selectedIndex),
              // 🏪 Свой магазин: пункт появляется у продавца, у
              // которого на витрине уже что-то есть (17.09.2026).
              // У этого экрана своя копия панели, поэтому пункт
              // повторён и здесь.
              if (showStore) _buildNavItem(storeIconAsset, 6, _selectedIndex),
              _buildNavItem(userIconAsset, 5, _selectedIndex),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNavItem(String iconPath, int index, int current) {
    final isSelected = index == current;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(50),
        onTap: () {
          final wasNavigated = _navigateToScreen(index);
          if (wasNavigated) {
            setState(() => _selectedIndex = index);
          }
        },
        child: Padding(
          // Отступы сжимаются, когда в ряду появляется седьмой
          // значок: иначе панель не помещается по ширине.
          padding: EdgeInsets.symmetric(
            horizontal: navItemGap(
              context,
              showStore: StoreMenuService.hasStore.value,
            ),
            vertical: 13.5,
          ),
          child: Image.asset(
            iconPath,
            width: 28,
            height: 28,
            color: isSelected ? activeIconColor : inactiveIconColor,
          ),
        ),
      ),
    );
  }

  Widget _buildCenterAdd(int index, int current) {
    final isSelected = index == current;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(50),
        onTap: () {
          final wasNavigated = _navigateToScreen(index);
          if (wasNavigated) {
            setState(() => _selectedIndex = index);
          }
        },
        child: Padding(
          // Отступы сжимаются, когда в ряду появляется седьмой
          // значок: иначе панель не помещается по ширине.
          padding: EdgeInsets.symmetric(
            horizontal: navItemGap(
              context,
              showStore: StoreMenuService.hasStore.value,
            ),
            vertical: 13.5,
          ),
          child: Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            child: Image.asset(
              plusIconAsset,
              width: 28,
              height: 28,
              color: isSelected ? activeIconColor : inactiveIconColor,
            ),
          ),
        ),
      ),
    );
  }

  /// Переходит на экран с индексом [index].
  /// Возвращает [true] если навигация была успешна, [false] если авторизация отклонена.
  bool _navigateToScreen(int index) {
    // Индексы 2, 3, 4, 5 требуют авторизацию
    final authRequiredIndices = {2, 3, 4, 5, 6};
    
    if (authRequiredIndices.contains(index)) {
      final token = TokenService.currentToken;
      if (token == null || token.isEmpty) {
        // ❌ Неавторизованный пользователь не может перейти на эти экраны
        SnackBarHelper.showAuthRequired(
          context,
          'Войдите в свой профиль или создайте новый, чтобы продолжить',
        );
        return false; // Навигация отклонена
      }
    }

    final String routeName;
    switch (index) {
      case 0:
        routeName = HomePage.routeName;
        Navigator.of(context).pushReplacementNamed(routeName);
        break;
      case 1:
        routeName = FullCategoryScreen.routeName;
        Navigator.of(context).pushReplacementNamed(routeName);
        break;
      case 2:
        routeName = CategorySelectionScreen.routeName;
        Navigator.of(context).pushNamed(routeName);
        break;
      case 3:
        // Гостю — корзина, вошедшему — покупки (17.09.2026). У этого экрана
        // своя копия нижней панели, поэтому правило повторено и здесь.
        final token = TokenService.currentToken;

        if (token == null || token.isEmpty) {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => const CartScreen(selectAllOnOpen: true),
            ),
          );

          break;
        }

        routeName = MyPurchasesScreen.routeName;
        Navigator.of(context).pushReplacementNamed(routeName);
        break;
      case 4:
        routeName = MessagesPage.routeName;
        Navigator.of(context).pushReplacementNamed(routeName);
        break;
      case 5:
        routeName = ProfileDashboard.routeName;
        Navigator.of(context).pushReplacementNamed(routeName);
        break;
      case 6:
        // Свой магазин. Экрану нужны имя, аватарка и id продавца, поэтому
        // открывается своим маршрутом, а не по имени.
        openMyStore(context);

        return true;
      default:
        return false;
    }
    
    return true; // Навигация успешна
  }

  Widget _buildFilterDropdown({required String label, VoidCallback? onTap}) {
    return GestureDetector(
      onTap: onTap,
      child: const Icon(Icons.import_export, color: Colors.white, size: 25),
    );
  }

  /// ═══════════════════════════════════════════════════════════════════════════
  /// МОЩНАЯ СИСТЕМА КЛИЕНТСКОЙ ФИЛЬТРАЦИИ
  /// Универсальный метод для всех типов фильтров
  /// ═══════════════════════════════════════════════════════════════════════════

  /// Применяет ВСЕ типы фильтров на клиенте одновременно
  /// Поддерживает: города, value_selected, values (диапазоны), булевы, текстовые
  List<Listing> _applyClientSideFiltering(
    List<Listing> listings,
    Map<String, dynamic> filters,
  ) {
    if (filters.isEmpty || listings.isEmpty) {
      return listings;
    }

    // DEBUG: Проверяем наличие ID 3 в начале
    final has3AtStart = listings.any((l) => l.id == 3);

    log.d(
      '\n🟢 ═══════════════════════════════════════════════════════════════',
    );
    log.d('🟢 CLIENT-SIDE FILTERING STARTED');
    log.d('🟢 Initial listings: ${listings.length}');
    
    // DEBUG: Проверяем наличие ID 3
    if (has3AtStart) {
      final listing3 = listings.firstWhere((l) => l.id == 3);
      log.d('🔍 ID=3 присутствует на входе');
      log.d('   - location: ${listing3.location}');
      log.d('   - city: ${listing3.city}');
      log.d('   - characteristics: ${listing3.characteristics.keys.toList()}');
    }
    
    log.d('🟢 Filters to apply: ${filters.keys.toList()}');
    log.d(
      '🟢 ═══════════════════════════════════════════════════════════════\n',
    );

    var result = listings;

    // 🔴 ВАЖНО: Если есть value_selected API фильтры, сервер УЖЕ отфильтровал результаты!
    // Клиентская перефильтрация вернет 0, потому что объявления не содержат характеристики.
    // Пропускаем клиентскую фильтрацию при наличии API фильтров.
    final hasApiFilters = filters.containsKey('value_selected') &&
        filters['value_selected'] is Map &&
        (filters['value_selected'] as Map).isNotEmpty;

    if (hasApiFilters) {
      log.d('⏭️  SKIPPING CLIENT-SIDE FILTERING - API ALREADY FILTERED');
      log.d('   API фильтры уже применены на сервере, используем результаты как есть\n');
    } else {
      // 1️⃣ ФИЛЬТРАЦИЯ ПО ГОРОДУ: УЖЕ СДЕЛАНА ПЕРЕД этим методом!
      // Город фильтруется в _loadAdverts() на клиенте перед вызовом этого метода
      // поэтому здесь нам не нужно его обрабатывать

      // 2️⃣ ФИЛЬТРАЦИЯ ПО value_selected АТРИБУТАМ (Ландшафт, Инфраструктура и т.д.)
      if (filters.containsKey('value_selected') &&
          filters['value_selected'] is Map) {
        final valueSelectedMap = (filters['value_selected'] as Map)
            .cast<String, dynamic>();
        log.d('🔍 VALUE_SELECTED FILTERS:');
        log.d('   Full Map: $valueSelectedMap');
        valueSelectedMap.forEach((k, v) {
          log.d('   ├─ Key=$k, Value=$v (type=${v.runtimeType})');
          if (v is Map) {
            log.d('   │  └─ Map keys: ${v.keys.toList()}');
            v.forEach((mk, mv) {
              log.d('   │     ├─ $mk: $mv');
            });
          } else if (v is List) {
            log.d('   │  └─ List length: ${v.length}');
            v.forEach((item) {
              log.d('   │     ├─ $item (type=${item.runtimeType})');
            });
          }
        });
        result = _filterByValueSelected(result, valueSelectedMap);
      }
    }

    // 3️⃣ ФИЛЬТРАЦИЯ ПО values АТРИБУТАМ (диапазоны, цена, площадь и т.д.)
    // Только если НЕТ API фильтров
    if (!hasApiFilters &&
        filters.containsKey('values') &&
        filters['values'] is Map) {
      result = _filterByValues(
        result,
        (filters['values'] as Map).cast<String, dynamic>(),
      );
    }

    // 4️⃣ ФИЛЬТРАЦИЯ ПО БУЛЕВЫМ АТРИБУТАМ (Ипотека, Возможен торг и т.д.)
    // Только если НЕТ API фильтров
    if (!hasApiFilters &&
        filters.containsKey('boolean') &&
        filters['boolean'] is Map) {
      result = _filterByBoolean(
        result,
        (filters['boolean'] as Map).cast<String, dynamic>(),
      );
    }

    log.d(
      '\n🟢 ═══════════════════════════════════════════════════════════════',
    );
    log.d('🟢 CLIENT-SIDE FILTERING COMPLETED');
    log.d('🟢 Final listings: ${result.length}');
    
    // DEBUG: Проверяем где закончилось ID 3
    if (has3AtStart) {
      final still3 = result.any((l) => l.id == 3);
      if (still3) {
        log.d('✅ ID=3 ОСТАЛАСЬ после всех фильтров');
      } else {
        log.d('❌ ID=3 БЫ ИСКЛЮЧЕНА на этапе клиентской фильтрации!');
      }
    }
    
    log.d(
      '🟢 ═══════════════════════════════════════════════════════════════\n',
    );

    return result;
  }

  /// Фильтрует объявления по value_selected атрибутам (ID < 1000)
  /// Примеры: Ландшафт, Инфраструктура, тип Дома и т.д.
  List<Listing> _filterByValueSelected(
    List<Listing> listings,
    Map<String, dynamic> valueSelectedFilters,
  ) {
    if (valueSelectedFilters.isEmpty) {
      return listings;
    }

    log.d('🟢 FILTER BY value_selected ATTRIBUTES');
    log.d('   Filters: $valueSelectedFilters');

    // DEBUG: логируем структуру фильтров
    valueSelectedFilters.forEach((key, value) {
      log.d('   Filter key=$key, value=$value (type=${value.runtimeType})');
      if (value is List) {
        log.d('      List items: $value');
      } else if (value is Set) {
        log.d('      Set items: $value');
      }
    });

    log.d('   BEFORE: ${listings.length} listings');

    // ДЕБАГ: показываем характеристики для первых 5 объявлений
    log.d('\n📊 ХАРАКТЕРИСТИКИ ПЕРВЫХ 5 ОБЪЯВЛЕНИЙ:');
    for (int i = 0; i < listings.length && i < 5; i++) {
      final listing = listings[i];
      log.d('\n   📌 Объявление ID=${listing.id}:');
      if (listing.characteristics.isEmpty) {
        log.d('      ⚠️ БЕЗ ХАРАКТЕРИСТИК!');
      } else {
        log.d('      Всего своиств: ${listing.characteristics.length}');
        listing.characteristics.forEach((attrId, value) {
          log.d('      ├─ Атрибут $attrId: $value');
        });
      }
    }
    log.d('\n🟢 НАЧАЛО ФИЛЬТРАЦИИ:\n');

    final filtered = listings.where((listing) {
      // Каждый фильтр должен совпадать - логика AND между фильтрами
      for (final filterEntry in valueSelectedFilters.entries) {
        final attrIdStr = filterEntry.key;
        final selectedValueIds = filterEntry.value;

        // Получаем значение из characteristics
        final characteristic = listing.characteristics[attrIdStr];

        // DEBUG для этого конкретного объявления
        if (listing.id == 3 || listing.id == 104 || listing.id == 103) {
          log.d('   🔍🔍 ID=${listing.id}, атрибут $attrIdStr:');
          log.d('      От фильтра ожидаем: $selectedValueIds (type=${selectedValueIds.runtimeType})');
          log.d('      В объявлении: $characteristic (type=${characteristic?.runtimeType})');
        }

        // 🔴 ВАЖНО: Если нет характеристики - ИСКЛЮЧАЕМ объявление
        // (не пропускаем фильтр, а полностью исключаем объявление)
        if (characteristic == null) {
          if (listing.id == 3 || listing.id == 104 || listing.id == 103) {
            log.d('      ❌ БЕЗ ХАРАКТЕРИСТИКИ - ИСКЛЮЧЕНО\n');
          }
          return false; // Объявление НЕ прходит фильтр
        }

        // Извлекаем названия из characteristic для сравнения
        // Если characteristic это Map с 'value', то это название опции (например, "Река")
        final characteristicNames = _extractCharacteristicNames(characteristic);
        final characteristicSet = _normalizeToSet(characteristicNames);

        // Также получаем ВСЕ возможные значения (для сравнения по ID, если нужно)
        final allValues = _getAllCharacteristicValuesAsSet(characteristic);

        // Нормализуем selectedValueIds в Set<String> (значения из фильтра могут быть ID или названия)
        final selectedIds = _normalizeToSet(selectedValueIds);

        if (listing.id == 3 || listing.id == 104 || listing.id == 103) {
          log.d('      Основное значение: $characteristicSet');
          log.d('      Все значения: $allValues');
          log.d('      Ожидаемые значения (нормализованные): $selectedIds');
        }

        // ✅ ВАЖНО: Проверяем совпадение по ID/значениям
        // selectedIds содержит ID значений из фильтра (например, "154")
        // characteristicSet содержит значение из объявления (может быть ID "154" или текст)
        // allValues содержит ВСЕ значения из Map характеристики
        
        // Определяем, есть ли хотя бы одно совпадение
        bool hasMatch = false;
        
        // Проверяем основное значение
        if (characteristicSet.isNotEmpty) {
          hasMatch = characteristicSet.any((name) => selectedIds.contains(name));
        }
        
        // Если совпадение не найдено, проверяем все значения
        if (!hasMatch) {
          hasMatch = allValues.any((val) => selectedIds.contains(val));
        }

        if (listing.id == 3 || listing.id == 104 || listing.id == 103) {
          log.d('      Результат: ${hasMatch ? '✅ СОВПАДАЕТ' : '❌ НЕ СОВПАДАЕТ'}\n');
        }

        if (!hasMatch) {
          if (listing.id == 3 || listing.id == 104 || listing.id == 103) {
            log.d('   ⛔ ОБЪЯВЛЕНИЕ ИСКЛЮЧЕНО: не совпадает фильтр атрибута $attrIdStr\n');
          }
          return false;
        }
      }

      if (listing.id == 3 || listing.id == 104 || listing.id == 103) {
        log.d('   ✅ ОБЪЯВЛЕНИЕ ПРОШЛО ВСЕ ФИЛЬТРЫ value_selected\n');
      }
      return true;
    }).toList();

    log.d('   AFTER: ${filtered.length} listings\n');
    return filtered;
  }

  /// Извлекает названия/значения из характеристики для сравнения в фильтре
  /// Приводит все к единому формату (названиям опций вроде "Река", "Клубные дома" и т.д.)
  dynamic _extractCharacteristicNames(dynamic characteristic) {
    if (characteristic == null) return null;

    if (characteristic is Map) {
      // 🔑 ПРИОРИТЕТ 1: Если есть поле 'value' - это может быть ID значения (число)
      // Это первый выбор, так как это то, что хранится в атрибутах объявления
      if (characteristic.containsKey('value') &&
          characteristic['value'] != null) {
        // Возвращаем как строку для сравнения (API отправляет ID как строки)
        final value = characteristic['value'];
        log.d('      NAMES: extracted "value" field: $value (type=${value.runtimeType})');
        return value is int ? value.toString() : value.toString();
      }

      // 🔑 ПРИОРИТЕТ 2: Если есть поле 'title' - используем название
      if (characteristic.containsKey('title') &&
          characteristic['title'] != null) {
        log.d(
          '      NAMES: extracted "title" field: ${characteristic['title']}',
        );
        return characteristic['title'].toString();
      }

      // 🔑 ПРИОРИТЕТ 3: Если есть 'value_id' - это ID значения
      if (characteristic.containsKey('value_id') &&
          characteristic['value_id'] != null) {
        log.d(
          '      NAMES: extracted "value_id" field: ${characteristic['value_id']}',
        );
        return characteristic['value_id'].toString();
      }

      return characteristic;
    }

    // Для простых значений - возвращаем как строку
    return characteristic.toString();
  }

  /// Получает ВСЕ возможные значения из характеристики для сравнения
  /// Включает названия (value), ID (value_id, id) и т.д. для гибкого сравнения
  Set<String> _getAllCharacteristicValuesAsSet(dynamic characteristic) {
    final values = <String>{};

    if (characteristic == null) return values;

    if (characteristic is Map) {
      // Добавляем все значения из Map в виде строк
      characteristic.forEach((k, v) {
        if (v != null && v.toString().isNotEmpty) {
          values.add(v.toString()); // Строка ("Река", "154" и т.д.)
        }
      });
      log.d('      VALUES: all from Map: $values');
    } else {
      // Если это не Map, добавляем само значение
      final valueStr = characteristic.toString();
      if (valueStr.isNotEmpty) {
        values.add(valueStr);
      }
      log.d('      VALUES: single value: $values');
    }

    return values;
  }

  /// Фильтрует объявления по values атрибутам (ID >= 1000)
  /// Примеры: Цена, Площадь, Этаж и т.д. (диапазоны)
  List<Listing> _filterByValues(
    List<Listing> listings,
    Map<String, dynamic> valuesFilters,
  ) {
    if (valuesFilters.isEmpty) {
      return listings;
    }

    log.d('\n🟢 ═══════════════════════════════════════════════════════════');
    log.d('🟢 FILTER BY values ATTRIBUTES (Range filters)');
    log.d('🟢 Filter count: ${valuesFilters.length}');
    
    // 📊 Логируем ПОЛНУЮ структуру валидата фильтров
    log.d('\n🔬 FILTER STRUCTURE DEBUG:');
    valuesFilters.forEach((key, value) {
      log.d('   ├─ Key="$key" (type=${key.runtimeType}):');
      if (value is Map) {
        log.d('   │  └─ Map (${value.length} items):');
        value.forEach((k, v) {
          log.d('   │     ├─ $k: $v (${v.runtimeType})');
        });
      } else if (value is List) {
        log.d('   │  └─ List (${value.length} items)');
      } else {
        log.d('   │  └─ ${value.runtimeType}: $value');
      }
    });
    log.d('═══════════════════════════════════════════════════════════');
    
    log.d('🟢 Listings BEFORE: ${listings.length}');
    log.d('🟢 ═══════════════════════════════════════════════════════════');

    final filtered = listings.where((listing) {
      // DEBUG: Логируем информацию о каждом объявлении
      final listingAttrs = listing.characteristics;
      
      // Каждый фильтр должен совпадать - логика AND между фильтрами
      for (final filterEntry in valuesFilters.entries) {
        final attrIdStr = filterEntry.key;
        final filterValue = filterEntry.value;

        log.d('\n   🔍 Checking filter: attr=$attrIdStr');
        log.d('      Filter value: $filterValue (type: ${filterValue.runtimeType})');
        log.d('      Listing characteristics keys: ${listingAttrs.keys.toList()}');
        
        // Получаем значение из characteristics
        final characteristic = listingAttrs[attrIdStr];
        log.d('      Characteristic for attr=$attrIdStr: $characteristic');

        // 🟢 ИЗМЕНЕННАЯ ЛОГИКА: Если нет характеристики - ПРОПУСКАЕМ этот фильтр (не исключаем объявление)
        // Это позволит показать объявления, даже если некоторые не имеют этого атрибута
        if (characteristic == null) {
          log.d('      ⚠️  NO CHARACTERISTIC for attr=$attrIdStr - SKIPPING THIS FILTER');
          continue;  // ← Важное изменение: continue вместо return false
        }

        // Если это Map с min/max (диапазон)
        if (filterValue is Map &&
            (filterValue.containsKey('min') ||
                filterValue.containsKey('max'))) {
          final minFilter = filterValue['min'];
          final maxFilter = filterValue['max'];

          final minNum = _parseNumber(minFilter);
          final maxNum = _parseNumber(maxFilter);

          log.d('      Range filter: min=$minNum, max=$maxNum');

          // Если оба пусты, пропускаем фильтр
          if (minNum == null && maxNum == null) {
            log.d('      ⚠️  Both min and max are empty - SKIPPING');
            continue;
          }

          // Извлекаем значение из characteristic
          dynamic advertVal = characteristic;
          if (characteristic is Map) {
            // Может быть {value: 100, max_value: 200} (диапазон) или {value: 150} (одно значение)
            if (characteristic.containsKey('value')) {
              advertVal = characteristic['value'];
              log.d('      Characteristic is Map with value field: $advertVal');
              
              if (characteristic.containsKey('max_value')) {
                // Это диапазон (например, этажи 1-3)
                final advertMin = _parseNumber(characteristic['value']);
                final advertMax = _parseNumber(characteristic['max_value']);

                log.d('      Range characteristic: $advertMin-$advertMax');

                if (advertMin != null && advertMax != null) {
                  // 🟢 УЛУЧШЕННАЯ ЛОГИКА: Проверяем пересечение диапазонов
                  // Объявление подходит если его диапазон пересекается с фильтром
                  bool intersects = true;
                  if (minNum != null) intersects = intersects && (advertMax >= minNum);
                  if (maxNum != null) intersects = intersects && (advertMin <= maxNum);

                  if (!intersects) {
                    log.d('      ❌ Range $advertMin-$advertMax does NOT intersect with $minNum-$maxNum');
                    return false;  // Исключаем это объявление
                  } else {
                    log.d('      ✅ Range $advertMin-$advertMax INTERSECTS with $minNum-$maxNum');
                    continue;  // Это объявление прошло проверку, проверим следующий фильтр
                  }
                }
              }
            } else if (characteristic.containsKey('id') && characteristic.containsKey('title')) {
              // Это может быть объект атрибута, извлекаем значение по-другому
              log.d('      Characteristic is attribute object');
              continue;  // Пропускаем, т.к. не можем извлечь числовое значение
            }
          }

          // Если это простое число или строка с числом - проверяем диапазон
          final advertNum = _parseNumber(advertVal);
          log.d('      Parsed numeric value: $advertNum');
          
          if (advertNum != null) {
            bool ok = true;
            if (minNum != null) ok = ok && (advertNum >= minNum);
            if (maxNum != null) ok = ok && (advertNum <= maxNum);

            if (!ok) {
              log.d('      ❌ Value $advertNum NOT in range $minNum-$maxNum');
              return false;  // Исключаем это объявление
            } else {
              log.d('      ✅ Value $advertNum IS in range $minNum-$maxNum');
              continue;  // Объявление прошло проверку
            }
          } else {
            log.d('      ⚠️  Could not parse numeric value from: $advertVal');
            continue;  // Не можем проверить, пропускаем этот фильтр
          }
        } else if (filterValue is List) {
          // Если это список значений
          log.d('      Filter is a list: $filterValue');
          continue;
        } else {
          // Другие типы значений
          log.d('      Filter type not recognized: ${filterValue.runtimeType}');
          continue;
        }
      }

      log.d('\n   ✅ Listing ID=${listing.id} PASSED all range filters');
      return true;
    }).toList();

    log.d('\n🟢 Listings AFTER: ${filtered.length}');
    log.d('🟢 ═══════════════════════════════════════════════════════════\n');
    return filtered;
  }

  /// Фильтрует объявления по булевым атрибутам (true/false)
  List<Listing> _filterByBoolean(
    List<Listing> listings,
    Map<String, dynamic> booleanFilters,
  ) {
    if (booleanFilters.isEmpty) {
      return listings;
    }

    log.d('🟢 FILTER BY BOOLEAN ATTRIBUTES');
    log.d('   Filters: $booleanFilters');
    log.d('   BEFORE: ${listings.length} listings');

    final filtered = listings.where((listing) {
      // Каждый фульгер должен совпадать - логика AND между фильтрами
      for (final filterEntry in booleanFilters.entries) {
        final attrIdStr = filterEntry.key;
        final expectedValue = filterEntry.value;

        // Получаем значение из characteristics
        final characteristic = listing.characteristics[attrIdStr];

        if (characteristic == null) {
          continue;
        }

        // Извлекаем булево значение
        bool advertBool = false;
        if (characteristic is bool) {
          advertBool = characteristic;
        } else if (characteristic is Map &&
            characteristic.containsKey('value')) {
          advertBool = characteristic['value'] == true;
        }

        // Проверяем совпадение
        bool matches = false;
        if (expectedValue == true) {
          matches = advertBool;
        } else if (expectedValue == false) {
          matches = !advertBool;
        }

        if (!matches) {
          log.d(
            '      ❌ ID=${listing.id}, attr=$attrIdStr: $advertBool != $expectedValue',
          );
          return false;
        }

        log.d(
          '      ✅ ID=${listing.id}, attr=$attrIdStr: $advertBool == $expectedValue',
        );
      }

      return true;
    }).toList();

    log.d('   AFTER: ${filtered.length} listings\n');
    return filtered;
  }

  /// Нормализует значение в Set<String> для сравнения
  /// Приводит всё (ID, названия, числа) к строковому формату
  Set<String> _normalizeToSet(dynamic value) {
    if (value == null) {
      log.d('      NORMALIZE: NULL input -> {}');
      return {};
    }

    // Если это Set - конвертируем все элементы в String
    if (value is Set) {
      final result = value
          .map((e) {
            if (e == null) return '';
            return e.toString();
          })
          .where((s) => s.isNotEmpty)
          .toSet();
      log.d('      NORMALIZE: Set (${value.length} items) -> $result');
      return result;
    }

    // Если это List - конвертируем все элементы в String
    if (value is List) {
      final result = value
          .map((e) {
            if (e == null) return '';
            return e.toString();
          })
          .where((s) => s.isNotEmpty)
          .toSet();
      log.d('      NORMALIZE: List with ${value.length} items -> $result');
      return result;
    }

    // Если это Map - обрабатываем специально
    if (value is Map) {
      log.d('      NORMALIZE: Map with keys=${value.keys.toSet()}');
      // Если это Map {value: X} - извлекаем X и рекурсим
      if (value.containsKey('value') && value['value'] != null) {
        log.d('      NORMALIZE: Found "value" key, recursing...');
        return _normalizeToSet(value['value']);
      }
      // Если это Map с числовыми или строковыми значениями
      final result = value.values
          .map((v) {
            if (v == null) return '';
            return v.toString();
          })
          .where((s) => s.isNotEmpty)
          .toSet();
      if (result.isNotEmpty) {
        log.d('      NORMALIZE: Map values -> $result');
        return result;
      }
      return {};
    }

    // Для всего остального - преобразуем в String
    final result = {value.toString()};
    log.d('      NORMALIZE: ${value.runtimeType} -> $result');
    return result;
  }

  /// Парсит число из различных форматов (string, int, double, null)
  num? _parseNumber(dynamic value) {
    if (value == null || value == '') return null;
    if (value is num) return value;
    if (value is String) return num.tryParse(value);
    return null;
  }
}
