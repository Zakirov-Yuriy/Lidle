import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:lidle/services/api/products_cabinet_api.dart';
import 'package:lidle/pages/products/product_details_screen.dart';
import 'package:lidle/pages/products/pravka_tovara_screen.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lidle/pages/profile_dashboard/my_listings/new_listing_notifier.dart';
import 'package:lidle/pages/add_listing/feed_payment_screen.dart';
import 'package:shimmer/shimmer.dart';
import 'package:lidle/constants.dart';
import 'package:lidle/blocs/connectivity/connectivity_bloc.dart';
import 'package:lidle/blocs/connectivity/connectivity_state.dart';
import 'package:lidle/blocs/connectivity/connectivity_event.dart';
import 'package:lidle/widgets/components/header.dart';
import 'package:lidle/widgets/components/custom_checkbox.dart';
import 'package:lidle/widgets/dialogs/responses_sort_dialog.dart';
import 'package:lidle/widgets/navigation/bottom_navigation.dart';
import 'package:lidle/widgets/no_internet_screen.dart';
import 'package:lidle/blocs/navigation/navigation_bloc.dart';
import 'package:lidle/blocs/navigation/navigation_state.dart';
import 'package:lidle/blocs/navigation/navigation_event.dart';
import 'package:lidle/pages/dynamic_filter/dynamic_filter.dart';
import 'package:lidle/pages/profile_dashboard/my_listings/indoor_advertising_screen.dart';
import 'package:lidle/pages/profile_dashboard/my_listings/outdoor_advertising_screen.dart';
import 'package:lidle/pages/profile_dashboard/my_listings/my_listings_property_details_screen.dart';
import 'package:lidle/pages/profile_dashboard/my_listings/advert_qr_screen.dart';
import 'package:lidle/services/my_adverts_service.dart';
import 'package:lidle/services/user_service.dart';
import 'package:lidle/models/main_content_model.dart';
import 'package:lidle/models/home_models.dart';
import 'package:lidle/hive_service.dart';
import 'package:lidle/core/logger.dart';

// ============================================================
// "Утилиты для форматирования"
// ============================================================
/// Форматирует цену: "1000000,00" → "1 000 000 ₽"
String _formatPriceWithRuble(String price) {
  if (price.isEmpty) return '₽';
  
  // Удаляем копейки (всё после запятой)
  final integerPart = price.contains(',') 
      ? price.split(',')[0] 
      : price.split('.')[0];
  
  // Добавляем пробелы между разрядами
  final parts = <String>[];
  for (var i = integerPart.length; i > 0; i -= 3) {
    final start = (i - 3) < 0 ? 0 : (i - 3);
    parts.insert(0, integerPart.substring(start, i));
  }
  
  final formatted = parts.join(' ');
  return '$formatted ₽';
}

// ============================================================

class MyListingsScreen extends StatefulWidget {
  static const routeName = '/my-listings';

  final int? categoryId;
  final int? tabIndex; // 0: Активные, 1: Неактивные, 2: Архив, 3: На модерации

  const MyListingsScreen({super.key, this.categoryId, this.tabIndex});

  @override
  State<MyListingsScreen> createState() => _MyListingsScreenState();
}

class _MyListingsScreenState extends State<MyListingsScreen> {
  int _currentTab = 0;
  int _selectedCatalogIndex = 0; // Индекс выбранного каталога (в _visibleCatalogs)
  int _selectedCategoryIndex = 0; // Индекс выбранной категории (в _advertMetaCategories)
  int? _selectedCatalogId; // ID выбранного каталога для сохранения выбора между вкладками
  int? _selectedCategoryId; // ID выбранной категории для фильтрации
  bool _selectAllChecked = false;
  bool _isSelectionMode = false; // Режим выбора
  Set<int> _selectedListingIds = {};

  static const accentColor = Color(0xFF00B7FF);
  static const yellowColor = Color(0xFFE8FF00);
  static const greenColor = Color(0xFF00D084);

  List<String> _currentSort = ['По цене'];

  // Мета-данные объявлений (только каталоги и категории с объявлениями)
  List<AdvertMetaCatalog> _advertMetaCatalogs = [];
  // Каталоги, отфильтрованные под текущую вкладку: показываем только те,
  // где есть хотя бы одна категория с объявлениями в этой вкладке.
  List<AdvertMetaCatalog> _visibleCatalogs = [];
  // Категории выбранного каталога, отфильтрованные под текущую вкладку.
  List<AdvertMetaCategory> _advertMetaCategories = [];
  bool _isLoadingMetadata = false;
  String? _errorMessage;

  // Реальные объявления с API
  /*
   * ТОВАРЫ В ОБЩЕМ СПИСКЕ (решение заказчика, 25.12.2026).
   *
   * Экран построен вокруг объявления: вкладки, каталоги, категории,
   * сортировки. Товары живут отдельной частью площадки, у них свои разделы
   * и свои состояния. Поэтому они не подмешиваются в списки объявлений, а
   * лежат рядом и дорисовываются в конце каждой вкладки.
   *
   * Так ничего из работающего не трогается, а человек видит всё в одном
   * месте, как и просили.
   *
   * Состояния товара и вкладки:
   *   в продаже (1)        вкладка «Активные»
   *   снят с продажи (2)   вкладка «Неактивные»
   *   ждёт публикации (0)  вкладка «На модерации»
   *
   * Архива у товаров пока нет: он появится вместе с честным знаком.
   */
  List<Map<String, dynamic>> _tovaryVProdazhe = [];
  List<Map<String, dynamic>> _tovarySnyatye = [];
  List<Map<String, dynamic>> _tovaryZhdut = [];

  /// Вкладка «CRM»: товары, приехавшие загрузкой, в продаже.
  ///
  /// Эта вкладка про происхождение, а не про состояние: там лежит всё, что
  /// пришло из файлов и фидов. Товары из прайса туда же и относятся.
  List<Map<String, dynamic>> _tovaryIzZagruzok = [];

  // Сколько ВСЕГО таких товаров у человека. На экран приходит первая
  // страница, а в подписи вкладки должно стоять общее число.
  int _vsegoVProdazhe = 0;
  int _vsegoSnyatyh = 0;
  int _vsegoZhdut = 0;
  int _vsegoIzZagruzok = 0;

  /// Товары в архиве (25.12.2026, честный знак).
  ///
  /// Маркированный товар кончился, карточка ушла с витрины, но осталась:
  /// код маркировки привязан к проданной упаковке, и терять след нельзя.
  List<Map<String, dynamic>> _tovaryVArhive = [];
  int _vsegoVArhive = 0;

  /// Поле «сколько привезли» для возврата из архива.
  ///
  /// ЖИВЁТ В СОСТОЯНИИ ЭКРАНА, а не внутри окна. Созданное на время окна и
  /// уничтоженное сразу после нажатия, оно роняло приложение: окно в этот
  /// момент ещё доигрывает анимацию закрытия и продолжает рисовать поле уже
  /// уничтоженным управлением. Поймали 25.12.2026, и это второй раз: тем же
  /// кончился ручной ввод штрих-кода 23.12.2026.
  final TextEditingController _ostatokVozvrata = TextEditingController();

  /// Какая страница товаров уже загружена, по вкладкам (25.12.2026).
  ///
  /// Ключ это номер вкладки: 0 активные, 1 неактивные, 2 архив, 3 модерация,
  /// 4 CRM. Товары подгружаются по мере прокрутки, как объявления: на вкладке
  /// CRM их шесть с лишним сотен, и показывать первые пятьдесят значит
  /// обещать в подписи то, чего человек не долистает.
  final Map<int, int> _stranicaTovarov = {0: 1, 1: 1, 2: 1, 3: 1, 4: 1};

  List<UserAdvert> _activeListings = [];
  List<UserAdvert> _inactiveListings = [];
  List<UserAdvert> _archiveListings = [];
  List<UserAdvert> _moderationListings = [];
  List<UserAdvert> _crmListings = []; // Объявления с фида на модерации (вкладка CRM)
  bool _crmLoading = false;
  List<UserAdvert> _manualListings = []; // Активные объявления, созданные вручную (вкладка «Все»)
  bool _manualLoading = false;
  // Размер страницы для ленивой подгрузки (infinite scroll).
  // Грузим по чуть-чуть и докидываем при прокрутке вниз, чтобы экран не висел
  // на аккаунтах с сотнями объявлений.
  static const int _pageSize = 20;

  // Контроллер внешнего скролла экрана: весь экран — это один ListView,
  // а вкладки внутри него нескроллируемые (shrinkWrap + NeverScrollable).
  // Поэтому «доскроллил до низа» ловим здесь, а не во вложенных списках.
  final ScrollController _outerScrollController = ScrollController();

  // Пагинация для каждого статуса
  int _activeListingsPage = 1;
  int _inactiveListingsPage = 1;
  int _archiveListingsPage = 1;
  int _moderationListingsPage = 1;
  int _manualListingsPage = 1;
  int _crmListingsPage = 1;

  // Является ли страница последней для каждого статуса
  bool _activeIsLastPage = false;
  bool _inactiveIsLastPage = false;
  bool _archiveIsLastPage = false;
  bool _moderationIsLastPage = false;
  bool _manualIsLastPage = false;
  bool _crmIsLastPage = false;

  // Полное количество объявлений в каждой вкладке (meta.total с сервера).
  // Нужно для подписей вкладок: показываем реальный тотал, а не сколько
  // уже подгрузилось на экран.
  int _activeTotal = 0;
  int _inactiveTotal = 0;
  int _archiveTotal = 0;
  int _moderationTotal = 0;
  int _manualTotal = 0;
  int _crmTotal = 0;

  bool _isLoadingMore = false;

  /// Флаг для отслеживания, загружены ли метаданные данные
  /// Предотвращает повторную загрузку при переходе между вкладками
  bool _metadataLoaded = false;

  /// Флаг для отслеживания загрузки объявлений по категориям
  /// Отдельно от _isLoadingMetadata для избежания конфликтов
  bool _listingsLoading = false;

  @override
  void initState() {
    super.initState();
    // Ленивая подгрузка: как только внешний скролл почти у дна — тянем
    // следующую страницу текущей вкладки.
    _outerScrollController.addListener(_onOuterScroll);
    _loadTabCounts(); // общие счётчики вкладок (видны всегда)
    _loadCrmListings();
    _loadManualListings();
    _zagruzitTovary();
    if (!_metadataLoaded) {
      _isLoadingMetadata = true;
      _loadAdvertMetadata().then((_) {
        // После загрузки метаданных установить категорию и вкладку из параметров
        if (widget.categoryId != null) {
          _setInitialCategoryAndTab();
        }
      });
    }
  }

  @override
  void dispose() {
    _outerScrollController.removeListener(_onOuterScroll);
    _outerScrollController.dispose();
    _ostatokVozvrata.dispose();
    super.dispose();
  }

  /// Обработчик внешнего скролла: у дна экрана подгружаем следующую страницу
  /// текущей вкладки (за 300px до конца, чтобы подгрузка была плавной).
  void _onOuterScroll() {
    if (!_outerScrollController.hasClients) return;
    // Не докидываем страницы, пока идёт полная (пере)загрузка списков или
    // предыдущая подгрузка, либо если уже дошли до конца текущей вкладки.
    if (_isLoadingMore ||
        _listingsLoading ||
        _manualLoading ||
        _crmLoading ||
        _currentTabIsLastPage()) {
      return;
    }
    final position = _outerScrollController.position;
    if (position.pixels >= position.maxScrollExtent - 300) {
      _loadMoreListings();
    }
  }

  /// Кончились ли страницы (28.09.2026).
  ///
  /// Раньше ответ был один: `1 >= (response.lastPage ?? 1)`. Если сервер не
  /// прислал `meta.last_page` (или прислал не в том месте), выходило
  /// «страница и так последняя», и подгрузка выключалась сразу после первой
  /// пачки. Со стороны это выглядело так: пролистал два-три экрана и список
  /// кончился, хотя объявлений сотни.
  ///
  /// Теперь решение принимается по трём признакам, от надёжного к запасному:
  ///
  ///   1. знаем, сколько всего (`meta.total`) — грузим, пока не набрали
  ///      столько же;
  ///   2. страница пришла пустой — брать больше нечего;
  ///   3. пришло МЕНЬШЕ, чем просили — значит это хвост списка.
  ///
  /// `last_page` учитывается, но только как подтверждение: сам по себе он
  /// больше ничего не выключает.
  ///
  /// [loadedCount] — сколько всего уже лежит в списке вкладки ПОСЛЕ добавления
  /// этой страницы.
  bool _noMorePages(MyAdvertsResponse response, int loadedCount, {int? added}) {
    // Страница пришла, но ни одной новой карточки в ней не оказалось: дальше
    // листать бессмысленно, иначе экран будет вечно просить одно и то же.
    if (added != null && added == 0) {
      return true;
    }

    final int total = response.meta?.total ?? response.total ?? 0;

    if (total > 0) {
      return loadedCount >= total;
    }

    if (response.data.isEmpty) {
      return true;
    }

    return response.data.length < _pageSize;
  }

