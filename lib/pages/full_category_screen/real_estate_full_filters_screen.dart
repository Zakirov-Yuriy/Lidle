import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lidle/constants.dart';
import 'package:lidle/hive_service.dart';
import 'package:lidle/services/address_service.dart';
import 'package:lidle/services/api_service.dart';
import 'package:lidle/services/token_service.dart';
import 'package:lidle/models/filter_models.dart';
import 'package:lidle/widgets/dialogs/selection_dialog.dart';
import 'package:lidle/widgets/dialogs/place_search_dialog.dart';
import 'package:lidle/services/places_service.dart';
import 'package:lidle/services/selected_city_service.dart';
import 'package:lidle/models/place_filter.dart';
import 'package:lidle/widgets/components/custom_checkbox.dart';
import 'package:lidle/pages/full_category_screen/real_estate_filtered_screen.dart';
import 'package:lidle/pages/full_category_screen/real_estate_subfilters_screen.dart';
import 'package:lidle/core/logger.dart';

// ============================================================
// "Полный экран фильтров недвижимости"
// ============================================================

class RealEstateFullFiltersScreen extends StatefulWidget {
  final String selectedCategory;
  final int categoryId; // ID конечной категории для загрузки фильтров
  final String?
  selectedCity; // Город выбранный на промежуточном экране фильтров
  final String? selectedDateSort; // Сортировка по дате (new/old)
  final String? selectedPriceSort; // Сортировка по цене (expensive/cheap)
  final String? selectedSellerType; // Тип продавца (private/business/all)
  final String? catalogName; // 🎯 Название каталога (Недвижимость, Автомобили и т.д.)

  /// Цена от и до с предыдущего экрана фильтров (задача 109, 14.12.2026).
  /// Подставляется в поля, чтобы человек не набирал её заново.
  final int? priceMin;
  final int? priceMax;

  /// Каталог, когда конкретная категория не выбрана (задача 109).
  /// «Недвижимость» это каталог, а не категория, см. пояснение в
  /// `real_estate_filtered_screen.dart`.
  final int? catalogId;

  const RealEstateFullFiltersScreen({
    super.key,
    required this.selectedCategory,
    this.categoryId = 1, // По умолчанию 1, но должна быть конечная категория
    this.selectedCity,
    this.selectedDateSort,
    this.selectedPriceSort,
    this.selectedSellerType,
    this.catalogName, // 🎯 По умолчанию null, будет использовано значение из параметра
    this.priceMin,
    this.priceMax,
    this.catalogId,
  });

  @override
  State<RealEstateFullFiltersScreen> createState() =>
      _RealEstateFullFiltersScreenState();
}