  /// Дописать страницу в конец списка, пропуская то, что уже есть
  /// (28.09.2026).
  ///
  /// Страницы считаются по смещению, и если между запросами объявление
  /// сменило статус, соседние страницы съезжают и один и тот же объект
  /// приезжает дважды. На экране это дубль карточки, а в счётчике расхождение
  /// с `meta.total`.
  /// Возвращает, сколько карточек реально добавилось.
  int _appendUnique(List<UserAdvert> target, List<UserAdvert> incoming) {
    final seen = target.map((a) => a.id).toSet();
    int added = 0;

    for (final advert in incoming) {
      if (seen.add(advert.id)) {
        target.add(advert);
        added++;
      }
    }

    return added;
  }

  /// Дотянуть следующую страницу, если экран ещё не прокручивается
  /// (28.09.2026).
  ///
  /// Карточки высокие, но на планшете и в длинном экране двадцати штук может
  /// не хватить, чтобы появился скролл. Без скролла не будет и события
  /// прокрутки, а значит подгрузка никогда не начнётся: список замирает на
  /// первой странице. Поэтому после каждой загрузки проверяем, есть ли куда
  /// прокручивать, и если нет — тянем дальше сами.
  void _ensureScrollable() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_outerScrollController.hasClients) return;
      if (_isLoadingMore || _currentTabIsLastPage()) return;

      final position = _outerScrollController.position;

      if (position.maxScrollExtent <= 0 ||
          position.pixels >= position.maxScrollExtent - 300) {
        _loadMoreListings();
      }
    });
  }

  /// Достигнут ли конец списка для текущей вкладки.
  bool _currentTabIsLastPage() {
    // Кончиться должны И объявления, И товары: подгрузка идёт сначала по
    // объявлениям, потом по товарам (25.12.2026).
    return _obyavleniyaKonchilis(_currentTab) &&
        _tovaryKonchilis(_currentTab);
  }

  /// Кончились ли страницы ОБЪЯВЛЕНИЙ этой вкладки.
  bool _obyavleniyaKonchilis(int tab) {
    switch (tab) {
      case 0:
        return _activeIsLastPage;
      case 1:
        return _inactiveIsLastPage;
      case 2:
        return _archiveIsLastPage;
      case 3:
        return _moderationIsLastPage;
      case 4:
        return _crmIsLastPage;
      case 5:
        return _manualIsLastPage;
      default:
        return true;
    }
  }

  /// Установить начальную категорию и вкладку из параметров конструктора
  void _setInitialCategoryAndTab() {
    try {
      final categoryId = widget.categoryId;
      final tabIndex =
          widget.tabIndex ?? 3; // По умолчанию вкладка "На модерации"

      if (categoryId == null) return;

      // Найти категорию в загруженных метаданных
      for (
        int catalogIdx = 0;
        catalogIdx < _advertMetaCatalogs.length;
        catalogIdx++
      ) {
        final catalog = _advertMetaCatalogs[catalogIdx];
        for (int catIdx = 0; catIdx < catalog.categories.length; catIdx++) {
          final category = catalog.categories[catIdx];
          if (category.categoryId == categoryId) {
            // Нашли нужную категорию. Фиксируем выбор и пересчитываем видимые
            // чипсы под нужную вкладку (чтобы каталог/категория совпали с ней).
            if (mounted) {
              setState(() {
                _currentTab = tabIndex;
                _selectedCatalogId = catalog.catalogId;
                _selectedCategoryId = categoryId;
                _recomputeVisibleForTab(tabIndex);
              });
            }
            // Загрузить объявления для этой категории
            if (_selectedCategoryId != null) {
              _loadListingsByCategory(_selectedCategoryId!);
            }
            return;
          }
        }
      }
    } catch (e) {
      // log.d('Error setting initial category and tab: $e');
    }
  }

  /// Опубликовать объявление из вкладки CRM (кнопка "Опубликовать").
  /// Если публикация фида платная и подписки нет, бэк вернёт
  /// `payment_required` — открываем экран оплаты, после успешной оплаты
  /// объявления публикуются автоматически (плюс повторяем публикацию).
  Future<void> _publishFromCrm(UserAdvert advert) async {
    try {
      final token = HiveService.getUserData('token') as String?;
      if (token == null) return;

      final res = await MyAdvertsService.publishAdvert(
        advertId: advert.id,
        token: token,
      );

      if (res['payment_required'] == true) {
        final paid = await Navigator.of(context).push<bool>(
          MaterialPageRoute(builder: (_) => const FeedPaymentScreen()),
        );
        if (paid != true) return; // оплату отменили — ничего не меняем
        // Оплата прошла: подписка активна, ожидавшие объявления уже
        // опубликованы на бэке; повторяем публикацию этого объявления
        // (если оно ещё pending — станет active, если уже active — 200).
        await MyAdvertsService.publishAdvert(
          advertId: advert.id,
          token: token,
        );
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Объявление опубликовано'),
            backgroundColor: Colors.green,
          ),
        );
        // Обновляем ВСЕ списки и счётчики: объявление уходит из CRM в
        // активные/«Все», поэтому одного _loadCrmListings недостаточно.
        await _refreshAfterMutation();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Ошибка публикации: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  /// Загрузить ОПУБЛИКОВАННЫЕ объявления из фида (вкладка CRM).
  /// Это активные объявления пользователя, пришедшие из CRM-фида —
  /// сюда они попадают после нажатия «Опубликовать» на экране предпросмотра.
  /// Есть ли объявления этой категории в указанной вкладке (по флагам с бэка).
  /// Если флаг не пришёл (старый бэк) — считаем, что есть (показываем как раньше).
  bool _categoryInTab(AdvertMetaCategory c, int tab) {
    switch (tab) {
      case 0: // Активные
        return c.hasActive ?? true;
      case 1: // Неактивные
        return c.hasInactive ?? true;
      case 2: // Архив
        return c.hasArchive ?? true;
      case 3: // На модерации
        return c.hasModeration ?? true;
      case 4: // CRM
        return c.hasCrm ?? true;
      case 5: // Все
        return c.hasManual ?? true;
      default:
        return true;
    }
  }

  /// Вкладки, на которых фильтр по каталогу и категории НЕ применяется
  /// (12.10.2026, решение заказчика).
  ///
  /// CRM и «Все» показывают всё, что есть у человека, одной лентой: в CRM
  /// это объявления из фида, в «Все» заведённые руками. Раньше оба списка
  /// фильтровались выбранным каталогом, и человек, выбравший «Недвижимость»,
  /// видел в CRM только её, хотя вкладка называется CRM, а не
  /// «CRM по выбранному каталогу».
  ///
  /// Сами чипсы каталогов и категорий на этих вкладках остаются видимыми, так
  /// решил заказчик, но на содержимое не влияют.
  static bool _unfilteredTab(int tab) => tab == 4 || tab == 5;

  /// Категории каталога, доступные в текущей вкладке.
  List<AdvertMetaCategory> _categoriesInCatalogForTab(
    AdvertMetaCatalog catalog,
    int tab,
  ) => catalog.categories.where((c) => _categoryInTab(c, tab)).toList();

  /// Каталоги, у которых есть хотя бы одна категория в текущей вкладке.
  List<AdvertMetaCatalog> _catalogsForTab(int tab) => _advertMetaCatalogs
      .where((cat) => _categoriesInCatalogForTab(cat, tab).isNotEmpty)
      .toList();

  /// Пересчитать видимые каталоги/категории под вкладку [tab]. Сохраняет
  /// текущий выбор каталога/категории, если он остаётся доступным, иначе берёт
  /// первый. Меняет ТОЛЬКО поля состояния — вызывать внутри setState, без
  /// сетевых загрузок.
  /// Человек сам выбрал каталог в чипсах.
  ///
  /// Пока не выбрал, на «Активных» первым встаёт каталог недвижимости
  /// (12.10.2026, решение заказчика). После его выбора правило молчит:
  /// иначе каждый переход на «Активные» утаскивал бы из выбранного раздела
  /// в недвижимость. Поймали 25.12.2026.
  bool _chelovekVybralKatalog = false;

  /// Есть ли в этой вкладке товары.
  ///
  /// Товары лежат отдельно от метаданных объявлений, и список каталогов
  /// пересчитывается только по объявлениям. Поэтому каталог, где у человека
  /// есть товары, но нет объявлений нужного состояния, из списка выпадал, а
  /// выбор перескакивал на чужой каталог: выбрал одежду, нажал «На
  /// модерации», оказался в недвижимости. Поймали 25.12.2026.
  /// Список товаров этой вкладки. Пустой, если во вкладке товаров не бывает.
  List<Map<String, dynamic>> _spisokTovarov(int tab) {
    switch (tab) {
      case 0:
        return _tovaryVProdazhe;
      case 1:
        return _tovarySnyatye;
      case 2:
        return _tovaryVArhive;
      case 3:
        return _tovaryZhdut;
      case 4:
        return _tovaryIzZagruzok;
      default:
        return const [];
    }
  }

  /// Сколько ВСЕГО товаров в этой вкладке, по ответу сервера.
  int _vsegoTovarov(int tab) {
    switch (tab) {
      case 0:
        return _vsegoVProdazhe;
      case 1:
        return _vsegoSnyatyh;
      case 2:
        return _vsegoVArhive;
      case 3:
        return _vsegoZhdut;
      case 4:
        return _vsegoIzZagruzok;
      default:
        return 0;
    }
  }

  /// Все ли товары этой вкладки уже на экране.
  bool _tovaryKonchilis(int tab) {
    return _spisokTovarov(tab).length >= _vsegoTovarov(tab);
  }

  /// Положить подгруженную страницу товаров в нужный список.
  void _dobavitTovary(int tab, List<Map<String, dynamic>> pribylo) {
    switch (tab) {
      case 0:
        _tovaryVProdazhe = [..._tovaryVProdazhe, ...pribylo];
        break;
      case 1:
        _tovarySnyatye = [..._tovarySnyatye, ...pribylo];
        break;
      case 2:
        _tovaryVArhive = [..._tovaryVArhive, ...pribylo];
        break;
      case 3:
        _tovaryZhdut = [..._tovaryZhdut, ...pribylo];
        break;
      case 4:
        _tovaryIzZagruzok = [..._tovaryIzZagruzok, ...pribylo];
        break;
    }
  }

  /// Подгрузить следующую страницу ТОВАРОВ текущей вкладки (25.12.2026).
  ///
  /// Зовётся, когда объявления во вкладке кончились: сначала человек
  /// пролистывает объявления, потом идут товары, и порядок на экране такой
  /// же, как порядок загрузки.
  Future<void> _podgruzitTovary(int tab) async {
    final sleduyushchaya = (_stranicaTovarov[tab] ?? 1) + 1;

    final itog = await ProductsCabinetApi.moiTovary(
      switch (tab) {
        0 => 1,
        1 => 2,
        2 => 3,
        3 => 0,
        _ => null,
      },
      stranica: sleduyushchaya,

      // Отбор тот же, что при первой загрузке, иначе вторая страница
      // придёт из другого набора. Та же причина, что у объявлений в CRM.
      razdel: tab == 4 ? null : _selectedCategoryId,
      tolkoIzZagruzok: tab == 4,
    );

    if (!mounted) return;

    setState(() {
      _stranicaTovarov[tab] = sleduyushchaya;
      _dobavitTovary(tab, itog.tovary);

      // Число всего берём свежее: пока человек листал, товар могли завести
      // или снять.
      switch (tab) {
        case 0:
          _vsegoVProdazhe = itog.vsego;
          break;
        case 1:
          _vsegoSnyatyh = itog.vsego;
          break;
        case 2:
          _vsegoVArhive = itog.vsego;
          break;
        case 3:
          _vsegoZhdut = itog.vsego;
          break;
        case 4:
          _vsegoIzZagruzok = itog.vsego;
          break;
      }
    });
  }

  bool _estTovaryVoVkladke(int tab) {
    switch (tab) {
      case 0:
        return _tovaryVProdazhe.isNotEmpty;
      case 1:
        return _tovarySnyatye.isNotEmpty;
      case 2:
        return _tovaryVArhive.isNotEmpty;
      case 3:
        return _tovaryZhdut.isNotEmpty;
      case 4:
        return _tovaryIzZagruzok.isNotEmpty;
      default:
        return false;
    }
  }

  void _recomputeVisibleForTab(int tab) {
    // На вкладках без фильтра сужать список чипсов незачем: показываем все
    // каталоги человека, иначе выбор скакал бы при каждом переходе между
    // вкладками, а влиять ему всё равно не на что.
    var catalogs = _unfilteredTab(tab)
        ? _advertMetaCatalogs
        : _catalogsForTab(tab);

    // Выбранный каталог выпал из списка, но товары в этой вкладке есть,
    // значит выпал он только из-за объявлений. Оставляем выбор человека:
    // уводить его в чужой раздел, когда он смотрит свои товары, нельзя.
    if (!_unfilteredTab(tab) &&
        _selectedCatalogId != null &&
        _estTovaryVoVkladke(tab) &&
        !catalogs.any((c) => c.catalogId == _selectedCatalogId)) {
      catalogs = _advertMetaCatalogs;
    }

    _visibleCatalogs = catalogs;

    if (catalogs.isEmpty) {
      _advertMetaCategories = const [];
      _selectedCatalogIndex = 0;
      _selectedCategoryIndex = 0;
      _selectedCatalogId = null;
      _selectedCategoryId = null;
      return;
    }

    // Сохранить выбранный каталог, если он есть в этой вкладке, иначе первый.
    int catalogIdx = 0;
    if (_selectedCatalogId != null) {
      final idx = catalogs.indexWhere((c) => c.catalogId == _selectedCatalogId);
      if (idx >= 0) catalogIdx = idx;
    }
    _selectedCatalogIndex = catalogIdx;
    _selectedCatalogId = catalogs[catalogIdx].catalogId;

    var categories = _unfilteredTab(tab)
        ? catalogs[catalogIdx].categories
        : _categoriesInCatalogForTab(catalogs[catalogIdx], tab);

    // То же самое с категориями: выбранная могла выпасть из-за объявлений,
    // а товары в ней есть.
    if (!_unfilteredTab(tab) &&
        _selectedCategoryId != null &&
        _estTovaryVoVkladke(tab) &&
        !categories.any((c) => c.categoryId == _selectedCategoryId)) {
      categories = catalogs[catalogIdx].categories;
    }

    _advertMetaCategories = categories;

    if (categories.isEmpty) {
      _selectedCategoryIndex = 0;
      _selectedCategoryId = null;
      return;
    }

    // Сохранить выбранную категорию, если она есть в этой вкладке, иначе первую.
    int catIdx = 0;
    if (_selectedCategoryId != null) {
      final idx = categories.indexWhere(
        (c) => c.categoryId == _selectedCategoryId,
      );
      if (idx >= 0) catIdx = idx;
    }
    _selectedCategoryIndex = catIdx;
    _selectedCategoryId = categories[catIdx].categoryId;
  }

  /// Переключение вкладки: пересчитываем чипсы под вкладку и, если выбранная
  /// категория сменилась (в новой вкладке прежней нет), перезагружаем списки.
  void _onTabChanged(int tab) {
    final int? prevCategoryId = _selectedCategoryId;
    setState(() {
      _currentTab = tab;
      _recomputeVisibleForTab(tab);

      // На «Активных» первым показываем каталог недвижимости (12.10.2026,
      // решение заказчика): это основной раздел площадки, и открывать вкладку
      // на случайном каталоге незачем. Но только пока человек не выбрал
      // каталог сам: его выбор важнее умолчания.
      if (tab == 0 && !_chelovekVybralKatalog) {
        _preferRealEstate(tab);
      }
    });
    if (_selectedCategoryId != null && _selectedCategoryId != prevCategoryId) {
      _loadListingsByCategory(_selectedCategoryId!);
    }
  }

  /// Поставить первым каталог недвижимости, если он есть в этой вкладке.
  ///
  /// Ищем ПО НАЗВАНИЮ, а не по номеру: номера каталогов на деве и на проде
  /// разные, захардкоженный id зацепил бы на проде чужой раздел. Это уже
  /// обжигало в командах для фидов.
  ///
  /// Если недвижимости в этой вкладке нет, оставляем то, что выбрал
  /// `_recomputeVisibleForTab`. Меняет только поля состояния, вызывать внутри
  /// setState.
  void _preferRealEstate(int tab) {
    if (_visibleCatalogs.isEmpty) {
      return;
    }

    final idx = _visibleCatalogs.indexWhere(
      (c) => c.name.toLowerCase().contains('недвиж'),
    );

    if (idx < 0 || idx == _selectedCatalogIndex) {
      return;
    }

    _selectedCatalogIndex = idx;
    _selectedCatalogId = _visibleCatalogs[idx].catalogId;

    final categories = _categoriesInCatalogForTab(_visibleCatalogs[idx], tab);
    _advertMetaCategories = categories;

    if (categories.isEmpty) {
      _selectedCategoryIndex = 0;
      _selectedCategoryId = null;

      return;
    }

    _selectedCategoryIndex = 0;
    _selectedCategoryId = categories.first.categoryId;
  }

  Future<void> _loadCrmListings() async {
    try {
      final token = HiveService.getUserData('token') as String?;
      if (token == null) return;

      if (mounted) setState(() => _crmLoading = true);

      // БЕЗ фильтра по каталогу и категории (12.10.2026): вкладка показывает
      // все объявления из фида одной лентой. Прежний рассинхрон, из-за
      // которого фильтр сюда вернули 30.09.2026 («CRM 810» над списком из
      // шестидесяти), здесь невозможен: счётчик берётся из этого же ответа, а
      // запрос теперь один и тот же везде.
      final response = await MyAdvertsService.getCrmPublishedList(
        token: token,
        page: 1,
        limit: _pageSize,
      );

      // Прежде здесь стоял отказ от ответа, если к этому моменту выбрались
      // каталог или категория: список тогда грузился дважды, с фильтром и
      // без, и побеждать должен был отфильтрованный. Теперь фильтра у этой
      // вкладки нет вовсе, и выбрасывать ответ не из-за чего (12.10.2026).

      if (mounted) {
        setState(() {
          _crmListings = response.data;
          _crmListingsPage = 1;
          _crmTotal = response.meta?.total ?? response.data.length;
          _crmIsLastPage = _noMorePages(response, response.data.length);
          _crmLoading = false;
        });
        _ensureScrollable();
      }
    } catch (e) {
      if (mounted) setState(() => _crmLoading = false);
    }
  }

  /// Загрузить активные объявления, созданные ВРУЧНУЮ (вкладка «Все»).
  /// Фидовые объявления сюда не попадают — их бэк исключает по manual_only=1.
  /// Фильтруется выбранным каталогом и категорией, как остальные вкладки
  /// (30.09.2026).
  Future<void> _loadManualListings() async {
    try {
      final token = HiveService.getUserData('token') as String?;
      if (token == null) return;

      if (mounted) setState(() => _manualLoading = true);

      // БЕЗ фильтра по каталогу и категории (12.10.2026), как и в CRM:
      // вкладка показывает все активные объявления, заведённые руками.
      final response = await MyAdvertsService.getMyAdverts(
        token: token,
        statusId: 1, // active
        manualOnly: true,
        page: 1,
        limit: _pageSize,
      );

      if (mounted) {
        setState(() {
          _manualListings = response.data;
          _manualListingsPage = 1;
          _manualTotal = response.meta?.total ?? response.data.length;
          _manualIsLastPage = _noMorePages(response, response.data.length);
          _manualLoading = false;
        });
        _ensureScrollable();
      }
    } catch (e) {
      if (mounted) setState(() => _manualLoading = false);
    }
  }

  /// Свои товары для вкладок.
  ///
  /// Тремя запросами разом, по одному на состояние. Молча: экран построен
  /// вокруг объявлений, и если товары не достались, человек увидит экран без
  /// них, а не ошибку во весь экран.
  Future<void> _zagruzitTovary() async {
    try {
      // Раздел берём тот же, что выбран для объявлений. Не выбран, значит
      // показываем все свои товары: так же ведёт себя и список объявлений.
      final razdel = _selectedCategoryId;

      final itogi = await Future.wait([
        ProductsCabinetApi.moiTovary(1, razdel: razdel),
        ProductsCabinetApi.moiTovary(2, razdel: razdel),
        ProductsCabinetApi.moiTovary(0, razdel: razdel),

        // Вкладка «CRM» живёт без отбора по разделу, как и у объявлений:
        // там показывают всё пришедшее из файлов и фидов. И БЕЗ отбора по
        // состоянию: загруженное прайсом попадает туда целиком, хоть в
        // продаже, хоть ждущее публикации, хоть снятое (25.12.2026).
        ProductsCabinetApi.moiTovary(null, tolkoIzZagruzok: true),

        // Архив: кончившиеся маркированные товары (25.12.2026).
        ProductsCabinetApi.moiTovary(3, razdel: razdel),
      ]);

      if (!mounted) return;

      setState(() {
        // Полная перезагрузка: счёт страниц начинается заново, иначе
        // подгрузка продолжила бы с середины прежнего набора.
        _stranicaTovarov.updateAll((_, __) => 1);

        _tovaryVProdazhe = itogi[0].tovary;
        _tovarySnyatye = itogi[1].tovary;
        _tovaryZhdut = itogi[2].tovary;
        _tovaryIzZagruzok = itogi[3].tovary;

        _vsegoVProdazhe = itogi[0].vsego;
        _vsegoSnyatyh = itogi[1].vsego;
        _vsegoZhdut = itogi[2].vsego;
        _vsegoIzZagruzok = itogi[3].vsego;

        _tovaryVArhive = itogi[4].tovary;
        _vsegoVArhive = itogi[4].vsego;
      });
    } catch (_) {
      // Молчим намеренно, см. пояснение выше.
    }
  }

  /// Первые счётчики вкладок «Все» и «CRM», до того как выбраны каталог и
  /// категория. Дальше цифры перезаписываются из тех же запросов, которыми
  /// грузятся списки, поэтому подпись всегда совпадает со списком.
  /// Счётчики «Активные»/«Неактивные»/«Архив»/«На модерации» считаются по
  /// выбранным каталогу/категории в _loadListingsByCategory/_loadListingsByCatalog.
  Future<void> _loadTabCounts() async {
    try {
      final token = HiveService.getUserData('token') as String?;
      if (token == null) return;

      final results = await Future.wait([
        // CRM.
        // Оба запроса БЕЗ фильтра (12.10.2026): числа у этих двух вкладок
        // общие и не зависят от выбранного каталога, поэтому они видны и
        // верны всегда, даже когда вкладка не нажата.
        MyAdvertsService.getCrmPublishedList(
            token: token,
            page: 1,
            limit: _pageSize),
        // «Все» — созданные вручную активные (statusId 1 + manual_only).
        MyAdvertsService.getMyAdverts(
            statusId: 1,
            manualOnly: true,
            token: token,
            page: 1,
            limit: _pageSize),
      ]);

      if (!mounted) return;
      setState(() {
        _crmTotal = results[0].meta?.total ?? results[0].data.length;
        _manualTotal = results[1].meta?.total ?? results[1].data.length;
      });
    } catch (_) {
      // Счётчики не критичны — молча игнорируем.
    }
  }

  /// Загрузить мета-информацию объявлений (каталоги и категории с объявлениями)
  Future<void> _loadAdvertMetadata() async {
    try {
      final token = HiveService.getUserData('token') as String?;
      if (token == null) {
        if (mounted) {
          setState(() {
            _isLoadingMetadata = false;
            _errorMessage = 'Токен не найден';
          });
        }
        return;
      }

      if (mounted) {
        setState(() => _isLoadingMetadata = true);
      }

      final response = await MyAdvertsService.getAdvertsMeta(token: token);

      if (response.data.isNotEmpty) {
        final metaData = response.data[0];
        if (mounted) {
          setState(() {
            _advertMetaCatalogs = metaData.catalogs;

            // Подбираем видимые каталоги/категории под текущую вкладку и
            // выбираем первую доступную категорию для фильтра. Каталоги и
            // категории показываем только те, что реально есть в этой вкладке.
            _recomputeVisibleForTab(_currentTab);

            // То же правило, что и при переключении вкладки вручную: на
            // «Активных» первым идёт каталог недвижимости (12.10.2026).
            if (_currentTab == 0 && !_chelovekVybralKatalog) {
              _preferRealEstate(_currentTab);
            }

            _isLoadingMetadata = false;
            _metadataLoaded = true;
          });

          // Если на текущей вкладке объявлений нет, переключаемся на первую
          // непустую вкладку (в порядке отображения: CRM, Все, Активные,
          // Неактивные, Архив, На модерации), чтобы пользователь сразу видел
          // контент, а не пустой экран.
          if (_selectedCategoryId == null) {
            const tabOrder = [4, 5, 0, 1, 2, 3];
            for (final t in tabOrder) {
              if (_catalogsForTab(t).isNotEmpty) {
                setState(() {
                  _currentTab = t;
                  _recomputeVisibleForTab(t);

                  if (t == 0 && !_chelovekVybralKatalog) {
                    _preferRealEstate(t);
                  }
                });
                break;
              }
            }
          }

          // Грузим по ВЫБРАННОЙ категории (в UI подсвечена первая категория,
          // _selectedCategoryIndex = 0). Раньше тут грузилось по всему каталогу
          // (все категории), из-за чего счётчики «Активные»/«На модерации» были
          // завышены и «исправлялись» только после повторного выбора той же
          // категории. Теперь начальная загрузка сразу совпадает с фильтром.
          if (_selectedCategoryId != null) {
            await _loadListingsByCategory(_selectedCategoryId!);
          } else if (_selectedCatalogId != null) {
            await _loadListingsByCatalog(_selectedCatalogId!);
          }
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoadingMetadata = false;
          _errorMessage = 'Ошибка загрузки мета-информации: $e';
          _metadataLoaded = true;
        });
      }
    }
  }

  /// Загрузить объявления по всему каталогу (все страницы)
  Future<void> _loadListingsByCatalog(int catalogId) async {
    // Сменили каталог, значит сменился и раздел: товары пересобираем.
    _zagruzitTovary();

    try {
      final token = HiveService.getUserData('token') as String?;
      if (token == null) {
        if (mounted) {
          setState(() {
            _errorMessage = 'Токен не найден';
          });
        }
        return;
      }

      // Используем отдельный флаг для загрузки объявлений
      if (mounted) {
        setState(() => _listingsLoading = true);
      }

      // Запасной путь (когда категория не определилась). Тоже грузим только
      // первую страницу по каждому статусу.
      final results = await Future.wait([
        // «Активные» — по выбранному каталогу (как и остальные статусные вкладки).
        MyAdvertsService.getMyAdverts(
            statusId: 1, catalogId: catalogId, token: token, page: 1, limit: _pageSize),
        MyAdvertsService.getMyAdverts(
            statusId: 2, catalogId: catalogId, token: token, page: 1, limit: _pageSize),
        MyAdvertsService.getMyAdverts(
            statusId: 3, catalogId: catalogId, token: token, page: 1, limit: _pageSize),
        MyAdvertsService.getMyAdverts(
            statusId: 8, catalogId: catalogId, token: token, page: 1, limit: _pageSize),
        // «CRM» и «Все» — БЕЗ фильтра по каталогу (12.10.2026): выбор
        // каталога на эти две вкладки не влияет.
        MyAdvertsService.getCrmPublishedList(
            token: token, page: 1, limit: _pageSize),
        MyAdvertsService.getMyAdverts(
            statusId: 1, manualOnly: true,
            token: token, page: 1, limit: _pageSize),
      ]);

      if (mounted) {
        setState(() {
          _activeListings = results[0].data;
          _inactiveListings = results[1].data;
          _moderationListings = results[2].data;
          _archiveListings = results[3].data;
          _crmListings = results[4].data;
          _manualListings = results[5].data;

          _activeListingsPage = 1;
          _inactiveListingsPage = 1;
          _moderationListingsPage = 1;
          _archiveListingsPage = 1;
          _crmListingsPage = 1;
          _manualListingsPage = 1;

          // Счётчики берём из тех же ответов, что и списки (30.09.2026):
          // иначе подпись «CRM 810» висит над списком из шестидесяти, а
          // ленивая подгрузка ждёт страниц, которых нет.
          _crmTotal = results[4].meta?.total ?? results[4].data.length;
          _manualTotal = results[5].meta?.total ?? results[5].data.length;
          _activeTotal = results[0].meta?.total ?? results[0].data.length;
          _inactiveTotal = results[1].meta?.total ?? results[1].data.length;
          _moderationTotal = results[2].meta?.total ?? results[2].data.length;
          _archiveTotal = results[3].meta?.total ?? results[3].data.length;

          _activeIsLastPage = _noMorePages(results[0], results[0].data.length);
          _inactiveIsLastPage = _noMorePages(results[1], results[1].data.length);
          _moderationIsLastPage = _noMorePages(results[2], results[2].data.length);
          _archiveIsLastPage = _noMorePages(results[3], results[3].data.length);
          _crmIsLastPage = _noMorePages(results[4], results[4].data.length);
          _manualIsLastPage = _noMorePages(results[5], results[5].data.length);

          _isLoadingMore = false;
          _listingsLoading = false;

          // Списки «CRM» и «Все» эта загрузка тоже заполняет, значит их
          // отдельные признаки загрузки надо снять здесь же (05.10.2026).
          // Иначе данные на экране есть, а вкладка показывает скелетон,
          // потому что ждёт свой запрос, который давно вышел ни с чем.
          _crmLoading = false;
          _manualLoading = false;
        });

        // Если первой страницы не хватило, чтобы экран начал прокручиваться,
        // сами дотянем следующую (28.09.2026).
        _ensureScrollable();

        // 📢 Проверяем - может это только что созданное объявление, которое теперь активно?
        // (т.е. прошло модерацию и стало видно в списке активных)
        if (_activeListings.isNotEmpty) {
          for (final advert in _activeListings) {
            if (NewListingNotifier.instance.isLastCreatedAdvert(advert.id)) {
              // Это наше недавно созданное объявление! Показываем PublishedScreen один раз
              NewListingNotifier.instance.notify(advert);
              break;
            }
          }
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoadingMore = false;
          _listingsLoading = false;
          _errorMessage = 'Ошибка загрузки объявлений: $e';
        });
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_errorMessage ?? 'Ошибка загрузки')),
        );
      }
    }
  }

  /// Загрузить объявления по выбранной категории (первая страница) - для фильтрации
  Future<void> _loadListingsByCategory(int categoryId) async {
    // Товары отбираются по тому же разделу, поэтому перезагружаем их вместе
    // с объявлениями: иначе в новом разделе остались бы прежние товары.
    _zagruzitTovary();

    try {
      final token = HiveService.getUserData('token') as String?;
      if (token == null) {
        if (mounted) {
          setState(() {
            _errorMessage = 'Токен не найден';
          });
        }
        return;
      }

      // Используем отдельный флаг для загрузки объявлений
      if (mounted) {
        setState(() => _listingsLoading = true);
      }

      // Грузим ТОЛЬКО первую страницу каждого статуса (по _pageSize штук).
      // Остальное подтянется лениво при прокрутке вниз (_loadMoreListings).
      // Все шесть — по выбранной категории (30.09.2026).
      final results = await Future.wait([
        // «Активные» — по выбранной категории (как и остальные статусные вкладки).
        MyAdvertsService.getMyAdverts(
            statusId: 1, categoryId: categoryId, token: token, page: 1, limit: _pageSize),
        MyAdvertsService.getMyAdverts(
            statusId: 2, categoryId: categoryId, token: token, page: 1, limit: _pageSize),
        MyAdvertsService.getMyAdverts(
            statusId: 3, categoryId: categoryId, token: token, page: 1, limit: _pageSize),
        MyAdvertsService.getMyAdverts(
            statusId: 8, categoryId: categoryId, token: token, page: 1, limit: _pageSize),
        // «CRM» и «Все» — БЕЗ фильтра по категории (12.10.2026).
        MyAdvertsService.getCrmPublishedList(
            token: token, page: 1, limit: _pageSize),
        MyAdvertsService.getMyAdverts(
            statusId: 1, manualOnly: true,
            token: token, page: 1, limit: _pageSize),
      ]);

      if (mounted) {
        setState(() {
          // Порядок: [0]=1 активные, [1]=2 неактивные, [2]=3 модерация,
          // [3]=8 архив, [4]=CRM, [5]=Все (ручные активные).
          _activeListings = results[0].data;
          _inactiveListings = results[1].data;
          _moderationListings = results[2].data;
          _archiveListings = results[3].data;
          _crmListings = results[4].data;
          _manualListings = results[5].data;

          _activeListingsPage = 1;
          _inactiveListingsPage = 1;
          _moderationListingsPage = 1;
          _archiveListingsPage = 1;
          _crmListingsPage = 1;
          _manualListingsPage = 1;

          // Все шесть счётчиков берём из тех же ответов, что и списки: иначе
          // подпись «Все 34» не совпадёт с отфильтрованным списком, а ленивая
          // подгрузка будет ждать страницы, которых нет (30.09.2026).
          _crmTotal = results[4].meta?.total ?? results[4].data.length;
          _manualTotal = results[5].meta?.total ?? results[5].data.length;
          _activeTotal = results[0].meta?.total ?? results[0].data.length;
          _inactiveTotal = results[1].meta?.total ?? results[1].data.length;
          _moderationTotal = results[2].meta?.total ?? results[2].data.length;
          _archiveTotal = results[3].meta?.total ?? results[3].data.length;

          _activeIsLastPage = _noMorePages(results[0], results[0].data.length);
          _inactiveIsLastPage = _noMorePages(results[1], results[1].data.length);
          _moderationIsLastPage = _noMorePages(results[2], results[2].data.length);
          _archiveIsLastPage = _noMorePages(results[3], results[3].data.length);
          _crmIsLastPage = _noMorePages(results[4], results[4].data.length);
          _manualIsLastPage = _noMorePages(results[5], results[5].data.length);

          _isLoadingMore = false;
          _listingsLoading = false;
        });

        // Если первой страницы не хватило, чтобы экран начал прокручиваться,
        // сами дотянем следующую (28.09.2026).
        _ensureScrollable();

        // 📢 Проверяем - может это только что созданное объявление, которое теперь активно?
        // (т.е. прошло модерацию и стало видно в списке активных)
        if (_activeListings.isNotEmpty) {
          for (final advert in _activeListings) {
            if (NewListingNotifier.instance.isLastCreatedAdvert(advert.id)) {
              // Это наше недавно созданное объявление! Показываем PublishedScreen один раз
              NewListingNotifier.instance.notify(advert);
              break;
            }
          }
        }
      }
    } catch (e) {
      // log.d('=== Ошибка загрузки объявлений: $e');
      if (mounted) {
        setState(() {
          _isLoadingMore = false;
          _listingsLoading = false;
          _errorMessage = 'Ошибка загрузки объявлений: $e';
        });
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_errorMessage ?? 'Ошибка загрузки')),
        );
      }
    }
  }

  /// id статуса объявлений для вкладок, которые фильтруются по категории.
  /// ВАЖНО: архив это 8, модерация это 3 (раньше тут было перепутано).
  int _statusIdForTab(int tab) {
    switch (tab) {
      case 0:
        return 1; // активные
      case 1:
        return 2; // неактивные
      case 2:
        return 8; // архив
      case 3:
        return 3; // модерация (бэк отдаёт статусы 3 и 4)
      default:
        return 1;
    }
  }

  /// Текущая загруженная страница вкладки.
  int _pageForTab(int tab) {
    switch (tab) {
      case 0:
        return _activeListingsPage;
      case 1:
        return _inactiveListingsPage;
      case 2:
        return _archiveListingsPage;
      case 3:
        return _moderationListingsPage;
      case 4:
        return _crmListingsPage;
      case 5:
        return _manualListingsPage;
      default:
        return 1;
    }
  }

  /// Сколько всего в этой вкладке, с учётом товаров.
  ///
  /// Число объявлений приходит с сервера, товары добавляем своим числом:
  /// иначе подпись на вкладке не совпадает с тем, что человек видит в
  /// списке, и это сразу читается как ошибка.
  int _tabTotal(int tab) {
    switch (tab) {
      case 4:
        return _crmTotal + _vsegoIzZagruzok;
      case 5:
        return _manualTotal;
      case 0:
        return _activeTotal + _vsegoVProdazhe;
      case 1:
        return _inactiveTotal + _vsegoSnyatyh;
      case 2:
        return _archiveTotal + _vsegoVArhive;
      case 3:
        return _moderationTotal + _vsegoZhdut;
      default:
        return 0;
    }
  }

  /// Подпись вкладки с числом (или без числа, если пусто).
  /// Число берём из meta.total, чтобы показывать реальный тотал, а не
  /// сколько строк уже подгрузилось на экран при ленивой прокрутке.
  String _tabLabel(int tab) {
    const names = {
      4: 'CRM',
      5: 'Все',
      0: 'Активные',
      1: 'Неактивные',
      2: 'Архив',
      3: 'На модерации',
    };
    final name = names[tab] ?? '';
    final total = _tabTotal(tab);
    return total > 0 ? '$name $total' : name;
  }

  /// Загрузить следующую страницу текущей вкладки (ленивая подгрузка).
  Future<void> _loadMoreListings() async {
    if (_isLoadingMore || _currentTabIsLastPage()) return;

    final int tab = _currentTab;

    // Объявления кончились, но товары ещё есть: дальше листаем их.
    if (_obyavleniyaKonchilis(tab) && !_tovaryKonchilis(tab)) {
      if (mounted) {
        setState(() => _isLoadingMore = true);
      }

      try {
        await _podgruzitTovary(tab);
      } catch (_) {
        // Список построен вокруг объявлений, и ронять его из-за товаров
        // нельзя: не достали страницу, значит просто не дорисовали.
      } finally {
        if (mounted) {
          setState(() => _isLoadingMore = false);
        }
      }

      return;
    }

    try {
      final token = HiveService.getUserData('token') as String?;
      if (token == null) return;

      if (mounted) {
        setState(() => _isLoadingMore = true);
      }

      final int nextPage = _pageForTab(tab) + 1;
      final MyAdvertsResponse response;

      if (tab == 4) {
        // CRM — отдельный эндпоинт, и, как первая страница, БЕЗ фильтра
        // (12.10.2026): выборка должна быть той же, иначе вторая страница
        // придёт из другого набора.
        response = await MyAdvertsService.getCrmPublishedList(
          token: token,
          page: nextPage,
          limit: _pageSize,
        );
      } else if (tab == 5) {
        response = await MyAdvertsService.getMyAdverts(
          token: token,
          statusId: 1,
          manualOnly: true,
          page: nextPage,
          limit: _pageSize,
        );
      } else {
        // Активные/неактивные/архив/модерация — по выбранной категории.
        response = await MyAdvertsService.getMyAdverts(
          statusId: _statusIdForTab(tab),
          categoryId: _selectedCategoryId,
          // Первая страница могла прийти по каталогу (категория не выбрана).
          // Без этого вторая приходила без фильтра, и в список подмешивались
          // чужие каталоги (30.09.2026).
          catalogId: _selectedCategoryId == null ? _selectedCatalogId : null,
          token: token,
          page: nextPage,
          limit: _pageSize,
        );
      }

      if (!mounted) return;

      // Номер страницы берём СВОЙ, а не из ответа (28.09.2026). Если сервер
      // пришлёт мету без `current_page`, разбор подставит единицу, счётчик
      // страниц откатится назад, и вкладка начнёт бесконечно запрашивать одну
      // и ту же вторую страницу.
      final int loadedPage = nextPage;

      // Для Активных/Неактивных/Архива/Модерации держим счётчик в синхроне со
      // списком (он по категории). Все/CRM — общий счётчик (_loadTabCounts).
      final int total = response.meta?.total ?? 0;

      setState(() {
        switch (tab) {
          case 0:
            {
              final int added = _appendUnique(_activeListings, response.data);
              _activeListingsPage = loadedPage;
              _activeIsLastPage =
                  _noMorePages(response, _activeListings.length, added: added);
              if (total > 0) _activeTotal = total;
              break;
            }
          case 1:
            {
              final int added = _appendUnique(_inactiveListings, response.data);
              _inactiveListingsPage = loadedPage;
              _inactiveIsLastPage =
                  _noMorePages(response, _inactiveListings.length, added: added);
              if (total > 0) _inactiveTotal = total;
              break;
            }
          case 2:
            {
              final int added = _appendUnique(_archiveListings, response.data);
              _archiveListingsPage = loadedPage;
              _archiveIsLastPage =
                  _noMorePages(response, _archiveListings.length, added: added);
              if (total > 0) _archiveTotal = total;
              break;
            }
          case 3:
            {
              final int added = _appendUnique(_moderationListings, response.data);
              _moderationListingsPage = loadedPage;
              _moderationIsLastPage =
                  _noMorePages(response, _moderationListings.length, added: added);
              if (total > 0) _moderationTotal = total;
              break;
            }
          case 4:
            {
              final int added = _appendUnique(_crmListings, response.data);
              _crmListingsPage = loadedPage;
              _crmIsLastPage =
                  _noMorePages(response, _crmListings.length, added: added);
              if (total > 0) _crmTotal = total;
              break;
            }
          case 5:
            {
              final int added = _appendUnique(_manualListings, response.data);
              _manualListingsPage = loadedPage;
              _manualIsLastPage =
                  _noMorePages(response, _manualListings.length, added: added);
              if (total > 0) _manualTotal = total;
              break;
            }
        }
        _isLoadingMore = false;
      });

      // Экран мог так и не стать прокручиваемым (например, страница пришла
      // короткой) — тогда сразу тянем следующую, иначе подгрузка замрёт.
      _ensureScrollable();
    } catch (e) {
      // log.d('=== Ошибка загрузки дополнительных объявлений: $e');
      if (mounted) {
        setState(() {
          _isLoadingMore = false;
        });
      }
    }
  }

  void _showSortDialog() {
    showDialog(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20),
        child: ResponsesSortDialog(
          currentSort: _currentSort,
          onSortChanged: (newSort) {
            setState(() {
              _currentSort = newSort;
            });
          },
        ),
      ),
    );
  }

  void _showDeleteMultipleDialog() {
    showDialog(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: Colors.transparent,
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: const Color(0xFF1E2732),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  GestureDetector(
                    onTap: () => Navigator.pop(context),
                    child: const Icon(Icons.close, color: Colors.white),
                  ),
                ],
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const SizedBox(width: 24),
                  const Text(
                    'Удалить публикации',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 22),
              Row(
                children: [
                  RichText(
                    text: const TextSpan(
                      style: TextStyle(color: Colors.white, fontSize: 14),
                      children: [
                        TextSpan(
                          text: 'Внимание: ',
                          style: TextStyle(color: Color(0xFFE8FF00)),
                        ),
                        TextSpan(
                          text: 'если вы хотите\nудалить выбранные публикации.',
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  const Text(
                    'Подтвердите действие',
                    style: TextStyle(color: Colors.white54, fontSize: 14),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  GestureDetector(
                    onTap: () => Navigator.pop(context),
                    child: const Text(
                      'Отмена',
                      style: TextStyle(
                        color: Colors.white,
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  ),
                  const SizedBox(width: 20),
                  SizedBox(
                    height: 40,
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: Color(0xFF00B7FF)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      onPressed: () {
                        _deleteSelected();
                        Navigator.pop(context);
                      },
                      child: const Text(
                        'Подтвердить',
                        style: TextStyle(color: Color(0xFF00B7FF)),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<ConnectivityBloc, ConnectivityState>(
      listener: (context, connectivityState) {
        if (connectivityState is ConnectedState) {
          Future.delayed(const Duration(milliseconds: 500), () {
            if (mounted) {
              _loadAdvertMetadata();
            }
          });
        }
      },
      child: BlocBuilder<ConnectivityBloc, ConnectivityState>(
        builder: (context, connectivityState) {
          if (connectivityState is DisconnectedState) {
            return NoInternetScreen(
              onRetry: () {
                context.read<ConnectivityBloc>().add(
                  const CheckConnectivityEvent(),
                );
              },
            );
          }

          return BlocListener<NavigationBloc, NavigationState>(
            listener: (context, state) {
              if (state is NavigationToProfile ||
                  state is NavigationToHome ||
                  state is NavigationToFavorites ||
                  state is NavigationToMessages) {
                context.read<NavigationBloc>().executeNavigation(context);
              }
            },
            listenWhen: (previous, current) =>
                current is NavigationToProfile ||
                current is NavigationToHome ||
                current is NavigationToFavorites ||
                current is NavigationToMessages,
            child: Scaffold(
              extendBody: true,
              backgroundColor: primaryBackground,
              body: SafeArea(
                bottom: false,
                child: ListView(
                  controller: _outerScrollController,
                  children: [
                    // ───── Header ─────
                    Padding(
                      padding: const EdgeInsets.only(bottom: 20, right: 25),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          GestureDetector(
                            onTap: () => Navigator.of(context).pop(),
                            child: const Header(),
                          ),
                          const Spacer(),
                        ],
                      ),
                    ),

                    // ───── Back / Cancel ─────
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 25),
                      child: Row(
                        children: [
                          GestureDetector(
                            onTap: () {
                            if (_isSelectionMode) {
                              // Если режим выбора активен - отменяем выбор
                              setState(() {
                                _isSelectionMode = false;
                                _selectedListingIds.clear();
                                _selectAllChecked = false;
                              });
                            } else {
                              // Иначе возвращаемся на предыдущий экран
                              Navigator.pop(context);
                            }
                            },
                            // Нажатие на всю строку, а не только на стрелку: попасть пальцем
                            // в иконку шириной 16 точек трудно, а заголовок рядом читается
                            // как часть той же кнопки «назад».
                            behavior: HitTestBehavior.opaque,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.arrow_back_ios,
                                  color: Color.fromARGB(255, 255, 255, 255),
                                  size: 16,
                                ),
                                const SizedBox(width: 8),
                                const Text(
                                  'Активные / Неактивные',
                                  style: TextStyle(
                                    color: Color.fromARGB(255, 255, 255, 255),
                                    fontSize: 18,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Spacer(),
                          GestureDetector(
                            onTap: _showSortDialog,
                            child: const Icon(
                              Icons.swap_vert,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 10),

                    // ───── Catalog ─────
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 25),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Каталог',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 6),
                          if (_isLoadingMetadata)
                            _buildCatalogSkeleton()
                          else if (_visibleCatalogs.isEmpty)
                            const Center(
                              child: Text(
                                'Каталоги не найдены',
                                style: TextStyle(
                                  color: Colors.white54,
                                  fontSize: 14,
                                ),
                              ),
                            )
                          else
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: List.generate(
                                  _visibleCatalogs.length,
                                  (index) => Padding(
                                    padding: EdgeInsets.only(
                                      right:
                                          index < _visibleCatalogs.length - 1
                                          ? 8
                                          : 0,
                                    ),
                                    child: _catalogButton(
                                      _visibleCatalogs[index].name,
                                      _selectedCatalogIndex == index,
                                      onPressed: () {
                                        // Категории выбранного каталога под
                                        // текущую вкладку.
                                        final categories =
                                            _categoriesInCatalogForTab(
                                              _visibleCatalogs[index],
                                              _currentTab,
                                            );
                                        setState(() {
                                          // Выбор человека: дальше не уводим
                                          // его в недвижимость на «Активных».
                                          _chelovekVybralKatalog = true;
                                          _selectedCatalogIndex = index;
                                          _selectedCatalogId =
                                              _visibleCatalogs[index].catalogId;
                                          _advertMetaCategories = categories;
                                          _selectedCategoryIndex = 0;
                                          _selectedCategoryId = categories.isEmpty
                                              ? null
                                              : categories[0].categoryId;
                                        });
                                        // Загрузить объявления первой категории нового каталога
                                        if (_selectedCategoryId != null) {
                                          _loadListingsByCategory(
                                            _selectedCategoryId!,
                                          );
                                        }
                                      },
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 10),

                    // ───── Categories ─────
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 25),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Категории',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 6),
                          if (_isLoadingMetadata)
                            _buildCategoriesSkeleton()
                          else if (_advertMetaCategories.isEmpty)
                            const Center(
                              child: Text(
                                'Категории не найдены',
                                style: TextStyle(
                                  color: Colors.white54,
                                  fontSize: 14,
                                ),
                              ),
                            )
                          else
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: List.generate(
                                  _advertMetaCategories.length,
                                  (index) => Padding(
                                    padding: EdgeInsets.only(
                                      right:
                                          index <
                                              _advertMetaCategories.length - 1
                                          ? 8
                                          : 0,
                                    ),
                                    child: _catalogButton(
                                      _advertMetaCategories[index].name,
                                      _selectedCategoryIndex == index,
                                      onPressed: () {
                                        final categoryId =
                                            _advertMetaCategories[index]
                                                .categoryId;
                                        setState(() {
                                          _selectedCategoryIndex = index;
                                          // Обновить ID категории для фильтрации
                                          _selectedCategoryId = categoryId;
                                        });
                                        // Загрузить объявления для выбранной категории
                                        _loadListingsByCategory(categoryId);
                                      },
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 10),

                    // ───── Tabs ─────
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 25),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    GestureDetector(
                                      onTap: () =>
                                          _onTabChanged(4),
                                      child: Text(
                                        _tabLabel(4),
                                        style: TextStyle(
                                          color: _currentTab == 4
                                              ? accentColor
                                              : Colors.white,
                                          fontSize: 14,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 16),
                                    GestureDetector(
                                      onTap: () =>
                                          _onTabChanged(5),
                                      child: Text(
                                        _tabLabel(5),
                                        style: TextStyle(
                                          color: _currentTab == 5
                                              ? accentColor
                                              : Colors.white,
                                          fontSize: 14,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 16),
                                    GestureDetector(
                                      onTap: () =>
                                          _onTabChanged(0),
                                      child: Text(
                                        _tabLabel(0),
                                        style: TextStyle(
                                          color: _currentTab == 0
                                              ? accentColor
                                              : Colors.white,
                                          fontSize: 14,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 16),
                                    GestureDetector(
                                      onTap: () =>
                                          _onTabChanged(1),
                                      child: Text(
                                        _tabLabel(1),
                                        style: TextStyle(
                                          color: _currentTab == 1
                                              ? accentColor
                                              : Colors.white,
                                          fontSize: 14,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 16),
                                    GestureDetector(
                                      onTap: () =>
                                          _onTabChanged(2),
                                      child: Text(
                                        _tabLabel(2),
                                        style: TextStyle(
                                          color: _currentTab == 2
                                              ? accentColor
                                              : Colors.white,
                                          fontSize: 14,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 16),
                                    GestureDetector(
                                      onTap: () =>
                                          _onTabChanged(3),
                                      child: Text(
                                        _tabLabel(3),
                                        style: TextStyle(
                                          color: _currentTab == 3
                                              ? accentColor
                                              : Colors.white,
                                          fontSize: 14,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 9),
                                Stack(
                                  children: [
                                    Container(
                                      height: 1,
                                      width: _getTabsTotalWidth(),
                                      color: Colors.white24,
                                    ),
                                    AnimatedPositioned(
                                      duration:
                                          const Duration(milliseconds: 200),
                                      left: _getTabPosition(_currentTab),
                                      child: Container(
                                        height: 2,
                                        width: _getTabWidth(_currentTab),
                                        color: accentColor,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 5),

                    // ───── Select all section ─────
                    if (_isSelectionMode)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 25),
                        child: Row(
                          children: [
                            CustomCheckbox(
                              value: _selectAllChecked,
                              onChanged: (value) {
                                setState(() {
                                  _selectAllChecked = value;
                                  if (_selectAllChecked) {
                                    // Select all listings from current tab
                                    final currentListings =
                                        _getCurrentTabListings();
                                    _selectedListingIds.addAll(
                                      currentListings.map((l) => l.id),
                                    );
                                  } else {
                                    _selectedListingIds.clear();
                                  }
                                });
                              },
                            ),
                            const SizedBox(width: 8),
                            const Text(
                              'Выбрать все',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 15,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const Spacer(),
                            if (_selectedListingIds.isNotEmpty) ...[
                              if (_currentTab != 3) ...[
                                GestureDetector(
                                  onTap: () {
                                    _moveToArchive();
                                  },
                                  child: Text(
                                    _currentTab == 2 ? 'Из архива' : 'В архив',
                                    style: const TextStyle(
                                      color: accentColor,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Container(
                                  width: 1,
                                  height: 19,
                                  color: Colors.grey.withValues(alpha: 0.5),
                                ),
                                const SizedBox(width: 10),
                              ],
                              GestureDetector(
                                onTap: () {
                                  _showDeleteMultipleDialog();
                                },
                                child: const Text(
                                  'Удалить',
                                  style: TextStyle(
                                    color: Color(0xFFFF3B30),
                                    fontSize: 14,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),

                    // ───── Content ─────
                    _buildTabContent(),
                    SizedBox(
                      height: bottomNavHeight + bottomNavPaddingBottom + 16,
                    ),
                  ],
                ),
              ),
              bottomNavigationBar: BottomNavigation(
                onItemSelected: (index) {
                  if (index == 3) {
                    // Shopping cart icon
                    context.read<NavigationBloc>().add(
                      NavigateToMyPurchasesEvent(),
                    );
                  } else {
                    context.read<NavigationBloc>().add(
                      SelectNavigationIndexEvent(index),
                    );
                  }
                },
              ),
            ),
          );
        },
      ),
    );
  }

  // ─────────────────────────────────────────────
  // ACTIVE TAB
  // ─────────────────────────────────────────────

  Widget _activeTab() {
    // Вкладка «Активные» = активные объявления выбранной категории (статус 1).
    // Бэк в этом списке уже отдаёт и ручные, и фидовые активные, поэтому
    // отдельно подмешивать CRM не нужно (иначе счётчик задваивался и не
    // совпадал с сайтом, плюс ломалась ленивая подгрузка). Опубликованные
    // из фида отдельно доступны на вкладке «CRM».
    final filteredListings = _activeListings;

    // Пусто только тогда, когда нет ни объявлений, ни товаров: иначе человек
    // с одними товарами видел бы надпись «Активные пусты» над своим же
    // списком.
    if (filteredListings.isEmpty && _tovaryVProdazhe.isEmpty) {
      return _emptyTab(
        'assets/messages/non.png',
        'Активные пусты',
        'У вас нет активных объявлений,\nкак только вы добавите\nобъявление оно тут появится',
      );
    }

    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification is ScrollEndNotification) {
          final metrics = notification.metrics;
          if (metrics.pixels == metrics.maxScrollExtent &&
              !_activeIsLastPage &&
              !_isLoadingMore) {
            _loadMoreListings();
          }
        }
        return false;
      },
      child: ListView(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 3, 16, 16),
        children: [
          for (int i = 0; i < filteredListings.length; i++) ...[
            _listingCard(filteredListings[i], 0),
            if (i < filteredListings.length - 1) const SizedBox(height: 10),
          ],

          // Товары в продаже: дорисовываются следом за объявлениями.
          ..._tovaryVkladki(_tovaryVProdazhe),

          // Индикатор подгрузки
          if (_isLoadingMore) ...[
            const SizedBox(height: 16),
            const Center(
              child: SizedBox(
                height: 20,
                width: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF00B7FF)),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ─────────────────────────────────────────────
  // INACTIVE TAB
  // ─────────────────────────────────────────────

  Widget _inactiveTab() {
    final filteredListings = _inactiveListings;

    // Пусто только когда нет ни объявлений, ни снятых товаров.
    if (filteredListings.isEmpty && _tovarySnyatye.isEmpty) {
      return _emptyTab(
        'assets/messages/non.png',
        'Неактивные пусты',
        'У вас нет неактивных объявлений,\nкак только вы деактивируете\nобъявление оно тут появится',
      );
    }

    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification is ScrollEndNotification) {
          final metrics = notification.metrics;
          if (metrics.pixels == metrics.maxScrollExtent &&
              !_inactiveIsLastPage &&
              !_isLoadingMore) {
            _loadMoreListings();
          }
        }
        return false;
      },
      child: ListView(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
        children: [
          for (int i = 0; i < filteredListings.length; i++) ...[
            _listingCard(filteredListings[i], 1),
            if (i < filteredListings.length - 1) const SizedBox(height: 10),
          ],

          // Товары, снятые с продажи.
          ..._tovaryVkladki(_tovarySnyatye),

          // Индикатор подгрузки
          if (_isLoadingMore) ...[
            const SizedBox(height: 16),
            const Center(
              child: SizedBox(
                height: 20,
                width: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF00B7FF)),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ─────────────────────────────────────────────
  // ARCHIVE TAB
  // ─────────────────────────────────────────────

  Widget _archiveTab() {
    final filteredListings = _archiveListings;

    // Пусто только когда нет ни объявлений, ни товаров в архиве.
    if (filteredListings.isEmpty && _tovaryVArhive.isEmpty) {
      return _emptyTab(
        'assets/messages/non.png',
        'Архив пуст',
        'У вас нет объявлений в архиве,\nкак только вы перенесете\nобъявления они будут тут',
      );
    }

    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification is ScrollEndNotification) {
          final metrics = notification.metrics;
          if (metrics.pixels == metrics.maxScrollExtent &&
              !_archiveIsLastPage &&
              !_isLoadingMore) {
            _loadMoreListings();
          }
        }
        return false;
      },
      child: ListView(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          for (int i = 0; i < filteredListings.length; i++) ...[
            _listingCard(filteredListings[i], 2),
            if (i < filteredListings.length - 1) const SizedBox(height: 10),
          ],

          // Товары, ушедшие в архив (25.12.2026).
          ..._tovaryVkladki(_tovaryVArhive),

          // Индикатор подгрузки
          if (_isLoadingMore) ...[
            const SizedBox(height: 16),
            const Center(
              child: SizedBox(
                height: 20,
                width: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF00B7FF)),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ─────────────────────────────────────────────
  // MODERATION TAB
  // ─────────────────────────────────────────────


  // ─────────────────────────────────────────────
  // CRM TAB (объявления с фида на модерации)
  // ─────────────────────────────────────────────

  Widget _crmTab() {
    if (_crmLoading) {
      return _buildTabContentSkeleton();
    }

    final filteredListings = _crmListings;

    // Пусто только когда нет ни объявлений из фида, ни товаров из загрузок.
    if (filteredListings.isEmpty && _tovaryIzZagruzok.isEmpty) {
      return _emptyTab(
        'assets/messages/non.png',
        'CRM пусто',
        'Здесь появятся опубликованные\nобъявления из фида.\nОпубликуйте их на экране предпросмотра',
      );
    }

    // Карточки рендерим со стилем «Активные» (tabIndex 0) — те же кнопки и логика.
    // Подгрузка следующих страниц идёт через внешний скролл (_onOuterScroll).
    return ListView(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      children: [
        for (int i = 0; i < filteredListings.length; i++) ...[
          _listingCard(filteredListings[i], 0),
          if (i < filteredListings.length - 1) const SizedBox(height: 10),
        ],

        // Товары, приехавшие загрузкой: эта вкладка про происхождение, а
        // не про состояние, и прайс сюда относится так же, как фид.
        ..._tovaryVkladki(_tovaryIzZagruzok),

        if (_isLoadingMore) ..._loadingMoreIndicator(),
      ],
    );
  }

  /// Вкладка «Все» — активные объявления, созданные ВРУЧНУЮ (без фидовых).
  Widget _allTab() {
    if (_manualLoading) {
      return _buildTabContentSkeleton();
    }

    final filteredListings = _manualListings;

    if (filteredListings.isEmpty) {
      return _emptyTab(
        'assets/messages/non.png',
        'Пусто',
        'Здесь появятся активные объявления,\nсозданные вручную.',
      );
    }

    // Карточки рендерим со стилем «Активные» (tabIndex 0).
    // Подгрузка следующих страниц идёт через внешний скролл (_onOuterScroll).
    return ListView(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      children: [
        for (int i = 0; i < filteredListings.length; i++) ...[
          _listingCard(filteredListings[i], 0),
          if (i < filteredListings.length - 1) const SizedBox(height: 10),
        ],
        if (_isLoadingMore) ..._loadingMoreIndicator(),
      ],
    );
  }

  /// Индикатор подгрузки следующей страницы (крутилка внизу списка).
  List<Widget> _loadingMoreIndicator() {
    return const [
      SizedBox(height: 16),
      Center(
        child: SizedBox(
          height: 20,
          width: 20,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF00B7FF)),
          ),
        ),
      ),
    ];
  }

  Widget _moderationTab() {
    final filteredListings = _moderationListings;

    // Пусто только когда нет ни объявлений, ни товаров, ждущих публикации.
    if (filteredListings.isEmpty && _tovaryZhdut.isEmpty) {
      return _emptyTab(
        'assets/messages/non.png',
        'На модерации пусто',
        'У вас нет объявлений на модерации,\nкак только вы отправите\nобъявление оно тут появится',
      );
    }

    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification is ScrollEndNotification) {
          final metrics = notification.metrics;
          if (metrics.pixels == metrics.maxScrollExtent &&
              !_moderationIsLastPage &&
              !_isLoadingMore) {
            _loadMoreListings();
          }
        }
        return false;
      },
      child: ListView(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          for (int i = 0; i < filteredListings.length; i++) ...[
            _listingCard(filteredListings[i], 3),
            if (i < filteredListings.length - 1) const SizedBox(height: 10),
          ],

          // Товары, ждущие публикации: приехали прайсом и ещё не выставлены.
          ..._tovaryVkladki(_tovaryZhdut),

          // Индикатор подгрузки
          if (_isLoadingMore) ...[
            const SizedBox(height: 16),
            const Center(
              child: SizedBox(
                height: 20,
                width: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF00B7FF)),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ─────────────────────────────────────────────
  // LISTING CARD
  // ─────────────────────────────────────────────

  Widget _listingCard(UserAdvert advert, int tabIndex) {
    final isSelected = _selectedListingIds.contains(advert.id);

    return GestureDetector(
      onLongPress: () {
        setState(() {
          _isSelectionMode = true;
          _selectedListingIds.add(advert.id);
        });
      },
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: formBackground,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // image + info
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_isSelectionMode)
                  CustomCheckbox(
                    value: isSelected,
                    onChanged: (value) {
                      setState(() {
                        if (value) {
                          _selectedListingIds.add(advert.id);
                        } else {
                          _selectedListingIds.remove(advert.id);
                          // Выйти из режима выбора если ничего не выбрано
                          if (_selectedListingIds.isEmpty) {
                            _isSelectionMode = false;
                            _selectAllChecked = false;
                          }
                        }
                        _selectAllChecked = false;
                      });
                    },
                  ),
                if (_isSelectionMode) const SizedBox(width: 12),
                GestureDetector(
                  onTap: () {
                    // Создаем базовый Listing из UserAdvert для отображения
                    final listing = Listing(
                      id: advert.id.toString(),
                      imagePath:
                          advert.thumbnail ?? "assets/home_page/image.png",
                      images: advert.thumbnail != null
                          ? [advert.thumbnail!]
                          : [],
                      title: advert.name ?? "Без названия",
                      price: advert.price ?? "0",
                      location: advert.address ?? "",
                      date: advert.createdAt ?? "",
                      isFavorited: false,
                      sellerName: "",
                      sellerAvatar: "",
                      sellerRegistrationDate: "",
                      description: "",
                      characteristics: {},
                      userId: null,
                    );

                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) =>
                            MyListingsPropertyDetailsScreen(listing: listing),
                      ),
                    );
                  },
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: advert.thumbnail != null
                        ? Image.network(
                            advert.thumbnail!,
                            width: 72,
                            height: 72,
                            fit: BoxFit.cover,
                            errorBuilder: (context, error, stackTrace) {
                              return Container(
                                width: 72,
                                height: 72,
                                color: Colors.grey[800],
                                child: const Icon(
                                  Icons.image_not_supported,
                                  color: Colors.white54,
                                ),
                              );
                            },
                          )
                        : Container(
                            width: 72,
                            height: 72,
                            color: Colors.grey[800],
                            child: const Icon(
                              Icons.image,
                              color: Colors.white54,
                            ),
                          ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        advert.name ?? "Без названия",
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Flexible(
                            child: Text(
                              _formatPriceWithRuble(advert.price ?? "0"),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          // Значок «Ai» только там, где ИИ РЕАЛЬНО переписал
                          // заголовок/описание (ai_rewritten). Если у объявления
                          // сгенерировано лишь SEO (а текст оригинальный из фида
                          // или ручной), значок не показываем.
                          if (advert.aiRewritten == true) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                border: Border.all(color: accentColor),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                'Ai',
                                style: TextStyle(
                                  color: accentColor,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        advert.address ?? "",
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white54,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),

            const Divider(color: Colors.white24, height: 24),

            if (tabIndex == 4) ...[
              Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      onTap: () => _publishFromCrm(advert),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: Colors.transparent,
                          border: Border.all(
                            color: const Color(0xFF00D084),
                            width: 1.5,
                          ),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Text(
                          'Опубликовать',
                          style: TextStyle(
                            color: Color(0xFF00D084),
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: GestureDetector(
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => DynamicFilter(
                              categoryId: _selectedCategoryId ?? 2,
                              advertId: advert.id,
                            ),
                          ),
                        );
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: Colors.transparent,
                          border: Border.all(
                            color: const Color(0xFF00B7FF),
                            width: 1.5,
                          ),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Text(
                          'Редактировать',
                          style: TextStyle(
                            color: Color(0xFF00B7FF),
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
            ],

            if (tabIndex == 3) ...[
              const Center(
                child: Text(
                  'Объявление находится на модерации. В течении 24 часов администрация проверит ваше объявление',
                  textAlign: TextAlign.start,
                  style: TextStyle(color: Colors.white54, fontSize: 16),
                ),
              ),
              const SizedBox(height: 5),
              Row(
                children: [
                  Expanded(
                    child: _actionButton('Поддержка Лидле', Colors.white),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _actionButton(
                      'Редактировать',
                      accentColor,
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => DynamicFilter(
                              categoryId: _selectedCategoryId ?? 2,
                              advertId: advert.id,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
            ] else if (tabIndex != 4) ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // При нуле значение не показываем (пусто после двоеточия),
                        // число появляется, как только счётчик вырос.
                        // «Просмотров» = показы карточки в выдаче (главная, лента
                        // категории, фильтр, поиск). «Переходов» = открытия карточки.
                        Text(
                          'Просмотров: ${(advert.viewsCount ?? 0) == 0 ? "" : advert.viewsCount}',
                          style: const TextStyle(color: Colors.white54, fontSize: 13),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Переходов: ${(advert.clickCount ?? 0) == 0 ? "" : advert.clickCount}',
                          style: const TextStyle(color: Colors.white54, fontSize: 13),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Поделились: ${(advert.shareCount ?? 0) == 0 ? "" : advert.shareCount}',
                          style: const TextStyle(color: Colors.white54, fontSize: 13),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Звонки: ${(advert.callCount ?? 0) == 0 ? "" : advert.callCount}',
                          style: const TextStyle(color: Colors.white54, fontSize: 13),
                        ),
                        const SizedBox(height: 4),
                        // «Написали» — сколько человек написали (сообщения).
                        Text(
                          'Написали: ${(advert.messageCount ?? 0) == 0 ? "" : advert.messageCount}',
                          style: const TextStyle(color: Colors.white54, fontSize: 13),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Контакты: ${(advert.contactCount ?? 0) == 0 ? "" : advert.contactCount}',
                          style: const TextStyle(color: Colors.white54, fontSize: 13),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Избранные: ${(advert.favoritesCount ?? 0) == 0 ? "" : advert.favoritesCount}',
                          style: const TextStyle(color: Colors.white54, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  // QR код
                  GestureDetector(
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => AdvertQrScreen(
                            advertId: advert.id,
                            advertTitle: advert.name ?? "Объявление",
                            advertPrice: advert.price ?? "0",
                          ),
                        ),
                      );
                    },
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.white12,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Column(
                        children: [
                          Icon(
                            Icons.qr_code,
                            color: accentColor,
                            size: 24,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'QR код',
                            style: TextStyle(
                              color: accentColor,
                              fontSize: 10,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 16),

              if (tabIndex == 0) ...[
                Row(
                  children: [
                    Expanded(
                      child: _actionButton(
                        'Деактивировать',
                        yellowColor,
                        onPressed: () {
                          _deactivateAdvert(advert.id);
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _actionButton(
                        'Редактировать',
                        accentColor,
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => DynamicFilter(
                                categoryId: _selectedCategoryId ?? 2,
                                advertId: advert.id,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ],

              if (tabIndex == 1)
                Row(
                  children: [
                    Expanded(
                      child: _actionButton(
                        'Активировать',
                        greenColor,
                        onPressed: () {
                          _activateAdvert(advert.id);
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _actionButton(
                        'Редактировать',
                        accentColor,
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => DynamicFilter(
                                categoryId: _selectedCategoryId ?? 2,
                                advertId: advert.id,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              if (tabIndex == 2)
                Row(
                  children: [
                    Expanded(
                      child: _actionButton(
                        'Активировать',
                        greenColor,
                        onPressed: () {
                          _activateAdvert(advert.id);
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _actionButton(
                        'Редактировать',
                        accentColor,
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => DynamicFilter(
                                categoryId: _selectedCategoryId ?? 2,
                                advertId: advert.id,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),

              const SizedBox(height: 12),

              Row(
                children: [
                  Expanded(
                    child: _actionButton(
                      'Наружная реклама',
                      Colors.white,
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) =>
                                const OutdoorAdvertisingScreen(),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _actionButton(
                      'Внутренняя реклама',
                      Colors.white,
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) =>
                                const IndoorAdvertisingScreen(),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────
  // BUTTON
  // ─────────────────────────────────────────────

  Widget _actionButton(String title, Color color, {VoidCallback? onPressed}) {
    return SizedBox(
      height: 39,
      width: double.infinity,
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          side: BorderSide(color: color),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          padding: EdgeInsets.symmetric(horizontal: 8),
        ),
        onPressed: onPressed ?? () {},
        child: Text(
          title,
          style: TextStyle(
            color: color,
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────
  // CATALOG BUTTON
  // ─────────────────────────────────────────────

  Widget _catalogButton(
    String title,
    bool isActive, {
    required VoidCallback onPressed,
  }) {
    return SizedBox(
      height: 34,
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          side: BorderSide(color: isActive ? accentColor : Colors.white),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        onPressed: onPressed,
        child: Text(
          title,
          style: TextStyle(
            color: isActive ? accentColor : Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────
  // BUILD TAB CONTENT
  // ─────────────────────────────────────────────

  Widget _buildTabContent() {
    // Показываем skeleton при загрузке метаданных ИЛИ объявлений
    if (_isLoadingMetadata || _listingsLoading) {
      return _buildTabContentSkeleton();
    }

    switch (_currentTab) {
      case 0:
        return _activeTab();
      case 1:
        return _inactiveTab();
      case 2:
        return _archiveTab();
      case 3:
        return _moderationTab();
      case 4:
        return _crmTab();
      case 5:
        return _allTab();
      default:
        return _activeTab();
    }
  }

  // ─────────────────────────────────────────────
  // HELPER METHODS
  // ─────────────────────────────────────────────

  double _getTextWidth(String text) {
    final textPainter = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(fontSize: 14, fontFamily: 'SF Pro Display'),
      ),
      maxLines: 1,
      textDirection: TextDirection.ltr,
    )..layout();
    return textPainter.width;
  }

/// Суммарная ширина всех вкладок с отступами — для линии-фона под ними.
  double _getTabsTotalWidth() {
    double total = 0;
    for (final idx in _tabVisualOrder) {
      total += _getTabWidth(idx) + 16;
    }
    return total;
  }

  
  // Визуальный порядок вкладок слева направо (по индексам):
  // CRM(4), Все(5), Активные(0), Неактивные(1), Архив(2), На модерации(3)
  static const List<int> _tabVisualOrder = [4, 5, 0, 1, 2, 3];

  double _getTabPosition(int tabIndex) {
    double position = 0;
    for (final idx in _tabVisualOrder) {
      if (idx == tabIndex) break;
      position += _getTabWidth(idx) + 16;
    }

    // Индивидуальная подстройка каждой вкладки.
    // Отрицательное значение двигает подчёркивание ЛЕВЕЕ,
    // положительное — ПРАВЕЕ. Подбери числа под свой экран.
    switch (tabIndex) {
      case 4: // CRM
        position += 0;
        break;
      case 5: // Все
        position -= 0;
        break;
      case 0: // Активные
        position -= 0;
        break;
      case 1: // Неактивные
        position -= -5;
        break;
      case 2: // Архив
        position -= -8;
        break;
      case 3: // На модерации
        position -= -8;
        break;
    }

    return position;
  }

  double _getTabWidth(int tabIndex) {
    if (tabIndex < 0 || tabIndex > 5) return 0;
    return _getTextWidth(_tabLabel(tabIndex));
  }

  List<UserAdvert> _getCurrentTabListings() {
    switch (_currentTab) {
      case 0:
        return _activeListings;
      case 1:
        return _inactiveListings;
      case 2:
        return _archiveListings;
      case 3:
        return _moderationListings;
      case 4:
        return _crmListings;
      case 5:
        return _manualListings;
      default:
        return _activeListings;
    }
  }

  /// Перенести выбранные объявления в архив (или вернуть из архива в активные).
  ///
  /// Раньше метод только переставлял объявления между локальными списками и
  /// НЕ обращался к серверу, поэтому смена статуса не сохранялась: после любой
  /// перезагрузки списка объявления возвращались обратно, а счётчики не сходились.
  /// Теперь для каждого выбранного объявления вызываем updateAdvertStatus
  /// (статус 8 — архив; из вкладки «Архив» возвращаем в активные, статус 1),
  /// а затем перечитываем все списки с сервера через _refreshAfterMutation().
  ///
  /// ВАЖНО про id статусов (см. документацию API):
  /// 1 = active, 2 = inactive, 3 = pending_moderation, 8 = archived.
  /// Архив это 8, а НЕ 3. Отправка 3 переводила бы объявление на модерацию,
  /// такой переход бэк отклоняет (422), а клиент 422 глотает молча — из-за
  /// этого кнопка «В архив» раньше не давала видимого эффекта.
  Future<void> _moveToArchive() async {
    if (_selectedListingIds.isEmpty) return;

    final token = HiveService.getUserData('token') as String?;
    if (token == null) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Токен не найден')));
      }
      return;
    }

    // Из вкладки «Архив» (2) возвращаем в активные (статус 1),
    // из остальных вкладок отправляем в архив (статус 8).
    final int targetStatusId = _currentTab == 2 ? 1 : 8;
    final ids = _selectedListingIds.toList();

    // Сразу выходим из режима выбора, чтобы UI не завис в выделении.
    setState(() {
      _selectedListingIds.clear();
      _selectAllChecked = false;
      _isSelectionMode = false;
    });

    try {
      // Меняем статус на сервере для каждого выбранного объявления.
      for (final id in ids) {
        await MyAdvertsService.updateAdvertStatus(
          advertId: id,
          statusId: targetStatusId,
          token: token,
        );
      }

      // Перечитываем ВСЕ списки и счётчики с сервера.
      await _refreshAfterMutation();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              targetStatusId == 1
                  ? 'Возвращено из архива'
                  : 'Перенесено в архив',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Ошибка: $e')));
      }
    }
  }

  void _deleteSelected() async {
    if (_selectedListingIds.isEmpty) return;

    try {
      final token = HiveService.getUserData('token') as String?;
      if (token == null) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('Токен не найден')));
        }
        return;
      }

      // Удаляем ВСЕ выбранные объявления на сервере
      for (final advertId in _selectedListingIds) {
        await MyAdvertsService.deleteAdvert(advertId: advertId, token: token);
      }

      // После успешного удаления на сервере - обновляем ВСЕ списки и счётчики.
      await _refreshAfterMutation();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Объявления успешно удалены')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Ошибка удаления: $e')));
      }
    }
  }

  /// Полностью обновить ВСЕ списки и счётчики после смены статуса объявления
  /// (актив/деактив/архив/удаление/публикация из CRM).
  ///
  /// Раньше после активации/деактивации перезагружались только вкладки по
  /// каталогу (актив/неактив/архив/модерация) через _loadListingsByCategory.
  /// А вкладки «Все» (_manualListings) и «CRM» (_crmListings) грузились только
  /// один раз в initState, поэтому их содержимое и счётчики оставались старыми
  /// до полного перезахода в аккаунт. Из-за этого объявление после включения
  /// «висело» в Активных, но не появлялось в «Все», а счётчики не сходились.
  /// Теперь обновляем всё разом.
  Future<void> _refreshAfterMutation() async {
    // Общие счётчики вкладок пересчитываем после смены статуса объявления.
    _loadTabCounts();
    // _loadListingsByCategory/_loadListingsByCatalog обновляют сразу все шесть
    // списков (включая «CRM» и «Все») с текущим фильтром по категории.
    if (_selectedCategoryId != null) {
      await _loadListingsByCategory(_selectedCategoryId!);
    } else if (_selectedCatalogId != null) {
      await _loadListingsByCatalog(_selectedCatalogId!);
    } else {
      await Future.wait([_loadManualListings(), _loadCrmListings()]);
    }
  }

  /// Активировать объявление
  void _activateAdvert(int advertId) async {
    try {
      final token = HiveService.getUserData('token') as String?;
      if (token == null) return;

      await MyAdvertsService.activateAdvert(advertId: advertId, token: token);

      // Обновляем ВСЕ списки и счётчики (включая «Все» и «CRM»).
      await _refreshAfterMutation();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Объявление активировано')),
        );
      }
    } catch (e) {
      // log.d('Ошибка активации: $e');
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Ошибка: $e')));
      }
    }
  }

  /// Деактивировать объявление
  void _deactivateAdvert(int advertId) async {
    try {
      final token = HiveService.getUserData('token') as String?;
      if (token == null) return;

      await MyAdvertsService.deactivateAdvert(advertId: advertId, token: token);

      // Обновляем ВСЕ списки и счётчики (включая «Все» и «CRM»).
      await _refreshAfterMutation();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Объявление деактивировано')),
        );
      }
    } catch (e) {
      // log.d('Ошибка деактивации: $e');
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Ошибка: $e')));
      }
    }
  }

  // ─────────────────────────────────────────────
  // EMPTY TAB
  // ─────────────────────────────────────────────

  /*
   * КАРТОЧКА ТОВАРА В ОБЩЕМ СПИСКЕ (25.12.2026).
   *
   * Похожа на карточку объявления, но проще: у товара нет ни адреса, ни
   * откликов, зато есть остаток и точка продаж. Пометка «товар» нужна,
   * чтобы человек понимал, почему карточка ведёт себя иначе: нажатие
   * открывает карточку товара, а не объявления.
   */
  Widget _kartochkaTovara(Map<String, dynamic> tovar) {
    final nomer = tovar['id'] is int
        ? tovar['id'] as int
        : int.tryParse('${tovar['id']}');

    final nazvanie = '${tovar['name'] ?? ''}'.trim();
    final tochka = '${tovar['shop']?['name'] ?? ''}'.trim();
    final vProdazhe = '${tovar['status'] ?? ''}' == '1';

    // Архив: маркированный товар кончился (25.12.2026). Кнопки у такой
    // карточки другие, и пометка тоже своя.
    final vArhive = '${tovar['status'] ?? ''}' == '3';

    final ostatok = tovar['stock_quantity'] is int
        ? tovar['stock_quantity'] as int
        : int.tryParse('${tovar['stock_quantity']}');

    int chislo(String klyuch) {
      final znachenie = tovar[klyuch];

      return znachenie is int
          ? znachenie
          : int.tryParse('${znachenie ?? ''}') ?? 0;
    }

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: formBackground,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Картинка и сведения. Нажатие открывает карточку товара, как у
          // объявления нажатие открывает объявление.
          GestureDetector(
            onTap: nomer == null ? null : () => _otkrytTovar(nomer),
            behavior: HitTestBehavior.opaque,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _kartinkaTovara(tovar),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        nazvanie.isEmpty ? 'Без названия' : nazvanie,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _cenaTovara(tovar),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF6C64B)
                                  .withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: const Text(
                              'товар',
                              style: TextStyle(
                                color: Color(0xFFF6C64B),
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),

                          // Пометка архива (25.12.2026): вкладка «Архив»
                          // говорит об этом сама, а вот в «CRM» и в поиске
                          // архивная карточка стоит рядом с обычными.
                          if (vArhive) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(
                                  0xFF7F8EA1,
                                ).withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: const Text(
                                'в архиве',
                                style: TextStyle(
                                  color: Color(0xFFBCC7D4),
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                          ],

                          Expanded(
                            child: Text(
                              [
                                if (nomer != null) 'Т$nomer',
                                if (ostatok != null) '$ostatok шт',
                                if (tochka.isNotEmpty) tochka,
                              ].join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color(0xFF7F8EA1),
                                fontSize: 11,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const Divider(color: Color(0xFF3A4A5E), height: 20),

          /*
           * ПОКАЗАТЕЛИ И КОД (25.12.2026).
           *
           * Те же, что у объявления, но без звонков и контактов: у товара
           * их не бывает, покупатель кладёт его в корзину, а не звонит по
           * каждой позиции. Показывать пустые строки значит обещать то,
           * чего не будет.
           */
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _pokazatelTovara('Просмотров', chislo('views_count')),
                    _pokazatelTovara('Переходов', chislo('click_count')),
                    _pokazatelTovara('Поделились', chislo('share_count')),
                    _pokazatelTovara('Отзывы', chislo('comments_count')),
                    _pokazatelTovara('Избранные', chislo('favorites_count')),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              if (nomer != null)
                GestureDetector(
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => AdvertQrScreen(
                        tovar: true,
                        advertId: nomer,
                        advertTitle: nazvanie.isEmpty ? 'Товар' : nazvanie,
                        advertPrice: _cenaTovara(tovar).replaceAll(' руб.', ''),
                      ),
                    ),
                  ),
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1C2836),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Column(
                      children: [
                        Icon(Icons.qr_code_2, color: Colors.white, size: 30),
                        SizedBox(height: 4),
                        Text(
                          'QR код',
                          style: TextStyle(color: Colors.white, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),

          const SizedBox(height: 12),

          Row(
            children: [
              Expanded(
                child: _actionButton(
                  // Снятый товар предлагаем вернуть в продажу: кнопка всегда
                  // показывает обратное тому, в каком он сейчас состоянии.
                  // Архивный возвращается отдельно, с новым остатком: он
                  // кончился, и вернуть его с нулём значит тут же отправить
                  // обратно в архив.
                  vArhive
                      ? 'Вернуть в продажу'
                      : (vProdazhe ? 'Деактивировать' : 'Активировать'),
                  vArhive
                      ? const Color(0xFF00D084)
                      : (vProdazhe
                            ? const Color(0xFFE3E335)
                            : const Color(0xFF00D084)),
                  onPressed: nomer == null
                      ? null
                      : () => vArhive
                            ? _vernutTovarIzArhiva(nomer)
                            : _pereklyuchitTovar(nomer, vProdazhe),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _actionButton(
                  'Редактировать',
                  const Color(0xFF00B7FF),
                  onPressed: () => _pravitTovar(tovar),
                ),
              ),
            ],
          ),

          const SizedBox(height: 10),

          Row(
            children: [
              Expanded(
                child: _actionButton(
                  'Наружная реклама',
                  Colors.white,
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const OutdoorAdvertisingScreen(),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _actionButton(
                  'Внутренняя реклама',
                  Colors.white,
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const IndoorAdvertisingScreen(),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Строка показателя. Ноль не показываем, как и у объявления: пустое
  /// место после двоеточия читается спокойнее, чем частокол нулей.
  Widget _pokazatelTovara(String podpis, int znachenie) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(
        '$podpis: ${znachenie == 0 ? '' : znachenie}',
        style: const TextStyle(color: Colors.white54, fontSize: 13),
      ),
    );
  }

  void _otkrytTovar(int nomer) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ProductDetailsScreen(productId: nomer)),
    );
  }

  /// Снять с продажи или вернуть в неё.
  /// Вернуть карточку из архива, спросив новый остаток (25.12.2026).
  ///
  /// Остаток спрашиваем обязательно: товар ушёл в архив именно потому, что
  /// кончился, и вернуть его с нулём значит отправить обратно тем же
  /// правилом, не дав человеку понять, что произошло.
  Future<void> _vernutTovarIzArhiva(int nomer) async {
    _ostatokVozvrata.clear();

    final skolko = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: formBackground,
        title: const Text(
          'Вернуть в продажу',
          style: TextStyle(color: Colors.white, fontSize: 17),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Сколько единиц привезли? Карточка вернётся на витрину с этим '
              'остатком.',
              style: TextStyle(color: Colors.white70, fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _ostatokVozvrata,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              style: const TextStyle(color: Colors.white),
              decoration: const InputDecoration(
                hintText: 'Например, 10',
                hintStyle: TextStyle(color: Colors.white38),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text(
              'Отмена',
              style: TextStyle(color: Colors.white70),
            ),
          ),
          TextButton(
            onPressed: () {
              final chislo = int.tryParse(_ostatokVozvrata.text.trim()) ?? 0;

              Navigator.pop(context, chislo > 0 ? chislo : null);
            },
            child: const Text(
              'Вернуть',
              style: TextStyle(color: Color(0xFF00B7FF)),
            ),
          ),
        ],
      ),
    );

    if (skolko == null || !mounted) return;

    try {
      await ProductsCabinetApi.vernutIzArhiva(nomer, skolko);

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Товар снова в продаже'),
          behavior: SnackBarBehavior.floating,
        ),
      );

      await _zagruzitTovary();
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('$e'.replaceFirst('Exception: ', '')),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _pereklyuchitTovar(int nomer, bool seychasVProdazhe) async {
    try {
      await ProductsCabinetApi.massovyyStatus(
        [nomer],
        seychasVProdazhe ? 2 : 1,
      );

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(seychasVProdazhe
              ? 'Товар снят с продажи'
              : 'Товар снова в продаже'),
          behavior: SnackBarBehavior.floating,
        ),
      );

      await _zagruzitTovary();
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('$e'.replaceFirst('Exception: ', '')),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  /// Правка товара.
  ///
  /// Короткой формой, а не полной формой позиции: товар из прайса не
  /// принадлежит витрине, и полная форма для него просто не откроется.
  Future<void> _pravitTovar(Map<String, dynamic> tovar) async {
    final izmenili = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => PravkaTovaraScreen(tovar: tovar)),
    );

    if (izmenili == true && mounted) {
      await _zagruzitTovary();
    }
  }

  Widget _kartinkaTovara(Map<String, dynamic> tovar) {
    String? ssylka;

    final odna = '${tovar['image'] ?? ''}'.trim();

    if (odna.startsWith('http')) {
      ssylka = odna;
    } else {
      final spisok = tovar['images'];

      if (spisok is List) {
        for (final adres in spisok) {
          final tekst = '$adres'.trim();

          if (tekst.startsWith('http')) {
            ssylka = tekst;
            break;
          }
        }
      }
    }

    Widget zaglushka() => Container(
          color: Colors.white10,
          alignment: Alignment.center,
          child: const Icon(Icons.image_outlined,
              color: Colors.white24, size: 22),
        );

    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        width: 58,
        height: 58,
        child: ssylka == null
            ? zaglushka()
            : Image.network(
                ssylka,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => zaglushka(),
              ),
      ),
    );
  }

  String _cenaTovara(Map<String, dynamic> tovar) {
    final cena = tovar['price'];
    final chislo = cena is num ? cena : num.tryParse('${cena ?? ''}');

    if (chislo == null) return 'цена не указана';

    return '${chislo.toStringAsFixed(0)} ₽';
  }

  /// Карточки товаров в конец вкладки.
  List<Widget> _tovaryVkladki(List<Map<String, dynamic>> tovary) {
    if (tovary.isEmpty) return const [];

    return [
      const SizedBox(height: 10),
      for (int i = 0; i < tovary.length; i++) ...[
        _kartochkaTovara(tovary[i]),
        if (i < tovary.length - 1) const SizedBox(height: 10),
      ],
    ];
  }

  Widget _emptyTab(String imagePath, String title, String description) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.only(top: 70.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Image.asset(imagePath, height: 120, fit: BoxFit.contain),
            const SizedBox(height: 24),
            Text(
              title,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              description,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white54,
                fontSize: 14,
                height: 1.4,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────
  // SKELETON LOADERS 💀
  // ─────────────────────────────────────────────

  /// Skeleton для каталога (горизонтальный список кнопок)
  Widget _buildCatalogSkeleton() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Каталог',
          style: TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: List.generate(
              4,
              (index) => Padding(
                padding: EdgeInsets.only(right: index < 3 ? 8 : 0),
                child: Shimmer.fromColors(
                  baseColor: const Color(0xFF374B5C),
                  highlightColor: const Color(0xFF4A5C6A),
                  child: Container(
                    height: 34,
                    width: 100 + (index * 15),
                    decoration: BoxDecoration(
                      color: const Color(0xFF374B5C),
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Skeleton для категорий (горизонтальный список кнопок)
  Widget _buildCategoriesSkeleton() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Категории',
          style: TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: List.generate(
              4,
              (index) => Padding(
                padding: EdgeInsets.only(right: index < 3 ? 8 : 0),
                child: Shimmer.fromColors(
                  baseColor: const Color(0xFF374B5C),
                  highlightColor: const Color(0xFF4A5C6A),
                  child: Container(
                    height: 34,
                    width: 85 + (index * 10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF374B5C),
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Skeleton для карточки объявления
  Widget _buildListingCardSkeleton() {
    return Shimmer.fromColors(
      baseColor: const Color(0xFF374B5C),
      highlightColor: const Color(0xFF4A5C6A),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: formBackground,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Image + text block
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Image skeleton
                Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    color: const Color(0xFF374B5C),
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
                const SizedBox(width: 12),
                // Text skeleton
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Title
                      Container(
                        height: 14,
                        width: double.infinity,
                        decoration: BoxDecoration(
                          color: const Color(0xFF374B5C),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                      const SizedBox(height: 8),
                      // Price
                      Container(
                        height: 16,
                        width: 120,
                        decoration: BoxDecoration(
                          color: const Color(0xFF374B5C),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                      const SizedBox(height: 6),
                      // Address
                      Container(
                        height: 12,
                        width: 150,
                        decoration: BoxDecoration(
                          color: const Color(0xFF374B5C),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            // Divider
            Container(height: 1, color: Colors.white24),
            const SizedBox(height: 12),
            // Stats skeleton (3 lines)
            ...List.generate(
              3,
              (index) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Container(
                  height: 13,
                  width: 200,
                  decoration: BoxDecoration(
                    color: const Color(0xFF374B5C),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Skeleton для содержимого вкладки (список карточек объявлений)
  Widget _buildTabContentSkeleton() {
    return ListView(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      children: [
        _buildListingCardSkeleton(),
        const SizedBox(height: 10),
        _buildListingCardSkeleton(),
        const SizedBox(height: 10),
      ],
    );
  }
}