class _RealEstateFullFiltersScreenState
    extends State<RealEstateFullFiltersScreen> {
  String dealType = "sell";

  bool? mortgageYes = null; // По умолчанию неактивна (ни да, ни нет)

  bool? installmentYes = null; // По умолчанию неактивна (ни да, ни нет)

  /// Даты для поиска по свободному времени.
  ///
  /// Ищется РЕАЛЬНАЯ занятость, а не текст объявления: решение заказчика от
  /// 02.09.2026. Объявления без подключённой брони из выдачи не пропадают —
  /// их подавляющее большинство, и прятать их значило бы показывать почти
  /// пустой список на каждый запрос с датами.
  DateTime? bookingFrom;
  DateTime? bookingTo;

  /*
   * ЦЕНА ОТ И ДО (задача 109, 14.12.2026).
   *
   * Цена это собственное поле объявления, а не характеристика категории,
   * поэтому поле здесь своё и показывается всегда, даже когда у категории
   * нет ни одной характеристики для фильтра.
   *
   * На сервер уходит как `filters[price][min]` и `filters[price][max]`.
   */
  final TextEditingController priceMin = TextEditingController();
  final TextEditingController priceMax = TextEditingController();

  bool noCommission = false;
  bool exchange = false;
  bool urgent = false;
  bool realtor = false;
  bool buyerOffer = false;
  bool registrySale = false;

  bool isSecondary = true; // По умолчанию вторичка

  bool? isPrivate = null; // По умолчанию неактивна
  String sellerType = ""; // Тип продавца (private/business/all)

  Set<String> selectedCity = {};
  Set<String> selectedStreet = {};
  String? _cityFromWidget; // 🟢 Город из параметра widget - имеет приоритет над сохраненным городом
  Set<String> selectedBuildingTypes = {};
  Set<String> selectedWallTypes = {};
  Set<String> selectedLayout = {};
  Set<String> selectedBathrooms = {};
  Set<String> selectedHeating = {};
  Set<String> selectedRenovation = {};
  Set<String> selectedComfort = {};
  Set<String> selectedMultimedia = {};
  Set<String> selectedCommunication = {};
  Set<String> selectedInfrastructure = {};
  Set<String> selectedLandscape = {};
  Set<String> selectedRooms = {};

  // Города загруженные с API (динамически)
  List<String> apiCities = [];
  bool isLoadingCities = false;

  // Улицы загруженные с API (динамически)
  List<String> apiStreets = [];
  bool isLoadingStreets = false;
  String? currentCityId; // ID выбранного города для загрузки улиц

  // Динамические фильтры из API
  List<Attribute> _attributes = [];

  /// Поля, у которых в окне выбора кружки: выбрать можно один вариант
  /// («Количество залов в заведении», 28.09.2026).
  Set<int> _singleSelectIds = <int>{};

  Map<int, dynamic> _selectedValues = {};
  bool _isLoadingFilters = true;
  String? _errorMessage;
  Map<int, TextEditingController> _controllers = {};

  final houseNumberController = TextEditingController();
  final areaController = TextEditingController();
  final kitchenAreaController = TextEditingController();
  final floorsController = TextEditingController();
  final floorController = TextEditingController();
  final constructionMin = TextEditingController();
  final constructionMax = TextEditingController();

  @override
  void initState() {
    super.initState();
    log.d('\n🚀 ════════════════════════════════════════════════════');
    log.d('🚀 RealEstateFullFiltersScreen.initState() CALLED');
    log.d('🚀 Received parameters:');
    log.d('   selectedCategory: "${widget.selectedCategory}"');
    log.d('   categoryId: ${widget.categoryId} ⚠️ THIS WILL BE USED TO LOAD FILTERS');
    log.d('   selectedCity: "${widget.selectedCity}"');
    log.d('   selectedDateSort: "${widget.selectedDateSort}"');
    log.d('   selectedPriceSort: "${widget.selectedPriceSort}"');
    log.d('   selectedSellerType: "${widget.selectedSellerType}"');
    log.d('🚀 ════════════════════════════════════════════════════\n');
    
    /*
     * Цена с предыдущего экрана (задача 109). Ставим ДО загрузки
     * сохранённых фильтров: если человек только что набрал цену руками,
     * она важнее прошлого сохранения.
     */
    if (widget.priceMin != null) priceMin.text = widget.priceMin.toString();
    if (widget.priceMax != null) priceMax.text = widget.priceMax.toString();

    // Initialize with empty list, will be populated from API
    apiCities = [];
    
    // 🟢 ЗАПОМИНАЕМ город из параметра - он имеет приоритет над сохраненным городом из Hive!
    final cityFromWidget = widget.selectedCity;
    
    // Инициализируем выбранный город если он передан с промежуточного экрана
    if (cityFromWidget != null && cityFromWidget.isNotEmpty) {
      selectedCity = {cityFromWidget};
      log.d(
        '🟢 Город инициализирован в RealEstateFullFiltersScreen: $cityFromWidget',
      );
    }
    // Инициализируем сортировку если она передана с промежуточного экрана
    if (widget.selectedDateSort != null &&
        widget.selectedDateSort!.isNotEmpty) {
      _selectedDateSort = widget.selectedDateSort ?? "";
      log.d(
        '🟢 Сортировка по дате инициализирована: ${widget.selectedDateSort}',
      );
    }
    if (widget.selectedPriceSort != null &&
        widget.selectedPriceSort!.isNotEmpty) {
      _selectedPriceSort = widget.selectedPriceSort ?? "";
      log.d(
        '🟢 Сортировка по цене инициализирована: ${widget.selectedPriceSort}',
      );
    }
    // Инициализируем тип продавца если он передан с промежуточного экрана
    if (widget.selectedSellerType != null &&
        widget.selectedSellerType!.isNotEmpty) {
      sellerType = widget.selectedSellerType!;
      if (sellerType == "private") {
        isPrivate = true;
        log.d('🟢 Тип продавца инициализирован: Частное лицо');
      } else if (sellerType == "business") {
        isPrivate = false;
        log.d('🟢 Тип продавца инициализирован: Бизнес');
      } else if (sellerType == "all") {
        // Для опции "Все" показываем обе кнопки активными
        log.d('🟢 Тип продавца инициализирован: Все');
      }
    }
    log.d('📍 About to call _loadDynamicFilters()');
    _loadDynamicFilters(); // Загружаем динамические фильтры с API
    log.d('📍 _loadDynamicFilters() called, now loading cities');
    _loadCities(); // Загружаем города с API
    // Загружаем улицы для выбранного города
    if (selectedCity.isNotEmpty) {
      _loadStreetsForCity(selectedCity.first);
    }
    
    // 🟢 СОХРАНЯЕМ город из параметра чтобы потом восстановить его после _loadSavedCategoryFilters()
    _cityFromWidget = cityFromWidget;
    
    log.d('✅ initState() completed');
  }

  @override
  void dispose() {
    // Очистка всех текстовых контроллеров
    for (var controller in _controllers.values) {
      controller.dispose();
    }
    houseNumberController.dispose();
    areaController.dispose();
    kitchenAreaController.dispose();
    floorsController.dispose();
    floorController.dispose();
    constructionMin.dispose();
    constructionMax.dispose();
    priceMin.dispose();
    priceMax.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: primaryBackground,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 25, vertical: 25),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildHeader(),

              const SizedBox(height: 19),
              _buildCategoryFilterBlock(),

              const SizedBox(height: 10),
              _buildSortBlock(),
              const SizedBox(height: 10),
              const Divider(color: Colors.white24),
              const SizedBox(height: 0),

              const SizedBox(height: 10),

              // _buildTitle("Выберите улицу"),
              // _buildSelector(
              //   selectedStreet.isEmpty
              //       ? "Выберите улицу"
              //       : selectedStreet.first,
              //   onTap: () {
              //     showDialog(
              //       context: context,
              //       builder: (_) {
              //         return CitySelectionDialog(
              //           title: "Улица",
              //           options: apiStreets.isNotEmpty
              //               ? apiStreets
              //               : const ['Загружаю улицы...'],
              //           selectedOptions: selectedStreet,
              //           onSelectionChanged: (v) =>
              //               setState(() => selectedStreet = v),
              //         );
              //       },
              //     );
              //   },
              //   showArrow: true,
              // ),

              // const SizedBox(height: 16),
              // _buildTitle("Номер дома"),
              // _buildInput("12", houseNumberController),
              // const SizedBox(height: 10),
              // const Divider(color: Colors.white24),

              // // const SizedBox(height: 12),
              // _buildTitle("Вид сделки"),
              // const SizedBox(height: 4),
              // _buildThreeButtons(
              //   labels: const ["Совместная", "Продажа", "Аренда"],
              //   selectedIndex: dealType == "joint"
              //       ? 0
              //       : dealType == "sell"
              //       ? 1
              //       : 2,
              //   onSelect: (i) {
              //     setState(() {
              //       dealType = i == 0
              //           ? "joint"
              //           : i == 1
              //           ? "sell"
              //           : "rent";
              //     });
              //     Navigator.push(
              //       context,
              //       MaterialPageRoute(
              //         builder: (context) => RealEstateSubfiltersScreen(
              //           selectedCategory: widget.selectedCategory,
              //           selectedDealType: dealType,
              //         ),
              //       ),
              //     );
              //   },
              // ),
              // const SizedBox(height: 10),
              // const Divider(color: Colors.white24),
              // const SizedBox(height: 10),

              // Динамические фильтры из API
              _buildDynamicFilters(),

              // const SizedBox(height: 24),
              // const Divider(color: Colors.white24),
              const SizedBox(height: 14),

              // _buildTitle("Частное лицо / Бизнес"),
              // const SizedBox(height: 4),
              // _buildTwoOption(
              //   yes: "Частное лицо",
              //   no: "Бизнес",
              //   selected: isPrivate,
              //   onChange: (v) => setState(() => isPrivate = v),
              // ),

              // const SizedBox(height: 21),
              // const Divider(color: Colors.white24),
              // const SizedBox(height: 21),

              _buildBottomButtons(),

              const SizedBox(height: 60),
            ],
          ),
        ),
      ),
    );
  }

  /// Загружает динамические фильтры с API
  Future<void> _loadDynamicFilters() async {
    try {
      setState(() {
        _isLoadingFilters = true;
        _errorMessage = null;
      });

      final token = TokenService.currentToken;
      log.d('\n🟢 ════════════════════════════════════════════════════');
      log.d('🟢 _loadDynamicFilters() CALLED');
      log.d('🟢 Token: ${token != null ? 'Present' : 'Missing'}');
      log.d('🟢 selectedCategory (from widget): "${widget.selectedCategory}"');

      // Используем categoryId переданный в конструктор (конечная категория)
      int categoryId = widget.categoryId; // Должна быть конечная категория (is_endpoint=true)
      
      log.d('🟢 categoryId (from widget): $categoryId ⚠️ THIS IS WHAT WILL BE USED FOR API CALL');
      log.d('🟢 ════════════════════════════════════════════════════\n');
      
      log.d('🔄 Fetching filters for categoryId: $categoryId (from widget)');

      final response = await ApiService.getListingsFilterAttributes(
        categoryId: categoryId,
        token: token,
      );

      log.d('� API Response: $response');

      if (response['success'] == true && response['data'] != null) {
        final List<dynamic> attributesData = response['data'] as List<dynamic>;
        final attributes = <Attribute>[];

        log.d('📋 Total attributes in response: ${attributesData.length}');

        // Поля, у которых окно выбора с кружками: один вариант, а не
        // несколько. В модель Attribute это не кладём — она собирается
        // генератором (freezed), поэтому держим рядом.
        final singleSelect = <int>{};

        for (int i = 0; i < attributesData.length; i++) {
          try {
            final raw = attributesData[i] as Map<String, dynamic>;
            final attr = Attribute.fromJson(raw);
            attributes.add(attr);

            if (raw['is_single_select'] == true) {
              singleSelect.add(attr.id);
            }

            log.d(
              '  ✅ [$i] ID=${attr.id}, Title="${attr.title}", Style="${attr.style}", IsRange=${attr.isRange}, IsMultiple=${attr.isMultiple}',
            );
          } catch (e) {
            log.d('❌ Error parsing attribute at index $i: $e');
          }
        }

        // Экран получает ВСЕ поля формы подачи, включая блоки «Добавить
        // меню», «Добавить оплату» и «Таблицу распределения»: фильтровать по
        // ним нечего. Оставляем отмеченные администратором как фильтруемые, а
        // если в категории не отмечено ни одного поля — показываем всё, как
        // раньше, иначе человек остался бы вообще без фильтров (28.09.2026).
        final marked = attributes.where((a) => a.isFilter).toList();
        final visible = marked.isNotEmpty ? marked : attributes;

        log.d(
          '📋 В фильтре ${visible.length} из ${attributes.length} полей'
          '${marked.isEmpty ? ' (пометок «в фильтре» нет, показываю все)' : ''}',
        );

        setState(() {
          _attributes = visible;
          _singleSelectIds = singleSelect;
          _isLoadingFilters = false;
        });
        
        // Загружаем сохраненные фильтры для этой категории
        _loadSavedCategoryFilters();

        log.d('✅ Successfully loaded ${attributes.length} filter attributes');
      } else {
        log.d('❌ Response success=${response['success']}, data=${response['data']}');
        throw Exception(response['message'] ?? 'Failed to load filters');
      }
    } catch (e) {
      log.d('❌ Error loading filters: $e');
      log.d('   Stack trace: $e');
      setState(() {
        _errorMessage = e.toString();
        _isLoadingFilters = false;
      });
    }
  }
  
  /// Загружает сохраненные фильтры для текущей категории из Hive
  void _loadSavedCategoryFilters() {
    final savedFilters = HiveService.getCategoryFilters(widget.categoryId);

    if (savedFilters.isEmpty) {
      log.d('⚠️  Сохраненных фильтров не найдено');
      return;
    }

    log.d('\n💾 ═══════════════════════════════════════');
    log.d('💾 _loadSavedCategoryFilters() - RESTORING FILTERS');
    log.d('💾 Количество ключей: ${savedFilters.length}');

    setState(() {
      // 🟢 ВОССТАНАВЛИВАЕМ ГОРОД ИЗ HIVE ТОЛЬКО ЕСЛИ ОН НЕ БЫЛ ПЕРЕДАН ИЗ ПАРАМЕТРА!
      if (_cityFromWidget == null || _cityFromWidget!.isEmpty) {
        // Город НЕ передан из параметра - восстанавливаем из Hive
        if (savedFilters.containsKey('_city') && savedFilters['_city'] is List) {
          final cityList = (savedFilters['_city'] as List).cast<String>();
          if (cityList.isNotEmpty) {
            selectedCity = cityList.toSet();
            log.d('✅ Город восстановлен из Hive: ${selectedCity.first}');
          }
        }
      } else {
        // Город ПЕРЕДАН из параметра - используем его (НЕ перезаписываем!)
        log.d('🟢 Город из параметра widget сохранен (приоритет над Hive): $_cityFromWidget');
      }

      // 🟢 ВОССТАНАВЛИВАЕМ СОРТИРОВКУ
      if (savedFilters.containsKey('_sortDate') && savedFilters['_sortDate'] is String) {
        _selectedDateSort = savedFilters['_sortDate'] as String;
        log.d('✅ Сортировка по дате восстановлена: $_selectedDateSort');
      }
      /*
       * Цена от и до (задача 109).
       *
       * Сохранённое НЕ перебивает то, что человек набрал на предыдущем
       * экране: он только что это сделал, значит оно и важнее.
       */
      if (widget.priceMin == null && savedFilters['_priceMin'] != null) {
        priceMin.text = savedFilters['_priceMin'].toString();
      }

      if (widget.priceMax == null && savedFilters['_priceMax'] != null) {
        priceMax.text = savedFilters['_priceMax'].toString();
      }

      if (savedFilters.containsKey('_sortPrice') && savedFilters['_sortPrice'] is String) {
        _selectedPriceSort = savedFilters['_sortPrice'] as String;
        log.d('✅ Сортировка по цене восстановлена: $_selectedPriceSort');
      }

      // Восстанавливаем атрибуты фильтров
      for (final entry in savedFilters.entries) {
        final key = entry.key;
        final value = entry.value;

        // Пропускаем специальные ключи (город, сортировка)
        if (key.startsWith('_')) {
          continue;
        }

        // Пытаемся распарсить ключ как ID атрибута
        final attrId = int.tryParse(key);
        if (attrId != null) {
          dynamic restoredValue = value;
          
          // Если это Map (диапазон) - убеждаемся что 'min' и 'max' это строки
          if (value is Map) {
            final normalizedMap = <String, dynamic>{};
            value.forEach((k, v) {
              normalizedMap[k.toString()] = v?.toString() ?? '';
            });
            restoredValue = normalizedMap;
            log.d('✅ Restored RANGE атрибут: $key');
          } 
          // Если это List (был Set, конвертирован в List при сохранении)
          else if (value is List) {
            restoredValue = (value as List).cast<String>().toSet();
            log.d('✅ Restored SET атрибут: $key');
          }
          // Если это Set (выбранные значения)
          else if (value is Set) {
            restoredValue = value;
            log.d('✅ Restored SET атрибут: $key');
          }
          // Если это boolean
          else if (value is bool) {
            restoredValue = value;
            log.d('✅ Restored BOOL атрибут: $key');
          }
          // Обычная строка
          else {
            restoredValue = value;
            log.d('✅ Restored атрибут: $key = $value');
          }
          
          _selectedValues[attrId] = restoredValue;
          
          // Если это диапазон - инициализируем TextEditingControllers
          if (restoredValue is Map) {
            final minKey = attrId * 2;
            final maxKey = attrId * 2 + 1;
            
            final minValue = restoredValue['min']?.toString() ?? '';
            final maxValue = restoredValue['max']?.toString() ?? '';
            
            _controllers[minKey] = TextEditingController(text: minValue);
            _controllers[maxKey] = TextEditingController(text: maxValue);
          }
        }
      }
    });

    log.d('💾 ═══════════════════════════════════════\n');
  }
  
  /// Сохраняет текущее состояние фильтров для восстановления при следующих посещениях
  Future<void> _saveFilterState() async {
    final stateToSave = <String, dynamic>{};

    // Сохраняем все атрибуты из _selectedValues
    _selectedValues.forEach((key, value) {
      // Пропускаем пустые диапазоны
      if (value is Map) {
        final minEmpty = (value['min']?.toString().isEmpty ?? true);
        final maxEmpty = (value['max']?.toString().isEmpty ?? true);
        if (minEmpty && maxEmpty) return;
      }
      // Пропускаем пустые Set'ы
      if (value is Set && value.isEmpty) return;
      // Пропускаем false boolean'ы
      if (value is bool && !value) return;
      // Пропускаем пустые строки и null
      if (value == '' || value == null) return;

      // ВАЖНО: Конвертируем Set в List для Hive
      if (value is Set) {
        stateToSave[key.toString()] = value.toList();
      } else {
        stateToSave[key.toString()] = value;
      }
    });

    // Вид каждого поля: отмеченные варианты, вписанное значение или «от и до»
    // (28.09.2026). Экран выдачи раскладывает фильтры по веткам запроса, а
    // сами поля он не загружает, и раньше угадывал вид по номеру поля:
    // «меньше тысячи — варианты, меньше двух тысяч — значения, дальше
    // булево». На полях, заведённых позже, это стало давать неверную ветку, и
    // фильтр молча не работал.
    final kinds = <String, String>{};

    for (final attribute in _attributes) {
      if (!stateToSave.containsKey(attribute.id.toString())) {
        continue;
      }

      kinds[attribute.id.toString()] = attribute.isRange
          ? 'range'
          : (attribute.values.isEmpty ? 'text' : 'selected');
    }

    if (kinds.isNotEmpty) {
      stateToSave['_kinds'] = kinds;
    }

    // 🟢 ИСПРАВЛЕНИЕ: Сохраняем выбранный город!
    if (selectedCity.isNotEmpty) {
      stateToSave['_city'] = selectedCity.toList(); // Преобразуем Set в List
      log.d('✅ Город сохранен: ${selectedCity.first}');
    }

    // 🟢 Сохраняем сортировку
    if (_selectedDateSort.isNotEmpty) {
      stateToSave['_sortDate'] = _selectedDateSort;
      log.d('✅ Сортировка по дате сохранена: $_selectedDateSort');
    }
    if (_selectedPriceSort.isNotEmpty) {
      stateToSave['_sortPrice'] = _selectedPriceSort;
      log.d('✅ Сортировка по цене сохранена: $_selectedPriceSort');
    }

    // Цена от и до (задача 109). Пустую границу не сохраняем.
    if (priceMin.text.trim().isNotEmpty) {
      stateToSave['_priceMin'] = priceMin.text.trim();
    }

    if (priceMax.text.trim().isNotEmpty) {
      stateToSave['_priceMax'] = priceMax.text.trim();
    }

    log.d('\n💾 ═══════════════════════════════════════');
    log.d('💾 SAVING FILTER STATE TO HIVE');
    log.d('💾 Items to save: ${stateToSave.length}');
    log.d('💾 ═══════════════════════════════════════\n');

    await HiveService.saveCategoryFilters(widget.categoryId, stateToSave);
  }

  /// Отображает динамические фильтры
  Widget _buildDynamicFilters() {
    if (_isLoadingFilters) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Column(
          children: [
            const CircularProgressIndicator(color: Colors.lightBlue),
            const SizedBox(height: 12),
            const Text(
              'Загружаю фильтры...',
              style: TextStyle(color: Colors.white70, fontSize: 14),
            ),
          ],
        ),
      );
    }

    if (_errorMessage != null) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.red.withOpacity(0.1),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: Colors.red.withOpacity(0.5)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '❌ Ошибка загрузки фильтров:',
              style: TextStyle(color: Colors.red, fontSize: 14, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(
              _errorMessage ?? 'Unknown error',
              style: const TextStyle(color: Colors.red, fontSize: 12),
            ),
            const SizedBox(height: 12),
            GestureDetector(
              onTap: _loadDynamicFilters,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.lightBlue,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: const Text(
                  'Попробовать снова',
                  style: TextStyle(color: Colors.white, fontSize: 13),
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (_attributes.isEmpty) {
      log.d(
        '🔴 _attributes.isEmpty! _isLoadingFilters=$_isLoadingFilters, _errorMessage=$_errorMessage, total: ${_attributes.length}',
      );
      return Container(
        padding: const EdgeInsets.symmetric(vertical: 16),
        alignment: Alignment.center,
        child: const Text(
          'Нет доступных фильтров',
          style: TextStyle(color: Colors.white70, fontSize: 14),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ..._attributes.map((attr) {
          if (attr.isHidden) {
            return const SizedBox.shrink();
          }

          if (attr.title.contains('Вам предложат цену')) {
            return const SizedBox.shrink();
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [_buildFilterField(attr), const SizedBox(height: 10)],
          );
        }).toList(),
      ],
    );
  }

  /// Отображает фильтр в зависимости от его типа
  Widget _buildFilterField(Attribute attr) {
    // Логика определения типа фильтра на основе флагов и документации
    // Приоритет: styleSingle точное совпадение > isSpecialDesign > (isTitleHidden && isMultiple) > isRange > empty > isPopup > isMultiple > Style B1 > else

    // log.d(
    //   '    🎨 _buildFilterField: ID=${attr.id}, Title="${attr.title}", '
    //   'values.count=${attr.values.length}, isRange=${attr.isRange}, '
    //   'isMultiple=${attr.isMultiple}, isSpecialDesign=${attr.isSpecialDesign}, '
    //   'isTitleHidden=${attr.isTitleHidden}, isPopup=${attr.isPopup}, '
    //   'styleSingle="${attr.styleSingle ?? ""}"',
    // );

    // Окно выбора с кружками: один вариант («Количество залов в заведении»,
    // 28.09.2026). Идёт первым: окно то же, что у галочек, и прежние ветки
    // об этом не знают.
    if (_singleSelectIds.contains(attr.id) && attr.values.isNotEmpty) {
      log.d('    -> Rendering as POPUP SELECT RADIO - is_single_select');
      return _buildPopupSingleSelectFilter(attr);
    }

    // Style F: Popup диалог с квадратными чекбоксами - определяется по styleSingle="F"
    if (attr.styleSingle == "F" && attr.values.isNotEmpty) {
      log.d('    -> Rendering as POPUP SELECT CHECKBOXES (Style F) - styleSingle="F"');
      return _buildStyleFPopupFilter(attr);
    }

    // Style C: Да/Нет кнопки (Ипотека, Вид сделки)
    if (attr.isSpecialDesign) {
      log.d('    -> Rendering as YES/NO BUTTONS (Style C) - isSpecialDesign=true');
      return _buildSpecialDesignFilter(attr);
    }

    // Style I: Чекбоксы без popup (Возможность торга, Без комиссии)
    if (attr.isTitleHidden && attr.isMultiple && attr.values.isNotEmpty) {
      log.d('    -> Rendering as CHECKBOXES (Style I) - isTitleHidden && isMultiple');
      return _buildCheckboxFilter(attr);
    }

    // Диапазоны от/до (Style A, E, G)
    if (attr.isRange) {
      log.d('    -> Rendering as RANGE (Style A/E/G) - isRange=true');
      return _buildRangeFilterField(attr);
    }

    // Текстовое поле (Style H)
    if (attr.values.isEmpty) {
      log.d('    -> Rendering as TEXT INPUT (Style H) - no values');
      return _buildTextFilterField(attr);
    }

    // Style F: Popup диалог с чекбоксами (fallback)
    if (attr.isPopup && attr.values.isNotEmpty) {
      log.d('    -> Rendering as POPUP SELECT CHECKBOXES (Style F) - isPopup=true');
      return _buildStyleFPopupFilter(attr);
    }

    // Style D: Multiple select (Тип дома)
    if (attr.isMultiple) {
      log.d('    -> Rendering as MULTIPLE SELECT POPUP (Style D) - isMultiple=true');
      return _buildStyleDMultipleFilter(attr);
    }

    // Style B1: Одиночный чекбокс
    if (attr.values.length == 1 && !attr.isRange && !attr.isSpecialDesign && !attr.isPopup) {
      log.d('    -> Rendering as SINGLE CHECKBOX (Style B1) - one value only');
      return _buildStyleB1Filter(attr);
    }

    // Single select dropdown
    log.d('    -> Rendering as DROPDOWN SELECT - default single select');
    return _buildSingleSelectFilter(attr);
  }

  /// Style C: Кнопки Да/Нет для специального дизайна (Ипотека, Вид сделки)
  /// Выводит кнопки для выбора одного из вариантов (Да/Нет, Совместная/Продажа/Аренда и т.д)
  Widget _buildSpecialDesignFilter(Attribute attr) {
    _selectedValues[attr.id] ??= '';
    String selected = _selectedValues[attr.id] is String
        ? _selectedValues[attr.id] as String
        : '';

    // Найти текстовое значение по сохраненному ID для отображения
    String displayText = '';
    if (selected.isNotEmpty) {
      final matchingValue = attr.values.firstWhere(
        (v) => v.id.toString() == selected || v.value == selected,
        orElse: () => const Value(id: 0, value: ''),
      );
      displayText = matchingValue.value;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!attr.isTitleHidden) _buildTitle(attr.title),
        if (!attr.isTitleHidden) const SizedBox(height: 8),
        Row(
          children: attr.values.asMap().entries.map((entry) {
            final index = entry.key;
            final value = entry.value;
            // Сравниваем по ID, а не по текстовому значению
            final isSelected = selected == value.id.toString();

            return Expanded(
              child: Padding(
                padding: EdgeInsets.only(
                  right: index < attr.values.length - 1 ? 8.0 : 0,
                ),
                child: GestureDetector(
                  onTap: () {
                    setState(() {
                      // 🟢 Сохраняем ID, не текстовое значение!
                      _selectedValues[attr.id] =
                          isSelected ? '' : value.id.toString();
                      log.d(
                        '✅ Special Design: "${value.value}" → ID=${value.id}',
                      );
                    });
                  },
                  child: Container(
                    height: 40,
                    decoration: BoxDecoration(
                      color: isSelected ? activeIconColor : Colors.transparent,
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(
                        color: isSelected ? Colors.transparent : Colors.white70,
                        width: 1,
                      ),
                    ),
                    child: Center(
                      child: Text(
                        value.value,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: isSelected ? Colors.white : Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  /// Style I: Чекбоксы для множественного выбора (Возможность торга, Без комиссии)
  /// Выводит список чекбоксов с возможностью выбрать несколько вариантов
  /// isTitleHidden=true скрывает название фильтра
  Widget _buildCheckboxFilter(Attribute attr) {
    _selectedValues[attr.id] ??= <String>{};
    Set<String> selected = _selectedValues[attr.id] is Set
        ? (_selectedValues[attr.id] as Set).cast<String>()
        : <String>{};

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Если название не скрыто, показываем его
        if (!attr.isTitleHidden)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildTitle(attr.title),
              const SizedBox(height: 8),
            ],
          ),
        // Чекбоксы
        Column(
          children: [
            ...attr.values.asMap().entries.map((entry) {
              final index = entry.key;
              final value = entry.value;
              final valueId = value.id.toString();
              final isChecked = selected.contains(valueId);

              return GestureDetector(
                onTap: () {
                  setState(() {
                    if (isChecked) {
                      selected.remove(valueId);
                    } else {
                      selected.add(valueId);
                    }
                    _selectedValues[attr.id] = selected;
                  });
                },
                child: Padding(
                  padding: EdgeInsets.only(
                    bottom: index < attr.values.length - 1 ? 12.0 : 0,
                  ),
                  child: Row(
                    children: [
                      CustomCheckbox(
                        value: isChecked,
                        onChanged: (_) {
                          setState(() {
                            if (isChecked) {
                              selected.remove(valueId);
                            } else {
                              selected.add(valueId);
                            }
                            _selectedValues[attr.id] = selected;
                          });
                        },
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          value.value,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 14,
                            height: 1.3,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ],
        ),
      ],
    );
  }

  /// Текстовое поле
  Widget _buildTextFilterField(Attribute attr) {
    final controller = _controllers.putIfAbsent(
      attr.id,
      () => TextEditingController(text: _selectedValues[attr.id] ?? ''),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!attr.isTitleHidden) _buildTitle(attr.title),
        if (!attr.isTitleHidden) const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: secondaryBackground,
            borderRadius: BorderRadius.circular(6),
          ),
          child: TextField(
            controller: controller,
            style: const TextStyle(color: Colors.white),
            decoration: InputDecoration(
              hintText: attr.title,
              hintStyle: const TextStyle(color: Colors.white70),
              border: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 12,
              ),
            ),
            onChanged: (value) {
              setState(() {
                _selectedValues[attr.id] = value;
              });
            },
          ),
        ),
      ],
    );
  }

  /// Диапазон от/до
  Widget _buildRangeFilterField(Attribute attr) {
    _selectedValues[attr.id] ??= {'min': '', 'max': ''};
    Map<String, dynamic> range = _selectedValues[attr.id] is Map
        ? _selectedValues[attr.id] as Map<String, dynamic>
        : {'min': '', 'max': ''};

    final minKey = attr.id * 2;
    final maxKey = attr.id * 2 + 1;

    final minController = _controllers.putIfAbsent(
      minKey,
      () => TextEditingController(text: range['min'] ?? ''),
    );

    final maxController = _controllers.putIfAbsent(
      maxKey,
      () => TextEditingController(text: range['max'] ?? ''),
    );

    // Знак валюты справа от «До» (28.09.2026): у средней суммы чека это ₽.
    // Приходит полем `vm_text` того же атрибута.
    final unit = (attr.vmText ?? '').trim();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!attr.isTitleHidden) _buildFieldTitle(attr.title),
        if (!attr.isTitleHidden) const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: _buildRangeInput('От', minController, (value) {
                setState(() {
                  range['min'] = value;
                  _selectedValues[attr.id] = range;
                });
              }),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildRangeInput('До', maxController, (value) {
                setState(() {
                  range['max'] = value;
                  _selectedValues[attr.id] = range;
                });
              }),
            ),
            if (unit.isNotEmpty) ...[
              const SizedBox(width: 12),
              Container(
                width: 56,
                height: 45,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: secondaryBackground,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  unit,
                  style: const TextStyle(color: Colors.white, fontSize: 16),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  /// Название поля, где часть в скобках приглушена (28.09.2026).
  ///
  /// «Средняя сумма чека (на одного человека)»: скобка это пояснение, а не
  /// часть названия, и на макете она серая и мельче.
  Widget _buildFieldTitle(String title) {
    final match = RegExp(r'^(.*?)\s*(\(.*\))\s*$').firstMatch(title.trim());

    if (match == null) {
      return _buildTitle(title);
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: match.group(1),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w500,
              ),
            ),
            TextSpan(
              text: ' ${match.group(2)}',
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }

  /// Инпут для диапазона
  Widget _buildRangeInput(
    String hint,
    TextEditingController controller,
    ValueChanged<String> onChanged,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: secondaryBackground,
        borderRadius: BorderRadius.circular(6),
      ),
      child: TextField(
        controller: controller,
        keyboardType: TextInputType.number,
        style: const TextStyle(color: Colors.white),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: const TextStyle(color: Colors.white70),
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 12,
          ),
        ),
        onChanged: onChanged,
      ),
    );
  }

  /// Одиночный выбор dropdown
  Widget _buildSingleSelectFilter(Attribute attr) {
    _selectedValues[attr.id] ??= '';
    String selected = _selectedValues[attr.id] is String
        ? _selectedValues[attr.id] as String
        : '';

    // Найти текстовое значение по сохраненному ID/значению для отображения
    String displayText = selected;
    if (selected.isNotEmpty) {
      final matchingValue = attr.values.firstWhere(
        (v) => v.id.toString() == selected || v.value == selected,
        orElse: () => const Value(id: 0, value: ''),
      );
      displayText = matchingValue.value;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!attr.isTitleHidden) _buildTitle(attr.title),
        if (!attr.isTitleHidden) const SizedBox(height: 8),
        GestureDetector(
          onTap: () {
            showDialog(
              context: context,
              builder: (_) => SelectionDialog(
                title: attr.title,
                options: attr.values.map((v) => v.value).toList(),
                selectedOptions: displayText.isEmpty ? {} : {displayText},
                onSelectionChanged: (newSelected) {
                  setState(() {
                    if (newSelected.isEmpty) {
                      _selectedValues[attr.id] = '';
                    } else {
                      // 🔴 ВАЖНО: Преобразуем текстовое значение в ID!
                      final selectedText = newSelected.first;
                      final matchingValue = attr.values.firstWhere(
                        (v) => v.value == selectedText,
                        orElse: () => const Value(id: 0, value: ''),
                      );
                      if (matchingValue.id != 0) {
                        _selectedValues[attr.id] = matchingValue.id.toString();
                        log.d(
                          '✅ Single Select: "${selectedText}" → ID=${matchingValue.id}',
                        );
                      } else {
                        _selectedValues[attr.id] = '';
                      }
                    }
                  });
                },
                allowMultipleSelection: false,
              ),
            );
          },
          child: Container(
            height: 45,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: secondaryBackground,
              borderRadius: BorderRadius.circular(5),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    displayText.isEmpty ? 'Выбрать' : displayText,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: displayText.isEmpty ? Colors.white70 : Colors.white,
                    ),
                  ),
                ),
                const Icon(Icons.keyboard_arrow_down, color: Colors.white70),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Style F: Popup с чекбоксами для множественного выбора
  Widget _buildStyleFPopupFilter(Attribute attr) {
    _selectedValues[attr.id] ??= <String>{};
    Set<String> storedIds = _selectedValues[attr.id] is Set
        ? (_selectedValues[attr.id] as Set).cast<String>()
        : <String>{};

    // Преобразуем сохраненные IDы в текстовые значения для отображения
    List<String> displayValues = <String>[];
    if (storedIds.isNotEmpty) {
      for (var attrValue in attr.values) {
        if (storedIds.contains(attrValue.id.toString())) {
          displayValues.add(attrValue.value);
        }
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!attr.isTitleHidden) _buildTitle(attr.title),
        if (!attr.isTitleHidden) const SizedBox(height: 8),
        GestureDetector(
          onTap: () {
            // Преобразуем IDы в текстовые значения для диалога
            Set<String> displaySelected = <String>{};
            if (storedIds.isNotEmpty) {
              for (var attrValue in attr.values) {
                if (storedIds.contains(attrValue.id.toString())) {
                  displaySelected.add(attrValue.value);
                }
              }
            }
            
            showDialog(
              context: context,
              builder: (_) => SelectionDialog(
                title: attr.title,
                options: attr.values.map((v) => v.value).toList(),
                selectedOptions: displaySelected,
                onSelectionChanged: (newSelected) {
                  setState(() {
                    final selectedIds = <String>{};
                    for (var value in attr.values) {
                      if (newSelected.contains(value.value)) {
                        selectedIds.add(value.id.toString());
                      }
                    }
                    _selectedValues[attr.id] = selectedIds;
                  });
                },
                allowMultipleSelection: true,
              ),
            );
          },
          child: Container(
            height: 45,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: secondaryBackground,
              borderRadius: BorderRadius.circular(5),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    storedIds.isEmpty ? 'Выбрать' : displayValues.join(', '),
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: storedIds.isEmpty ? Colors.white70 : Colors.white,
                    ),
                  ),
                ),
                const Icon(Icons.keyboard_arrow_down, color: Colors.white70),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Окно выбора с кружками: один вариант (28.09.2026).
  ///
  /// То же окно, что у списков с галочками, но выбрать можно только одно:
  /// «Количество залов в заведении» это одно число, а не набор. Выбранное
  /// хранится тем же набором номеров, просто из одного: тогда и сохранение
  /// настроек, и сборка запроса работают без отдельной ветки.
  Widget _buildPopupSingleSelectFilter(Attribute attr) {
    _selectedValues[attr.id] ??= <String>{};
    final Set<String> storedIds = _selectedValues[attr.id] is Set
        ? (_selectedValues[attr.id] as Set).cast<String>()
        : <String>{};

    final displayValues = <String>[
      for (final value in attr.values)
        if (storedIds.contains(value.id.toString())) value.value,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!attr.isTitleHidden) _buildTitle(attr.title),
        if (!attr.isTitleHidden) const SizedBox(height: 8),
        GestureDetector(
          onTap: () {
            showDialog(
              context: context,
              builder: (_) => SelectionDialog(
                title: attr.title,
                options: attr.values.map((v) => v.value).toList(),
                selectedOptions: displayValues.toSet(),
                onSelectionChanged: (newSelected) {
                  setState(() {
                    final selectedIds = <String>{};

                    for (final value in attr.values) {
                      if (newSelected.contains(value.value)) {
                        selectedIds.add(value.id.toString());
                      }
                    }

                    _selectedValues[attr.id] = selectedIds;
                  });
                },
                allowMultipleSelection: false,
              ),
            );
          },
          child: Container(
            height: 45,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: secondaryBackground,
              borderRadius: BorderRadius.circular(5),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    storedIds.isEmpty ? 'Выбрать' : displayValues.join(', '),
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: storedIds.isEmpty ? Colors.white70 : Colors.white,
                    ),
                  ),
                ),
                const Icon(Icons.keyboard_arrow_down, color: Colors.white70),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Style D: Multiple select с popup
  Widget _buildStyleDMultipleFilter(Attribute attr) {
    _selectedValues[attr.id] ??= <String>{};
    Set<String> storedIds = _selectedValues[attr.id] is Set
        ? (_selectedValues[attr.id] as Set).cast<String>()
        : <String>{};

    // 🔴 FIX: Преобразуем сохраненные IDы в текстовые значения для отображения в диалоге
    // SelectionDialog ожидает текстовых значений (value.value), но мы храним IDы (value.id)
    Set<String> displaySelected = <String>{};
    List<String> displayValues = <String>[]; // Для отображения в поле выбора
    
    if (storedIds.isNotEmpty) {
      for (var attrValue in attr.values) {
        if (storedIds.contains(attrValue.id.toString())) {
          displaySelected.add(attrValue.value);
          displayValues.add(attrValue.value);
          log.d(
            '   🔄 Display conversion: ID=${attrValue.id} ("${attrValue.value}") is selected',
          );
        }
      }
    }

    log.d(
      '🎨 StyleD Filter Built: ID=${attr.id}, Title="${attr.title}", Current selected IDs: $storedIds, Display text: $displaySelected',
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!attr.isTitleHidden) _buildTitle(attr.title),
        if (!attr.isTitleHidden) const SizedBox(height: 8),
        GestureDetector(
          onTap: () {
            log.d(
              '🎯 StyleD Dialog opened: ID=${attr.id}, Title="${attr.title}", Current stored IDs: $storedIds',
            );
            showDialog(
              context: context,
              builder: (_) => SelectionDialog(
                title: attr.title,
                options: attr.values.map((v) => v.value).toList(),
                selectedOptions: displaySelected,  // ✅ FIX: Передаем текстовые значения, не IDы
                onSelectionChanged: (newSelected) {
                  log.d(
                    '✅ StyleD Selection changed: ID=${attr.id}, newSelected=$newSelected',
                  );
                  setState(() {
                    // Преобразуем выбранные значения в их ID
                    final selectedIds = <String>{};
                    for (var value in attr.values) {
                      if (newSelected.contains(value.value)) {
                        log.d(
                          '   🔄 Converting: "${value.value}" (ID=${value.id}) → added to selectedIds',
                        );
                        selectedIds.add(value.id.toString());
                      }
                    }
                    _selectedValues[attr.id] = selectedIds;
                    log.d(
                      '✅ StyleD Selection saved: _selectedValues[${attr.id}] = $selectedIds',
                    );
                  });
                },
                allowMultipleSelection: true,
              ),
            );
          },
          child: Container(
            height: 45,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: secondaryBackground,
              borderRadius: BorderRadius.circular(5),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    storedIds.isEmpty 
                      ? 'Выбрать' 
                      : displayValues.join(', '),
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: storedIds.isEmpty ? Colors.white70 : Colors.white,
                    ),
                  ),
                ),
                const Icon(Icons.keyboard_arrow_down, color: Colors.white70),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Style B1: Одиночный чекбокс без контейнера (Возможен торг)
  /// Выводит просто текст с квадратным чекбоксом справа, без фонового контейнера
  /// Используется для одиночного чекбокса в списке фильтров
  Widget _buildStyleB1Filter(Attribute attr) {
    _selectedValues[attr.id] ??= false;
    bool isChecked =
        _selectedValues[attr.id] == true ||
        _selectedValues[attr.id] == attr.values[0].id.toString();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GestureDetector(
          onTap: () {
            setState(() {
              // Переключаем между false и ID значения
              _selectedValues[attr.id] = isChecked
                  ? false
                  : attr.values[0].id.toString();
            });
          },
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  attr.title,
                  style: const TextStyle(color: Colors.white, fontSize: 16),
                ),
              ),
              const SizedBox(width: 0),
              // Квадратный чекбокс
              Container(
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  color: isChecked ? activeIconColor : Colors.transparent,
                  border: Border.all(
                    color: isChecked ? activeIconColor : Colors.white70,
                    width: 2,
                  ),
                  borderRadius: BorderRadius.circular(3),
                ),
                child: isChecked
                    ? const Center(
                        child: Icon(Icons.check, color: Colors.white, size: 14),
                      )
                    : null,
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Загружает города с API (динамически)
  /// Получает все области (регионы) и их города, собирает в единый список
  Future<void> _loadCities() async {
    setState(() => isLoadingCities = true);
    log.d(
      '🔄 Начинаем загрузку городов с API (real_estate_full_filters_screen)...',
    );

    try {
      // Получаем текущий токен из Hive
      final token = HiveService.getUserData('token') as String?;
      log.d('🔑 Токен получен: ${token != null ? "✅ YES" : "❌ NO"}');

      // Получаем все области с API
      final regionsResponse = await AddressService.getRegions(token: token);
      final regions = regionsResponse.data;
      log.d('✅ Загружено ${regions.length} областей');

      if (regions.isEmpty) {
        log.d('⚠️ Регионов не найдено!');
        if (mounted) {
          setState(() => apiCities = []);
        }
        return;
      }

      // Для каждой области получаем города
      final citiesMap = <String, Map<String, dynamic>>{};

      for (int i = 0; i < regions.length; i++) {
        final region = regions[i];
        final regionName = region.name ?? 'Неизвестная область';

        try {
          // Ищем города по названию региона
          final response = await AddressService.searchAddresses(
            query: regionName,
            token: token,
            types: ['city'],
            filters: region.id != null ? {'main_region_id': region.id} : null,
          );

          // Получаем города из результатов
          for (final result in response.data) {
            if (result.city != null) {
              final cityId = result.city!.id;
              final cityName = result.city!.name;

              if (cityId != null && cityName != null && cityName.isNotEmpty) {
                if (!citiesMap.containsKey(cityName)) {
                  citiesMap[cityName] = {'id': cityId, 'name': cityName};
                }
              }
            }
          }
        } catch (e) {
          log.d('   ❌ Ошибка при загрузке городов для области $regionName: $e');
        }
      }

      var allCities = citiesMap.values
          .map((c) => c['name'] as String)
          .toList();
      log.d('✅ ИТОГО загружено уникальных городов с API: ${allCities.length}');
      log.d('✅ ИТОГО города после объединения: ${allCities.length} (дедупликация через Set)');

      // Сортируем города для удобства
      allCities.sort();

      if (mounted && allCities.isNotEmpty) {
        setState(() {
          apiCities = allCities;
          log.d(
            '✅ apiCities обновлены в real_estate_full_filters_screen (${apiCities.length} городов)',
          );
          log.d('🏙️ apiCities final value: ${apiCities.length} cities - $apiCities');
        });
      } else if (mounted) {
        log.d('⚠️ Города не найдены (allCities.length = ${allCities.length})');
        setState(() => apiCities = []);
      }
    } catch (e) {
      log.d('❌ КРИТИЧЕСКАЯ ОШИБКА при загрузке городов: $e');
      if (mounted) {
        setState(() => apiCities = []);
      }
    } finally {
      if (mounted) {
        setState(() => isLoadingCities = false);
      }
    }
  }

  /// Загружает улицы для выбранного города с API
  Future<void> _loadStreetsForCity(String cityName) async {
    setState(() => isLoadingStreets = true);
    log.d(
      '🔄 Начинаем загрузку улиц для города: $cityName (real_estate_full_filters_screen)...',
    );

    try {
      // Получаем текущий токен из Hive
      final token = HiveService.getUserData('token') as String?;
      log.d('🔑 Токен получен: ${token != null ? "✅ YES" : "❌ NO"}');

      // Ищем улицы по названию города
      final response = await AddressService.searchAddresses(
        query: cityName,
        token: token,
        types: ['street'],
      );

      log.d('✅ Загружено ${response.data.length} результатов поиска');

      // Собираем уникальные улицы
      final streetsMap = <String, String>{};

      for (final result in response.data) {
        if (result.street != null && result.street!.name != null) {
          final streetName = result.street!.name!;
          if (!streetsMap.containsKey(streetName)) {
            streetsMap[streetName] = streetName;
          }
        }
      }

      final allStreets = streetsMap.values.toList();
      allStreets.sort(); // Сортируем алфавитно

      if (mounted && allStreets.isNotEmpty) {
        setState(() {
          apiStreets = allStreets;
          log.d(
            '✅ apiStreets обновлены для города "$cityName" (${apiStreets.length} улиц)',
          );
        });
      } else if (mounted) {
        log.d('⚠️ Улицы не найдены для города "$cityName"');
        setState(() => apiStreets = []);
      }
    } catch (e) {
      log.d('❌ КРИТИЧЕСКАЯ ОШИБКА при загрузке улиц: $e');
      log.d('🔍 Stack: ${StackTrace.current}');
      if (mounted) {
        setState(() => apiStreets = []);
      }
    } finally {
      if (mounted) {
        setState(() => isLoadingStreets = false);
        log.d('✅ Загрузка улиц завершена (isLoadingStreets = false)');
      }
    }
  }

  Widget _buildHeader() {
    return Row(
      children: [
        GestureDetector(
          onTap: () => Navigator.pop(context),
          child: const Icon(Icons.close, color: Colors.white, size: 18),
        ),
        const SizedBox(width: 13),
        const Text(
          "Фильтры",
          style: TextStyle(
            fontSize: 18,
            color: Color.fromARGB(255, 255, 255, 255),
          ),
        ),
        const Spacer(),
        GestureDetector(
          onTap: () async {
            log.d('\n🔴 ════════════════════════════════════════');
            log.d('🔴 RESET BUTTON TAPPED');
            log.d('🔴 ════════════════════════════════════════');
            
            setState(() {
              // Очищаем все фильтры
              _selectedValues.clear();
              _selectedDateSort = "";
              _selectedPriceSort = "";
              selectedCity.clear();
              selectedStreet.clear();
              dealType = "sell";
              isPrivate = null;
              
              log.d('🔴 Cleared: all filters');
            });
            
            // Удалить сохраненные фильтры для этой категории
            await HiveService.deleteCategoryFilters(widget.categoryId);
            log.d('🔴 Deleted saved filters from Hive for category 1');
            log.d('🔴 ════════════════════════════════════════\n');
          },
          child: const Text(
            "Сбросить",
            style: TextStyle(color: Colors.lightBlue, fontSize: 16),
          ),
        ),
      ],
    );
  }

  String _selectedDateSort = ""; // Новые или Старые
  String _selectedPriceSort = ""; // Дорогие или Дешевые

  Widget _buildCategoryFilterBlock() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          "Категории",
          style: TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 12),
        _buildSelectedBox(
          widget.selectedCategory,
          showRemove: false,
          backgroundColor: const Color(0xFF6B7280),
          textColor: Colors.black,
          fitWidth: true,
          verticalPadding: 6,
        ),
        const SizedBox(height: 21),
        _buildTitle("Выберите город"),
        _buildSelector(
          selectedCity.isEmpty
              ? (SelectedCityService().isAllRegions
                  ? 'Все регионы'
                  : 'Выберите город')
              : selectedCity.first,
          onTap: () async {
            // Тот же поиск по всей стране, что в форме подачи (28.09.2026).
            // Раньше здесь был список городов, собранный заранее: в нём не
            // было ни мелких посёлков, ни самой Москвы, а на запрос «москва»
            // выпадали автодороги с этим словом в названии.
            final picked = await showDialog<PlaceSuggestion>(
              context: context,
              builder: (_) => PlaceSearchDialog(
                title: 'Город или посёлок',
                hint: 'Например, Мариуполь',
                promptText: 'Введите название города или посёлка',
                emptyText: 'Такого населённого пункта не нашлось',
                allRegionsTitle: 'Все регионы',
                allRegionsSelected: SelectedCityService().isAllRegions,
                onSearch: (query) => PlacesService.cities(query),
              ),
            );

            if (picked == null || !mounted) return;

            // Запоминаем место целиком, с номером: отбор делает сервер
            // (01.10.2026, задача 24).
            if (picked.isAll) {
              SelectedCityService().setAllRegions();

              setState(() => selectedCity = <String>{});

              return;
            }

            SelectedCityService().setPlace(
              PlaceFilter(
                cityId: picked.isRegion ? null : picked.id,
                regionId: picked.isRegion ? picked.id : null,
                name: picked.name,
              ),
            );

            setState(() => selectedCity = {picked.name});

            // Улицы выбранного города: экран показывает их отдельным полем.
            _loadStreetsForCity(picked.name);
          },
          showArrow: true,
        ),
        const SizedBox(height: 16),
        _buildTitle("Выберите категорию"),
        GestureDetector(
          onTap: () => Navigator.pop(context),
          child: Container(
            height: 60,
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: secondaryBackground,
              borderRadius: BorderRadius.circular(5),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        widget.selectedCategory,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _getCategorySubtitle(),
                        style: const TextStyle(
                          color: Color(0xFF7A7A7A),
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ),
                ),
                const Text(
                  'Изменить',
                  style: TextStyle(color: Colors.lightBlue, fontSize: 14),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSortBlock() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          "Сортировка",
          style: TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 12),

        Row(
          children: [
            _sortButton("Новые", "new"),
            const SizedBox(width: 10),
            _sortButton("Старые", "old"),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            _sortButton("Дорогие", "expensive"),
            const SizedBox(width: 10),
            _sortButton("Дешевые", "cheap"),
          ],
        ),
      ],
    );
  }

  String _getCategorySubtitle() {
    // 🎯 Используем передаваемое название каталога, если оно есть, иначе "Недвижимость"
    final catalogName = widget.catalogName ?? 'Недвижимость';
    return '$catalogName / ${widget.selectedCategory}';
  }

  Widget _sortButton(String label, String key) {
    final bool isActive = (key == "new" || key == "old")
        ? _selectedDateSort == key
        : _selectedPriceSort == key;

    return Expanded(
      child: GestureDetector(
        onTap: () {
          setState(() {
            if (key == "new" || key == "old") {
              _selectedDateSort = key;
            } else if (key == "expensive" || key == "cheap") {
              _selectedPriceSort = key;
            }
          });
        },
        child: Container(
          height: 35,
          decoration: BoxDecoration(
            color: isActive ? activeIconColor : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: isActive ? Colors.transparent : Colors.white,
            ),
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                color: isActive ? Colors.white : Colors.white,
                fontSize: 16,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTitle(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 9.0),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 16,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }

  Widget _buildSelectedBox(
    String text, {
    required bool showRemove,
    VoidCallback? onRemove,
    Color? backgroundColor,
    Color? textColor,
    bool fitWidth = false,
    double verticalPadding = 12,
  }) {
    return Container(
      width: fitWidth ? null : double.infinity,
      padding: EdgeInsets.symmetric(horizontal: 14, vertical: verticalPadding),
      decoration: BoxDecoration(
        color: backgroundColor ?? secondaryBackground,
        borderRadius: BorderRadius.circular(5),
      ),
      child: Row(
        mainAxisSize: fitWidth ? MainAxisSize.min : MainAxisSize.max,
        children: [
          Text(text, style: TextStyle(color: textColor ?? Colors.white)),
          if (showRemove)
            GestureDetector(
              onTap: onRemove,
              child: const Icon(Icons.close, color: Colors.white70),
            ),
        ],
      ),
    );
  }

  Widget _buildSelector(
    String text, {
    VoidCallback? onTap,
    bool showArrow = false,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 45,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: secondaryBackground,
          borderRadius: BorderRadius.circular(5),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(text, style: const TextStyle(color: Colors.white)),
            ),
            if (showArrow)
              const Icon(Icons.chevron_right, color: Colors.white70),
          ],
        ),
      ),
    );
  }

  /*
   * Прежний `_buildPriceBlock` отсюда убран (задача 109, 14.12.2026).
   *
   * Он нигде не показывался, а оба поля в нём смотрели на ОДИН контроллер
   * площади: что в «от», что в «до» попадало одно и то же значение.
   * Настоящий блок цены теперь ниже, со своими полями.
   */

  Widget _buildCheck(String text, bool value, Function(bool) onChanged) {
    return Row(
      children: [
        Expanded(
          child: GestureDetector(
            onTap: () => onChanged(!value),
            child: Text(text, style: const TextStyle(color: Colors.white)),
          ),
        ),

        CustomCheckbox(value: value, onChanged: onChanged),
      ],
    );
  }

  Widget _buildToggleYesNo({
    required String labelYes,
    required String labelNo,
    required bool? selected,
    required Function(bool?) onChange,
  }) {
    return Row(
      children: [
        Expanded(
          child: _toggleButton(labelYes, selected == true, () {
            onChange(true);
          }),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _toggleButton(labelNo, selected == false, () {
            onChange(false);
          }),
        ),
      ],
    );
  }

  Widget _toggleButton(String text, bool active, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 35,
        decoration: BoxDecoration(
          color: active ? Colors.lightBlue : Colors.transparent,
          borderRadius: BorderRadius.circular(5),
          border: Border.all(
            color: active ? Colors.transparent : Colors.white70,
          ),
        ),
        child: Center(
          child: Text(
            text,
            style: TextStyle(color: active ? Colors.white : Colors.white70),
          ),
        ),
      ),
    );
  }

  Widget _buildThreeButtons({
    required List<String> labels,
    required int selectedIndex,
    required Function(int) onSelect,
  }) {
    return Row(
      children: [
        for (int i = 0; i < labels.length; i++) ...[
          Expanded(
            child: GestureDetector(
              onTap: () => onSelect(i),
              child: Container(
                height: 35,
                margin: EdgeInsets.only(right: i != labels.length - 1 ? 8 : 0),
                decoration: BoxDecoration(
                  color: selectedIndex == i
                      ? Colors.lightBlue
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: selectedIndex == i
                        ? Colors.transparent
                        : Colors.white70,
                  ),
                ),
                child: Center(
                  child: Text(
                    labels[i],
                    style: TextStyle(
                      color: selectedIndex == i ? Colors.white : Colors.white70,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildSelectorDropdown({
    required String label,
    required Set<String> selected,
    required List<String> options,
    required Function(Set<String>) onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildTitle(label),

        GestureDetector(
          onTap: () {
            showDialog(
              context: context,
              builder: (_) {
                return SelectionDialog(
                  title: label,
                  options: options,
                  selectedOptions: selected,
                  onSelectionChanged: onChanged,
                  allowMultipleSelection: true,
                );
              },
            );
          },
          child: Container(
            height: 45,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: secondaryBackground,
              borderRadius: BorderRadius.circular(5),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    selected.isEmpty ? "Выбрать" : selected.join(", "),
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
                const Icon(Icons.keyboard_arrow_down, color: Colors.white70),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildRange(
    String label,
    TextEditingController a,
    TextEditingController b,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildTitle(label),

        Row(
          children: [
            Expanded(child: _buildInput("От", a)),
            const SizedBox(width: 12),
            Expanded(child: _buildInput("До", b)),
          ],
        ),
      ],
    );
  }

  Widget _buildInput(String label, TextEditingController controller) {
    return Container(
      height: 45,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: secondaryBackground,
        borderRadius: BorderRadius.circular(5),
      ),
      child: Center(
        child: TextField(
          controller: controller,
          style: const TextStyle(color: Colors.white),
          decoration: InputDecoration(
            border: InputBorder.none,
            hintText: label,
            hintStyle: const TextStyle(color: Colors.white),
          ),
        ),
      ),
    );
  }

  Widget _buildTwoOption({
    required String yes,
    required String no,
    required bool? selected,
    required Function(bool) onChange,
  }) {
    return Row(
      children: [
        Expanded(
          child: _toggleButton(yes, selected == true, () => onChange(true)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _toggleButton(no, selected == false, () => onChange(false)),
        ),
      ],
    );
  }

  Widget _buildBottomButtons() {
    return Column(
      children: [
        // Свободные даты это поле фильтра, а не кнопка, и стоять оно должно
        // среди полей (28.09.2026). Раньше блок разделял «Сохранить настройки
        // фильтра» и «Показать», и кнопки выглядели не парой.
        _buildPriceBlock(),
        const SizedBox(height: 14),
        _buildBookingDatesBlock(),
        const SizedBox(height: 14),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              side: const BorderSide(color: Colors.red),
              minimumSize: const Size.fromHeight(51),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),

            onPressed: () async {
              // Сохраняем текущие фильтры в Hive
              await _saveFilterState();
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('✅ Фильтры сохранены')),
                );
              }
            },
            child: const Text(
              "Сохранить настройки фильтра",
              style: TextStyle(color: Colors.red),
            ),
          ),
        ),
        const SizedBox(height: 14),
        // const SizedBox(height: 14),
        // SizedBox(
        //   width: double.infinity,
        //   child: OutlinedButton(
        //     style: OutlinedButton.styleFrom(
        //       side: const BorderSide(color: Colors.white70),
        //       minimumSize: const Size.fromHeight(51),
        //       shape: RoundedRectangleBorder(
        //         borderRadius: BorderRadius.circular(8),
        //       ),
        //     ),
        //     onPressed: () {
        //       // TODO: Показать на карте
        //     },
        //     child: const Text(
        //       "Показать на карте",
        //       style: TextStyle(color: Colors.white),
        //     ),
        //   ),
        // ),
        // const SizedBox(height: 14),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.lightBlue,
              minimumSize: const Size.fromHeight(51),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed: () async {
              // Сохраняем фильтры перед переходом на экран результатов
              await _saveFilterState();
              
              if (mounted) {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => RealEstateFilteredScreen(
                      selectedCategory: widget.selectedCategory,
                      categoryId: widget.categoryId,
                      selectedCity: selectedCity.isNotEmpty ? selectedCity.first : null,  // 🟢 ИСПРАВЛЕНО: используем текущий выбранный город
                      // Обе границы вместе: одна без второй не имеет смысла,
                      // и сервер её не примет.
                      bookingFrom: (bookingFrom != null && bookingTo != null)
                          ? bookingFrom
                          : null,
                      bookingTo: (bookingFrom != null && bookingTo != null)
                          ? bookingTo
                          : null,
                      // Цена от и до (задача 109).
                      priceMin: _cenaIzPolya(priceMin),
                      priceMax: _cenaIzPolya(priceMax),
                      catalogId: widget.catalogId,
                    ),
                  ),
                );
              }
            },
            child: const Text(
              "Показать",
              style: TextStyle(color: Colors.white),
            ),
          ),
        ),
      ],
    );
  }

  /// Число из поля цены: всё нечисловое выбрасываем, пустое поле это
  /// «без ограничения» (задача 109).
  int? _cenaIzPolya(TextEditingController pole) {
    final tolkoTsifry = pole.text.replaceAll(RegExp(r'[^0-9]'), '');

    if (tolkoTsifry.isEmpty) return null;

    return int.tryParse(tolkoTsifry);
  }

  /*
   * Блок «Цена» (задача 109, 14.12.2026).
   *
   * Стоит рядом с «Свободно в даты» и показывается ВСЕГДА, даже когда у
   * категории нет ни одной характеристики для фильтра и выше написано
   * «Нет доступных фильтров». Цена есть у любого объявления, и отбор по
   * ней не зависит от того, завели ли в админке характеристики.
   */
  Widget _buildPriceBlock() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Цена',
          style: TextStyle(color: Colors.white, fontSize: 16),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(child: _polePriceWidget(priceMin, 'От')),
            const SizedBox(width: 12),
            Expanded(child: _polePriceWidget(priceMax, 'До')),
          ],
        ),
      ],
    );
  }

  Widget _polePriceWidget(TextEditingController controller, String hint) {
    return Container(
      height: 45,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: secondaryBackground,
        borderRadius: BorderRadius.circular(5),
      ),
      child: Center(
        child: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          style: const TextStyle(color: Colors.white),
          decoration: InputDecoration(
            border: InputBorder.none,
            hintText: hint,
            hintStyle: const TextStyle(color: Colors.white),
          ),
        ),
      ),
    );
  }

  /// Блок «Свободно в даты».
  ///
  /// Стоит рядом с кнопкой показа намеренно: это последнее, что человек
  /// уточняет перед выдачей, и здесь он видит его, а не ищет среди двух
  /// десятков фильтров выше.
  Widget _buildBookingDatesBlock() {
    final hasRange = bookingFrom != null && bookingTo != null;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: formBackground,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Свободно в даты',
            style: TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _buildDateField(
                  label: 'С какого',
                  value: bookingFrom,
                  onPick: (date) => setState(() {
                    bookingFrom = date;
                    // Конец раньше начала не бывает: сбрасываем, чтобы
                    // человек не отправил перевёрнутый промежуток.
                    if (bookingTo != null && bookingTo!.isBefore(date)) {
                      bookingTo = null;
                    }
                  }),
                  firstDate: DateTime.now(),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildDateField(
                  label: 'По какое',
                  value: bookingTo,
                  onPick: (date) => setState(() => bookingTo = date),
                  firstDate: bookingFrom ?? DateTime.now(),
                ),
              ),
            ],
          ),
          if (hasRange) ...[
            const SizedBox(height: 8),
            GestureDetector(
              onTap: () => setState(() {
                bookingFrom = null;
                bookingTo = null;
              }),
              child: const Text(
                'Убрать даты',
                style: TextStyle(color: activeIconColor, fontSize: 13),
              ),
            ),
          ],
          const SizedBox(height: 8),
          Text(
            hasRange
                ? 'Покажем то, что действительно свободно в эти даты. Объявления без подключённой брони останутся в списке: их занятость нам неизвестна.'
                : 'Выберите обе даты, чтобы искать по реальной занятости.',
            style: const TextStyle(color: Colors.grey, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _buildDateField({
    required String label,
    required DateTime? value,
    required void Function(DateTime) onPick,
    required DateTime firstDate,
  }) {
    return GestureDetector(
      onTap: () async {
        final picked = await showDatePicker(
          context: context,
          firstDate: firstDate,
          lastDate: DateTime.now().add(const Duration(days: 365)),
          initialDate: value ?? firstDate,
          builder: (context, child) => Theme(
            data: ThemeData.dark().copyWith(
              colorScheme: const ColorScheme.dark(primary: activeIconColor),
            ),
            child: child!,
          ),
        );

        if (picked != null) onPick(picked);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          color: secondaryBackground,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(color: Colors.grey, fontSize: 11)),
            const SizedBox(height: 4),
            Text(
              value == null ? 'Выбрать' : _humanDate(value),
              style: TextStyle(
                color: value == null ? Colors.grey : Colors.white,
                fontSize: 15,
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _humanDate(DateTime date) {
    const months = [
      'янв', 'фев', 'мар', 'апр', 'мая', 'июн',
      'июл', 'авг', 'сен', 'окт', 'ноя', 'дек',
    ];
    return '${date.day} ${months[(date.month - 1).clamp(0, 11)]}';
  }

}
