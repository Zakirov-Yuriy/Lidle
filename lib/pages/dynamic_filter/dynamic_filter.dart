import 'dart:io';
import 'dart:async';

import 'package:flutter/material.dart';
// Для подписи сохранённой даты («Пн, 20 апреля») при открытии объявления
// на редактирование: с сервера приходит yyyy-MM-dd.
import 'package:intl/intl.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:lidle/models/map_point.dart';
import 'package:lidle/widgets/common/advert_point_field.dart';
import 'package:lidle/widgets/components/custom_switch.dart';
import 'package:lidle/widgets/components/custom_checkbox.dart';
import 'package:lidle/widgets/components/j_calendar/j_calendar_widget.dart';
import 'package:lidle/widgets/components/k_calendar/k_calendar_widget.dart';
import 'package:lidle/widgets/dialogs/selection_dialog.dart';
import 'package:lidle/widgets/dialogs/city_selection_dialog.dart';
import 'package:lidle/widgets/dialogs/street_selection_dialog.dart';
// Поиск населённого пункта и улицы одним полем (упрощение адреса, 24.09.2026).
import 'package:lidle/widgets/dialogs/place_search_dialog.dart';
import 'package:lidle/services/places_service.dart';
import 'package:lidle/blocs/auth/auth_bloc.dart';
import 'package:lidle/blocs/auth/auth_event.dart';
import 'package:lidle/blocs/connectivity/connectivity_bloc.dart';
import 'package:lidle/blocs/connectivity/connectivity_state.dart';
import 'package:lidle/blocs/connectivity/connectivity_event.dart';
import 'package:lidle/widgets/no_internet_screen.dart';
import '../../../constants.dart';
import '../../../services/api_service.dart';
import '../../../services/address_service.dart';
import '../../../services/user_service.dart';
import '../../../services/attribute_resolver.dart';
import '../../../models/filter_models.dart';
import '../../../models/create_advert_model.dart';
import '../../../models/main_content_model.dart';
import '../../../services/token_service.dart';
import 'package:lidle/core/cache/cache_service.dart';
import 'package:lidle/core/cache/cache_keys.dart';
import 'package:lidle/pages/add_listing/real_estate_subcategories_screen.dart';
import 'package:lidle/pages/add_listing/publication_tariff_screen.dart';
import 'package:lidle/pages/profile_dashboard/my_listings/my_listings_screen.dart';
import 'package:lidle/pages/profile_dashboard/my_listings/new_listing_notifier.dart';
import 'package:lidle/core/logger.dart';

// Выделенные чистые виджеты (шаг 2 рефакторинга).
// Логику/состояние они не знают — принимают всё параметрами.
import 'widgets/style_header.dart';
import 'widgets/labeled_text_field.dart';
import 'widgets/labeled_dropdown.dart';
import 'widgets/choice_button.dart';
import 'widgets/form_primary_button.dart';
import 'widgets/required_label.dart';
import 'widgets/booking_field.dart';
import 'widgets/form_block_fields.dart';
import 'block/block_item_screen.dart';
import 'block/menu_screen.dart';
import 'block/scenarios_screen.dart';
import 'package:lidle/models/products/product_publication.dart';
import 'package:lidle/models/scenario.dart';
import 'package:lidle/pages/products/add_product/product_payment_screen.dart';
import 'package:lidle/services/scenarios_service.dart';
import 'widgets/period_fields.dart';
import 'package:lidle/models/block_item.dart';
import 'package:lidle/models/menu_content.dart';
import 'package:lidle/services/block_items_service.dart';
import 'package:lidle/services/company_contact_service.dart';
import 'package:lidle/models/advert_form_config.dart';
import 'package:lidle/services/api/attributes_api.dart';
import 'widgets/checkbox_label.dart';
// Виджеты полей (шаг 3.1 рефакторинга).
import 'widgets/price_input_field.dart';
import 'widgets/numeric_input_field.dart';
import 'widgets/dynamic_text_input_field.dart';
import 'widgets/area_range_field.dart';
// Виджеты полей (шаг 3.2 рефакторинга).
import 'widgets/checkbox_field.dart';
import 'widgets/hidden_checkbox_field.dart';
// Виджеты полей (шаг 3.3 рефакторинга).
import 'widgets/barcode_field.dart';
import 'widgets/boolean_field.dart';
import 'widgets/choice_button_grid.dart';
import 'widgets/button_group_field.dart';
// Виджеты полей (шаг 3.4 рефакторинга).
import 'widgets/single_select_dropdown_field.dart';
import 'widgets/multiple_select_dropdown_field.dart';
import 'widgets/multiple_select_popup_field.dart';
// Виджеты полей (шаг 3.5 рефакторинга).
import 'widgets/range_field.dart';
// Логика диспетчеризации полей (шаг 3.6 рефакторинга).
import 'dynamic_filter_field_resolver.dart';
// Виджеты полей (шаг 3.2 рефакторинга) — чекбоксы.
import 'widgets/checkbox_field.dart';
import 'widgets/hidden_checkbox_field.dart';

// Part-файлы со stateful-миксинами (шаг 4 рефакторинга).
// Используем `part` вместо отдельных библиотек, чтобы сохранить
// приватность (underscore-имена) для полей и методов state.
part 'state/address_api_mixin.dart';

// ============================================================
// "Утилиты для форматирования"
// ============================================================
/// Форматирует число в строку с пробелами как разделитель тысяч
/// Примеры:
///   - "10000" → "10 000"
///   - "1234567" → "1 234 567"
///   - "100" → "100"
String _formatNumberWithSpaces(String value) {
  // Удаляем все пробелы, чтобы получить чистое число
  final cleanValue = value.replaceAll(' ', '');
  
  if (cleanValue.isEmpty) return '';
  
  // Разбиваем на группы по 3 цифры справа налево и вставляем пробелы
  final parts = <String>[];
  for (var i = cleanValue.length; i > 0; i -= 3) {
    final start = (i - 3) < 0 ? 0 : (i - 3);
    parts.insert(0, cleanValue.substring(start, i));
  }
  
  return parts.join(' ');
}

/// Получает чистое число из отформатированной строки (удаляет пробелы)
String _getCleanNumber(String formattedValue) {
  return formattedValue.replaceAll(' ', '');
}

// ============================================================
// "Виджет: Экран добавления аренды квартиры в недвижимость"
// ============================================================
class DynamicFilter extends StatefulWidget {
  static const String routeName = '/add-real-estate-apt';

  final int? categoryId;
  final int?
  advertId; // ID объявления для редактирования (если null - создание нового)
  final String? defaultRegion; // Область по умолчанию
  final String? defaultCity; // Город по умолчанию
  final int? defaultRegionId; // ID области по умолчанию (для быстрой инициализации)
  final int? defaultCityId; // ID города по умолчанию (для быстрой инициализации)
  final String? defaultPhone2; // Второй телефон по умолчанию
  final String? defaultStreet; // Улица по умолчанию (адрес компании)
  final int? defaultStreetId; // ID улицы по умолчанию
  final String? defaultBuilding; // Номер дома по умолчанию (адрес компании)
  final int? defaultBuildingId; // ID дома по умолчанию

  /// Объявление о недвижимости.
  ///
  /// Для недвижимости улица и номер дома НЕ подставляются из адреса компании
  /// (16.09.2026): область и город у неё из раза в раз одни и те же, а дом
  /// каждый раз новый, и подставленный адрес офиса приходилось стирать перед
  /// каждой подачей. Область и город подставляются как обычно.
  final bool isRealEstate;

  /// Открыт с экрана модерации фидовых объявлений. В этом режиме кнопка
  /// «Обновить» просто сохраняет правки и возвращает на экран модерации
  /// (объявление помечается отредактированным), а не ведёт на экран тарифа/
  /// публикации.
  final bool fromModeration;

  const DynamicFilter({
    super.key,
    this.categoryId,
    this.advertId,
    this.defaultRegion,
    this.defaultCity,
    this.defaultRegionId,
    this.defaultCityId,
    this.defaultPhone2,
    this.defaultStreet,
    this.defaultStreetId,
    this.defaultBuilding,
    this.defaultBuildingId,
    this.isRealEstate = false,
    this.fromModeration = false,
  });

  @override
  State<DynamicFilter> createState() => _DynamicFilterState();
}

// ============================================================
// "Класс состояния: Управление состоянием экрана аренды квартиры"
// ============================================================
class _DynamicFilterState extends State<DynamicFilter>
    with _AddressApiMixin {
  // =============== UI Mode ===============
  static const bool _isSubmissionMode =
      true; // DynamicFilter is for creating/submitting ads

  // =============== Edit Mode ===============
  bool _isEditMode = false; // Режим редактирования

  /// Настройки бронирования из блока стиля L или M.
  ///
  /// `null` значит «блока в форме нет или бронь не включали»: тогда поле
  /// `booking` в запрос не попадает вовсе, и сервер не заводит лишнего
  /// расписания каждому объявлению категории.
  Map<String, dynamic>? _bookingSettings;

  /// Что уже настроено у объявления. Заполняется при редактировании, чтобы
  /// блок открылся с текущими значениями, а не с умолчаниями: иначе
  /// сохранение формы молча сбрасывало бы настройки владельца.
  Map<String, dynamic>? _bookingInitial;

  /// Первый встреченный атрибут бронирования.
  ///
  /// Блок брони у объявления ровно один, даже если заказчик по недосмотру
  /// повесил на категорию и L, и M. Два расписания невозможны: часы и ночи
  /// меряют одно и то же время, и второй блок либо блокировал бы первый, либо
  /// молча затирал его настройки по дороге на сервер.
  int? _bookingAttributeId;
  // ignore: unused_field
  Map<String, dynamic>? _editAdvertData; // Данные объявления для редактирования
  // ignore: unused_field
  bool _isLoadingEditData = false; // Загрузка данных объявления
  int? _editAdvertCategoryId; // Категория объявления при редактировании

  // =============== Main state ===============
  List<Attribute> _attributes = [];
  Map<int, dynamic> _selectedValues = {};
  bool _isLoading = true;
  bool _isPublishing = false;

  /// Публикация по всей стране (07.10.2026, задача 73).
  ///
  /// Город в форме остаётся обязательным: это адрес продавца, по нему
  /// считается регион и собираются выгрузки. Отметка снимает только
  /// ограничение показа: объявление видно в выдаче любого города.
  /// Пометка характеристики, которая означает «Показывать по всей России».
  /// Приходит с сервера в поле `type_field`.
  static const String kNationwideTypeField = 'nationwide';

  /// Та ли это характеристика. Пометку держит [AttributesApi]: модель
  /// собирается генератором, которого в проекте нет, поэтому новое поле у
  /// неё не завести.
  bool _isNationwideAttribute(Attribute attr) =>
      AttributesApi.typeFieldOf(attr.id) == kNationwideTypeField;

  bool _isNationwide = false;
  String _publishingProgress = '';
  Map<int, TextEditingController> _controllers = {};

  // Category name and attribute resolver
  String _categoryName = '';
  late AttributeResolver _attributeResolver = AttributeResolver(
    [],
  ); // Инициализируется when filters loaded

  // User contacts
  List<Map<String, dynamic>> _userPhones = [];
  List<Map<String, dynamic>> _userEmails = [];
  List<Map<String, dynamic>> _userTelegrams = [];
  List<Map<String, dynamic>> _userWhatsapps = [];
  List<Map<String, dynamic>> _userMaxes = [];

  // Text Controllers
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _descriptionController = TextEditingController();
  final TextEditingController _priceController = TextEditingController();

  /// Постоянная часть формы по категории (22.09.2026): есть ли «Цена»,
  /// подпись первого поля, путь категории. Приходит с атрибутами.
  AdvertFormConfig _form = AdvertFormConfig.fallback;

  /// Заполненные экраны блоков «Добавить …» (залы ресторана) по номеру
  /// блока. Уходят на сервер после объявления (22.09.2026).
  final Map<int, List<BlockItemDraft>> _blockItems = {};

  /// Залы, удалённые при правке: их надо удалить и на сервере.
  final List<int> _removedBlockItemIds = [];

  /// Сценарии бизнеса, «Таблица распределения» (22.09.2026).
  List<ScenarioDraft> _scenarios = [];
  bool _scenariosDirty = false;
  final TextEditingController _contactNameController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _phone1Controller = TextEditingController();
  final TextEditingController _phone2Controller = TextEditingController();
  final TextEditingController _telegramController = TextEditingController();
  final TextEditingController _whatsappController = TextEditingController();
  // NOTE: контроллеры _regionController/_cityController/_streetController/
  // _buildingController живут в `_AddressApiMixin` (методы миксина
  // пишут в них напрямую). Доступны здесь через `with _AddressApiMixin`.

  // ===== Свич "ИИ" для заголовка/описания (только фидовые объявления) =====
  //
  // У объявлений из фида бэк отдаёт и оригинальный текст (name/description),
  // и переписанный ИИ (name_draft/description_draft). Свич справа от метки
  // поля выбирает, что показать: включён — текст ИИ (по умолчанию),
  // выключен — оригинал из фида.
  bool _isFeedAdvert = false;
  String _feedOriginalName = '';
  String _feedOriginalDescription = '';
  String? _feedAiName; // null, если ИИ ещё не переписал заголовок
  String? _feedAiDescription; // null, если ИИ ещё не переписал описание
  bool _titleAiEnabled = true; // по умолчанию показываем ИИ-текст
  bool _descriptionAiEnabled = true;

  // 🔧 BUGFIX: FocusNode для управления фокусом цены и предотвращения автоскролла
  final FocusNode _priceFocusNode = FocusNode();

  // Scroll controller for error handling
  final ScrollController _scrollController = ScrollController();

  /// Метка на карте, поставленная человеком (задача 71, 27.11.2026).
  ///
  /// Пусто означает «считай по адресу»: точку найдёт сервер после
  /// сохранения. Заполнено означает, что человек показал место сам, и тогда
  /// координаты уходят вместе с адресом, а сервер помечает их как его
  /// метку и больше не пересчитывает.
  MapPoint? _pin;

  // NOTE: Все адресные поля (regions/cities/streets/buildings lists,
  // search caches, selected values/IDs) живут в `_AddressApiMixin`
  // (part-файл этой же библиотеки). Они доступны тут благодаря
  // `with _AddressApiMixin` — обращайся к ним напрямую по имени.

  // =============== Validation Errors ===============
  Map<String, String?> _fieldErrors = {}; // Stores validation error messages

  @override
  void initState() {
    super.initState();

    // 🔧 ВАЖНО: Инициализируем _cities как пустой список
    // Города будут загружены ТОЛЬКО с API после выбора региона
    _cities = [];
    // log.d(
    //   '✅ initState: _cities инициализирован как пустой список (будут загружены с API)',
    // );

    // Проверить режим редактирования
    _isEditMode = widget.advertId != null;
    // log.d('🔧 DynamicFilter initState:');
    // log.d('   - advertId: ${widget.advertId}');
    // log.d('   - categoryId: ${widget.categoryId}');
    // log.d('   - isEditMode: $_isEditMode');

    // Используем разные сценарии инициализации для создания vs редактирования
    if (_isEditMode) {
      // При редактировании: сначала загрузить данные, потом атрибуты
      // log.d('   → Starting initialization for EDITING mode');
      _initializeForEditing();
    } else {
      // При создании: загрузить атрибуты, контакты, регионы
      // log.d('   → Starting initialization for CREATION mode');
      _initializeForCreation();
    }
  }

  /// Инициализация для создания нового объявления
  Future<void> _initializeForCreation() async {
    // ✅ Load attributes and support data concurrently
    await Future.wait([_loadAttributes(), _loadUserContacts(), _loadRegions()]);

    // 🔧 Адрес по умолчанию: из переданного экраном выбора категории, а если
    // там пусто, из профиля компании (22.09.2026), см. _companyAddress().
    await _initializeDefaultAddressValues();

    // Черновик, надиктованный Алисе (задача 106, 11.12.2026).
    await _podstavitChernovikAlisy();

    // Автозаполнение для тестирования (after all data loaded)
    Future.delayed(const Duration(milliseconds: 500), () {
      _autoFillFormForTesting();
    });
  }

  /// Подставить в форму то, что человек надиктовал Алисе (задача 106).
  ///
  /// Голосом навык собирает только название и цену: раздел, адрес,
  /// контакты и фотографии голосом не собрать. Названное лежит у нас
  /// черновиком неделю, и когда человек открывает форму подачи, оно
  /// подставляется сюда.
  ///
  /// Черновик отдаётся ОДИН РАЗ и на сервере очищается: иначе человек,
  /// зашедший подать второе объявление, увидел бы поля от первого.
  ///
  /// Ошибку глушим молча. Черновика нет почти у всех, и падать или
  /// показывать уведомление из-за его отсутствия незачем: форма просто
  /// откроется пустой, как раньше.
  Future<void> _podstavitChernovikAlisy() async {
    // Правим только пустые поля: если человек уже начал заполнять форму
    // сам, затирать его ввод нельзя.
    if (_titleController.text.isNotEmpty) return;

    try {
      final response = await ApiService.get('/me/alice-draft');
      final data = response['data'];

      if (data is! Map) return;

      final name = (data['name'] ?? '').toString().trim();
      final price = data['price'];

      if (name.isEmpty) return;

      if (!mounted) return;

      setState(() {
        _titleController.text = name;

        if (price != null && _priceController.text.isEmpty) {
          _priceController.text = _formatNumberWithSpaces(price.toString());
        }
      });
    } catch (_) {
      // Молча: см. комментарий выше.
    }
  }

  /// Инициализация для редактирования объявления
  Future<void> _initializeForEditing() async {
    // log.d(
    //   '📝 [EDIT MODE] Step 1: Loading advert data FIRST to get category...',
    // );

    // 1️⃣ СНАЧАЛА загружаем только ID категории из объявления
    // НЕ заполняем данные в контроллеры еще - им нужны атрибуты
    await _loadAdvertCategoryOnly();

    // log.d(
    //   '📝 [EDIT MODE] Step 2: Now loading attributes for category $_editAdvertCategoryId...',
    // );

    // 2️⃣ Теперь загружаем атрибуты для ПРАВИЛЬНОЙ категории
    await _loadAttributes();

    // log.d(
    //   '📝 [EDIT MODE] Step 3: Attributes loaded. Now loading full advert data...',
    // );

    // ✅ Add delay for setState() to process attribute changes in UI
    await Future.delayed(const Duration(milliseconds: 100));

    // 3️⃣ ПОТОМ загружаем все данные объявления (используем правильные атрибуты)
    await _loadAdvertDataForEditing();

    // Залы и другие экраны блоков «Добавить …» (22.09.2026).
    if (widget.advertId != null) await _loadBlockItems(widget.advertId!);

    // log.d(
    //   '📝 [EDIT MODE] Step 4: Repopulating controllers after attributes + advert data loaded...',
    // );

    // 4️⃣ Пересоздаем контроллеры с правильными значениями
    if (_isEditMode && _editAdvertData != null) {
      _repopulateControllersAfterAttributesLoaded();
    }

    // log.d('📝 [EDIT MODE] Step 5: Loading contacts and regions...');

    // 5️⃣ Загружаем вспомогательные данные
    await _loadUserContacts();
    await _loadRegions();

    // log.d('📝 [EDIT MODE] Initialization complete!');
  }

  /// Перезагружает данные фильтра при восстановлении подключения
  Future<void> _reloadFilterData() async {
    try {
      setState(() {
        _isLoading = true;
      });

      if (_isEditMode) {
        // При редактировании: перезагружаем данные объявления и атрибуты
        await Future.wait([
          _loadAttributes(),
          _loadUserContacts(),
          _loadRegions(),
        ]);
        // Если есть данные объявления, обновляем их
        if (widget.advertId != null) {
          await _loadAdvertDataForEditing();
          _repopulateControllersAfterAttributesLoaded();
        }
      } else {
        // При создании: перезагружаем атрибуты и данные поддержки
        await Future.wait([
          _loadAttributes(),
          _loadUserContacts(),
          _loadRegions(),
        ]);
      }

      setState(() {
        _isLoading = false;
      });
    } catch (e) {
      // log.d('Error reloading filter data: $e');
      setState(() {
        _isLoading = false;
      });
    }
  }

  /// 🔧 Инициализирует значения области, города и телефона по умолчанию
  /// Вызывается при создании нового объявления если переданы widget.defaultRegion и/или widget.defaultCity
  Future<void> _initializeDefaultAddressValues() async {
    try {
      // 0️⃣ Откуда брать область и город.
      //
      // Экран выбора категории передаёт их из памяти телефона, а туда они
      // попадают только после того, как человек откроет экран «Данные
      // компании». На свежей установке там пусто, и форма открывалась с
      // пустым адресом (22.09.2026). Тогда спрашиваем профиль компании.
      String? defRegion = widget.defaultRegion;
      int? defRegionId = widget.defaultRegionId;
      String? defCity = widget.defaultCity;
      int? defCityId = widget.defaultCityId;

      if (defRegion == null || defRegion.isEmpty) {
        final company = await _companyAddress();
        if (company != null) {
          defRegion = company.region;
          defRegionId = company.regionId;
          defCity = company.city;
          defCityId = company.cityId;
        }
      }

      final fRegion = defRegion;
      final fRegionId = defRegionId;
      final fCity = defCity;
      final fCityId = defCityId;

      // Населённый пункт по умолчанию из адреса компании (24.09.2026).
      //
      // Раньше город подставлялся только через область: сначала выбиралась
      // область, по ней загружался список городов, и в нём искался нужный. Если
      // область не совпадала (Москва лежит внутри области), город терялся.
      // Теперь достаточно самого города: область сервер выводит из него сам.
      if (fCityId != null && fCity != null && fCity.isNotEmpty) {
        setState(() {
          _selectedCity = {fCity};
          _selectedCityId = fCityId;
          _cityController.text = fCity;
          _selectedCityPlaceLabel =
              (fRegion != null && fRegion.isNotEmpty) ? fRegion : null;
          _selectedRegionId = fRegionId;
          _selectedCityMainRegionId = fRegionId;
          if (fRegionId != null) {
            mainRegionId = fRegionId;
          }
          if (fRegion != null && fRegion.isNotEmpty) {
            _selectedRegion = {fRegion};
            _regionController.text = fRegion;
          }
        });

        log.d('🎯 Город по умолчанию: "$fCity" (ID: $fCityId)');
      } else if (fRegionId != null && fRegion != null && fRegion.isNotEmpty) {
        // Города у компании нет. Так выглядит адрес в Москве, Петербурге и
        // Севастополе: там в справочнике сам регион и есть населённый пункт.
        // Проверяем это у сервера и подставляем его в поле города.
        // null значит «сервер не ответил»: считаем, что это обычная область.
        final isRegionCity =
            await PlacesService.isRegionCity(fRegionId, fRegion) ?? false;

        if (!mounted) return;

        setState(() {
          _selectedRegion = {fRegion};
          _selectedRegionId = fRegionId;
          mainRegionId = fRegionId;

          if (isRegionCity) {
            _selectedPlaceRegionId = fRegionId;
            _selectedCity = {fRegion};
            _cityController.text = fRegion;
            _selectedCityMainRegionId = fRegionId;
          }
        });
      }

      // 3.5️⃣ Улица и номер дома по умолчанию (адрес компании).
      //
      // Для недвижимости пропускаем: дом в объявлении каждый раз свой, и
      // адрес офиса человеку пришлось бы стирать вручную (16.09.2026).
      // «Бронирование» тоже: заведений у компании бывает несколько, а
      // область и город обычно одни (22.09.2026).
      if (!widget.isRealEstate &&
          !_form.isBooking &&
          widget.defaultStreet != null &&
          widget.defaultStreet!.isNotEmpty &&
          widget.defaultStreetId != null) {
        setState(() {
          _selectedStreet = {widget.defaultStreet!};
          _selectedStreetId = widget.defaultStreetId;
          _streets = [
            {'name': widget.defaultStreet!, 'id': widget.defaultStreetId},
          ];
          if (widget.defaultBuilding != null &&
              widget.defaultBuilding!.isNotEmpty &&
              widget.defaultBuildingId != null) {
            _selectedBuilding = {widget.defaultBuilding!};
            _selectedBuildingId = widget.defaultBuildingId;
            _buildings = [
              {'name': widget.defaultBuilding!, 'id': widget.defaultBuildingId},
            ];
            _buildingController.text = widget.defaultBuilding!;
          }
        });
        log.d('🎯 Default street/building set from company');
      }

      // 4️⃣ Инициализируем второй телефон по умолчанию
      if (widget.defaultPhone2 != null && widget.defaultPhone2!.isNotEmpty) {
        setState(() {
          _phone2Controller.text = widget.defaultPhone2!;
        });
        log.d('🎯 Default phone2 set: "${widget.defaultPhone2}"');
      }
    } catch (e) {
      log.d('❌ Error initializing default address values: $e');
    }
  }

  /// Область и город из профиля компании (`GET /companies/{userId}`).
  ///
  /// Заодно кладём их в память телефона теми же ключами, что и экран «Данные
  /// компании», чтобы в следующий раз не ходить на сервер. Улицу и дом не
  /// трогаем: их ключи пишет только сам экран компании.
  ///
  /// Не получилось, значит null: адрес человек выберет сам, как раньше.
  Future<({String region, int regionId, String city, int? cityId})?>
      _companyAddress() async {
    try {
      final token = TokenService.currentToken;
      if (token == null || token.isEmpty) return null;

      int? asId(dynamic v) =>
          v is int ? v : (v is num ? v.toInt() : int.tryParse('${v ?? ''}'));

      var userId = asId(UserService.getLocal('userId'));
      userId ??= (await UserService.getProfile(token: token)).id;
      if (userId == null) return null;

      final resp = await CompanyContactService.getCompanyProfile(
        userId: userId,
        token: token,
      );
      final data = resp['data'] is Map ? resp['data'] as Map : const {};
      final address = data['address'] is Map ? data['address'] as Map : const {};

      final region = (address['main_region_name'] ?? '').toString();
      final regionId = asId(address['main_region_id']);
      if (region.isEmpty || regionId == null) return null;

      final city = (address['city_name'] ?? '').toString();
      final cityId = asId(address['city_id']);

      await UserService.saveLocal('companyRegion', region);
      await UserService.saveLocal('companyRegionId', '$regionId');
      await UserService.saveLocal('companyCity', city);
      await UserService.saveLocal('companyCityId', cityId?.toString() ?? '');

      log.d('🎯 Адрес компании из профиля: $region, $city');

      return (region: region, regionId: regionId, city: city, cityId: cityId);
    } catch (e) {
      log.d('⚠️ Не удалось получить адрес компании: $e');
      return null;
    }
  }

  @override
  void dispose() {
    // 🔧 BUGFIX: Очищаем FocusNode для цены
    _priceFocusNode.dispose();
    
    _scrollController.dispose();
    _titleController.dispose();
    _descriptionController.dispose();
    _priceController.dispose();
    _contactNameController.dispose();
    _emailController.dispose();
    _phone1Controller.dispose();
    _phone2Controller.dispose();
    _telegramController.dispose();
    _whatsappController.dispose();
    _buildingController.dispose();
    _controllers.forEach((key, controller) => controller.dispose());
    _controllers.clear();
    super.dispose();
  }

  /// Маппинг стилей фильтров: Style (просмотр) → Style2 (подача объявления)
  /// Согласно ui_filter_styles.md, при подаче объявления используются разные стили
  ///
  /// ВАЖНО: Style I (скрытые чекбоксы) → Style B (чекбоксы) для полей:
  /// - Возможен торг
  /// - Без комиссии
  /// - Возможность обмена
  /// Эти поля имеют is_title_hidden=true и is_multiple=true
  String _getSubmissionStyle(String apiStyle) {
    // API returns Style for viewing listings, but we need Style2 for submission form
    const styleMapping = {
      'A': 'A1', // Текстовое поле → Input
      'B': 'B', // Чекбокс → без изменений
      'C': 'C', // Да/Нет → без изменений
      'D': 'D1', // Множественный выбор → Popup/CheckboxList
      'E': 'E1', // Диапазон целых → Range (от/до)
      'F': 'F', // Popup множественный → без изменений
      'G': 'G1', // Числовое поле → Input (number)
      'H': 'H', // Текстовое поле → без изменений
      'I': 'B', // Скрытые чекбоксы → Style B (чекбокс) для подачи объявления
      'manual': 'manual',
    };
    return styleMapping[apiStyle] ?? apiStyle;
  }

  /// Получить ID атрибута "Вам предложат цену" безопасно
  /// Гарантирует наличие ID, так как атрибут всегда добавляется в _loadAttributes()
  int? _getOfferPriceAttributeId() {
    // Просто делегируем resolver'у — он уже умеет искать
    // по названию, частичному совпадению и другим критериям
    return _attributeResolver.getOfferPriceAttributeId();
  }

  /// Человекочитаемое имя поля для ошибок валидации с бэка.
  /// Сырые ключи (`attributes.values.1234`, `address.city_id`, `region_id`)
  /// превращаем в понятные названия («Этаж», «Город», «Область» и т.п.),
  /// чтобы менеджеру было ясно, какое поле некорректно.
  String _humanFieldLabel(String field) {
    const staticLabels = {
      'name': 'Заголовок',
      'description': 'Описание',
      'price': 'Цена',
      'is_auto_renew': 'Автопродление',
      'region_id': 'Область',
      'address': 'Адрес',
      'address.region_id': 'Регион',
      'address.city_id': 'Город',
      'address.district_id': 'Район',
      'address.street_id': 'Улица',
      'address.building_id': 'Дом',
      'contacts': 'Контакты',
      'attributes': 'Характеристики',
      'attributes.value_selected': 'Характеристики',
      'attributes.values': 'Характеристики',
    };
    if (staticLabels.containsKey(field)) return staticLabels[field]!;

    // Пытаемся вытащить id атрибута из ключа и подставить его название.
    final idMatch = RegExp(r'(\d+)').firstMatch(field);
    if (idMatch != null) {
      final attrId = int.tryParse(idMatch.group(1)!);
      if (attrId != null) {
        final attr = _attributes.firstWhere(
          (a) => a.id == attrId,
          orElse: () => Attribute(id: 0, title: '', order: 0, values: []),
        );
        if (attr.id != 0 && attr.title.isNotEmpty) return attr.title;
      }
    }
    return field;
  }

  Future<void> _loadAttributes() async {
    try {
      // Определяем категорию: из редактирования, затем из параметра, затем по умолчанию 2
      final categoryId = _editAdvertCategoryId ?? widget.categoryId ?? 2;
      log.d('');
      log.d('🎯 _loadAttributes() called:');
      log.d('   - categoryId: $categoryId');
      log.d('   Loading attributes for category: $categoryId');
      final token = TokenService.currentToken;

      // ИСПОЛЬЗУЕМ /adverts/create ВМЕСТО /meta/filters
      // Этот endpoint возвращает правильные ID атрибутов для конкретной категории
      // и включает обязательный атрибут "Вам предложат цену" (для категории 3)
      List<Attribute> loadedAttributes;

      try {
        // Пытаемся получить атрибуты через /adverts/create
        loadedAttributes = await ApiService.getAdvertCreationAttributes(
          categoryId: categoryId,
          token: token,
        );
        log.d('✅ Loaded attributes via /adverts/create');
      } catch (e) {
        log.d('⚠️ Fallback to /meta/filters');
        // Fallback на старый метод
        final response = await ApiService.getMetaFilters(
          categoryId: categoryId,
          token: token,
        );
        loadedAttributes = response.filters;
      }

      // 🔍 DEBUG: Логируем все атрибуты и ищем "Вам предложат цену"
      log.d('');
      log.d('📋 ALL ATTRIBUTES FOR CATEGORY $categoryId:');
      for (final attr in loadedAttributes) {
        if (attr.title.toLowerCase().contains('предложат') ||
            attr.title.toLowerCase().contains('торг') ||
            attr.id == 1048 || attr.id == 1050 || attr.id == 1051 || attr.id == 1052) {
          log.d('   ⭐ ID: ${attr.id}, Title: "${attr.title}", isRequired: ${attr.isRequired}');
        }
      }
      log.d('');

      // Convert to mutable list and apply Style → Style2 mapping for submission form
      var mutableFilters = List<Attribute>.from(loadedAttributes);

      // Apply submission style mapping (Style → Style2)
      // Save both original style and transformed style
      mutableFilters = mutableFilters.map((attr) {
        final submissionStyle = _getSubmissionStyle(attr.style);
        // Create new attribute with both styles preserved
        return Attribute(
          id: attr.id,
          title: attr.title,
          isFilter: attr.isFilter,
          isRange: attr.isRange,
          isMultiple: attr.isMultiple,
          isHidden: attr.isHidden,
          isRequired: attr.isRequired,
          isTitleHidden: attr.isTitleHidden,
          isSpecialDesign: attr.isSpecialDesign,
          isPopup: attr.isPopup,
          isMaxValue: attr.isMaxValue,
          maxValue: attr.maxValue,
          vmText: attr.vmText,
          dataType: attr.dataType,
          style: attr.style, // Keep original API style
          styleSingle: attr.styleSingle,
          style2: submissionStyle, // Add transformed style for submission
          order: attr.order,
          values: attr.values,
        );
      }).toList();

      // Инициализируем resolver для динамического поиска ID атрибутов
      _attributeResolver = AttributeResolver(mutableFilters);
      log.d('');
      log.d('📋 ═══════════════════════════════════════════════════════');
      log.d('📋 CATEGORY $categoryId - ATTRIBUTES LOADED');
      log.d('📋 ═══════════════════════════════════════════════════════');
      _attributeResolver.debugPrintAll(prefix: '   ');
      _attributeResolver.debugPrintCriticalAttributes(prefix: '   ');
      log.d('📋 ═══════════════════════════════════════════════════════');
      log.d('');

      // Получаем ID критических атрибутов динамически
      var offerPriceAttrId = _attributeResolver.getOfferPriceAttributeId();
      log.d('🔍 getOfferPriceAttributeId() returned: $offerPriceAttrId');

      // Если не нашли по имени, это может быть категория, которая не требует этого атрибута
      // (например, Jobs и т.д.). В этом случае просто возвращаем null и не добавляем атрибут
      if (offerPriceAttrId == null) {
        log.d('⚠️ Offer Price Attribute not found in this category (normal for non-real estate)');
      }

      // Проверяем наличие обязательного атрибута "Вам предложат цену"
      final hasOfferPriceAttr = mutableFilters.any(
        (a) => a.id == offerPriceAttrId,
      );

      log.d('');
      log.d('🔷 FINAL OFFER PRICE ATTRIBUTE:');
      log.d('   - ID: $offerPriceAttrId');
      log.d('   - Exists in filters: $hasOfferPriceAttr');
      if (hasOfferPriceAttr) {
        final attr = mutableFilters.firstWhere((a) => a.id == offerPriceAttrId!);
        log.d('   - Title: "${attr.title}"');
        log.d('   - Is Required: ${attr.isRequired}');
      }
      log.d('');

      if (mounted) {
        setState(() {
          _attributes = mutableFilters;
          _isLoading = false;
          _form = AttributesApi.formFor(categoryId);

          // 🔧 CRITICAL FIX: Clean up selected values that don't exist in this category
          // This prevents sending attributes from another category
          // (e.g., when editing an advert from one category, then switching to another)
          final validAttributeIds = mutableFilters.map((a) => a.id).toSet();
          _selectedValues.removeWhere(
            (attrId, _) => !validAttributeIds.contains(attrId),
          );

          // Инициализируем "Вам предложат цену" на false по умолчанию
          // Значение остаётся false до тех пор, пока пользователь не нажмёт чекбокс
          if (offerPriceAttrId != null &&
              mutableFilters.any((a) => a.id == offerPriceAttrId)) {
            _selectedValues[offerPriceAttrId] = false;
          }
        });
      }

      // Load category name
      _loadCategoryInfo();
    } catch (e) {
      // log.d('Error loading attributes from API: $e');
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
      // Retry after 5 seconds
      Future.delayed(const Duration(seconds: 5), () {
        if (mounted) _loadAttributes();
      });
    }
  }

  /// 🔍 Загружает ТОЛЬКО ID категории из объявления
  /// Используется при редактировании для определения правильной категории перед загрузкой атрибутов
  Future<void> _loadAdvertCategoryOnly() async {
    if (widget.advertId == null) return;

    try {
      final token = TokenService.currentToken;
      final advertId = widget.advertId!;

      log.d('📂 [CATEGORY] Loading category ID from advert $advertId...');

      final response = await ApiService.get('/adverts/$advertId', token: token);

      // Парсим ответ API
      late final Map<String, dynamic> advertData;
      if (response.containsKey('data')) {
        final data = response['data'];
        if (data is List && data.isNotEmpty) {
          advertData = data[0] as Map<String, dynamic>;
        } else if (data is Map<String, dynamic>) {
          advertData = data;
        } else {
          advertData = response;
        }
      } else {
        advertData = response;
      }

      // ✅ ИЗВЛЕКАЕМ КАТЕГОРИЮ ИЗ ОБЪЯВЛЕНИЯ
      int? extractedCategoryId;

      // Вариант 1: category_id
      if (advertData.containsKey('category_id') &&
          advertData['category_id'] != null) {
        extractedCategoryId = advertData['category_id'] as int;
        log.d('   ✅ Found category_id = $extractedCategoryId');
      }

      // Вариант 2: если category это Map с id
      if (extractedCategoryId == null &&
          advertData.containsKey('category') &&
          advertData['category'] is Map) {
        final categoryData = advertData['category'] as Map<String, dynamic>;
        if (categoryData.containsKey('id')) {
          extractedCategoryId = categoryData['id'] as int;
          log.d('   ✅ Found category.id = $extractedCategoryId');
        }
      }

      // Вариант 3: Если это передано как widget.categoryId (параметр навигации)
      if (extractedCategoryId == null && widget.categoryId != null) {
        extractedCategoryId = widget.categoryId;
        log.d('   ✅ Using widget.categoryId = $extractedCategoryId (fallback)');
      }

      // Установляем найденную категорию
      if (extractedCategoryId != null) {
        _editAdvertCategoryId = extractedCategoryId;
        log.d('   ✅ SET _editAdvertCategoryId = $_editAdvertCategoryId');
      } else {
        log.d('   ⚠️ Could not find category ID, will use default = 2');
        _editAdvertCategoryId = 2; // Default fallback
      }
    } catch (e) {
      log.d('   ❌ Error loading category ID: $e');
      _editAdvertCategoryId = 2; // Fallback
    }
  }

  /// Загрузить данные объявления для редактирования
  Future<void> _loadAdvertDataForEditing() async {
    if (widget.advertId == null) return;

    try {
      setState(() => _isLoadingEditData = true);

      final token = TokenService.currentToken;
      final advertId = widget.advertId!;

      // Получаем полные данные объявления через публичный эндпоинт
      // В API есть /adverts/{id} который возвращает все необходимые данные
      // log.d('📥 Loading advert data for editing: $advertId');

      final response = await ApiService.get('/adverts/$advertId', token: token);

      // Парсим ответ API: response всегда Map<String, dynamic>
      late final Map<String, dynamic> advertData;
      if (response.containsKey('data')) {
        final data = response['data'];
        if (data is List && data.isNotEmpty) {
          advertData = data[0] as Map<String, dynamic>;
        } else if (data is Map<String, dynamic>) {
          advertData = data;
        } else {
          advertData = response;
        }
      } else {
        advertData = response;
      }

      // log.d('📦 Loaded advert data: ${advertData.keys.toList()}');
      // log.d('📦 Full advert type data: ${advertData['type']}');

      // 🔄 КАТЕГОРИЯ УЖЕ ЗАГРУЖЕНА В _loadAdvertCategoryOnly()
      // Используем это значение для правильного парсинга атрибутов
      // log.d('   Using _editAdvertCategoryId = $_editAdvertCategoryId from previous load');

      if (mounted) {
        setState(() {
          _editAdvertData = advertData;
          _isLoadingEditData = false;
        });
      }

      // Заполняем основные поля формы
      await Future.delayed(const Duration(milliseconds: 100));

      // Заголовок и описание. Для фидовых объявлений бэк отдаёт и оригинал
      // (name/description), и переписанный ИИ (name_draft/description_draft).
      // Показываем ИИ-текст по умолчанию, а свич "ИИ" у поля даёт вернуть
      // оригинал из фида. Для обычных объявлений свича нет, ведём себя как
      // раньше — просто заполняем name/description.
      final originalName = advertData['name'] as String? ?? '';
      final originalDescription = advertData['description'] as String? ?? '';
      final aiNameRaw = advertData['name_draft'] as String?;
      final aiDescriptionRaw = advertData['description_draft'] as String?;

      final aiName =
          (aiNameRaw != null && aiNameRaw.isNotEmpty) ? aiNameRaw : null;
      final aiDescription =
          (aiDescriptionRaw != null && aiDescriptionRaw.isNotEmpty)
              ? aiDescriptionRaw
              : null;

      if (mounted) {
        setState(() {
          // Публикация по всей стране (07.10.2026, задача 73). Без этой
          // строки отметка слетала бы при каждом редактировании: форма
          // отправляет её всегда, и пустое значение затёрло бы прежний выбор.
          _isNationwide = advertData['is_nationwide'] == true;

          _isFeedAdvert = advertData['is_feed'] == true;

          /*
           * Метка, которую человек поставил раньше (задача 71, 27.11.2026).
           *
           * Берём только свою метку, посчитанную по адресу не берём: иначе
           * форма при первом же сохранении отправила бы её обратно как
           * поставленную рукой, и объявление навсегда перестало бы
           * пересчитываться при смене адреса.
           */
          final savedPoint = MapPoint.fromJson(advertData['point']);
          _pin = savedPoint != null && savedPoint.isPin ? savedPoint : null;

          _feedOriginalName = originalName;
          _feedOriginalDescription = originalDescription;
          _feedAiName = aiName;
          _feedAiDescription = aiDescription;

          // Свич включён по умолчанию (показываем ИИ), но только если ИИ-текст есть.
          _titleAiEnabled = aiName != null;
          _descriptionAiEnabled = aiDescription != null;

          _titleController.text = _titleAiEnabled ? aiName! : originalName;
          _descriptionController.text =
              _descriptionAiEnabled ? aiDescription! : originalDescription;
        });
      }

      if (advertData.containsKey('price')) {
        final price = advertData['price'];
        if (price != null) {
          // Форматируем цену с пробелами для отображения
          _priceController.text = _formatNumberWithSpaces(price.toString());
          // log.d('✅ Filled price: $price');
        }
      }

      // Адрес. Предпочитаем структурный блок advert_address (id + name по
      // уровням) — он заполняет выпадашки надёжно, включая область. Если бэк
      // его не прислал (старый формат ответа), откатываемся на разбор строки.
      final structuredAddress = advertData['advert_address'];
      if (structuredAddress is Map<String, dynamic>) {
        await _populateAddressFromStructured(structuredAddress);
        // log.d('✅ Filled address from structured block');
      } else if (advertData.containsKey('address')) {
        final fullAddress = advertData['address'] as String? ?? '';

        // 🔧 Парсим адрес при редактировании (запасной путь для старого API)
        // API возвращает адрес как строка: "г. Донецк, ул. Бутовская" или "Область, г. Донецк, ул. Бутовская, д. 70"
        await _populateAddressFieldsFromEdit(fullAddress);
        // log.d('✅ Filled address: $fullAddress');
      }

      // Заполняем контакты если есть (может быть в разных местах)
      String contactName = '';
      if (advertData.containsKey('contact_name')) {
        contactName = advertData['contact_name'] as String? ?? '';
      } else if (advertData.containsKey('user') && advertData['user'] is Map) {
        final user = advertData['user'] as Map<String, dynamic>;
        if (user.containsKey('name')) {
          contactName = user['name'] as String? ?? '';
        }
      }

      if (contactName.isNotEmpty) {
        // 📝 Парсим полное имя на отдельные части - в поле только первое слово (имя)
        final nameParts = contactName.trim().split(RegExp(r'\s+'));
        final firstName = nameParts.isNotEmpty ? nameParts.first : contactName;
        _contactNameController.text = firstName;
        // log.d('✅ Filled contact name (first name only): $firstName');
      }

      // ✅ ЗАПОЛНЯЕМ АТРИБУТЫ ИЗ ОБЪЯВЛЕНИЯ
      _populateAttributesFromAdvert(advertData);

      // ✅ ЗАГРУЖАЕМ ИЗОБРАЖЕНИЯ ИЗ ОБЪЯВЛЕНИЯ
      await _loadAdvertImages(advertData);

      // ✅ ЗАПОЛНЯЕМ КОНТАКТЫ ИЗ ОБЪЯВЛЕНИЯ
      _populateContactsFromAdvert(advertData);

      // Настройки бронирования лежат отдельно от объявления, в своих
      // таблицах, поэтому и запрашиваются отдельно. Без этого блок в форме
      // открывался бы с умолчаниями, и сохранение молча сбрасывало бы то,
      // что владелец настроил раньше.
      await _loadBookingSettings();

      // log.d('✅ Advert data loaded successfully');
    } catch (e) {
      // log.d('❌ Error loading advert data: $e');
      if (mounted) {
        setState(() => _isLoadingEditData = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Ошибка загрузки данных: $e')));
      }
    }
  }

  /// Подтягивает текущие настройки бронирования при редактировании.
  ///
  /// Молчим при любой неудаче: блок бронирования есть далеко не у всех
  /// категорий, и ругаться на человека из-за настроек, которых у объявления
  /// может и не быть, незачем. Тогда блок просто откроется с умолчаниями.
  Future<void> _loadBookingSettings() async {
    final advertId = widget.advertId;

    if (advertId == null) return;

    try {
      final response = await ApiService.get('/me/adverts/$advertId/booking');
      final data = response['data'];

      if (data is Map<String, dynamic> && mounted) {
        // Через setState: настройки приезжают ПОСЛЕ первой отрисовки формы, и
        // без перерисовки блок так и остался бы с умолчаниями.
        setState(() => _bookingInitial = data);
      }
    } catch (_) {
      // Настроек нет или бронь в этой категории не заведена — это не ошибка.
    }
  }

  /// 🔧 Заполняет атрибуты формы из загруженного объявления
  /// Парсит структуру attributes из API ответа и заполняет _selectedValues
  void _populateAttributesFromAdvert(Map<String, dynamic> advertData) {
    if (!advertData.containsKey('attributes')) {
      log.d('ℹ️ No attributes found in advert data');
      return;
    }

    try {
      final attributesData = advertData['attributes'];

      if (attributesData is Map<String, dynamic>) {
        log.d('🔍 Populating attributes from advert...');

        // ✅ Обратное маппирование value_selected - найти к каким атрибутам относятся ID значений
        if (attributesData.containsKey('value_selected')) {
          final valueSelected = attributesData['value_selected'];
          if (valueSelected is List && _attributes.isNotEmpty) {
            log.d('   value_selected IDs: $valueSelected');

            // Для каждого ID значения найти атрибут по его значениям
            for (final valueId in valueSelected) {
              // Поищем в _attributes, какой атрибут содержит это значение
              for (final attr in _attributes) {
                final matchingValue = attr.values.firstWhere(
                  (val) => val.id == valueId,
                  orElse: () => const Value(id: 0, value: ''),
                );

                if (matchingValue.id != 0) {
                  // Нашли! Добавляем это значение в selectedValues для этого атрибута
                  setState(() {
                    if (_selectedValues[attr.id] is Set<String>) {
                      (_selectedValues[attr.id] as Set<String>).add(
                        matchingValue.value,
                      );
                    } else {
                      _selectedValues[attr.id] = {matchingValue.value};
                    }
                  });
                  log.d(
                    '   ✅ Attr ${attr.id} "${attr.title}": added value "${matchingValue.value}"',
                  );
                  break; // Found, move to next value ID
                }
              }
            }
          }
        }

        // ✅ Заполняем values - это числовые/строковые атрибуты с поддержкой диапазонов
        if (attributesData.containsKey('values')) {
          final values = attributesData['values'];
          if (values is Map<String, dynamic>) {
            log.d('   values: $values');

            values.forEach((attrIdStr, valueData) {
              try {
                final attrId = int.parse(attrIdStr);
                final attr = _attributes.firstWhere(
                  (a) => a.id == attrId,
                  orElse: () =>
                      Attribute(id: 0, title: '', order: 0, values: []),
                );

                if (attr.id != 0) {
                  // Найден атрибут
                  if (valueData is Map<String, dynamic>) {
                    // Календарь (стили J и K): с сервера приходят строки
                    // "yyyy-MM-dd HH:mm" в value и value_to. Разбираем их
                    // обратно на подпись для экрана, машинную дату и время.
                    if (attr.dataType == 'date') {
                      final from = _parseCalendarStamp(valueData['value']);
                      final to = _parseCalendarStamp(valueData['value_to']);

                      setState(() {
                        _selectedValues[attrId] = {
                          'dateFrom': from?['label'],
                          'timeFrom': from?['time'],
                          'isoFrom': from?['iso'],
                          'dateTo': to?['label'],
                          'timeTo': to?['time'],
                          'isoTo': to?['iso'],
                        };
                      });
                      log.d(
                        '   ✅ Attr $attrId: календарь ${valueData['value']} — ${valueData['value_to']}',
                      );
                    }
                    // Проверяем есть ли это диапазон (max_value) или просто значение
                    else if (valueData.containsKey('max_value')) {
                      // Это диапазон (e.g. пол, площадь)
                      setState(() {
                        _selectedValues[attrId] = {
                          'min': valueData['value'],
                          'max': valueData['max_value'],
                        };
                      });
                      log.d(
                        '   ✅ Attr $attrId: range value=${valueData['value']}, max=${valueData['max_value']}',
                      );
                    } else if (valueData.containsKey('value')) {
                      // Простое числовое значение
                      final value = valueData['value'];

                      // Для булевских атрибутов (like оферт 1048)
                      if (attr.dataType == 'boolean') {
                        setState(() {
                          _selectedValues[attrId] =
                              (value == 1 || value == true);
                        });
                        log.d('   ✅ Attr $attrId: boolean value=$value');
                      } else {
                        // Значение кладём И в поле ввода, И в карту значений
                        // (07.10.2026). Раньше при готовом поле ввода оно
                        // уходило только туда, а карта оставалась пустой.
                        // Сбор перед отправкой идёт по карте, поэтому
                        // характеристика не уезжала на сервер вовсе, и
                        // человек видел заполненное поле и отказ
                        // «обязательный атрибут не заполнен».
                        if (_controllers[attrId] != null) {
                          _controllers[attrId]!.text = value.toString();
                        }

                        setState(() {
                          _selectedValues[attrId] = value.toString();
                        });
                        log.d('   ✅ Attr $attrId: value=$value');
                      }
                    }
                  } else {
                    // Простое значение без структуры
                    setState(() {
                      _selectedValues[attrId] = valueData;
                    });
                    log.d('   ✅ Attr $attrId: simple value=$valueData');
                  }
                } else {
                  log.d(
                    '   ⚠️ Attribute ID $attrId not found in loaded attributes',
                  );
                }
              } catch (e) {
                log.d('   ⚠️ Error parsing attribute "$attrIdStr": $e');
              }
            });
          }
        }

        log.d('✅ Attributes population complete');
      } else if (attributesData is List) {
        log.d('ℹ️ Attributes returned as list format');
        log.d('   List length: ${(attributesData as List).length}');

        // Обработка List формата: [{id, value, max_value, values_id}, ...]
        try {
          final attributesList = attributesData as List<dynamic>;
          // ⚠️ НЕ переносим старые значения! Начинаем с чистого листа
          final tempSelectedValues = <int, dynamic>{};

          log.d('   _attributes available: ${_attributes.length}');
          if (_attributes.isEmpty) {
            log.d('   ⚠️ WARNING: _attributes is empty! Cannot process values');
            return;
          }

          // Отслеживаем какие атрибуты обработаны
          final processedAttrIds = <int>{};

          for (final attrItem in attributesList) {
            if (attrItem is Map<String, dynamic> &&
                attrItem.containsKey('id')) {
              final attrId = attrItem['id'] as int?;
              if (attrId == null) continue;

              processedAttrIds.add(attrId);

              // Найти атрибут в loaded _attributes
              final attr = _attributes.firstWhere(
                (a) => a.id == attrId,
                orElse: () => Attribute(id: 0, title: '', order: 0, values: []),
              );

              if (attr.id == 0) {
                log.d('   ⚠️ Attr $attrId not found in _attributes');
                continue;
              }

              log.d('   Processing Attr $attrId "${attr.title}"...');

              // ✅ CASE 1: values_id - для множественных выборов (D1, F типы)
              if (attrItem.containsKey('values_id')) {
                final valuesId = attrItem['values_id'];
                if (valuesId is List && valuesId.isNotEmpty) {
                  log.d('      ✅ Has values_id: $valuesId');

                  final selectedSet = <String>{};
                  for (final valueId in valuesId) {
                    final valueInt = valueId is int
                        ? valueId
                        : (int.tryParse(valueId.toString()) ?? 0);

                    // Найти value по ID в attr.values
                    final matchingValue = attr.values.firstWhere(
                      (val) => val.id == valueInt,
                      orElse: () => const Value(id: 0, value: ''),
                    );

                    if (matchingValue.id != 0) {
                      selectedSet.add(matchingValue.value);
                    }
                  }

                  if (selectedSet.isNotEmpty) {
                    // 🔧 SPECIAL: Если это чекбокс (I тип) - преобразовать в boolean
                    if (attr.styleSingle == 'I') {
                      tempSelectedValues[attrId] =
                          true; // Если значение есть - true
                      log.d('      ✅ I-type checkbox: Set to TRUE');
                    } else {
                      // C1, D1, F типы - оставить как Set
                      tempSelectedValues[attrId] = selectedSet;
                      log.d(
                        '      ✅ Added to tempSelectedValues: $selectedSet',
                      );
                    }
                  } else {
                    log.d(
                      '      ⚠️ values_id пусто или не найдено в values - пропускаем',
                    );
                  }
                } else {
                  log.d(
                    '      ⚠️ values_id отсутствует или пусто - пропускаем',
                  );
                }
              }
              // ✅ CASE 2: календарь (стили J и K). Значение приходит парой
              // строк «yyyy-MM-dd HH:mm»: начало в value, конец в value_to.
              // Проверять надо ДО ветки диапазона и простого значения, иначе
              // дата уедет в них как обычная строка и в поля не вернётся.
              else if (attr.dataType == 'date' && attrItem['value'] != null) {
                final from = _parseCalendarStamp(attrItem['value']);
                final to = _parseCalendarStamp(attrItem['value_to']);

                tempSelectedValues[attrId] = {
                  'dateFrom': from?['label'],
                  'timeFrom': from?['time'],
                  'isoFrom': from?['iso'],
                  'dateTo': to?['label'] ?? from?['label'],
                  'timeTo': to?['time'],
                  'isoTo': to?['iso'],
                };
                log.d(
                  '      ✅ Календарь: ${attrItem['value']} — ${attrItem['value_to']}',
                );
              }
              // ✅ CASE 3: value + max_value - для диапазонов (E1 типы)
              else if (attrItem.containsKey('max_value') &&
                  attrItem['max_value'] != null) {
                final minVal = attrItem['value'];
                final maxVal = attrItem['max_value'];

                tempSelectedValues[attrId] = {'min': minVal, 'max': maxVal};
                log.d('      ✅ Range: $minVal - $maxVal');
              }
              // ✅ CASE 4: value - для простых значений (G1, H типы)
              else if (attrItem.containsKey('value') &&
                  attrItem['value'] != null) {
                final value = attrItem['value'];
                tempSelectedValues[attrId] = value;
                log.d('      ✅ Value: $value (type: ${value.runtimeType})');
              }
            }
          }

          // Ссылка на видео (20.10.2026, задача 10).
          //
          // Форма правки грузит обычную карточку объявления, а в ней ссылки
          // в списке характеристик НЕТ намеренно: она уже показана плеером,
          // и голый адрес строкой рядом с «Этаж» и «Площадь» выглядит
          // мусором. Поэтому поле видео открывалось пустым, и сохранение
          // затирало ссылку.
          //
          // Берём её из разобранного видео: сервер отдаёт его отдельным
          // полем карточки, вместе с исходным адресом.
          final videoReview = advertData['video_review'];

          if (videoReview is Map && videoReview['url'] != null) {
            final videoAttr = _attributes.firstWhere(
              (a) => a.style == 'V' || a.styleSingle == 'V1',
              orElse: () => Attribute(id: 0, title: '', order: 0, values: []),
            );

            if (videoAttr.id != 0) {
              tempSelectedValues[videoAttr.id] = '${videoReview['url']}';
              log.d('      ✅ Ссылка на видео: ${videoReview['url']}');
            }
          }

          log.d('   Processed ${processedAttrIds.length} attributes from API');
          log.d(
            '   tempSelectedValues prepared: ${tempSelectedValues.length} items',
          );
          log.d('   Content: $tempSelectedValues');

          // 🔄 Один раз setState() с ВСЕ значения
          if (tempSelectedValues.isNotEmpty) {
            setState(() {
              _selectedValues = tempSelectedValues;
            });
            log.d(
              '✅ setState() called. _selectedValues now has ${_selectedValues.length} items',
            );
          }

          log.d('✅ List format attributes processed');
        } catch (e) {
          log.d('❌ Error processing list format: $e');
        }
      }
    } catch (e) {
      log.d('❌ Error populating attributes: $e');
    }
  }

  /// � Пересоздает контроллеры с правильными значениями ПОСЛЕ загрузки атрибутов
  /// Это нужно для того чтобы UI отобразил предзаполненные значения
  void _repopulateControllersAfterAttributesLoaded() {
    try {
      log.d('🔄 Repopulating controllers after attributes loaded...');
      log.d('   _selectedValues: $_selectedValues');
      log.d('   _attributes count: ${_attributes.length}');

      // НЕ очищаем контроллеры! Просто обновляем их текст
      // Потому что они уже используются в UI через putIfAbsent

      for (final attr in _attributes) {
        if (_selectedValues.containsKey(attr.id)) {
          final value = _selectedValues[attr.id];

          log.d(
            '   Updating attr ${attr.id} "${attr.title}": value=$value (styleSingle: ${attr.styleSingle})',
          );

          // CASE 1: Множество (Set) - для C1 и F типов
          if (value is Set) {
            if (value.isEmpty) {
              log.d('     ℹ️ Empty set for attr ${attr.id} - skip');
              continue;
            }

            // ✅ Для C1 (single choice) и F (multiple select) - берем первый элемент
            final firstValue = value.first.toString();
            if (_controllers.containsKey(attr.id)) {
              _controllers[attr.id]!.text = firstValue;
              log.d('     ✅ Updated Controller (from set) with "$firstValue"');
            } else {
              _controllers[attr.id] = TextEditingController(text: firstValue);
              log.d('     ✅ Created Controller (from set) with "$firstValue"');
            }
          }
          // CASE 2: Простое текстовое значение
          else if (value is String) {
            if (_controllers.containsKey(attr.id)) {
              _controllers[attr.id]!.text = value;
              log.d('     ✅ Updated text controller with "$value"');
            } else {
              _controllers[attr.id] = TextEditingController(text: value);
              log.d('     ✅ Created text controller with "$value"');
            }
          }
          // CASE 3: Диапазон (E1) - обновляем оба контроллера
          else if (value is Map &&
              (value.containsKey('min') || value.containsKey('max'))) {
            final minVal = (value['min'] ?? '').toString();
            final maxVal = (value['max'] ?? '').toString();
            final minKey = attr.id * 2;
            final maxKey = attr.id * 2 + 1;

            if (_controllers.containsKey(minKey)) {
              _controllers[minKey]!.text = minVal;
            } else {
              _controllers[minKey] = TextEditingController(text: minVal);
            }

            if (_controllers.containsKey(maxKey)) {
              _controllers[maxKey]!.text = maxVal;
            } else {
              _controllers[maxKey] = TextEditingController(text: maxVal);
            }

            log.d('     ✅ Updated range controllers: min=$minVal, max=$maxVal');
          }
          // CASE 4: Числовое значение
          else if (value is num) {
            if (_controllers.containsKey(attr.id)) {
              _controllers[attr.id]!.text = value.toString();
            } else {
              _controllers[attr.id] = TextEditingController(
                text: value.toString(),
              );
            }
            log.d('     ✅ Updated numeric controller with $value');
          }
        }
      }

      // При редактировании оба чекбокса торга по умолчанию ВКЛЮЧЕНЫ и уходят
      // на бек: "Вам предложат цену" (скрытый обязательный атрибут 1048) и
      // видимый чекбокс "Возможен торг". offer-price и так всегда отправляется
      // как value:1 (см. сборку payload), поэтому включаем галочки, чтобы UI
      // совпадал с тем, что реально уходит на сервер.
      if (_isEditMode) {
        // Id атрибутов торга РАЗНЫЕ по категориям, поэтому берём их через
        // resolver, а не хардкодом (иначе, например, в коммерции «Вам предложат
        // цену» оставался выключенным). offer-price и так всегда уходит на бек
        // как value:1, здесь просто синхронизируем галочку с реальной отправкой.
        final offerPriceId = _getOfferPriceAttributeId();
        if (offerPriceId != null) {
          _selectedValues[offerPriceId] = true; // "Вам предложат цену"
        }
        final bargainId = _attributeResolver.getBargainAttributeId();
        if (bargainId != null) {
          _selectedValues[bargainId] = true; // "Возможен торг"
        }
        log.d('   ✅ Торг включён по умолчанию (offer-price + bargain, по resolver)');
      }

      // �🔔 ВАЖНО: Вызываем setState() чтобы UI пересчитался
      if (mounted) {
        setState(() {
          // Контроллеры обновлены выше, setState будет пересчитан UI
        });
      }

      log.d('✅ Controllers repopulation complete');
    } catch (e) {
      log.d('❌ Error repopulating controllers: $e');
    }
  }

  /// �📸 Загружает изображения объявления из API
  /// Скачивает каждое изображение и сохраняет локально
  Future<void> _loadAdvertImages(Map<String, dynamic> advertData) async {
    try {
      // Ищем изображения в разных возможных местах API ответа
      List<dynamic> imageUrls = [];

      if (advertData.containsKey('media') && advertData['media'] is List) {
        imageUrls = advertData['media'];
      } else if (advertData.containsKey('images') &&
          advertData['images'] is List) {
        imageUrls = advertData['images'];
      } else if (advertData.containsKey('photos') &&
          advertData['photos'] is List) {
        imageUrls = advertData['photos'];
      }

      if (imageUrls.isEmpty) {
        log.d('ℹ️ No images found in advert data');
        return;
      }

      log.d('📸 Found ${imageUrls.length} images, downloading...');

      final tempDir = await getTemporaryDirectory();
      final List<File> downloadedImages = [];
      // Имена файлов на сервере, синхронно с downloadedImages.
      final List<String> downloadedNames = [];

      for (int i = 0; i < imageUrls.length; i++) {
        try {
          final imageData = imageUrls[i];
          String? imageUrl;

          // Парсим URL из разных форматов
          if (imageData is String) {
            imageUrl = imageData;
          } else if (imageData is Map<String, dynamic>) {
            imageUrl =
                imageData['url'] ??
                imageData['link'] ??
                imageData['path'] ??
                imageData['image'];
          }

          if (imageUrl == null || imageUrl.isEmpty) {
            log.d('⚠️ Image $i has no URL');
            continue;
          }

          // Убедимся что URL полный
          if (!imageUrl.startsWith('http')) {
            imageUrl =
                'https://api.lidle.io' +
                (imageUrl.startsWith('/') ? '' : '/') +
                imageUrl;
          }

          // Скачиваем изображение
          log.d('  ↓ Downloading image $i: $imageUrl');
          final response = await http
              .get(Uri.parse(imageUrl))
              .timeout(
                const Duration(seconds: 15),
                onTimeout: () {
                  log.d('  ⏱️ Timeout downloading image $i');
                  throw TimeoutException('Timeout loading image $i');
                },
              );

          if (response.statusCode == 200) {
            // Сохраняем в временную директорию
            final fileName =
                'advert_image_${DateTime.now().millisecondsSinceEpoch}_$i.jpg';
            final file = File('${tempDir.path}/$fileName');
            await file.writeAsBytes(response.bodyBytes);

            downloadedImages.add(file);
            // Имя файла на сервере = последний сегмент URL (совпадает с тем,
            // что хранится в advert->images). Нужно, чтобы при сохранении
            // вернуть картинку строкой, а не перезаливать файлом.
            final segments = Uri.parse(imageUrl).pathSegments;
            downloadedNames.add(
              segments.isNotEmpty ? segments.last : imageUrl,
            );
            log.d('  ✅ Saved image $i: $fileName');
          } else {
            log.d('  ❌ Failed to download image $i: ${response.statusCode}');
          }
        } catch (e) {
          log.d('  ❌ Error downloading image $i: $e');
          // Продолжаем загружать остальные изображения
          continue;
        }
      }

      if (downloadedImages.isNotEmpty && mounted) {
        setState(() {
          _images.addAll(downloadedImages);
          _imageServerNames.addAll(downloadedNames);
          _originalServerImages.addAll(downloadedNames);
        });
        log.d(
          '✅ Images loaded successfully: ${downloadedImages.length}/${imageUrls.length}',
        );
      }
    } catch (e) {
      log.d('❌ Error loading advert images: $e');
    }
  }

  /// 📞 Заполняет контактные поля из объявления
  /// Берет контакты из объявления (не из профиля пользователя)
  /// Это важно для редактирования - показать исходные контакты, а не текущие
  void _populateContactsFromAdvert(Map<String, dynamic> advertData) {
    try {
      // Заполняем телефон
      if (advertData.containsKey('phone') && advertData['phone'] != null) {
        final phone = advertData['phone'].toString();
        if (phone.isNotEmpty) {
          _phone1Controller.text = phone;
          log.d('✅ Filled phone: $phone');
        }
      }

      // Заполняем email
      if (advertData.containsKey('email') && advertData['email'] != null) {
        final email = advertData['email'].toString();
        if (email.isNotEmpty) {
          _emailController.text = email;
          log.d('✅ Filled email: $email');
        }
      }

      // Заполняем telegram
      if (advertData.containsKey('telegram') &&
          advertData['telegram'] != null) {
        final telegram = advertData['telegram'].toString();
        if (telegram.isNotEmpty) {
          _telegramController.text = telegram;
          log.d('✅ Filled telegram: $telegram');
        }
      }

      // Заполняем whatsapp
      if (advertData.containsKey('whatsapp') &&
          advertData['whatsapp'] != null) {
        final whatsapp = advertData['whatsapp'].toString();
        if (whatsapp.isNotEmpty) {
          _whatsappController.text = whatsapp;
          log.d('✅ Filled whatsapp: $whatsapp');
        }
      }

      log.d('✅ Contacts population complete');
    } catch (e) {
      log.d('❌ Error populating contacts: $e');
    }
  }

  Future<void> _loadCategoryInfo() async {
    try {
      // В режиме редактирования показываем РЕАЛЬНУЮ категорию объявления
      // (_editAdvertCategoryId), а не параметр навигации widget.categoryId.
      // Иначе у фидовых объявлений в блоке «Категория» всегда висела дефолтная
      // «Продажа квартир», хотя объявление, например, коммерческое.
      final catId = _editAdvertCategoryId ?? widget.categoryId;
      if (catId == null) {
        if (mounted) {
          setState(() {
            _categoryName = 'Категория';
          });
        }
        return;
      }

      final token = TokenService.currentToken;
      // Get category info by ID
      final category = await ApiService.getCategory(catId, token: token);

      if (mounted) {
        setState(() {
          _categoryName = category.name;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _categoryName = 'Категория';
        });
      }
    }
  }

  Future<void> _loadUserContacts() async {
    try {
      final token = TokenService.currentToken;
      // log.d('📱 Token obtained, loading user contacts...');
      if (token == null) {
        // log.d('❌ Token is null, cannot load contacts');
        return;
      }

      // Load phones - REQUIRED for publishing
      try {
        // log.d('📞 Loading phones from /me/settings/phones...');
        final phonesResponse = await ApiService.get(
          '/me/settings/company/phones',
          token: token,
        );
        // API returns { "data": [...] } without success field
        if (phonesResponse['data'] is List) {
          _userPhones = List<Map<String, dynamic>>.from(phonesResponse['data']);
          // log.d('✅ Loaded phones: ${_userPhones.length} phone(s)');
        } else {
          // log.d('⚠️ Phones response format incorrect');
        }
      } catch (e) {
        // log.d('❌ Error loading phones: $e');
      }

      // Load emails
      try {
        // log.d('📧 Loading emails from /me/settings/emails...');
        final emailsResponse = await ApiService.get(
          '/me/settings/company/emails',
          token: token,
        );
        // API returns { "data": [...] } without success field
        if (emailsResponse['data'] is List) {
          _userEmails = List<Map<String, dynamic>>.from(emailsResponse['data']);
          // log.d('✅ Loaded emails: ${_userEmails.length} email(s)');
        } else {
          // log.d('⚠️ Emails response format incorrect');
        }
      } catch (e) {
        // log.d('❌ Error loading emails: $e');
      }

      // Load telegrams
      try {
        // log.d('💬 Loading telegrams from /me/settings/telegrams...');
        final telegramsResponse = await ApiService.get(
          '/me/settings/company/telegrams',
          token: token,
        );
        // API returns { "data": [...] } without success field
        if (telegramsResponse['data'] is List) {
          _userTelegrams = List<Map<String, dynamic>>.from(
            telegramsResponse['data'],
          );
          // log.d('✅ Loaded telegrams: ${_userTelegrams.length} telegram(s)');
        } else {
          // log.d('⚠️ Telegrams response format incorrect');
        }
      } catch (e) {
        // log.d('❌ Error loading telegrams: $e');
      }

      // Max компании (поле «Ссылка на ваш чат в Max»).
      try {
        final maxesResponse = await ApiService.get(
          '/me/settings/company/maxes',
          token: token,
        );
        if (maxesResponse['data'] is List) {
          _userMaxes = List<Map<String, dynamic>>.from(maxesResponse['data']);
        }
      } catch (e) {
        // ignore
      }

      // У компании нет whatsapp — не подставляем чужой контакт в объявление.
      _userWhatsapps = [];

      // Название КОМПАНИИ → «Контактное лицо», плюс первый email/телефон/telegram
      // компании. Префилл делаем только при СОЗДАНИИ, чтобы при редактировании не
      // перетереть контакты, сохранённые в самом объявлении.
      try {
        final userProfile = await UserService.getProfile(token: token);
        String companyName = '';
        try {
          final companyResp = await ApiService.get(
            '/companies/${userProfile.id}',
            token: token,
          );
          // GET /companies/{id} возвращает data КОЛЛЕКЦИЕЙ (список из одной
          // компании), поэтому имя лежит в data[0].name. Раньше data парсили
          // как объект и companyName всегда выходил пустым — контактное лицо
          // компании не подставлялось. Обрабатываем и список, и объект.
          final rawCompanyData = companyResp['data'];
          Map<String, dynamic> companyData = <String, dynamic>{};
          if (rawCompanyData is List &&
              rawCompanyData.isNotEmpty &&
              rawCompanyData.first is Map) {
            companyData = Map<String, dynamic>.from(rawCompanyData.first as Map);
          } else if (rawCompanyData is Map) {
            companyData = Map<String, dynamic>.from(rawCompanyData);
          }
          companyName = (companyData['name'] ?? '').toString().trim();
        } catch (e) {
          // log.d('⚠️ Error loading company name: $e');
        }

        // Префилл контактами компании. В режиме редактирования заполняем ТОЛЬКО
        // пустые поля, чтобы не перетереть контакты, уже сохранённые в самом
        // объявлении. У фидовых объявлений своих контактов нет (в объявлении
        // приходит только название компании как «Контактное лицо»), поэтому
        // раньше при публикации из фида email, телефоны и Max оставались
        // пустыми. Теперь пустые поля подставляются из данных компании и в
        // режиме редактирования тоже.
        if (mounted) {
          setState(() {
            // Контактное лицо = ПОЛНОЕ название компании (магазина) из
            // /companies/{id}. Для фидовых объявлений (режим модерации)
            // перезаписываем всегда: в объявление контактное лицо приходит из
            // имени пользователя и обрезается до первого слова («ООО Авангард»
            // -> «ООО»), поэтому берём полное название компании. Для ручного
            // создания/редактирования — только если поле пустое.
            if (companyName.isNotEmpty &&
                (widget.fromModeration ||
                    _contactNameController.text.trim().isEmpty)) {
              _contactNameController.text = companyName;
            }
            // Первый email компании.
            if (_userEmails.isNotEmpty &&
                _emailController.text.trim().isEmpty) {
              _emailController.text = (_userEmails[0]['email'] ?? '').toString();
            }
            // Первый и второй телефон компании.
            if (_userPhones.isNotEmpty &&
                _phone1Controller.text.trim().isEmpty) {
              _phone1Controller.text = (_userPhones[0]['phone'] ?? '').toString();
            }
            if (_userPhones.length > 1 &&
                _phone2Controller.text.trim().isEmpty) {
              _phone2Controller.text = (_userPhones[1]['phone'] ?? '').toString();
            }
            // Ссылка на чат в Max: сначала из maxes компании, иначе telegram.
            if (_telegramController.text.trim().isEmpty) {
              if (_userMaxes.isNotEmpty) {
                _telegramController.text =
                    (_userMaxes[0]['username'] ?? '').toString();
              } else if (_userTelegrams.isNotEmpty) {
                _telegramController.text =
                    (_userTelegrams[0]['username'] ?? '').toString();
              }
            }
          });
        }
      } catch (e) {
        // log.d('⚠️ Error loading company contacts: $e');
      }

      if (mounted) {
        setState(() {});
      }
      // log.d('✅ User contacts loading complete');
    } catch (e) {
      // log.d('❌ Error loading user contacts: $e');
      // log.d('   Stack trace: ${StackTrace.current}');
    }
  }

  // 🧪 ТЕСТОВОЕ АВТОЗАПОЛНЕНИЕ ФОРМЫ (ОТКЛЮЧЕНО)
  // Автозаполнение было нужно для тестирования, теперь отключено
  void _autoFillFormForTesting() {
    if (!mounted) return;

    // Автозаполнение отключено - все поля оставляем пустыми
    // Пользователь должен заполнить форму вручную

    // Только инициализируем обязательный атрибут "Вам предложат цену" значением true
    // Но только если этот атрибут существует в этой категории
    final offerPriceAttrId = _getOfferPriceAttributeId();
    if (offerPriceAttrId != null &&
        _attributes.any((a) => a.id == offerPriceAttrId)) {
      _selectedValues[offerPriceAttrId] = true;
      // log.d('🧪 Auto-fill DISABLED - user must fill form manually');
      // log.d('   Only initialized required attribute $offerPriceAttrId = true');
    } else {
      // log.d('🧪 Auto-fill DISABLED - could not find offer price attribute');
    }
  }

  int? mainRegionId = 1; // Track main_region.id for top-level region_id
  List<File> _images = [];
  // Индекс главной фотографии в _images. Главная показывается первой в
  // объявлении (сервер хранит её как images[0]). По умолчанию — первая.
  int _mainImageIndex = 0;
  // Для каждого элемента _images: имя файла на сервере (если это уже
  // загруженная картинка объявления) или null (если это только что выбранное
  // локальное фото). Индексы синхронизированы с _images.
  final List<String?> _imageServerNames = [];
  // Имена всех картинок, пришедших с сервера при открытии на редактирование.
  // Нужны, чтобы понять, какие из них пользователь удалил.
  final List<String> _originalServerImages = [];
  final ImagePicker _picker = ImagePicker();

  /// Снимает одну фотографию с камеры
  Future<void> _pickImageFromCamera() async {
    final pickedFile = await _picker.pickImage(source: ImageSource.camera);
    if (pickedFile != null) {
      setState(() {
        _images.add(File(pickedFile.path));
        _imageServerNames.add(null); // новое локальное фото
        _fieldErrors.remove('images');
      });
    }
  }

  /// Выбирает несколько фотографий из галереи
  Future<void> _pickMultipleImagesFromGallery() async {
    final pickedFiles = await _picker.pickMultiImage();
    if (pickedFiles.isNotEmpty) {
      setState(() {
        // Добавляем выбранные фотографии в список
        for (final pickedFile in pickedFiles) {
          _images.add(File(pickedFile.path));
          _imageServerNames.add(null); // новое локальное фото
        }
        _fieldErrors.remove('images');
      });
      if (mounted) {
        // log.d();
      }
    }
  }

  void _showImageSourceActionSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF232E3C),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
      builder: (BuildContext context) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Spacer(),
                  Padding(
                    padding: const EdgeInsets.only(right: 13.0),
                    child: IconButton(
                      icon: const Icon(Icons.close, color: Colors.white),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(left: 30.0),
                child: Column(
                  children: <Widget>[
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: SvgPicture.asset(
                        'assets/showImageSourceActionSheet/camera-01.svg',
                      ),
                      title: const Text(
                        'Сделать фотографию',
                        style: TextStyle(color: Colors.white),
                      ),
                      onTap: () {
                        _pickImageFromCamera();
                        Navigator.of(context).pop();
                      },
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: SvgPicture.asset(
                        'assets/showImageSourceActionSheet/image-01.svg',
                      ),
                      title: const Text(
                        'Загрузить несколько фотографий',
                        style: TextStyle(color: Colors.white),
                      ),
                      onTap: () {
                        Navigator.of(context).pop();
                        _pickMultipleImagesFromGallery();
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _removeImage(int index) {
    setState(() {
      _images.removeAt(index);
      if (index < _imageServerNames.length) {
        _imageServerNames.removeAt(index);
      }
      // Поддерживаем корректный индекс главной фотографии.
      if (_images.isEmpty) {
        _mainImageIndex = 0;
      } else if (index == _mainImageIndex) {
        // Удалили главную — главной становится первая.
        _mainImageIndex = 0;
      } else if (index < _mainImageIndex) {
        _mainImageIndex -= 1;
      }
    });
  }

  /// Пометить фотографию как главную (показывается первой в объявлении).
  void _setMainImage(int index) {
    if (index < 0 || index >= _images.length) return;
    if (index == _mainImageIndex) return; // уже главная — ничего не делаем
    setState(() {
      _mainImageIndex = index;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Эта фотография теперь главная — она будет показываться первой в объявлении',
        ),
        duration: Duration(seconds: 3),
      ),
    );
  }

  bool? isIndividualSelected =
      null; // null = not selected, true = Частное лицо, false = Бизнес
  bool isSecondarySelected = true;
  bool isMortgageYes = true;

  bool isBargain = false;
  bool isNoCommission = false;
  bool isExchange = false;
  bool isPledge = false;
  bool isUrgent = false;
  bool isInstallment = false;
  bool isRemoteDeal = false;
  bool isClientPrice = false;
  bool isAutoRenewal = false;
  bool isAutoRenewal1 = false;

  String _selectedAction = 'publish';

  // ignore: unused_element
  void _togglePersonType(bool isIndividual) {
    setState(() {
      isIndividualSelected = isIndividual;
      // Dynamically get seller type attribute ID instead of hardcoding 19
      final sellerTypeAttrId = _attributeResolver.getSellerTypeAttributeId();
      if (sellerTypeAttrId != null) {
        _selectedValues[sellerTypeAttrId] = isIndividual
            ? 'Частное лицо'
            : 'Бизнес';
        // log.d();
      } else {
        // log.d('⚠️ Seller type attribute ID not found in category');
      }
    });
  }

  CreateAdvertRequest _collectFormData() {
    // Collect attributes
    final Map<String, dynamic> attributes = {
      'value_selected': <int>[],
      'values': <String, dynamic>{},
    };

    // 🔍 ДИАГНОСТИКА: Начало сбора атрибутов
    log.d('');
    log.d('═══════════════════════════════════════════════════════');
    log.d('🔍 ДИАГНОСТИКА: _collectFormData() Начало');
    log.d('═══════════════════════════════════════════════════════');
    log.d('📋 Загруженные атрибуты в _attributes:');
    for (final attr in _attributes) {
      log.d(
        '   - ID ${attr.id}: "${attr.title}" (is_multiple=${attr.isMultiple}, values=${attr.values.length})',
      );
    }
    log.d('');
    log.d('📂 Значения в _selectedValues (к обработке):');
    _selectedValues.forEach((k, v) {
      log.d('   - Key=$k: $v (Type: ${v.runtimeType})');
    });
    log.d('');

    _selectedValues.forEach((key, value) {
      // CRITICAL FIX: Skip attributes that don't exist in the loaded category
      // This prevents "Attribute does not belong to category" errors
      final attr = _attributes.firstWhere(
        (a) => a.id == key,
        orElse: () => Attribute(id: 0, title: '', order: 0, values: []),
      );
      if (attr.id == 0) {
        // log.d('⚠️ WARNING: Filter ID $key not found in loaded attributes! SKIPPING.');
        return; // Skip this attribute - it doesn't exist in this category
      }

      if (value is Set<String>) {
        // Multiple selection - but check if attribute allows multiple values
        // Some attributes like "Количество комнат" (ID=6) have is_multiple=false
        // These should only send ONE value to the API
        if (attr.isMultiple) {
          // API allows multiple - add all selected values
          // log.d();
          for (final val in value) {
            final attrValue = attr.values.firstWhere(
              (v) => _tidyValue(v.value) == _tidyValue(val),
              orElse: () => const Value(id: 0, value: ''),
            );
            if (attrValue.id != 0) {
              // log.d();
              attributes['value_selected'].add(attrValue.id);
            }
          }
        } else {
          // API allows only one value - take first
          // log.d();
          if (value.isNotEmpty) {
            final firstVal = value.first;
            final attrValue = attr.values.firstWhere(
              (v) => _tidyValue(v.value) == _tidyValue(firstVal),
              orElse: () => const Value(id: 0, value: ''),
            );
            if (attrValue.id != 0) {
              // log.d('   ✅ Adding single value: $firstVal (ID=${attrValue.id})');
              attributes['value_selected'].add(attrValue.id);
            } else {
              // log.d('   ❌ Value "$firstVal" not found in attribute values');
            }
          } else {
            // log.d('   ⚠️ No values selected for is_multiple=false attribute');
          }
        }

        // SPECIAL DIAGNOSTIC: Log attribute 6 handling
        if (key == 6) {
          // log.d('🔍🔍 SPECIAL DIAGNOSTIC FOR ATTRIBUTE 6 (ROOMS):');
          // log.d('   is_multiple: ${attr.isMultiple}');
          // log.d('   Selected values in Set: $value');
          // log.d('   Number of values: ${value.length}');
          // log.d('   All available values for attr 6:');
          for (final _ in attr.values) {
            // log.d('      - "${_.value}" (ID=${_.id})');
          }
          if (value.isNotEmpty) {
            // debug: value contains selected values
          }
        }
      } else if (value is Map && value.containsKey('timeFrom')) {
        // Время «с — до» (стиль T, 22.09.2026).
        final from = value['timeFrom'] as String?;
        if (from != null) {
          attributes['values']['$key'] = {
            'value': from,
            if (value['timeTo'] != null) 'value_to': value['timeTo'],
          };
        }
      } else if (value is Map && _looksLikeCalendar(value)) {
        // Календарь (стили J и K). Раньше этот Map попадал в ветку диапазона
        // ниже, а она читает только ключи min/max — их у календаря нет,
        // объект получался пустым, и выбранные даты молча не уезжали на
        // сервер. Теперь начало интервала уходит в value, конец в value_to,
        // оба в формате "yyyy-MM-dd HH:mm".
        final attrObj = {};
        final from = _calendarStamp(value['isoFrom'], value['timeFrom']);
        final to = _calendarStamp(value['isoTo'], value['timeTo']);

        if (from != null) {
          attrObj['value'] = from;
        }
        if (to != null) {
          attrObj['value_to'] = to;
        }
        if (attrObj.isNotEmpty) {
          attributes['values']['$key'] = attrObj;
        }
      } else if (value is Map) {
        // Range values - for attributes like 1040 (floor) - but NOT 1127 anymore
        final minVal = (value['min']?.toString() ?? '').trim();
        final maxVal = (value['max']?.toString() ?? '').trim();
        // log.d();

        // Parse values based on data type
        dynamic parsedValue;
        dynamic parsedMaxValue;
        if (minVal.isNotEmpty) {
          if (attr.dataType == 'integer') {
            parsedValue = int.tryParse(minVal);
          } else if (attr.dataType == 'numeric') {
            parsedValue = double.tryParse(minVal);
          } else {
            parsedValue = minVal;
          }
        }
        if (maxVal.isNotEmpty) {
          if (attr.dataType == 'integer') {
            parsedMaxValue = int.tryParse(maxVal);
          } else if (attr.dataType == 'numeric') {
            parsedMaxValue = double.tryParse(maxVal);
          } else {
            parsedMaxValue = maxVal;
          }
        }

        // Build object for range attribute
        final attrObj = {};
        if (parsedValue != null) {
          attrObj['value'] = parsedValue;
        }
        if (parsedMaxValue != null) {
          attrObj['max_value'] = parsedMaxValue;
        }
        if (attrObj.isNotEmpty) {
          attributes['values']['$key'] = attrObj;
          // log.d('   Added range attr $key: $attrObj');
        }
      } else if (value is String) {
        if (attr.values.isEmpty) {
          // Поле без вариантов: текст или число.
          //
          // Текстовое поле (стиль H, тип string). Раньше не отправлялось
          // вовсе («API не принимает»), но сервер строки принимает и
          // проверяет (AttributesWithCategoryRule, case 'string'). Без этого
          // обязательное «Название заведения» не проходило бы никогда
          // (22.09.2026).
          //
          // ЧИСЛА ТЕПЕРЬ ТОЖЕ ЗДЕСЬ (07.10.2026). Раньше числовые поля без
          // вариантов этот путь пропускал, а уезжала только «Общая площадь»,
          // и то отдельным куском кода, который искал её по слову «площадь».
          //
          // Пока площадь в категории была одна, это работало. Потом в
          // недвижимость добавили поля из фида: жилая площадь, площадь кухни,
          // площадь комнат. Поиск по слову стал находить первую попавшуюся,
          // «Общая площадь» не уезжала вовсе, и человек получал отказ
          // «Обязательный атрибут "Общая площадь" не заполнен» при заполненном
          // поле. Заодно тот кусок кода умел подставлять 50 вместо непонятого
          // числа и терял дробное: 44.5 превращалось в 50.
          //
          // Теперь уезжают все поля на общих правилах, и угадывать по названию
          // больше ничего не нужно.
          // Текст берём из самого поля ввода, а карту значений используем
          // как запасной источник. Это важно при правке объявления, см.
          // пояснение у добора ниже.
          final raw = _controllers[key]?.text ?? '';
          final payload = _plainFieldPayload(
            attr,
            raw.trim().isEmpty ? value : raw,
          );

          if (payload != null) {
            attributes['values']['$key'] = payload;
          }
        } else {
          // Single selection - lookup value ID
          final attrValue = attr.values.firstWhere(
            (v) => _tidyValue(v.value) == _tidyValue(value),
            orElse: () => const Value(id: 0, value: ''),
          );
          if (attrValue.id != 0) {
            attributes['value_selected'].add(attrValue.id);
            // log.d();
          }
        }
      } else if (value is num) {
        // ЧИСЛО В КАРТЕ ЗНАЧЕНИЙ (07.10.2026).
        //
        // Ветки для числа здесь не было вовсе, и оно молча пропадало. Так
        // терялась «Общая площадь» при правке объявления: загрузка кладёт в
        // карту значение С СЕРВЕРА как есть, то есть число 53, а не строку
        // «53». Все ветки рядом проверяют строку, множество, карту или
        // галочку, поэтому число не подходило ни под одну, и характеристика
        // до сервера не доезжала.
        //
        // На экране при этом всё было заполнено: поле ввода берёт текст из
        // своего контроллера, а он создаётся из того же числа. Человек видел
        // «53» и отказ «Обязательный атрибут "Общая площадь" не заполнен».
        //
        // Подтверждено логом сервера 07.10.2026: в запросе приходили только
        // этаж и «вам предложат цену», площади не было.
        final payload = _plainFieldPayload(attr, value.toString());

        if (payload != null) {
          attributes['values']['$key'] = payload;
        }
      } else if (value is bool && value) {
        // Checkbox or boolean value
        // Attribute 1048 (Вам предложат цену) is a boolean type with no values array
        // DO NOT add to value_selected - will be handled separately below
        // (value_selected should only contain VALUE IDs from options)
        log.d('   📌 Boolean attribute ID=$key, value=true (type=${attr.title})');
        if (key != 1048 && attr.values.isNotEmpty) {
          attributes['value_selected'].add(attr.values.first.id);
          log.d('      → Added to value_selected (has values array)');
        } else {
          log.d('      → Skipped (no values array, will be handled separately)');
        }
      }
    });

    // Ensure attribute 1048 (Вам предложат цену) is set if not already
    // This will be handled above in the value_selected block
    // No need to add as separate field anymore

    // DIAGNOSTIC: Map value_ids back to attributes
    // log.d('🔧 DIAGNOSTIC - Mapping value_ids to attributes:');
    for (final valueId in attributes['value_selected'] as List<int>) {
      String? foundAttrTitle = 'UNKNOWN';
      for (final attr in _attributes) {
        final matchingValue = attr.values.firstWhere(
          (v) => v.id == valueId,
          orElse: () => const Value(id: 0, value: ''),
        );
        if (matchingValue.id != 0) {
          foundAttrTitle = '${attr.id}:${attr.title}';
          // log.d();
          break;
        }
      }
      if (foundAttrTitle == 'UNKNOWN') {
        // log.d();
      }
    }
    // log.d('Collected attributes: $attributes');

    // Handle "Вам предложат цену" attribute (ID varies by category)
    // IMPORTANT: This should be in attributes.values, NOT in value_selected!
    // API expects: attributes.values['{id}'] = {'value': 1}
    // ⚠️ КРИТИЧНО: Отправляем только если атрибут существует в этой категории!
    final offerPriceAttrId = _getOfferPriceAttributeId();

    log.d('');
    log.d('🔍 [OFFER PRICE] Processing:');
    log.d('   - Offer Price Attribute ID: $offerPriceAttrId');
    
    if (offerPriceAttrId != null) {
      final existsInCategory = _attributes.any((a) => a.id == offerPriceAttrId);
      log.d('   - Exists in category: $existsInCategory');
      
      if (existsInCategory) {
        // Атрибут существует в этой категории - добавляем в запрос
        if (_selectedValues.containsKey(offerPriceAttrId) &&
            _selectedValues[offerPriceAttrId] == true) {
          log.d('   ✅ Adding to values (selected=true)');
          attributes['values']['$offerPriceAttrId'] = {'value': 1};
        } else {
          // If not explicitly selected, add by default (it's required)
          log.d('   ✅ Adding to values (default for required attr)');
          attributes['values']['$offerPriceAttrId'] = {'value': 1};
        }
      } else {
        log.d('   ❌ Attribute does NOT exist in category (skipping)');
      }
    } else {
      log.d('   ⚠️ Offer Price Attribute ID is null (not available for this category)');
    }

    // Добор полей ввода, которых нет в карте значений (07.10.2026).
    //
    // ЗАЧЕМ. При открытии объявления на правку значение числового поля
    // кладётся в САМО ПОЛЕ ВВОДА, а в карту значений не попадает. Потом
    // поле рисуется и ставит в карту пустую строку, потому что там ничего
    // нет. Выходит расхождение: на экране «53», в карте пусто.
    //
    // Сбор идёт по карте, поэтому характеристика не уезжала на сервер вовсе,
    // и человек получал отказ «Обязательный атрибут "Общая площадь" не
    // заполнен» при заполненном поле. Пока он не трогал поле руками, ничего
    // не менялось: карта заполняется только при вводе.
    //
    // Поле ввода это то, что человек видит, поэтому здесь оно и есть
    // источник правды.
    for (final attr in _attributes) {
      if (attr.values.isNotEmpty) {
        continue;
      }

      // Галочка «по всей России» уезжает отдельным полем объявления, среди
      // характеристик ей делать нечего.
      if (_isNationwideAttribute(attr)) {
        continue;
      }

      // Только простые поля. У поля «от и до» два своих поля ввода с
      // отдельными ключами, и собирается оно выше, целиком. Признак простого
      // поля это строка в карте значений: его рисование кладёт туда хотя бы
      // пустую строку.
      if (_selectedValues[attr.id] is! String) {
        continue;
      }

      if (attributes['values'].containsKey('${attr.id}')) {
        continue;
      }

      final text = _controllers[attr.id]?.text ?? '';
      final payload = _plainFieldPayload(attr, text);

      if (payload != null) {
        attributes['values']['${attr.id}'] = payload;
      }
    }

    // ССЫЛКА НА ВИДЕО УЕЗЖАЕТ ВСЕГДА (20.10.2026, задача 10).
    //
    // Берём её ПРЯМО ИЗ ПОЛЯ ВВОДА, а не из карты значений. Сбор выше идёт
    // по карте, и ссылка до сервера не доезжала: в запросе приходили только
    // этаж, площадь и торг, а поля видео не было вовсе. Подтверждено логом
    // сервера 20.10.2026 на объявлении 9691.
    //
    // Условие одно: поле должно существовать на экране. Если человек его не
    // видел, трогать ссылку нельзя — ни записать, ни удалить. А пустое поле
    // отправляем намеренно: это и есть «убрать видео».
    for (final attr in _attributes) {
      if (attr.style != 'V' && attr.styleSingle != 'V1') {
        continue;
      }

      final controller = _controllers[attr.id];

      if (controller == null) {
        continue;
      }

      attributes['values']['${attr.id}'] = {'value': controller.text.trim()};

      log.d('   🎬 Ссылка на видео: "${controller.text.trim()}"');
    }

    // «Общая площадь» больше не обрабатывается отдельно (07.10.2026).
    //
    // Здесь стоял кусок кода, который искал поле по слову «площадь» и
    // отправлял его сам. Он делал три вредные вещи: находил первую площадь
    // из нескольких, подставлял 50 вместо непонятого числа и терял дробную
    // часть, потому что читал значение как целое. После того как в
    // недвижимость добавились поля из фида (жилая площадь, площадь кухни,
    // площадь комнат), он стал находить не ту площадь, и объявление не
    // сохранялось: «Обязательный атрибут "Общая площадь" не заполнен» при
    // заполненном поле.
    //
    // Теперь все числовые поля уезжают общим путём выше, по своему типу.

    // NOTE: attribute_1048 (boolean type) is handled separately via toJson() in CreateAdvertRequest
    // It's extracted to top-level and NOT added to value_selected
    // (value_selected should only contain VALUE IDs, not attribute IDs)

    // Collect address
    // NOTE: address will be updated via searchAddresses() in _publishAdvert()
    // This just collects whatever UI values exist
    final Map<String, dynamic> address = {};

    // log.d('Collected address: $address');

    // Collect contacts with proper validation
    // According to API docs: user_phone_id is REQUIRED, user_email_id may be required
    final Map<String, dynamic> contacts = {};

    // Primary phone is required
    if (_userPhones.isNotEmpty) {
      contacts['user_phone_id'] = _userPhones.first['id'];
      // log.d('✅ Using phone ID: ${_userPhones.first['id']} (${_userPhones.first['phone']})');
    }

    // Email handling - ALWAYS include email ID if available
    // API requires email - error message says: "contacts.user_email_id: обязательно для заполнения"
    // This means email is REQUIRED, regardless of verification status
    if (_userEmails.isNotEmpty) {
      final emailData = _userEmails.first;
      final isVerified = emailData['email_verified_at'] != null;

      contacts['user_email_id'] = emailData['id'];
      if (isVerified) {
        // log.d('✅ Using verified email ID: ${emailData['id']} (${emailData['email']})');
      } else {
        // log.d('⚠️ Email NOT verified (email_verified_at=null): ${emailData['email']} - but API requires it, sending anyway');
      }
    } else {
      // log.d('❌ ERROR: No email contacts found!');
    }

    if (_userTelegrams.isNotEmpty) {
      contacts['user_telegram_id'] = _userTelegrams.first['id'];
    }
    if (_userWhatsapps.isNotEmpty) {
      contacts['user_whatsapp_id'] = _userWhatsapps.first['id'];
    }
    if (_userMaxes.isNotEmpty) {
      contacts['user_max_id'] = _userMaxes.first['id'];
    }

    // log.d('Collected contacts: $contacts');

    // 🔍 ДИАГНОСТИКА: Результат сбора атрибутов
    log.d('');
    log.d('✅ Собранные атрибуты для отправки:');
    log.d('   value_selected: ${attributes['value_selected']}');
    log.d('   values: ${attributes['values']}');
    log.d('═══════════════════════════════════════════════════════');
    log.d('');

    return CreateAdvertRequest(
      name: _titleController.text,
      description: _descriptionController.text,
      // Без поля «Цена» (Бронирование) отправляем пусто: сервер запишет 0.
      price: _form.showPrice ? _getCleanNumber(_priceController.text) : '',
      categoryId: _editAdvertCategoryId ?? widget.categoryId ?? 2,
      // Область объявления. Человек её не выбирает (24.09.2026), берём ту, что
      // пришла вместе с населённым пунктом; сервер всё равно пересчитает её по
      // городу сам.
      regionId: _selectedRegionId ?? mainRegionId ?? 1,
      address: address,
      attributes: attributes,
      contacts: contacts,
      isAutoRenew: isAutoRenewal,
      isNationwide: _isNationwide,
      booking: _bookingSettings,
    );
  }

  /// Scrolls to top of form to show validation errors
  void _scrollToTop() {
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        0.0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
    }
  }

  /// Validates all required fields and populates _fieldErrors map
  /// Returns true if all validations pass, false otherwise
  bool _validateForm() {
    // Clear previous errors
    _fieldErrors.clear();

    // Validate images
    if (_images.isEmpty) {
      _fieldErrors['images'] = 'Добавьте хотя бы одно изображение';
    }

    // Validate required text fields
    if (_titleController.text.isEmpty) {
      _fieldErrors['title'] = _form.isBooking
          ? 'Заполните название компании'
          : 'Заполните заголовок объявления';
    } else if (_titleController.text.length < 16) {
      _fieldErrors['title'] = 'Введите не менее 16 символов';
    }

    if (_descriptionController.text.isEmpty) {
      _fieldErrors['description'] = 'Заполните описание';
    } else if (_descriptionController.text.length < 70) {
      _fieldErrors['description'] = 'Введите не менее 70 символов';
    }

    if (_form.showPrice && _getCleanNumber(_priceController.text).isEmpty) {
      _fieldErrors['price'] = 'Заполните цену';
    }

    if (_contactNameController.text.isEmpty) {
      _fieldErrors['contactName'] = 'Заполните контактное лицо';
    }

    if (_phone1Controller.text.isEmpty) {
      _fieldErrors['phone1'] = 'Заполните номер телефона';
    }

    // Адрес: обязателен только населённый пункт (24.09.2026). Область человек
    // больше не выбирает, её выводит сервер по городу. Улица необязательна: в
    // сёлах улиц в справочнике нет, и раньше такие люди публиковать не могли.
    // У Москвы, Петербурга и Севастополя города в справочнике нет, выбирается
    // сам регион: тогда достаточно его.
    if (_selectedCity.isEmpty ||
        (_selectedCityId == null && _selectedPlaceRegionId == null)) {
      _fieldErrors['city'] = 'Выберите город или посёлок';
    }

    // Validate required attributes from API
    for (final attr in _attributes) {
      // Блоки-оформление (O, P) и бронь (L, M) значений не хранят: требовать
      // от них заполнения нечего, даже если в админке стоит «обязательно».
      const noValueStyles = {'L', 'M', 'O', 'P'};
      if (attr.isRequired && !noValueStyles.contains(attr.style)) {
        final value = _selectedValues[attr.id];
        if (value == null) {
          _fieldErrors['attr_${attr.id}'] = 'Заполните поле "${attr.title}"';
        } else if (value is String && value.isEmpty) {
          _fieldErrors['attr_${attr.id}'] = 'Заполните поле "${attr.title}"';
        } else if (value is Map) {
          final minVal = (value['min']?.toString() ?? '').trim();
          final maxVal = (value['max']?.toString() ?? '').trim();
          if (minVal.isEmpty && maxVal.isEmpty) {
            _fieldErrors['attr_${attr.id}'] = 'Заполните поле "${attr.title}"';
          }
        } else if (value is Set<String> && value.isEmpty) {
          _fieldErrors['attr_${attr.id}'] = 'Заполните поле "${attr.title}"';
        }
      }
    }

    // Validate special attribute: "Вам предложат цену" (ID varies by category)
    final offerPriceAttrId = _getOfferPriceAttributeId();
    if (offerPriceAttrId != null) {
      if (!_selectedValues.containsKey(offerPriceAttrId) ||
          _selectedValues[offerPriceAttrId] != true) {
        _fieldErrors['offerPrice'] =
            'Необходимо согласиться принимать предложения по цене';
      }
    }

    return _fieldErrors.isEmpty;
  }

  Future<void> _publishAdvert() async {
    try {
      // Validate all fields
      if (!_validateForm()) {
        // Update UI to show validation errors
        setState(() {});
        // Scroll to top to see errors
        _scrollToTop();
        return;
      }

      // Validate user phones
      if (_userPhones.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text(
              'Необходимо добавить телефон в настройках профиля',
            ),
            action: SnackBarAction(
              label: 'Настройки',
              onPressed: () {
                // TODO: Перейти в настройки профиля
                // Navigator.pushNamed(context, '/profile-settings');
              },
            ),
          ),
        );
        return;
      }

      var request = _collectFormData();

      // Search for address to get correct IDs from API
      var address = <String, dynamic>{};

      // Адрес: обязателен только населённый пункт (24.09.2026). Улица и дом
      // необязательны, область сервер выводит из города сам.
      if (_selectedCity.isEmpty ||
          (_selectedCityId == null && _selectedPlaceRegionId == null)) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Пожалуйста, выберите город или посёлок')),
        );
        setState(() => _isPublishing = false);
        return;
      }

      {
        try {
          final token = TokenService.currentToken;
          if (token != null) {
            // Строим ЧИСТЫЙ адрес - только плоские ID поля. Улицы и дома может
            // не быть: в сёлах улиц в справочнике нет.
            //
            // Пустые уровни отправляем как null, а не пропускаем: при
            // редактировании сервер обновляет адрес присланными полями, и
            // пропущенная улица осталась бы от прошлого города.
            address = <String, dynamic>{
              'city_id': _selectedCityId,
              'street_id': _selectedStreetId,
              'building_id': _selectedStreetId == null ? null : _selectedBuildingId,
            };

            // Подрегион адреса. Сервер всё равно выводит и область, и подрегион
            // из города сам, поэтому здесь достаточно того, что пришло вместе с
            // населённым пунктом. Ноль не отправляем: у городов-регионов
            // (Москва, Санкт-Петербург) подрегиона нет, там регион и есть область.
            final addressRegionId = _selectedPlaceRegionId ??
                ((_selectedCityRegionId != null && _selectedCityRegionId != 0)
                    ? _selectedCityRegionId
                    : _selectedRegionId);

            if (addressRegionId != null) {
              address['region_id'] = addressRegionId;
            }

            // Метка на карте, если человек её ставил (задача 71,
            // 27.11.2026). Источник метки сервер проставляет сам, нам
            // достаточно координат.
            if (_pin != null) {
              address['lat'] = _pin!.lat;
              address['lon'] = _pin!.lon;
            }


            // Номер дома уходит выше вместе с остальными уровнями адреса.
            // Отдельного building_number на сервере нет: дом берётся только из
            // адресного справочника, по building_id.

            // log.d('✅ Address prepared from selections:');
            // log.d('   region_id (for address): ${address['region_id']}');
            // log.d('   city_id: ${address['city_id']}');
            // log.d('   street_id: ${address['street_id']}');
            // log.d('   building_number: ${address['building_number']}');
            // log.d();
            // log.d('');
            // log.d('📋 DEBUG INFO - Selected values stored:');
            // log.d('   _selectedRegion: $_selectedRegion');
            // log.d('   _selectedRegionId: $_selectedRegionId');
            // log.d('   _selectedCity: $_selectedCity');
            // log.d('   _selectedCityId: $_selectedCityId');
            // log.d('   _selectedStreet: $_selectedStreet');
            // log.d('   _selectedStreetId: $_selectedStreetId');
            // log.d('   _selectedBuilding: $_selectedBuilding');
            // log.d('   _selectedBuildingId: $_selectedBuildingId');
            // log.d('');
            // log.d('📋 DEBUG INFO - Lists content:');
            // log.d('   _regions: ${_regions.map((r) => '${r['name']}(id=${r['id']})').toList()}');
            // log.d('   _cities: ${_cities.map((c) => '${c['name']}(id=${c['id']})').toList()}');
            // log.d('   _streets: ${_streets.map((s) => '${s['name']}(id=${s['id']})').toList()}');
            // log.d('   _buildings: ${_buildings.map((b) => '${b['name']}(id=${b['id']})').toList()}');

            // Recreate request with address from API selections
            if (address.isNotEmpty) {
              // Ensure 1048 is in values (not as separate attribute_1048 key)
              final updatedAttributes = Map<String, dynamic>.from(
                request.attributes,
              );

              // Make sure offer price attribute is in values with correct format {value: 1}
              // IMPORTANT: API expects {value: 1}, NOT boolean true
              final offerPriceAttrId = _attributeResolver
                  .getOfferPriceAttributeId();
              if (updatedAttributes.containsKey('attribute_1048')) {
                updatedAttributes.remove('attribute_1048');
                // log.d('   🗑️ Removed top-level attribute_1048 key');
              }
              if (updatedAttributes.containsKey('values')) {
                final values =
                    updatedAttributes['values'] as Map<String, dynamic>;
                // Remove any boolean values for offer price attributes
                if (values.containsKey('1048') && values['1048'] is! Map) {
                  values.remove('1048');
                  // log.d('   🗑️ Removed non-map 1048 from values');
                }
                if (values.containsKey('1050') && values['1050'] is! Map) {
                  values.remove('1050');
                  // log.d('   🗑️ Removed non-map 1050 from values');
                }
                // 🔧 FIX: Only set offer price attribute if it exists in this category
                // For Jobs and other categories without this attribute, offerPriceAttrId will be null
                if (offerPriceAttrId != null) {
                  values['$offerPriceAttrId'] = {'value': 1};
                  // log.d('   ✅ Set $offerPriceAttrId in values as {value: 1}');
                }
              }

              request = CreateAdvertRequest(
                name: request.name,
                description: request.description,
                price: request.price,
                categoryId: request.categoryId,
                regionId: _selectedRegionId ?? mainRegionId ?? 1,
                address: address,
                attributes: updatedAttributes,
                contacts: request.contacts,
                isAutoRenew: request.isAutoRenew,
                isNationwide: request.isNationwide,
                images: request.images,
                booking: _bookingSettings,
              );
            }
          }
        } catch (e) {
          // log.d('❌ Address search failed: $e');
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('Ошибка поиска адреса: $e')));
          setState(() => _isPublishing = false);
          return;
        }
      }

      log.d('═══════════════════════════════════════════════════════');
      log.d('📋 АДРЕС ПЕРЕД ОТПРАВКОЙ В API:');
      log.d('   region_id: ${address['region_id']}');
      log.d('   city_id: ${address['city_id']}');
      log.d('   street_id: ${address['street_id']}');
      log.d('   building_id: ${address['building_id']}');
      log.d('═══════════════════════════════════════════════════════');

      if (request.contacts.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Необходимо выбрать контактные данные')),
        );
        setState(() => _isPublishing = false);
        return;
      }

      final token = TokenService.currentToken;

      if (token == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Необходимо авторизоваться')),
        );
        setState(() => _isPublishing = false);
        return;
      }

      // Show loading with progress
      setState(() {
        _isPublishing = true;
        _publishingProgress = 'Подготовка объявления...';
      });

      // Log final request before sending
      log.d('════════════════════════════════════════════════════════');
      log.d('📤 ФИНАЛЬНЫЙ ЗАПРОС В API:');
      log.d('   name: ${request.name}');
      log.d('   price: ${request.price}');
      log.d('   categoryId: ${request.categoryId}');
      log.d('   АДРЕС (address):');
      log.d('      ├─ region_id: ${request.address['region_id']}');
      log.d('      ├─ city_id: ${request.address['city_id']}');
      log.d('      ├─ street_id: ${request.address['street_id']}');
      log.d('      └─ building_id: ${request.address['building_id']}');
      log.d(
        '   attributes.value_selected: ${request.attributes['value_selected']}',
      );
      log.d(
        '   attributes.values keys: ${request.attributes['values'].keys.toList()}',
      );
      log.d('================================================================');

      // VERIFY address has city_id (region_id is optional subregion)
      if (!request.address.containsKey('city_id') ||
          request.address['city_id'] == null) {
        // log.d('❌ ERROR: city_id is missing or null in address!');
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Ошибка: город не найден. Пожалуйста, выберите другой адрес',
            ),
          ),
        );
        setState(() => _isPublishing = false);
        return;
      }

      // Step 1: Create or update advert WITHOUT images first
      setState(() {
        _publishingProgress = _isEditMode
            ? 'Обновление объявления...'
            : 'Отправка объявления на модерацию...';
      });

      // 🔍 ДИАГНОСТИКА: Выводим что будет отправлено на API
      log.d('═══════════════════════════════════════════════════════');
      log.d('📤 ДИАГНОСТИКА: Отправляемые атрибуты');
      log.d('═══════════════════════════════════════════════════════');
      log.d('✅ Загруженные атрибуты в категории: ${request.categoryId}');
      log.d('   Всего атрибутов: ${_attributes.length}');
      for (final attr in _attributes) {
        log.d('   - ID ${attr.id}: ${attr.title}');
      }
      log.d('');
      log.d('📋 Отправляемые в API:');
      log.d('   value_selected: ${request.attributes['value_selected']}');
      log.d(
        '   values keys: ${(request.attributes['values'] as Map).keys.toList()}',
      );

      // Показываем какие value_id отправляются
      final valueIds = request.attributes['value_selected'] as List<int>;
      if (valueIds.isNotEmpty) {
        log.d('');
        log.d('📊 Поиск атрибутов для каждого value_id:');
        for (final valueId in valueIds) {
          String? foundAttr = '❌ НЕ НАЙДЕНО';
          for (final attr in _attributes) {
            final matchingVal = attr.values
                .where((v) => v.id == valueId)
                .firstOrNull;
            if (matchingVal != null) {
              foundAttr = '✅ ${attr.id}: ${attr.title} = ${matchingVal.value}';
              break;
            }
          }
          log.d('   Value ID $valueId → $foundAttr');
        }
      }

      // Показываем values
      final valuesMap = request.attributes['values'] as Map<String, dynamic>;
      if (valuesMap.isNotEmpty) {
        log.d('');
        log.d('🔢 Числовые/булевы атрибуты (values):');
        valuesMap.forEach((attrIdStr, value) {
          final attrId = int.tryParse(attrIdStr);
          final attr = _attributes.firstWhere(
            (a) => a.id == attrId,
            orElse: () =>
                Attribute(id: 0, title: 'UNKNOWN', order: 0, values: []),
          );
          log.d(
            '   Атрибут ID $attrIdStr: ${attr.title} (в категории: ${attr.id != 0 ? "ДА" : "НЕТ"}) = $value',
          );
        });
      }
      log.d('═══════════════════════════════════════════════════════');
      log.d('');

      // Выбираем нужный метод API в зависимости от режима
      final response = _isEditMode && widget.advertId != null
          ? await ApiService.updateAdvert(
              widget.advertId!,
              request,
              token: token,
            )
          : await ApiService.createAdvert(request, token: token);

      if (response['success'] != true) {
        // Hide loading
        setState(() {
          _isPublishing = false;
          _publishingProgress = '';
        });

        // Handle validation errors (422) or other errors
        String errorMessage = response['message'] ?? 'Ошибка операции';

        // If there are detailed validation errors, show them
        if (response['errors'] != null && response['errors'] is Map) {
          final errors = response['errors'] as Map<String, dynamic>;
          final errorLines = <String>[];

          errors.forEach((field, messages) {
            final label = _humanFieldLabel(field.toString());
            if (messages is List && messages.isNotEmpty) {
              errorLines.add('• $label: ${messages.first}');
            } else if (messages is String) {
              errorLines.add('• $label: $messages');
            }
          });

          if (errorLines.isNotEmpty) {
            errorMessage = 'Проверьте поля:\n${errorLines.join('\n')}';
          }
        }

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(errorMessage),
            duration: const Duration(seconds: 5),
          ),
        );
        return;
      }

      // Extract advert ID from response
      int? advertId;
      if (_isEditMode && widget.advertId != null) {
        // При редактировании используем существующий ID
        advertId = widget.advertId;
        // log.d('✅ Using existing advert ID for updating: $advertId');
      } else if (response['data'] != null) {
        if (response['data'] is List && (response['data'] as List).isNotEmpty) {
          // API returns data as a list, get first item
          final data = (response['data'] as List)[0] as Map<String, dynamic>;
          advertId = data['id'] as int?;
          // log.d('✅ Extracted advert ID from list: $advertId');
        } else if (response['data'] is Map) {
          // Alternative format: data as direct map
          final data = response['data'] as Map<String, dynamic>;
          advertId = data['id'] as int?;
          // log.d('✅ Extracted advert ID from map: $advertId');
        }
      }

      if (advertId == null) {
        // log.d('❌ ERROR: No advert ID returned from API!');
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Ошибка: не удалось получить ID объявления'),
            duration: Duration(seconds: 5),
          ),
        );
        setState(() {
          _isPublishing = false;
          _publishingProgress = '';
        });
        return;
      }

      // log.d(_isEditMode
      //     ? '✅ Advert updated with ID: $advertId'
      //     : '✅ Advert created with ID: $advertId');

      // Step 2: Sync images.
      // Уже загруженные картинки объявления отправляем строками-именами
      // (сервер требует передать все текущие, чтобы сохранить порядок),
      // а только что выбранные — файлами. Так при редактировании фидового
      // объявления мы не перезаливаем существующие фото заново.
      final existingNames = <String>[];
      for (int i = 0; i < _images.length; i++) {
        final serverName =
            i < _imageServerNames.length ? _imageServerNames[i] : null;
        if (serverName != null) {
          existingNames.add(serverName);
        }
      }
      // Картинки, которые пользователь убрал из ранее загруженных.
      final removedNames = _originalServerImages
          .where((name) => !existingNames.contains(name))
          .toList();

      // Порядок отправки: главная фотография идёт первой (сервер хранит её как
      // images[0]), остальные — в текущем порядке. Новые файлы и существующие
      // имена идут вперемешку по их реальной позиции.
      final orderedImages = <Map<String, dynamic>>[];
      if (_images.isNotEmpty) {
        final mainIndex =
            (_mainImageIndex >= 0 && _mainImageIndex < _images.length)
                ? _mainImageIndex
                : 0;
        final order = <int>[mainIndex];
        for (int i = 0; i < _images.length; i++) {
          if (i != mainIndex) order.add(i);
        }
        for (final i in order) {
          final serverName =
              i < _imageServerNames.length ? _imageServerNames[i] : null;
          if (serverName != null) {
            orderedImages.add({'name': serverName});
          } else {
            orderedImages.add({'path': _images[i].path});
          }
        }
      }

      if (_images.isNotEmpty || removedNames.isNotEmpty) {
        try {
          setState(() {
            _publishingProgress = 'Загрузка изображений...';
          });

          // Удаление и загрузку сервер не принимает в одном запросе, поэтому
          // сначала удаляем убранные, затем отправляем актуальный набор в
          // нужном порядке (главная — первой).
          if (removedNames.isNotEmpty) {
            await ApiService.uploadAdvertImages(
              advertId,
              const [],
              deleteImages: removedNames,
              token: token,
            );
          }
          if (orderedImages.isNotEmpty) {
            await ApiService.uploadAdvertImages(
              advertId,
              const [],
              orderedImages: orderedImages,
              token: token,
            );
          }
        } catch (e) {
          // log.d('⚠️ Warning: Error uploading images: $e');
          // Don't fail the entire operation if images fail - advert is already created
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Объявление создано, но ошибка при загрузке изображений: $e',
              ),
              duration: const Duration(seconds: 5),
            ),
          );
        }
      }

      // Залы и другие экраны блоков «Добавить …» (22.09.2026).
      if (_blockItems.values.any((l) => l.isNotEmpty) ||
          _removedBlockItemIds.isNotEmpty ||
          _scenariosDirty) {
        setState(() => _publishingProgress = 'Сохранение залов...');
        final errors = await _syncBlockItems(advertId);
        if (errors.isNotEmpty && mounted) {
          // Раньше об этом говорил снекбар: он уезжал за полсекунды под
          // следующим экраном, и человек уходил уверенным, что сохранилось
          // всё. Теперь окно, которое надо закрыть руками (23.09.2026).
          await showDialog<void>(
            context: context,
            builder: (context) => AlertDialog(
              backgroundColor: secondaryBackground,
              title: const Text(
                'Сохранилось не всё',
                style: TextStyle(color: textPrimary, fontSize: 17),
              ),
              content: Text(
                'Объявление сохранено, но эти блоки не ушли:\n\n${errors.join('\n')}',
                style: const TextStyle(color: textSecondary, fontSize: 14),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Понятно', style: TextStyle(color: activeIconColor)),
                ),
              ],
            ),
          );
        }
      }

      // Hide loading
      setState(() {
        _isPublishing = false;
        _publishingProgress = '';
      });

      // Log to console
      // log.d('✅ Объявление отправлено в админку');
      // log.d('Response: ${response['message']}');

      // 🗑️ Инвалидируем кеш объявлений и счётчиков профиля после публикации
      AppCacheService().invalidate(CacheKeys.profileListingsCounts);
      await AppCacheService().invalidateByPrefix(CacheKeys.advertsPrefix);
      // log.d('🗑️ Кеш профиля инвалидирован - счетчики обновятся при возврате');

      // 📢 Сохраняем ID недавно созданного объявления
      // На my_listings_screen проверим - стало ли это объявление активным (прошло модерацию)
      // Если да - покажем PublishedScreen один раз
      if (!_isEditMode && advertId != null) {
        NewListingNotifier.instance.setLastCreatedAdvertId(advertId);
      }

      // Редактирование с экрана модерации фидов: правки сохранены, бэк отметил
      // объявление отредактированным. Возвращаемся на экран модерации (там
      // появится зелёная галочка), без экрана тарифа и без публикации —
      // публикует менеджер отдельной кнопкой «Опубликовать».
      if (widget.fromModeration) {
        if (mounted) {
          Navigator.of(context).pop(true);
        }
        return;
      }

      // Show moderation dialog
      _showModerationDialog();
    } catch (e) {
      setState(() {
        _isPublishing = false;
        _publishingProgress = '';
      });

      // Check if it's a token expiration error
      if (e.toString().contains('Token expired') ||
          e.toString().contains('Токен истек')) {
        // Trigger logout and redirect to login
        context.read<AuthBloc>().add(const LogoutEvent());
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Сессия истекла. Пожалуйста, войдите снова'),
          ),
        );
        // Navigate to login screen
        Navigator.of(
          context,
        ).pushNamedAndRemoveUntil('/sign_in', (Route<dynamic> route) => false);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Ошибка: $e'),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    }
  }

  void _showModerationDialog() {
    final isEditMode = _isEditMode;
    
    // Получить ID категории
    final categoryId = widget.categoryId ?? _editAdvertCategoryId;

    log.d('═══════════════════════════════════════════════════════');
    log.d('🔄 НАВИГАЦИЯ НА PUBLICATION_TARIFF_SCREEN');
    log.d('═══════════════════════════════════════════════════════');
    log.d('   isEditMode: $isEditMode');
    log.d('   categoryId: $categoryId');
    log.d('   widget.categoryId: ${widget.categoryId}');
    log.d('   _editAdvertCategoryId: $_editAdvertCategoryId');
    log.d('═══════════════════════════════════════════════════════');

    // Используем Future для безопасной навигации
    Future.microtask(() {
      if (mounted && context.mounted) {
        try {
          Navigator.of(context).pushReplacementNamed(
            PublicationTariffScreen.routeName,
            arguments: {
              'isEditMode': isEditMode,
              'categoryId': categoryId,
              // Для редактируемого фидового объявления реально публикуем его
              // (с модерации в активные) на экране тарифа. Для новых объявлений
              // остаётся прежнее поведение — уходит на модерацию.
              'advertId': widget.advertId,
              'shouldPublish': isEditMode && _isFeedAdvert,
            },
          );
          log.d('✅ Навигация выполнена успешно');
        } catch (e) {
          log.d('❌ Ошибка навигации: $e');
          // Fallback: просто закрыть экран
          if (mounted) {
            Navigator.of(context).pop();
          }
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<ConnectivityBloc, ConnectivityState>(
      listener: (context, connectivityState) {
        if (connectivityState is ConnectedState) {
          Future.delayed(const Duration(milliseconds: 500), () {
            if (mounted) {
              _reloadFilterData();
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
          return Scaffold(
            backgroundColor: primaryBackground,
            body: SafeArea(
              child: SingleChildScrollView(
                controller: _scrollController,
                padding: const EdgeInsets.symmetric(
                  horizontal: defaultPadding,
                  vertical: 19,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildHeader(context),
                    const SizedBox(height: 17),
                    _buildImagesSection(context),
                    const SizedBox(height: 13),

                    _buildBasicInfoSection(context),
                    const SizedBox(height: 15),

                    _buildAttributesList(),

                    // ============================================================
                    // REQUIRED CONSENT ATTRIBUTE: "Вам предложат цену"
                    // ============================================================
                    // Hidden - functionality moved to "Возможен торг" checkbox
                    // When user checks "Возможен торг", this attribute is automatically set to true
                    const SizedBox(height: 18),

                    _buildAutoRenewalToggle(),
                    const SizedBox(height: 18),

                    _buildAddressSection(context),
                    const SizedBox(height: 18),

                    _buildContactsSection(),
                    const SizedBox(height: 22),

                    _buildSubmitSection(),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// Адаптер над [StyleHeader]. Поведение 1-в-1 с исходником:
  /// сам заголовок-текст был закомментирован, виджет просто добавляет
  /// небольшой отступ, если у атрибута задан style/styleSingle.
  Widget _buildStyleHeader(Attribute attr) {
    return StyleHeader(
      attribute: attr,
      isSubmissionMode: _isSubmissionMode,
    );
  }

  /// Адаптер над [LabeledTextField]. Сохраняет прежнюю сигнатуру,
  /// чтобы не править все места вызова. Логика очистки ошибки из
  /// `_fieldErrors` при вводе оставлена здесь — сам виджет про
  /// глобальную мапу ошибок не знает.
  /// Свич "ИИ" справа от метки поля (заголовок/описание фидового объявления).
  /// Включён — показываем текст ИИ, выключен — оригинал из фида.
  Widget _aiTextSwitch({
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Тот же стиль свича, что и в остальном приложении (CustomSwitch).
        CustomSwitch(value: value, onChanged: onChanged),
        const SizedBox(width: 6),
        const Text(
          'Ai',
          style: TextStyle(
            color: activeIconColor,
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }

  /// Переключение свича "ИИ" у заголовка: подставляем текст ИИ или оригинал.
  void _onTitleAiToggled(bool enabled) {
    setState(() {
      _titleAiEnabled = enabled;
      _titleController.text = (enabled && _feedAiName != null)
          ? _feedAiName!
          : _feedOriginalName;
      _fieldErrors.remove('title');
    });
  }

  /// Переключение свича "ИИ" у описания: подставляем текст ИИ или оригинал.
  void _onDescriptionAiToggled(bool enabled) {
    setState(() {
      _descriptionAiEnabled = enabled;
      _descriptionController.text = (enabled && _feedAiDescription != null)
          ? _feedAiDescription!
          : _feedOriginalDescription;
      _fieldErrors.remove('description');
    });
  }

  Widget _buildTextField({
    required String label,
    required String hint,
    String? fieldKey,
    int maxLines = 1,
    int minLength = 0,
    int? maxLength,
    TextInputType keyboardType = TextInputType.text,
    TextEditingController? controller,
    ValueChanged<String>? onChanged,
    Widget? trailing,
  }) {
    final hasError = fieldKey != null && _fieldErrors.containsKey(fieldKey);
    return LabeledTextField(
      label: label,
      hint: hint,
      controller: controller,
      trailing: trailing,
      errorMessage: hasError ? _fieldErrors[fieldKey] : null,
      hasError: hasError,
      maxLines: maxLines,
      minLength: minLength,
      maxLength: maxLength,
      keyboardType: keyboardType,
      onChanged: (value) {
        // Очищаем ошибку при вводе текста в обязательное поле.
        if (fieldKey != null && value.isNotEmpty) {
          setState(() {
            _fieldErrors.remove(fieldKey);
          });
        }
        // Вызываем оригинальный обработчик, если есть.
        onChanged?.call(value);
      },
    );
  }

  /// Значение поля без вариантов в том виде, в каком его ждёт сервер
  /// (07.10.2026). Возвращает null, если отправлять нечего.
  static Map<String, dynamic>? _plainFieldPayload(Attribute attr, String raw) {
    final text = raw.trim();

    // Ссылка на видео (стиль V, задача 10). Уезжает СТРОКОЙ, какой бы тип
    // данных ни стоял у характеристики, и ПУСТАЯ тоже (20.10.2026): стёртое
    // поле означает «убрать видео», и сервер по пустому значению удаляет
    // ссылку. Не отправь мы его, ролик остался бы в карточке навсегда.
    //
    // ЗАЧЕМ ОТДЕЛЬНО. Ниже значение собирается по типу данных, а у
    // характеристики, заведённой в админке, тип бывает не задан вовсе: поле
    // на экране при этом есть, оно строится по стилю. Человек вписывал
    // ссылку, нажимал сохранить, и она молча никуда не уезжала, а при
    // следующем открытии правки поле было пустым. Нашли 20.10.2026 на
    // объявлении 9691.
    if (attr.style == 'V' || attr.styleSingle == 'V1') {
      return {'value': text};
    }

    if (text.isEmpty) {
      return null;
    }

    switch (attr.dataType) {
      case 'string':
      // Штрих-код хранится обычной строкой (задача 38, 21.12.2026). Без
      // этой ветки значение молча терялось бы: незнакомый вид уходит в
      // `default` и возвращает пусто.
      case 'barcode':
        return {'value': text};
      case 'integer':
        // «44.0» это тоже целое: число могло приехать из фида с нулевой
        // дробной частью, и отбрасывать его из-за точки значило бы потерять
        // заполненное поле.
        final asInt = int.tryParse(text);
        final asDouble = double.tryParse(text.replaceAll(',', '.'));

        if (asInt != null) {
          return {'value': asInt};
        }
        if (asDouble != null && asDouble == asDouble.roundToDouble()) {
          return {'value': asDouble.toInt()};
        }

        return null;
      case 'numeric':
        // Запятая как разделитель: человек набирает «44,5», сервер ждёт точку.
        final parsed = double.tryParse(text.replaceAll(',', '.'));

        return parsed == null ? null : {'value': parsed};
      default:
        return null;
    }
  }

  /// Название значения характеристики без мусора (07.10.2026).
  ///
  /// Выбранное значение сопоставляется с его номером ПО ТЕКСТУ. Если в
  /// названии затесался перенос строки, табуляция, двойной или неразрывный
  /// пробел, сравнение не сходится, номер не находится, и характеристика до
  /// сервера не доезжает вовсе. Человек при этом видит заполненное поле и
  /// отказ «обязательный атрибут не заполнен» (найдено на деве 07.10.2026,
  /// вакансия оператора ПК, поле «График работы»).
  ///
  /// Чистим на обеих сторонах сравнения, поэтому мусор в справочнике больше
  /// ничего не ломает. Сами названия чинит команда `attributes:tidy-values`.
  static String _tidyValue(String value) {
    return value
        .replaceAll('\u00A0', ' ')
        .replaceAll('\u200B', ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  /// Адаптер над [LabeledDropdown]. Ошибки вычисляются здесь, сам
  /// виджет про `_fieldErrors` не знает.
  Widget _buildDropdown({
    required String label,
    required String hint,
    String? fieldKey,
    VoidCallback? onTap,
    String? subtitle,
    Widget? icon,
    bool showChangeText = false,
  }) {
    final hasError = fieldKey != null && _fieldErrors.containsKey(fieldKey);
    return LabeledDropdown(
      label: label,
      hint: hint,
      onTap: onTap,
      errorMessage: hasError ? _fieldErrors[fieldKey] : null,
      hasError: hasError,
      subtitle: subtitle,
      icon: icon,
      showChangeText: showChangeText,
    );
  }

  Widget _buildChoiceButton(
    String text,
    bool isSelected,
    VoidCallback onPressed,
  ) {
    return ChoiceButton(
      text: text,
      isSelected: isSelected,
      onPressed: onPressed,
    );
  }

  Widget _buildButton(
    String text, {
    required VoidCallback onPressed,
    bool isPrimary = false,
  }) {
    return FormPrimaryButton(
      text: text,
      onPressed: onPressed,
      isPrimary: isPrimary,
    );
  }

  // ignore: unused_element
  /// Адаптер над [AreaRangeField]. Помечен `unused_element` для
  /// идентичности с исходником — сам метод в оригинале тоже нигде
  /// не вызывался. Логика поиска атрибута «площадь» остаётся здесь.
  Widget _buildAreaRangeField() {
    final areaAttrId = _attributeResolver.getAreaAttributeId();

    if (areaAttrId == null) {
      // log.d('⚠️ Area attribute ID not found, skipping field');
      return const SizedBox.shrink();
    }

    _selectedValues[areaAttrId] ??= '';

    final controller = _controllers.putIfAbsent(
      areaAttrId,
      () => TextEditingController(text: _selectedValues[areaAttrId] ?? ''),
    );

    return AreaRangeField(
      controller: controller,
      onChanged: (value) {
        // log.d('onChanged for $areaAttrId area: $value');
        setState(() {
          _selectedValues[areaAttrId] = value;
        });
      },
    );
  }

  /// Вспомогательный метод для отрисовки метки с потенциально красной звездочкой
  Widget _buildLabel(String label, bool isRequired, {double fontSize = 16}) {
    return RequiredLabel(
      label: label,
      isRequired: isRequired,
      fontSize: fontSize,
    );
  }

  /// Вспомогательный метод для отрисовки текста с потенциальной красной звездочкой
  /// Возвращает либо обычный текст, либо Row с красной звездочкой
  Widget _buildCheckboxLabel(String text, bool showAsterisk, {double fontSize = 14}) {
    return CheckboxLabel(
      text: text,
      showAsterisk: showAsterisk,
      fontSize: fontSize,
    );
  }

  /// Выбирает виджет для рендера динамического атрибута.
  ///
  /// Вся логика определения «что строить» вынесена в чистую функцию
  /// [resolveFilterField] (см. `dynamic_filter_field_resolver.dart`).
  /// Здесь только диспатч enum-значения в соответствующий адаптер.
  /// Важно: резолвер может вернуть изменённый атрибут (например, с
  /// `copyWith(isMultiple: true)` для style F) — строим именно его.
  Widget _buildDynamicFilter(Attribute attr) {
    // Пометка смысла важнее стиля (08.10.2026). «Показывать по всей России»
    // внешне обычная галочка, но значение хранит не среди характеристик, а
    // отдельным полем объявления, поэтому и рисуется своим виджетом.
    if (_isNationwideAttribute(attr)) {
      return _buildNationwideField(attr);
    }

    final plan = resolveFilterField(attr);
    final a = plan.attribute;
    switch (plan.kind) {
      case FilterFieldKind.checkbox:
        return _buildCheckboxField(a);
      case FilterFieldKind.hiddenCheckbox:
        return _buildHiddenCheckboxField(a);
      case FilterFieldKind.boolean:
        return _buildB1Field(a);
      case FilterFieldKind.price:
        return _buildA1Field(a);
      case FilterFieldKind.numericInput:
        return _buildG1Field(a);
      // Штрих-код со сканером (задача 38, 21.12.2026). Характеристику
      // заводит админ, поле появляется в разделе, где она заведена: не
      // только у товаров, но и у объявлений, если понадобится.
      case FilterFieldKind.barcode:
        return _buildBarcodeField(a);

      case FilterFieldKind.textInput:
        return _buildTextInputField(a);
      case FilterFieldKind.range:
        return _buildRangeField(a, isInteger: a.dataType == 'integer');
      case FilterFieldKind.singleSelect:
        return _buildSingleSelectDropdown(a);
      case FilterFieldKind.multipleSelect:
        return _buildMultipleSelectDropdown(a);
      case FilterFieldKind.multipleSelectPopup:
        return _buildMultipleSelectPopup(a);
      case FilterFieldKind.buttonGroup:
        return _buildSpecialDesignField(a);
      case FilterFieldKind.rentTime:
        return _buildJ1Field(a);
      case FilterFieldKind.rentTimeCompact:
        return _buildK1Field(a);
      case FilterFieldKind.booking:
        return _buildBookingField(a);
      case FilterFieldKind.addList:
        return _buildAddListBlock(a);
      case FilterFieldKind.linkBlock:
        return LinkBlockField(attribute: a);
      case FilterFieldKind.scenarios:
        return LinkBlockField(attribute: a, onGo: _openScenarios);
      case FilterFieldKind.timeRange:
        final v = _selectedValues[a.id];
        final m = v is Map ? v : const {};
        return TimeRangeField(
          attribute: a,
          from: m['timeFrom'] as String?,
          to: m['timeTo'] as String?,
          onChanged: (f, t) => setState(() {
            _selectedValues[a.id] = {'timeFrom': f, 'timeTo': t};
          }),
        );
    }
  }

  /// Блок «Добавить …» (стиль O). Если у блока есть свой экран (поля из
  /// админки), плюс открывает его, добавленное видно списком (22.09.2026).
  Widget _buildAddListBlock(Attribute attr) {
    final fields = AttributesApi.blockFields(attr.id);
    final title = attr.title.toLowerCase();

    // Меню, товары и услуги описываются группами и позициями, а не обычными
    // полями (23.09.2026). Свой экран им нужен даже без полей из админки.
    final isMenu = title.contains('меню');
    final isProducts = title.contains('товар');
    final isServices = title.contains('услуг');
    final isDelivery = title.contains('доставк');

    // Сотрудники с 25.09.2026 тоже справочник человека: экран показывает
    // список с галочками «работает здесь», а не отдельные карточки в
    // объявлении.
    final isStaff = title.contains('сотрудник');

    // Оплата (25.09.2026): список способов один и тот же у всех и живёт на
    // сервере, поэтому экран тот же, что в разделе товаров, а в объявлении
    // остаётся только выбор и реквизиты этого места.
    final isPayment = title.contains('оплат');

    final isGrouped = isMenu || isProducts || isServices || isDelivery || isStaff;

    if (fields.isEmpty && !isGrouped && !isPayment) {
      return AddListBlockField(attribute: attr);
    }

    final items = _blockItems[attr.id] ?? const <BlockItemDraft>[];

    Future<void> open([int? index]) async {
      final initial = index == null ? null : items[index];

      // Оплата: свой экран, тот же, что в товарах. Возвращает выбор способов
      // и их реквизиты, а не экран блока, поэтому собираем содержимое сами
      // (25.09.2026).
      if (isPayment) {
        final draft = await _openPayment(initial);

        if (draft == null || !mounted) return;

        setState(() {
          final list = _blockItems.putIfAbsent(attr.id, () => []);

          if (index == null) {
            list.add(draft);
          } else {
            list[index] = draft;
          }
        });

        return;
      }

      final draft = await Navigator.push<BlockItemDraft>(
        context,
        MaterialPageRoute(
          builder: (_) => isGrouped
              ? MenuScreen(
                  block: attr,
                  fields: fields,
                  initial: initial,
                  advertId: widget.advertId,
                  config: isMenu
                      ? GroupedBlockConfig.menu
                      : isDelivery
                          ? GroupedBlockConfig.delivery
                          : isStaff
                              ? GroupedBlockConfig.staffDirectory
                              : isServices
                                  ? GroupedBlockConfig.services
                                  : GroupedBlockConfig.products,
                )
              : BlockItemScreen(block: attr, fields: fields, initial: initial),
        ),
      );

      if (draft == null || !mounted) return;

      setState(() {
        final list = _blockItems.putIfAbsent(attr.id, () => []);
        if (index == null) {
          list.add(draft);
        } else {
          list[index] = draft;
        }

        // Галочку сотрудника могли снять: снимаем его и со столов, иначе на
        // сервер уехало бы назначение, которого там уже нет (25.09.2026).
        if (isStaff) _dropUncheckedStaff();
      });
    }

    void remove(int i) => setState(() {
          final removed = _blockItems[attr.id]!.removeAt(i);
          if (removed.serverId != null) _removedBlockItemIds.add(removed.serverId!);

          // Удалённый зал выпадает и из сценариев.
          for (final scenario in _scenarios) {
            scenario.forget(removed);
          }

          // Удалённый экран сотрудников уносит и своих людей со столов.
          if (isStaff) _dropUncheckedStaff();

          if (_scenarios.isNotEmpty) _scenariosDirty = true;
        });

    // Карусель с картинкой осталась только у общего плана зала: там картинка
    // и есть содержимое блока. Остальное показываем списком (23.09.2026): у
    // меню и сотрудника фото необязательно, и вместо содержимого выходило
    // «План не добавлен».
    if (!attr.title.toLowerCase().contains('план')) {
      return BlockItemsListField(
        attribute: attr,
        items: items,
        onAdd: () => open(),
        onOpen: (i) => open(i),
        onRemove: remove,
        // Оплата показывается так же: у неё есть содержимое (способы), а
        // своих полей нет (25.09.2026).
        details: isGrouped || isPayment ? _menuLines : null,
        titleOf: isGrouped || isPayment ? _groupedTitle : null,
      );
    }

    return AddListBlockField(
      attribute: attr,
      items: items,
      onAdd: () => open(),
      onOpen: (i) => open(i),
      onRemove: remove,
    );
  }

  /// Название списка в форме: своё название, если оно есть (у меню), иначе
  /// первая группа (23.09.2026).
  String _groupedTitle(BlockItemDraft item) {
    if (item.summary.isNotEmpty && item.summary.first.value.trim().isNotEmpty) {
      return item.summary.first.value;
    }

    // Оплата: своих полей у блока нет, и после перезахода в объявление
    // подписи взяться неоткуда. Собираем её из выбранных способов
    // (25.09.2026).
    final chosen = item.menu.items
        .where((i) => i.key.startsWith('p') && i.selected)
        .map((i) => i.name)
        .where((name) => name.trim().isNotEmpty)
        .toList();

    if (chosen.isNotEmpty) return chosen.join(', ');

    final groups = item.menu.sortedGroups;

    return groups.isEmpty ? 'Без названия' : groups.first.name;
  }

  /// Что показать внутри раздела: группы и позиции, как в списке товаров
  /// публикации (23.09.2026). Цена или количество идут справа.
  List<BlockLine> _menuLines(BlockItemDraft item) {
    final lines = <BlockLine>[];

    for (final group in item.menu.sortedGroups) {
      lines.add(BlockLine(
        title: group.name.isEmpty ? 'Без названия' : group.name,
        isGroup: true,
      ));

      for (final dish in item.menu.ofGroup(group.key)) {
        // Цену могли не ставить: у доставки это значит «здесь не работает».
        final price = dish.price > 0 ? '${dish.price} ₽' : null;
        final amount = dish.weight > 0 ? '${dish.weight}' : null;

        // У сотрудника вместо цены должность, а справа галочка: список общий,
        // и в этом заведении работают не все (25.09.2026). У способа оплаты
        // справа просто «подключено».
        final isStaff = dish.key.startsWith('s');
        final isPayment = dish.key.startsWith('p');

        lines.add(BlockLine(
          title: '${dish.position}. ${dish.name}',
          subtitle: isStaff
              ? (dish.role.isEmpty ? null : dish.role)
              : dish.description.isEmpty
                  ? null
                  : dish.description,
          trailing: isStaff
              ? (dish.selected ? 'работает здесь' : '')
              : isPayment
                  ? (dish.selected ? 'подключено' : '')
                  : [price, amount].whereType<String>().join(' · '),
        ));
      }
    }

    return lines;
  }

  /// Экран оплаты: тот же, что в разделе товаров (25.09.2026).
  ///
  /// Человек отмечает способы, настраивает реквизиты и возвращается. Выбор
  /// уезжает вместе с объявлением содержимым блока: позиция на способ, ключ
  /// `p<способ>`, галочка и реквизиты этого места.
  Future<BlockItemDraft?> _openPayment(BlockItemDraft? initial) async {
    final chosen = <String>[];
    final settings = <String, PaymentSetting>{};

    for (final item in initial?.menu.items ?? const <MenuItem>[]) {
      if (!item.key.startsWith('p')) continue;

      final key = item.key.substring(1);

      if (item.selected) chosen.add(key);

      if (item.settings.isNotEmpty) {
        final parsed = PaymentSetting.tryFrom(item.settings);

        if (parsed != null) settings[key] = parsed;
      }
    }

    final choice = await Navigator.push<PaymentChoice>(
      context,
      MaterialPageRoute(
        builder: (_) => ProductPaymentScreen(chosen: chosen, settings: settings),
      ),
    );

    if (choice == null || !mounted) return null;

    final menu = MenuContent();
    final names = <String>[];

    menu.groups.add(MenuGroup(key: 'g0', name: 'Оплата', position: 1));

    var position = 0;

    for (final key in choice.methods) {
      final name = choice.titles[key] ?? key;

      names.add(name);

      menu.items.add(MenuItem(
        key: 'p$key',
        group: 'g0',
        name: name,
        selected: true,
        settings: choice.settings[key]?.toJson() ?? <String, dynamic>{},
        position: ++position,
      ));
    }

    final draft = initial ?? BlockItemDraft();

    return draft
      ..menu = menu
      ..summary = [
        MapEntry('Оплата', names.isEmpty ? 'Не выбрана' : names.join(', ')),
      ]
      ..dirty = true;
  }

  /// Сотрудники, отмеченные галочкой на экранах блока «Добавить сотрудника»
  /// (25.09.2026).
  ///
  /// Ключ позиции «s<номер>» ставит сервер, поэтому ищем по нему, а не по
  /// названию блока: блок в админке могут переименовать.
  List<StaffRef> get _checkedStaff {
    final people = <int, StaffRef>{};

    for (final list in _blockItems.values) {
      for (final screen in list) {
        for (final item in screen.menu.items) {
          if (!item.selected) continue;

          final person = StaffRef.tryFrom(item);
          if (person != null) people[person.id] = person;
        }
      }
    }

    return people.values.toList();
  }

  /// Снять со столов тех, у кого галочки больше нет (25.09.2026).
  void _dropUncheckedStaff() {
    if (_scenarios.isEmpty) return;

    final staff = _checkedStaff;
    var changed = false;

    for (final scenario in _scenarios) {
      if (scenario.keepOnly(staff)) changed = true;
    }

    // Отправляем заново только если кого-то действительно сняли.
    if (changed) _scenariosDirty = true;
  }

  /// «Перейти» у «Таблицы распределения»: сценарии из блоков этой формы.
  Future<void> _openScenarios() async {
    final blocks = List<Attribute>.from(_attributes)
      ..sort((a, b) => a.order.compareTo(b.order));

    final rows = [
      for (final block in blocks)
        if (resolveFilterField(block).kind == FilterFieldKind.addList)
          ScenarioRow(
            blockId: block.id,
            label: scenarioRowLabel(block.title),
            items: _blockItems[block.id] ?? const [],
          ),
    ];

    final result = await Navigator.push<List<ScenarioDraft>>(
      context,
      MaterialPageRoute(builder: (_) => ScenariosScreen(rows: rows, scenarios: _scenarios)),
    );

    if (result == null || !mounted) return;

    setState(() {
      _scenarios = result;
      _scenariosDirty = true;
    });
  }

  /// Залы объявления и сценарии с сервера (правка).
  Future<void> _loadBlockItems(int advertId) async {
    try {
      final loaded = await BlockItemsService.list(advertId);
      final scenarios = await ScenariosService.list(advertId, loaded);
      if (!mounted) return;
      setState(() {
        _blockItems
          ..clear()
          ..addAll(loaded);
        _scenarios = scenarios;
        _scenariosDirty = false;
      });
    } catch (_) {}
  }

  /// Отправить залы после объявления. Возвращает ошибки для показа.
  Future<List<String>> _syncBlockItems(int advertId) async {
    final errors = <String>[];

    for (final id in List<int>.from(_removedBlockItemIds)) {
      if (await BlockItemsService.delete(advertId, id)) {
        _removedBlockItemIds.remove(id);
      }
    }

    for (final entry in _blockItems.entries) {
      for (final item in entry.value) {
        if (!item.dirty) continue;
        final error = await BlockItemsService.save(advertId, entry.key, item);
        if (error != null) errors.add('«${item.title}»: $error');
      }
    }

    // Сценарии после залов: им нужны номера залов на сервере.
    if (_scenariosDirty) {
      final error = await ScenariosService.save(advertId, _scenarios);
      if (error == null) {
        _scenariosDirty = false;
      } else {
        errors.add('сценарии: $error');
      }
    }

    return errors;
  }

  /// Блок бронирования (стили L и M).
  ///
  /// Настройки НЕ идут в `attributes`: этот атрибут ничего не хранит в
  /// объявлении, он лишь метка категории. Собранное уезжает отдельным полем
  /// `booking` вместе с объявлением, одним запросом. Двумя запросами было бы
  /// хуже: не дошёл бы второй, и объявление осталось бы без брони, а человек
  /// был бы уверен, что включил её.
  Widget _buildBookingField(Attribute attr) {
    _bookingAttributeId ??= attr.id;

    // Второй такой атрибут в категории не рисуем вовсе: режим выбирается
    // внутри первого блока.
    if (_bookingAttributeId != attr.id) {
      return const SizedBox.shrink();
    }

    final isDaily = attr.style == 'M' || attr.styleSingle == 'M1';

    return BookingField(
      // Ключ меняется, когда настройки объявления доехали с сервера. Без
      // этого Flutter считает виджет тем же самым, сохраняет его состояние и
      // не перечитывает `initial`: форма редактирования открывалась бы с
      // умолчаниями поверх реальных настроек владельца.
      key: ValueKey('booking-${attr.id}-${_bookingInitial != null}'),
      attribute: attr,
      mode: isDaily ? 'daily' : 'slots',
      initial: _bookingInitial,
      labels: _form.bookingLabels,
      onChanged: (data) => _bookingSettings = data,
    );
  }

  // Style B1: Single checkbox (SUBMISSION MODE)
  /// Адаптер над [BooleanField]. В отличие от [CheckboxField]
  /// использует `attribute.title` с 16pt через [RequiredLabel].
  Widget _buildB1Field(Attribute attr) {
    _selectedValues[attr.id] = _selectedValues[attr.id] ?? false;
    final selected = _selectedValues[attr.id] is bool
        ? _selectedValues[attr.id] as bool
        : false;

    return BooleanField(
      attribute: attr,
      isSubmissionMode: _isSubmissionMode,
      value: selected,
      onChanged: (v) {
        // 🔧 BUGFIX: Используем Future.microtask() чтобы убрать фокус ПОСЛЕ закрытия диалога
        Future.microtask(() {
          FocusManager.instance.primaryFocus?.unfocus();
          _priceFocusNode.unfocus();
        });
        setState(() {
          _selectedValues[attr.id] = v;
        });
      },
    );
  }

  // Style B: Single checkbox
  /// Адаптер над [CheckboxField]. Приводит `_selectedValues[attr.id]`
  /// к `bool` и пробрасывает изменения обратно в state через setState.
  Widget _buildCheckboxField(Attribute attr) {
    _selectedValues[attr.id] = _selectedValues[attr.id] ?? false;
    final selected = _selectedValues[attr.id] is bool
        ? _selectedValues[attr.id] as bool
        : false;

    return CheckboxField(
      attribute: attr,
      isSubmissionMode: _isSubmissionMode,
      value: selected,
      onChanged: (v) {
        setState(() {
          _selectedValues[attr.id] = v;
        });
      },
    );
  }

  // Style J1: Rent time widget (calendar with date and time selection)
  // ==========================================================
  // Календарные атрибуты (стили J и K)
  // ==========================================================
  //
  // В `_selectedValues` у такого атрибута лежит Map из шести ключей:
  //   dateFrom / dateTo — подпись для экрана («Пн, 20 апреля»),
  //   timeFrom / timeTo — время «HH:mm»,
  //   isoFrom  / isoTo  — дата «yyyy-MM-dd», её и отправляем.
  // Подпись без года, поэтому на сервер уезжает именно ISO.

  /// Это Map календаря, а не диапазона «от — до» с ключами min/max.
  bool _looksLikeCalendar(Map value) {
    return value.containsKey('isoFrom') ||
        value.containsKey('isoTo') ||
        value.containsKey('dateFrom') ||
        value.containsKey('dateTo');
  }

  /// Склеивает дату и время в строку «yyyy-MM-dd HH:mm» для отправки.
  /// Без даты значения нет: одно время серверу ни о чём не говорит.
  String? _calendarStamp(dynamic iso, dynamic time) {
    final date = (iso ?? '').toString().trim();
    if (date.isEmpty) return null;

    final value = (time ?? '').toString().trim();

    return value.isEmpty ? '$date 00:00' : '$date $value';
  }

  /// Разбирает «yyyy-MM-dd HH:mm» с сервера обратно на подпись, дату и время.
  Map<String, String>? _parseCalendarStamp(dynamic raw) {
    final text = (raw ?? '').toString().trim();
    if (text.isEmpty) return null;

    final parts = text.split(' ');
    final parsed = DateTime.tryParse(parts.first);
    if (parsed == null) return null;

    // Подпись строим тем же форматом, что и сам календарь. Если данные
    // локали почему-то не загружены, показываем дату как есть: пустой
    // экран редактирования хуже некрасивой подписи.
    String label;
    try {
      final formatted = DateFormat('EEE, d MMMM', 'ru_RU').format(parsed);
      label = formatted[0].toUpperCase() + formatted.substring(1);
    } catch (_) {
      label = parts.first;
    }

    return {
      'iso': parts.first,
      'time': parts.length > 1 ? parts[1] : '00:00',
      'label': label,
    };
  }

  /// Обновить одну половину календарного значения, не потеряв вторую.
  /// Раньше обработчики пересобирали Map из четырёх ключей и стирали то,
  /// что записал соседний колбэк.
  void _updateCalendarValue(int attrId, Map<String, dynamic> patch) {
    final existing = _selectedValues[attrId];
    final current = existing is Map
        ? Map<String, dynamic>.from(existing)
        : <String, dynamic>{};

    current.addAll(patch);

    setState(() {
      _selectedValues[attrId] = current;
    });
  }

  Widget _buildJ1Field(Attribute attr) {
    // Initialize storage for date/time values with proper type safety
    // Use a local variable to ensure consistency within this build method
    final attrId = attr.id;

    // Гарантируем, что значение инициализировано как Map
    if (_selectedValues[attrId] is! Map) {
      _selectedValues[attrId] = {
        'dateFrom': null,
        'timeFrom': null,
        'dateTo': null,
        'timeTo': null,
      };
    }

    // Получаем ссылку на Map и гарантируем его наличие
    Map<String, dynamic> timeData =
        _selectedValues[attrId] as Map<String, dynamic>;

    // Убеждаемся, что все ключи существуют
    timeData.putIfAbsent('dateFrom', () => null);
    timeData.putIfAbsent('timeFrom', () => null);
    timeData.putIfAbsent('dateTo', () => null);
    timeData.putIfAbsent('timeTo', () => null);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildStyleHeader(attr),
        if (!attr.isTitleHidden)
          _buildLabel(attr.title, attr.isRequired),
        if (!attr.isTitleHidden) const SizedBox(height: 9),
        RentTimeWidget(
          dateFrom: timeData['dateFrom'] as String?,
          timeFrom: timeData['timeFrom'] as String?,
          dateTo: timeData['dateTo'] as String?,
          timeTo: timeData['timeTo'] as String?,
          // Машинные даты: подписи выше года не содержат, а виджету он нужен,
          // чтобы после правки одного лишь времени не отправить сегодняшнее
          // число вместо сохранённого.
          isoFrom: timeData['isoFrom'] as String?,
          isoTo: timeData['isoTo'] as String?,
          // Подпись для экрана.
          onDateFromSelected: (date) =>
              _updateCalendarValue(attrId, {'dateFrom': date}),
          onDateToSelected: (date) =>
              _updateCalendarValue(attrId, {'dateTo': date}),
          // Машинные дата и время — именно они уходят на сервер.
          onFromChanged: (date, time) =>
              _updateCalendarValue(attrId, {'isoFrom': date, 'timeFrom': time}),
          onToChanged: (date, time) =>
              _updateCalendarValue(attrId, {'isoTo': date, 'timeTo': time}),
        ),
      ],
    );
  }

  // Style K1/K: K-Calendar with date and time selection (compact format)
  Widget _buildK1Field(Attribute attr) {
    // Initialize storage for date/time values with proper type safety
    // Use a local variable to ensure consistency within this build method
    final attrId = attr.id;

    // Гарантируем, что значение инициализировано как Map
    if (_selectedValues[attrId] is! Map) {
      _selectedValues[attrId] = {
        'dateFrom': null,
        'timeFrom': null,
        'dateTo': null,
        'timeTo': null,
      };
    }

    // Получаем ссылку на Map и гарантируем его наличие
    Map<String, dynamic> timeData =
        _selectedValues[attrId] as Map<String, dynamic>;

    // Убеждаемся, что все ключи существуют
    timeData.putIfAbsent('dateFrom', () => null);
    timeData.putIfAbsent('timeFrom', () => null);
    timeData.putIfAbsent('dateTo', () => null);
    timeData.putIfAbsent('timeTo', () => null);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildStyleHeader(attr),
        if (!attr.isTitleHidden)
          _buildLabel(attr.title, attr.isRequired),
        if (!attr.isTitleHidden) const SizedBox(height: 9),
        KRentTimeWidget(
          dateFrom: timeData['dateFrom'] as String?,
          timeFrom: timeData['timeFrom'] as String?,
          dateTo: timeData['dateTo'] as String?,
          timeTo: timeData['timeTo'] as String?,
          // Дата у компактного календаря одна, машинное значение нужно по той
          // же причине, что и у полного.
          isoFrom: timeData['isoFrom'] as String?,
          // Подпись для экрана.
          onDateFromSelected: (date) =>
              _updateCalendarValue(attrId, {'dateFrom': date}),
          onDateToSelected: (date) =>
              _updateCalendarValue(attrId, {'dateTo': date}),
          // Машинные дата и время — именно они уходят на сервер.
          onFromChanged: (date, time) =>
              _updateCalendarValue(attrId, {'isoFrom': date, 'timeFrom': time}),
          onToChanged: (date, time) =>
              _updateCalendarValue(attrId, {'isoTo': date, 'timeTo': time}),
        ),
      ],
    );
  }

  // Style A1: Numeric field with currency (price field)
  /// Адаптер над [PriceInputField]. Сохраняет логику создания
  /// контроллера из `_selectedValues` и trim-приведение значения.
  Widget _buildA1Field(Attribute attr) {
    _selectedValues[attr.id] = _selectedValues[attr.id] ?? '';
    final controller = _controllers.putIfAbsent(attr.id, () {
      final value = _selectedValues[attr.id];
      final textValue = value is String ? value : (value?.toString() ?? '');
      return TextEditingController(text: textValue);
    });

    // StyleSingle A1: Display as single numeric input field with currency suffix
    // Example: Цена, Средний чек
    return PriceInputField(
      attribute: attr,
      isSubmissionMode: _isSubmissionMode,
      controller: controller,
      onChanged: (value) => _selectedValues[attr.id] = value.trim(),
    );
  }

  /// Адаптер над [NumericInputField]. Отладочные `log.d` сохранены
  /// ровно в тех же местах, что в исходнике: один набор логов при
  /// создании контроллера, один — на каждый ребилд виджета.
  Widget _buildG1Field(Attribute attr) {
    _selectedValues[attr.id] = _selectedValues[attr.id] ?? '';

    // 🔧 При редактировании: если контроллер уже существует с предзаполненным значением, используем его
    // При создании: создаем новый контроллер с пустым значением
    final controller = _controllers.putIfAbsent(attr.id, () {
      final value = _selectedValues[attr.id];
      log.d('🔍 Creating G1 controller for attr ${attr.id} "${attr.title}"');
      log.d(
        '   value from _selectedValues: $value (type: ${value.runtimeType})',
      );

      final textValue = value is String ? value : (value?.toString() ?? '');
      log.d('   textValue: "$textValue"');

      return TextEditingController(text: textValue);
    });

    // DEBUG: проверяем что контроллер имеет правильное значение
    log.d(
      '   Current controller text: "${controller.text}" for attr ${attr.id}',
    );

    // StyleSingle G1: Display as single numeric input field
    // Example: Общее площадь, Жилая площадь
    // Uses same styling as other text input fields (style A/H)
    final fieldKey = 'attr_${attr.id}';
    final hasError = _fieldErrors.containsKey(fieldKey);
    return NumericInputField(
      attribute: attr,
      isSubmissionMode: _isSubmissionMode,
      controller: controller,
      errorMessage: hasError ? _fieldErrors[fieldKey] : null,
      hasError: hasError,
      onChanged: (value) {
        // Очищаем ошибку при вводе — как было в адаптере _buildTextField.
        if (value.isNotEmpty) {
          setState(() {
            _fieldErrors.remove(fieldKey);
          });
        }
        _selectedValues[attr.id] = value.trim();
      },
    );
  }

  // Style C / C1: Special design (button group with variable number of options)
  /// Адаптер над [ButtonGroupField]. Разбирает значение
  /// (`String` или `Set<String>` — последнее для совместимости со
  /// старыми данными, где одиночный выбор хранился как Set) и
  /// сохраняет обратно как `String`.
  Widget _buildSpecialDesignField(Attribute attr) {
    _selectedValues[attr.id] = _selectedValues[attr.id] ?? '';

    // ✅ Обработка различных типов значений (String или Set).
    String selected = '';
    final value = _selectedValues[attr.id];

    if (value is String) {
      selected = value;
    } else if (value is Set<String> && value.isNotEmpty) {
      // Если значение это Set — берем первый элемент (одиночный выбор для C1).
      selected = value.first;
      log.d('   ✅ C1/C field: Extracted value from Set: $selected');
    }

    final fieldKey = 'attr_${attr.id}';
    final hasError = _fieldErrors.containsKey(fieldKey);

    return ButtonGroupField(
      attribute: attr,
      isSubmissionMode: _isSubmissionMode,
      selectedValue: selected,
      hasError: hasError,
      onChanged: (newValue) {
        // 🔧 BUGFIX: Используем Future.microtask() чтобы убрать фокус ПОСЛЕ закрытия диалога
        // Это предотвращает автоматический скролл к сфокусированному TextField
        Future.microtask(() {
          FocusManager.instance.primaryFocus?.unfocus();
          _priceFocusNode.unfocus();
        });
        setState(() {
          _selectedValues[attr.id] = newValue;
          _fieldErrors.remove(fieldKey);
        });
      },
    );
  }

  // ignore: unused_element
  /// Адаптер над [ChoiceButtonGrid]. После перевода
  /// [_buildSpecialDesignField] на [ButtonGroupField] этот метод
  /// стал неиспользуемым (помечен `unused_element`). Оставлен как
  /// тонкая обёртка на случай, если где-то снаружи обнаружится
  /// вызов. Для полного удаления достаточно убрать этот метод
  /// и проверить `flutter analyze`.
  Widget _buildButtonGrid({
    required List<Value> buttons,
    required String selectedValue,
    required Function(String) onButtonPressed,
  }) {
    return ChoiceButtonGrid(
      buttons: buttons,
      selectedValue: selectedValue,
      onButtonPressed: onButtonPressed,
    );
  }

  // Style D: Multiple select (dropdown list or popup based on is_popup flag)
  /// Адаптер над [SingleSelectDropdownField]. Приводит значение из
  /// `_selectedValues` к строке и пробрасывает изменения обратно
  /// через setState.
  Widget _buildSingleSelectDropdown(Attribute attr) {
    _selectedValues[attr.id] = _selectedValues[attr.id] ?? '';
    final selected = _selectedValues[attr.id] is String
        ? (_selectedValues[attr.id] as String)
        : '';

    final fieldKey = 'attr_${attr.id}';
    final hasError = _fieldErrors.containsKey(fieldKey);

    return SingleSelectDropdownField(
      attribute: attr,
      selectedValue: selected,
      hasError: hasError,
      errorMessage: hasError ? _fieldErrors[fieldKey] : null,
      onChanged: (newValue) {
        // 🔧 BUGFIX: Используем Future.microtask() чтобы убрать фокус ПОСЛЕ закрытия диалога
        // Это предотвращает автоматический скролл к сфокусированному TextField
        Future.microtask(() {
          FocusManager.instance.primaryFocus?.unfocus();
          _priceFocusNode.unfocus();
        });
        setState(() {
          _selectedValues[attr.id] = newValue;
          _fieldErrors.remove(fieldKey);
        });
      },
    );
  }

  /// Адаптер над [MultipleSelectDropdownField]. Обрабатывает случай,
  /// когда в `_selectedValues` уже лежит `Set` (возможно нетипизированный).
  Widget _buildMultipleSelectDropdown(Attribute attr) {
    _selectedValues[attr.id] = _selectedValues[attr.id] ?? <String>{};
    final selected = _selectedValues[attr.id] is Set
        ? (_selectedValues[attr.id] as Set).cast<String>()
        : <String>{};

    final fieldKey = 'attr_${attr.id}';
    final hasError = _fieldErrors.containsKey(fieldKey);

    return MultipleSelectDropdownField(
      attribute: attr,
      isSubmissionMode: _isSubmissionMode,
      selectedValues: selected,
      hasError: hasError,
      errorMessage: hasError ? _fieldErrors[fieldKey] : null,
      onChanged: (newSelected) {
        // 🔧 BUGFIX: Используем Future.microtask() чтобы убрать фокус ПОСЛЕ закрытия диалога
        // Это предотвращает автоматический скролл к сфокусированному TextField
        Future.microtask(() {
          FocusManager.instance.primaryFocus?.unfocus();
          _priceFocusNode.unfocus();
        });
        setState(() {
          _selectedValues[attr.id] = newSelected;
          _fieldErrors.remove(fieldKey);
        });
      },
    );
  }

  // Style E/E1 & G/G1: Range fields (E for integer, G for decimal)
  /// Адаптер над [RangeField]. Создаёт два контроллера (min/max)
  /// с синтетическими ключами в `_controllers` (`attr.id*2` и
  /// `attr.id*2+1` — как в исходнике), и пробрасывает изменения
  /// обратно в `_selectedValues` как Map `{'min': ..., 'max': ...}`.
  ///
  /// Параметр `isInteger` в исходном методе принимался, но нигде
  /// не использовался (клавиатура выбирается по `dataType`/`style`).
  /// Оставлен для обратной совместимости с 5 местами вызова
  /// в [_buildDynamicFilter], но внутрь виджета не передаётся.
  Widget _buildRangeField(Attribute attr, {required bool isInteger}) {
    _selectedValues[attr.id] ??= {'min': '', 'max': ''};
    final rangeMap = _selectedValues[attr.id] is Map
        ? _selectedValues[attr.id] as Map<String, dynamic>
        : {'min': '', 'max': ''};

    final minStr = rangeMap['min']?.toString() ?? '';
    final maxStr = rangeMap['max']?.toString() ?? '';
    final range = <String, String>{'min': minStr, 'max': maxStr};

    final minKey = attr.id * 2;
    final maxKey = attr.id * 2 + 1;
    final controllerMin = _controllers.putIfAbsent(
      minKey,
      () => TextEditingController(text: range['min']),
    );
    final controllerMax = _controllers.putIfAbsent(
      maxKey,
      () => TextEditingController(text: range['max']),
    );

    final fieldKey = 'attr_${attr.id}';
    final hasError = _fieldErrors.containsKey(fieldKey);

    return RangeField(
      attribute: attr,
      isSubmissionMode: _isSubmissionMode,
      controllerMin: controllerMin,
      controllerMax: controllerMax,
      hasError: hasError,
      onMinChanged: (value) {
        setState(() {
          range['min'] = value;
          _selectedValues[attr.id] = range;
          if (value.isNotEmpty) {
            _fieldErrors.remove(fieldKey);
          }
        });
      },
      onMaxChanged: (value) {
        setState(() {
          range['max'] = value;
          _selectedValues[attr.id] = range;
          if (value.isNotEmpty) {
            _fieldErrors.remove(fieldKey);
          }
        });
      },
    );
  }

  // Style F & D (with is_popup=true): Multiple select (popup/modal)
  /// Адаптер над [MultipleSelectPopupField]. Логика переноса длинного
  /// текста и маппинга wrapped ↔ original инкапсулирована в самом
  /// виджете — снаружи передаются и возвращаются оригинальные строки.
  Widget _buildMultipleSelectPopup(Attribute attr) {
    _selectedValues[attr.id] = _selectedValues[attr.id] ?? <String>{};
    final selected = _selectedValues[attr.id] is Set
        ? (_selectedValues[attr.id] as Set).cast<String>()
        : <String>{};

    final fieldKey = 'attr_${attr.id}';
    final hasError = _fieldErrors.containsKey(fieldKey);

    return MultipleSelectPopupField(
      attribute: attr,
      isSubmissionMode: _isSubmissionMode,
      // «Все» в окнах выбора только в «Бронировании» (22.09.2026).
      showSelectAll: _form.isBooking,
      selectedValues: selected,
      hasError: hasError,
      errorMessage: hasError ? _fieldErrors[fieldKey] : null,
      onChanged: (newSelected) {
        // 🔧 BUGFIX: Используем Future.microtask() чтобы убрать фокус ПОСЛЕ закрытия диалога
        Future.microtask(() {
          FocusManager.instance.primaryFocus?.unfocus();
          _priceFocusNode.unfocus();
        });
        setState(() {
          _selectedValues[attr.id] = newSelected;
          _fieldErrors.remove(fieldKey);
        });
      },
    );
  }

  // Style A/A1/H: Text input field
  /// Адаптер над [DynamicTextInputField]. Тип клавиатуры и подсказка
  /// вычисляются внутри самого виджета по `attribute.dataType` — сюда
  /// не проникают, логика остаётся в одном месте.
  Widget _buildTextInputField(Attribute attr) {
    _selectedValues[attr.id] = _selectedValues[attr.id] ?? '';
    final controller = _controllers.putIfAbsent(attr.id, () {
      final value = _selectedValues[attr.id];
      final textValue = value is String ? value : (value?.toString() ?? '');
      return TextEditingController(text: textValue);
    });

    return DynamicTextInputField(
      attribute: attr,
      isSubmissionMode: _isSubmissionMode,
      controller: controller,
      onChanged: (value) => _selectedValues[attr.id] = value.trim(),
    );
  }

  /// Поле штрих-кода со сканером (задача 38, 21.12.2026).
  ///
  /// Устроено как обычное текстовое: та же память значений и тот же
  /// управляющий, чтобы набранное не терялось при перестройке формы.
  /// Отличие только в самом виджете, у него есть кнопка камеры.
  Widget _buildBarcodeField(Attribute attr) {
    _selectedValues[attr.id] = _selectedValues[attr.id] ?? '';

    final controller = _controllers.putIfAbsent(attr.id, () {
      final value = _selectedValues[attr.id];
      final textValue = value is String ? value : (value?.toString() ?? '');

      return TextEditingController(text: textValue);
    });

    return BarcodeField(
      attribute: attr,
      controller: controller,
      onChanged: (value) => _selectedValues[attr.id] = value.trim(),
    );
  }

  // Style I: Hidden checkbox (no title, checkbox list)
  /// Адаптер над [HiddenCheckboxField]. Логика выбора лейбла
  /// (values[0].value → title → пропуск) инкапсулирована в самом виджете.
  Widget _buildHiddenCheckboxField(Attribute attr) {
    _selectedValues[attr.id] = _selectedValues[attr.id] ?? false;
    final selected = _selectedValues[attr.id] is bool
        ? _selectedValues[attr.id] as bool
        : false;

    return HiddenCheckboxField(
      attribute: attr,
      isSubmissionMode: _isSubmissionMode,
      value: selected,
      onChanged: (v) {
        setState(() {
          _selectedValues[attr.id] = v;
        });
      },
    );
  }

  // ========================================================================
  // Секции build() (шаг 5 рефакторинга).
  //
  // Эти методы рисуют отдельные логические куски экрана и остаются
  // внутри State, чтобы сохранить прямой доступ к полям формы и
  // `setState`. Цель — разгрузить один гигантский `build()` на
  // читаемые секции. UI/логику не меняют — просто переносят блоки
  // Widget-дерева 1-в-1.
  // ========================================================================

  /// Шапка экрана: крестик «закрыть» + заголовок «Создайте объявление».
  Widget _buildHeader(BuildContext context) {
    return Row(
      children: [
        GestureDetector(
          onTap: () => Navigator.pop(context),
          child: const Icon(
            Icons.close,
            color: Color.fromARGB(255, 255, 255, 255),
          ),
        ),
        const SizedBox(width: 13),
        const Text(
          'Создайте объявление',
          style: TextStyle(
            color: textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  /// Блок добавления фотографий: подпись «Опишите товар или услугу»,
  /// плашка-пикер изображений (либо «+» по центру, либо сетка из
  /// миниатюр), и сообщение об ошибке, если она есть.
  Widget _buildImagesSection(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Опишите товар или услугу',
          style: TextStyle(color: textPrimary, fontSize: 16),
        ),
        const SizedBox(height: 17),
        GestureDetector(
          onTap: () {
            _showImageSourceActionSheet(context);
          },
          child: Container(
            decoration: BoxDecoration(
              color: _images.isEmpty
                  ? (_fieldErrors.containsKey('images')
                        ? const Color(0xFF381a1a)
                        : secondaryBackground)
                  : primaryBackground,
              borderRadius: BorderRadius.circular(5),
            ),
            child: _images.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 28.0),
                          child: Icon(
                            Icons.add_circle_outline,
                            color: _fieldErrors.containsKey('images')
                                ? const Color(0xFFff7272)
                                : textSecondary,
                            size: 40,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 27.0),
                          child: Text(
                            'Добавить изображение',
                            style: TextStyle(
                              color: _fieldErrors.containsKey('images')
                                  ? const Color(0xFFff7272)
                                  : textSecondary,
                              fontSize: 16,
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                : GridView.builder(
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          crossAxisSpacing: 10,
                          mainAxisSpacing: 10,
                          childAspectRatio: 115 / 89,
                        ),
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: _images.length + 1,
                    itemBuilder: (context, index) {
                      if (index == _images.length) {
                        return GestureDetector(
                          onTap: () => _showImageSourceActionSheet(context),
                          child: Container(
                            width: 115,
                            height: 89,
                            decoration: BoxDecoration(
                              color: formBackground,
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: const Center(
                              child: Icon(
                                Icons.add_circle_outline_rounded,
                                color: textSecondary,
                                size: 30,
                              ),
                            ),
                          ),
                        );
                      }
                      return Container(
                        width: 115,
                        height: 89,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(5),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: Image.file(
                                _images[index],
                                fit: BoxFit.cover,
                              ),
                            ),
                            Positioned(
                              top: 7,
                              right: 11,
                              child: GestureDetector(
                                onTap: () => _removeImage(index),
                                child: Container(
                                  padding: const EdgeInsets.all(2),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withOpacity(0.5),
                                    borderRadius: BorderRadius.circular(5),
                                  ),
                                  child: const Icon(
                                    Icons.close,
                                    color: Colors.white,
                                    size: 18,
                                  ),
                                ),
                              ),
                            ),
                            // Чекбокс «сделать главной» — слева сверху, чтобы не
                            // мешать крестику удаления справа.
                            Positioned(
                              top: 7,
                              left: 7,
                              child: Container(
                                padding: const EdgeInsets.all(2),
                                decoration: BoxDecoration(
                                  color: Colors.black.withOpacity(0.35),
                                  borderRadius: BorderRadius.circular(7),
                                ),
                                child: CustomCheckbox(
                                  value: index == _mainImageIndex,
                                  onChanged: (_) => _setMainImage(index),
                                ),
                              ),
                            ),
                            // Плашка на выбранной главной фотографии.
                            if (index == _mainImageIndex)
                              Positioned(
                                left: 0,
                                right: 0,
                                bottom: 0,
                                child: Container(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 3),
                                  color: const Color(0xFF0EA5E9),
                                  child: const Text(
                                    'Главная',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ),
        if (_fieldErrors.containsKey('images'))
          Padding(
            padding: const EdgeInsets.only(top: 7),
            child: Text(
              _fieldErrors['images'] ?? 'Добавьте хотя бы одно изображение',
              style: const TextStyle(
                color: Color(0xFFFF1744),
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
      ],
    );
  }

  /// Основной блок текстовой информации объявления:
  /// заголовок, категория (переход на выбор подкатегории), описание
  /// и цена с символом ₽. Все поля — обязательные, с валидацией и
  /// показом ошибок.
  ///
  /// Поле «Цена» нарисовано inline (а не через [PriceInputField]) —
  /// это основная цена объявления, которая живёт в `_priceController`
  /// и отличается от атрибута-цены из фильтров.
  Widget _buildBasicInfoSection(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildTextField(
          label: _form.titleLabel,
          hint: _form.titleHint,
          fieldKey: 'title',
          controller: _titleController,
          // Свич "ИИ" только для фидовых объявлений, у которых ИИ переписал текст.
          trailing: (_isFeedAdvert && _feedAiName != null)
              ? _aiTextSwitch(
                  value: _titleAiEnabled,
                  onChanged: _onTitleAiToggled,
                )
              : null,
        ),
        if (!_fieldErrors.containsKey('title'))
          Padding(
            padding: const EdgeInsets.only(top: 7),
            child: Text(
              'Введите не менее 16 символов',
              style: TextStyle(color: textSecondary, fontSize: 12),
            ),
          ),
        const SizedBox(height: 15),

        _buildDropdown(
          label: 'Категория',
          fieldKey: 'category',
          hint: _categoryName.isEmpty ? 'Загрузка...' : _categoryName,
          // Путь категории с сервера («Бронирование / Рестораны и кафе»).
          // Раньше здесь было вшито «Недвижимость» для любой категории.
          subtitle: _form.breadcrumbs ?? 'Недвижимость',
          onTap: () {
            // У объявления из фида категорию не меняем (16.10.2026).
            //
            // Её назначил сам фид по своему справочнику, и следующая
            // выгрузка всё равно вернёт прежнюю: ручная правка проживёт до
            // ближайшего обновления. Поэтому у таких объявлений строка
            // категории только показывает, а не открывает выбор, и синей
            // надписи «Изменить» рядом с ней нет.
            if (_isFeedAdvert) return;

            // В «Бронировании» категорию выбирали на предыдущем экране:
            // возвращаемся туда, а не в подкатегории недвижимости.
            if (_form.isBooking) {
              Navigator.maybePop(context);
              return;
            }
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => const RealEstateSubcategoriesScreen(),
              ),
            );
          },
          showChangeText: !_isFeedAdvert,
        ),
        const SizedBox(height: 13),

        _buildTextField(
          label: 'Описание',
          hint: _form.isBooking
              ? 'Чем больше информации вы укажете о вашем заведении или услуге, тем привлекательнее оно будет для клиентов. Без ссылок, телефонов, матерных слов.'
              : 'Чем больше информации вы укажете о вашей квартире, тем привлекательнее она будет для покупателей. Без ссылок, телефонов, матершинных слов.',
          fieldKey: 'description',
          minLength: 70,
          maxLength: 1200,
          maxLines: 4,
          controller: _descriptionController,
          // Свич "ИИ" только для фидовых объявлений, у которых ИИ переписал текст.
          trailing: (_isFeedAdvert && _feedAiDescription != null)
              ? _aiTextSwitch(
                  value: _descriptionAiEnabled,
                  onChanged: _onDescriptionAiToggled,
                )
              : null,
        ),

        // В «Бронировании» поля «Цена» нет (22.09.2026): её заменяют
        // атрибуты вроде «Средней суммы чека», сервер цену там не требует.
        if (_form.showPrice) ...[
        const SizedBox(height: 24),

        // Поле «Цена» с символом ₽ в отдельной плашке справа.
        Row(
          children: [
            const Text(
              'Цена',
              style: TextStyle(color: textPrimary, fontSize: 16),
            ),
            const Text(
              '*',
              style: TextStyle(color: Color(0xFFFF1744), fontSize: 16),
            ),
          ],
        ),
        const SizedBox(height: 9),
        Row(
          children: [
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: _fieldErrors.containsKey('price')
                      ? const Color(0xFF381a1a)
                      : formBackground,
                  borderRadius: BorderRadius.circular(6),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _priceController,
                        focusNode: _priceFocusNode,
                        keyboardType: TextInputType.number,
                        style: TextStyle(
                          color: _fieldErrors.containsKey('price')
                              ? const Color(0xFFff7272)
                              : textPrimary,
                        ),
                        onChanged: (value) {
                          // Форматируем число с пробелами для отображения
                          final formatted = _formatNumberWithSpaces(value);
                          if (formatted != value) {
                            // Обновляем текст в контроллере с форматированием
                            final cursorPos = _priceController.selection.baseOffset;
                            _priceController.value = TextEditingValue(
                              text: formatted,
                              selection: TextSelection.collapsed(
                                offset: cursorPos + (formatted.length - value.length),
                              ),
                            );
                          }
                          
                          // Очищаем ошибку при вводе цены
                          if (value.isNotEmpty) {
                            setState(() {
                              _fieldErrors.remove('price');
                            });
                          }
                        },
                        decoration: InputDecoration(
                          hintText: '1 000 000',
                          hintStyle: TextStyle(
                            color: _fieldErrors.containsKey('price')
                                ? const Color(0xFFff7272)
                                : textSecondary,
                            fontSize: 14,
                          ),
                          border: InputBorder.none,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 10),
            Container(
              decoration: BoxDecoration(
                color: formBackground,
                borderRadius: BorderRadius.circular(6),
              ),
              width: 53,
              height: 48,
              alignment: Alignment.center,
              child: Text(
                '₽',
                style: TextStyle(color: textPrimary, fontSize: 16),
              ),
            ),
          ],
        ),
        if (_fieldErrors.containsKey('price'))
          Padding(
            padding: const EdgeInsets.only(top: 7),
            child: Text(
              _fieldErrors['price'] ?? 'Ошибка заполнения',
              style: const TextStyle(
                color: Color(0xFFFF1744),
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ],
    );
  }

  /// Скрытая характеристика без значения (08.10.2026).
  ///
  /// ЗАЧЕМ. Под поля из фида завели характеристики: жилая площадь, площадь
  /// кухни, площадь комнат, вид из окна, балкон. Нужны они затем, чтобы
  /// данные из фида попадали в карточку и работали в фильтрах. Но человеку,
  /// который подаёт объявление РУКАМИ, они не нужны: в макете их не было, и
  /// форма из-за них разрослась.
  ///
  /// Просто убрать их из справочника нельзя: тогда фиду будет некуда класть
  /// эти данные. Поэтому характеристика помечается в админке скрытой и
  /// ведёт себя так:
  ///
  ///   пустая    в форме не показывается вовсе;
  ///   заполнена показывается, чтобы значение было видно и его можно было
  ///             поправить или убрать.
  ///
  /// Обычных характеристик правило не касается: пометку ставят осознанно.
  bool _hiddenAndEmpty(Attribute attr) {
    if (!attr.isHidden) {
      return false;
    }

    // Текст в поле ввода это тоже значение, причём самое свежее.
    final typed = _controllers[attr.id]?.text ?? '';
    if (typed.trim().isNotEmpty) {
      return false;
    }

    final value = _selectedValues[attr.id];

    if (value == null) {
      return true;
    }
    if (value is String) {
      return value.trim().isEmpty;
    }
    if (value is bool) {
      return !value;
    }
    if (value is Iterable) {
      return value.isEmpty;
    }
    if (value is Map) {
      // Поле «от и до» и календарь: пустым считаем, когда пусты все части.
      return value.values.every(
        (part) => part == null || part.toString().trim().isEmpty,
      );
    }

    // Число и всё прочее это заполненное значение.
    return false;
  }

  /// Список динамических фильтров-атрибутов. Показывает индикатор
  /// загрузки, пока атрибуты не пришли с API, затем сортирует по
  /// `order`, фильтрует по непустому title и рендерит каждый через
  /// [_buildDynamicFilter] — внутренний диспетчер сам выбирает
  /// нужный виджет по стилю атрибута.
  Widget _buildAttributesList() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    final sorted = List<Attribute>.from(_attributes)
      ..sort((a, b) => a.order.compareTo(b.order));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final attr in sorted.where(
          (a) => a.title.isNotEmpty && !_hiddenAndEmpty(a),
        ))
          Column(
            children: [
              _buildDynamicFilter(attr),
              const SizedBox(height: 9),
            ],
          ),
      ],
    );
  }

  /// Блок автопродления: слева «Автопродление» + пояснение мелким
  /// текстом, справа [CustomSwitch]. Значение хранится в [isAutoRenewal]
  /// и уходит в `CreateAdvertRequest.isAutoRenew` при публикации.
  Widget _buildAutoRenewalToggle() {
    return Row(
      children: [
        const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Автопродление',
              style: TextStyle(color: textPrimary, fontSize: 16),
            ),
            Text(
              'Обьявление будет деактивирано\n через 30 дней',
              style: TextStyle(color: textMuted, fontSize: 11),
            ),
          ],
        ),
        const Spacer(),
        CustomSwitch(
          value: isAutoRenewal,
          onChanged: (v) => setState(() => isAutoRenewal = v),
        ),
      ],
    );
  }

  /// Секция ввода адреса: населённый пункт, улица, номер дома (24.09.2026).
  ///
  /// Было четыре каскадных поля, первым «Ваша область». На нём люди и
  /// застревали: Москва в справочнике лежит внутри области, свой посёлок в
  /// списке области не находился, и объявление опубликовать не получалось.
  /// Теперь спрашиваем сразу населённый пункт, поиском по всей стране, а
  /// область сервер выводит из города сам. Улица необязательна: в сёлах улиц в
  /// справочнике нет.
  Widget _buildAddressSection(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Галочка «Показывать по всей России» переехала отсюда в обычные
        // характеристики (08.10.2026).
        //
        // Здесь она стояла жёстко вшитой, а прятали её по признаку «это
        // недвижимость», который знало только приложение. Признак работал
        // при обычной подаче и не работал при правке объявления из фида: там
        // галочка вылезала в недвижимости, где её быть не должно.
        //
        // Теперь где показывать галочку, решает админка: в категории заводят
        // характеристику с пометкой «nationwide», и форма рисует её среди
        // прочих характеристик. Значение по-прежнему уезжает отдельным полем
        // объявления, а не в характеристики, см. _buildNationwideField.

        // Населённый пункт: город, посёлок, село.
        _buildDropdown(
          label: 'Ваш город или посёлок*',
          fieldKey: 'city',
          hint: _selectedCity.isEmpty
              ? 'Найдите свой населённый пункт'
              : _selectedCity.join(', '),
          subtitle: _selectedCityPlaceLabel,
          icon: const Icon(Icons.search, color: textSecondary),
          onTap: () => _pickCity(context),
        ),
        const SizedBox(height: 9),

        // Улица: необязательна, ищется внутри выбранного населённого пункта.
        _buildDropdown(
          label: 'Улица',
          fieldKey: 'street',
          hint: _selectedStreet.isEmpty
              ? 'Найдите улицу, если она есть'
              : _selectedStreet.join(', '),
          icon: const Icon(Icons.search, color: textSecondary),
          onTap: (_selectedCityId == null && _selectedPlaceRegionId == null)
              ? null
              : () => _pickStreet(context),
        ),
        const SizedBox(height: 9),

        // Номер дома: список из адресного справочника, необязателен.
        _buildDropdown(
          label: 'Номер дома',
          hint: _selectedBuilding.isEmpty
              ? 'Выберите номер дома'
              : _selectedBuilding.join(', '),
          icon: const Icon(
            Icons.keyboard_arrow_down_rounded,
            color: textSecondary,
          ),
          onTap: _selectedStreetId == null ? null : () => _pickBuilding(context),
        ),

        /*
         * МЕСТОПОЛОЖЕНИЕ НА КАРТЕ (задача 71, 27.11.2026).
         *
         * Метка встаёт сама по выбранному адресу, и её можно подвинуть
         * пальцем. Подвинутая метка считается главнее справочника: ни
         * пересчёт, ни ночной прогон её не трогают.
         */
        AdvertPointField(
          regionId: _selectedPlaceRegionId ?? _selectedCityRegionId ?? _selectedRegionId,
          cityId: _selectedCityId,
          streetId: _selectedStreetId,
          buildingId: _selectedStreetId == null ? null : _selectedBuildingId,
          pin: _pin,
          onPinChanged: (point) => setState(() => _pin = point),
        ),

      ],
    );
  }

  /// Где показ по всей стране запрещён.
  ///
  /// Галочка «Показывать по всей России» (08.10.2026).
  ///
  /// Рисуется как обычная характеристика, на своём месте по порядку, но
  /// значение хранит НЕ в характеристиках: оно уезжает отдельным полем
  /// объявления, потому что по нему идёт отбор в выдаче каждого города.
  ///
  /// Где эта галочка показывается, решает админка: характеристика с пометкой
  /// «nationwide» заводится в нужных категориях. Раньше признак «это
  /// недвижимость» знало только приложение, и при правке объявления из фида
  /// галочка вылезала там, где её быть не должно.
  Widget _buildNationwideField(Attribute attr) {
    final title = attr.title.isEmpty ? 'Показывать по всей России' : attr.title;
    final hint = (attr.vmText != null && attr.vmText!.trim().isNotEmpty)
        ? attr.vmText!
        : 'Объявление увидят в любом городе,\n а не только в вашем';

    // Своего отступа у поля нет: список характеристик уже разделяет их
    // одинаковым промежутком. Лишний отступ делал под галочкой заметную
    // дыру, вдвое больше, чем между остальными полями.
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(color: textPrimary, fontSize: 16),
              ),
              Text(
                hint,
                style: const TextStyle(color: textMuted, fontSize: 11),
              ),
            ],
          ),
        ),
        CustomCheckbox(
          value: _isNationwide,
          onChanged: (v) => setState(() => _isNationwide = v),
        ),
      ],
    );
  }

  /// Выбор населённого пункта. Сбрасывает улицу и дом: они были от прошлого
  /// города.
  Future<void> _pickCity(BuildContext context) async {
    final picked = await showDialog<PlaceSuggestion>(
      context: context,
      builder: (_) => PlaceSearchDialog(
        title: 'Ваш город или посёлок',
        hint: 'Например, Мариуполь',
        promptText: 'Введите название города или посёлка',
        emptyText: 'Такого населённого пункта не нашлось',
        onSearch: PlacesService.cities,
        selectedId: _selectedPlaceRegionId ?? _selectedCityId,
        selectedIsRegion: _selectedPlaceRegionId != null,
      ),
    );

    if (picked == null || !mounted) return;

    Future.microtask(() {
      FocusManager.instance.primaryFocus?.unfocus();
      _priceFocusNode.unfocus();
    });

    setState(() {
      _selectedCity = {picked.name};
      // Москва и подобные: это регион, а не город. Город (внутригородской
      // округ) подставится из выбранной улицы, а без улицы адрес останется на
      // уровне города-региона, и это нормальный адрес «Москва».
      _selectedPlaceRegionId = picked.isRegion ? picked.id : null;
      _selectedCityId = picked.isRegion ? null : picked.id;
      _selectedCityPlaceLabel = picked.isRegion ? null : picked.subtitle;
      _cityController.text = picked.name;

      // Область и подрегион берём у населённого пункта: спрашивать их у
      // человека больше не нужно, а серверу они нужны в адресе.
      _selectedCityRegionId = picked.regionId;
      _selectedCityMainRegionId = picked.mainRegionId;
      _selectedRegionId = picked.mainRegionId ?? picked.regionId;
      mainRegionId = _selectedRegionId;
      final regionName = picked.mainRegionName ?? '';
      _selectedRegion = regionName.isEmpty ? <String>{} : {regionName};
      _regionController.text = regionName;

      _fieldErrors.remove('city');

      // Улица и дом относились к прошлому городу.
      _selectedStreet.clear();
      _selectedStreetId = null;
      _streetController.clear();
      _streets.clear();
      _selectedBuilding.clear();
      _selectedBuildingId = null;
      _buildingController.clear();
      _buildings.clear();
      _lastStreetsSearchResults.clear();
      _lastStreetsSubregionResults.clear();
    });
  }

  /// Выбор улицы внутри населённого пункта. Сбрасывает дом.
  ///
  /// У города-региона (Москва) улицы ищутся по всему региону, и вместе с
  /// улицей приходит её внутригородской округ: его и запоминаем как город.
  Future<void> _pickStreet(BuildContext context) async {
    final cityId = _selectedCityId;
    final placeRegionId = _selectedPlaceRegionId;

    if (cityId == null && placeRegionId == null) return;

    final picked = await showDialog<PlaceSuggestion>(
      context: context,
      builder: (_) => PlaceSearchDialog(
        title: 'Улица',
        hint: 'Например, Ленина',
        promptText: 'Введите название улицы',
        emptyText: 'Такой улицы в справочнике нет, поле можно оставить пустым',
        onSearch: (query) => placeRegionId != null
            ? PlacesService.streetsInRegion(query, placeRegionId)
            : PlacesService.streets(query, cityId!),
        selectedId: _selectedStreetId,
      ),
    );

    if (picked == null || !mounted) return;

    Future.microtask(() {
      FocusManager.instance.primaryFocus?.unfocus();
      _priceFocusNode.unfocus();
    });

    setState(() {
      _selectedStreet = {picked.name};
      _selectedStreetId = picked.id;
      _streetController.text = picked.name;

      // Округ Москвы: человеку его не показываем, но серверу он нужен городом.
      if (placeRegionId != null && picked.cityId != null) {
        _selectedCityId = picked.cityId;
      }
      _lastStreetsSearchResults[picked.name] = picked.id;
      _lastStreetsSubregionResults[picked.name] =
          picked.regionId ?? _selectedCityRegionId;
      _fieldErrors.remove('street');

      _selectedBuilding.clear();
      _selectedBuildingId = null;
      _buildingController.clear();
      _buildings.clear();
    });
  }

  /// Выбор номера дома из справочника.
  Future<void> _pickBuilding(BuildContext context) async {
    final streetId = _selectedStreetId;
    if (streetId == null) return;

    final streetName = _selectedStreet.isEmpty ? '' : _selectedStreet.first;

    final items = await PlacesService.buildings(streetName, streetId);

    if (!mounted) return;

    if (items.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Домов этой улицы в справочнике нет'),
        ),
      );
      return;
    }

    final picked = await showDialog<PlaceSuggestion>(
      context: context,
      builder: (_) => PlaceSearchDialog(
        title: 'Номер дома',
        hint: 'Например, 12',
        promptText: 'Выберите номер дома',
        emptyText: 'Такого номера нет',
        initial: items,
        // Номер дома короткий, ищем по списку с первой же цифры.
        minQueryLength: 1,
        onSearch: (query) async {
          final needle = query.trim().toLowerCase();

          final found = items
              .where((item) => item.name.toLowerCase().contains(needle))
              .toList();

          // На длинных улицах в первую выдачу попадают не все дома: если в ней
          // нужного нет, спрашиваем сервер уже по самому номеру.
          if (found.isNotEmpty || needle.length < 2) return found;

          return PlacesService.buildings(query, streetId);
        },
        selectedId: _selectedBuildingId,
      ),
    );

    if (picked == null || !mounted) return;

    Future.microtask(() {
      FocusManager.instance.primaryFocus?.unfocus();
      _priceFocusNode.unfocus();
    });

    setState(() {
      _selectedBuilding = {picked.name};
      _selectedBuildingId = picked.id;
      _buildingController.text = picked.name;
      _buildings = <Map<String, dynamic>>[
        {'name': picked.name, 'id': picked.id},
      ];
    });
  }

  /// Старая секция адреса с четырьмя полями: область, город, улица, дом.
  /// Оставлена на случай отката, в форме не используется.
  // ignore: unused_element
  Widget _buildAddressSectionLegacy(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ADDRESS SECTION WITH API
        // Region field
        _buildDropdown(
          label: 'Ваша область*',
          fieldKey: 'region',
          hint: _selectedRegion.isEmpty
              ? 'Выберите область'
              : _selectedRegion.join(', '),
          icon: const Icon(
            Icons.keyboard_arrow_down_rounded,
            color: textSecondary,
          ),
          onTap: () {
            if (_regions.isEmpty) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Области загружаются...'),
                ),
              );
              return;
            }
            showDialog(
              context: context,
              builder: (BuildContext context) {
                return SelectionDialog(
                  title: 'Выберите область',
                  options: _regions
                      .map((r) => r['name'] as String)
                      .toList(),
                  selectedOptions: _selectedRegion,
                  onSelectionChanged: (Set<String> selected) {
                    if (selected.isNotEmpty) {
                      final selectedRegionName = selected.first;
                      final regionIndex = _regions.indexWhere(
                        (r) => r['name'] == selectedRegionName,
                      );
                      int? regionId;
                      if (regionIndex >= 0) {
                        regionId =
                            _regions[regionIndex]['id'] as int?;
                      }
                      // 🔧 BUGFIX: Используем Future.microtask() чтобы убрать фокус ПОСЛЕ закрытия диалога
                      // и перестройки UI. Это гарантирует что автоскролл не произойдет
                      Future.microtask(() {
                        FocusManager.instance.primaryFocus?.unfocus();
                        _priceFocusNode.unfocus();
                      });
                      setState(() {
                        _selectedRegion = selected;
                        _selectedRegionId = regionId;
                        mainRegionId = regionId;
                        _fieldErrors.remove(
                          'region',
                        ); // Clear error on selection
                        _selectedCity.clear();
                        _selectedStreet.clear();
                        _selectedCityId = null;
                        _selectedStreetId = null;
                        // 🆕 Сбрасываем информацию о регионе города при смене региона
                        _selectedCityRegionId = null;
                        _selectedCityMainRegionId = null;
                        _cities.clear();
                        _streets.clear();
                        _selectedBuilding.clear();
                        _selectedBuildingId = null;
                        _buildings.clear();
                        // 🆕 Очищаем кеш результатов поиска городов и их регионов
                        _lastCitiesSearchResults.clear();
                        _lastCitiesRegionResults.clear();
                        // 🆕 Очищаем кеш результатов поиска улиц
                        _lastStreetsSearchResults.clear();
                      });

                      log.d(
                        '🎯 Пользователь выбрал регион: "$selectedRegionName" (ID: $regionId)',
                      );

                      // 🔄 Загружаем города с API сразу после выбора региона
                      if (regionId != null) {
                        _loadCitiesForSelectedRegion();
                      }
                    }
                  },
                  allowMultipleSelection: false,
                );
              },
            );
          },
        ),
        const SizedBox(height: 9),

        // City field
        _buildDropdown(
          label: 'Ваш город*',
          fieldKey: 'city',
          hint: _selectedCity.isEmpty
              ? 'Выберите город'
              : _selectedCity.join(', '),
          icon: const Icon(
            Icons.keyboard_arrow_down_rounded,
            color: textSecondary,
          ),
          onTap: _selectedRegionId == null
              ? null
              : () {
                  // 🆕 Упрощенное открытие диалога города
                  // Поиск теперь делается ДИНАМИЧЕСКИ в диалоге при вводе пользователя
                  showDialog(
                    context: context,
                    builder: (BuildContext context) {
                      return CitySelectionDialog(
                        title: 'Ваш город',
                        options: _cities
                            .map((c) => c['name'] as String)
                            .toList(), // показываем уже загруженные города
                        selectedOptions: _selectedCity,
                        onSelectionChanged: (Set<String> selected) {
                          if (selected.isNotEmpty) {
                            final selectedCityName = selected.first;

                            // 🆕 Ищем ID города в кеше результатов поиска API
                            int? cityId =
                                _lastCitiesSearchResults[selectedCityName];
                            int? mainRegionId = _selectedRegionId;
                                        
                            // 🆕 Загружаем информацию о регионе города из кеша
                            int? cityRegionId;
                            int? cityMainRegionId;
                            if (_lastCitiesRegionResults.containsKey(selectedCityName)) {
                              final regionInfo = _lastCitiesRegionResults[selectedCityName];
                              cityRegionId = regionInfo?['region_id'];
                              cityMainRegionId = regionInfo?['main_region_id'];
                            }

                            log.d('');
                            log.d('✅ City selected from dialog:');
                            log.d('   - Name: "$selectedCityName"');
                            log.d(
                              '   - Looking in cache: ${_lastCitiesSearchResults.keys.toList()}',
                            );
                            log.d('   - Found ID: $cityId');
                            log.d('   - Region ID: $mainRegionId');
                            log.d('   - City region_id: $cityRegionId, main_region_id: $cityMainRegionId');

                            if (cityId == null) {
                              log.w(
                                '   ⚠️ WARNING: City not found in cache! This should not happen.',
                              );
                              log.w(
                                '   ⚠️ Will try to search for city ID via API...',
                              );
                            }

                            // 🔧 BUGFIX: Используем Future.microtask() чтобы убрать фокус ПОСЛЕ закрытия диалога
                            // и перестройки UI. Это гарантирует что автоскролл не произойдет
                            Future.microtask(() {
                              FocusManager.instance.primaryFocus?.unfocus();
                              _priceFocusNode.unfocus();
                            });
                            setState(() {
                              _selectedCity = selected;
                              _selectedCityId = cityId;
                              _selectedRegionId = mainRegionId;
                              // 🆕 Сохраняем информацию о регионе выбранного города
                              _selectedCityRegionId = cityRegionId;
                              _selectedCityMainRegionId = cityMainRegionId;
                              _fieldErrors.remove('city');
                              _selectedStreet.clear();
                              _selectedStreetId = null;
                              _streets.clear();
                              _selectedBuilding.clear();
                              _selectedBuildingId = null;
                              _buildings.clear();
                              // 🆕 Очищаем кеш результатов поиска улиц при смене города
                              _lastStreetsSearchResults.clear();
                            });
                            // 🆕 Предзагружаем улицы выбранного города, чтобы
                            // диалог "Улица" открывался со списком (как города
                            // после выбора региона), а не пустым.
                            _loadStreetsForSelectedCity();
                            log.d('');
                          }
                        },
                        // 🆕 Callback для поиска через API
                        onSearchQuery: _searchCitiesAPI,
                      );
                    },
                  );
                },
        ),
        const SizedBox(height: 9),

        // Street field
        _buildDropdown(
          label: 'Улица*',
          fieldKey: 'street',
          hint: _selectedStreet.isEmpty
              ? 'Выберите улицу'
              : _selectedStreet.join(', '),
          icon: const Icon(
            Icons.keyboard_arrow_down_rounded,
            color: textSecondary,
          ),
          onTap: _selectedCityId == null
              ? null
              : () async {
                  log.d('');
                  log.d(
                    '🔍 [STREET] Пользователь нажал на "Улица"',
                  );
                  log.d(
                    '   - _selectedCity: ${_selectedCity.toList()}',
                  );
                  log.d('   - _selectedCityId: $_selectedCityId');
                  log.d('   - _streets.length: ${_streets.length}');

                  if (_selectedCityId == null) {
                    log.d('   ❌ Не могу открыть диалог улиц: _selectedCityId == null');
                    return;
                  }

                  // Если список улиц ещё не загружен (город выбран, но
                  // предзагрузка при выборе города не успела/не сработала) —
                  // подгружаем первую партию, чтобы диалог не открывался пустым.
                  // Остальные улицы (сверх лимита API ~20) находятся по вводу
                  // в строку поиска через _searchStreetsAPI.
                  if (_streets.isEmpty) {
                    log.d('   ⏳ Улицы не загружены — подгружаем перед открытием диалога');
                    await _loadStreetsForSelectedCity();
                  }

                  log.d('🔓 Открываем диалог улиц (список + поиск через API при вводе)');
                  if (!mounted) return;
                  showDialog(
                      context: context,
                      builder: (BuildContext context) {
                        return StreetSelectionDialog(
                          title: 'Выберите улицу',
                          options: _streets
                              .map((s) => s['name'] as String)
                              .toList(),
                          selectedOptions: _selectedStreet,
                          onSelectionChanged: (Set<String> selected) {
                            if (selected.isNotEmpty) {
                              final selectedStreetName =
                                  selected.first;

                              // 🆕 Сначала ищем ID в кеше результатов поиска API
                              int? streetId =
                                  _lastStreetsSearchResults[selectedStreetName];
                              int? cityIdFromStreet;

                              log.d('');
                              log.d(
                                '✅ Street selected from dialog:',
                              );
                              log.d(
                                '   - Name: "$selectedStreetName"',
                              );
                              log.d(
                                '   - Looking in cache: ${_lastStreetsSearchResults.keys.toList()}',
                              );
                              log.d(
                                '   - Found ID in cache: $streetId',
                              );

                              // Если не нашли в кеше - ищем в локальном списке _streets
                              if (streetId == null) {
                                log.d(
                                  '   → Searching in local _streets list...',
                                );
                                final streetIndex = _streets
                                    .indexWhere(
                                      (s) =>
                                          s['name'] ==
                                          selectedStreetName,
                                    );
                                if (streetIndex >= 0) {
                                  streetId =
                                      _streets[streetIndex]['id']
                                          as int?;
                                  cityIdFromStreet =
                                      _streets[streetIndex]['city_id']
                                          as int?;
                                  log.d(
                                    '   ✅ Found in local list: ID=$streetId, cityId=$cityIdFromStreet',
                                  );
                                } else {
                                  log.w(
                                    '   ❌ Not found in local list either!',
                                  );
                                }
                              } else {
                                log.d('   ✅ Found in cache');
                              }

                              // 🔧 BUGFIX: Используем Future.microtask() чтобы убрать фокус ПОСЛЕ закрытия диалога
                              // и перестройки UI. Это гарантирует что автоскролл не произойдет
                              Future.microtask(() {
                                FocusManager.instance.primaryFocus?.unfocus();
                                _priceFocusNode.unfocus();
                              });
                              setState(() {
                                _selectedStreet = selected;
                                _selectedStreetId = streetId;
                                if (cityIdFromStreet != null) {
                                  _selectedCityId =
                                      cityIdFromStreet;
                                }
                                _fieldErrors.remove('street');
                                _selectedBuilding.clear();
                                _selectedBuildingId = null;
                                _buildings.clear();
                              });

                              log.d('   - Final ID: $streetId');
                              log.d('');
                            }
                          },
                          // 🆕 Добавляем callback для поиска через API
                          onSearchQuery: _searchStreetsAPI,
                        );
                      },
                    );
                },
        ),
        const SizedBox(height: 9),

        // Building number field - dropdown selection
        _buildDropdown(
          label: 'Номер дома',
          hint: _selectedBuilding.isEmpty
              ? 'Выберите номер дома'
              : _selectedBuilding.join(', '),
          icon: const Icon(
            Icons.keyboard_arrow_down_rounded,
            color: textSecondary,
          ),
          onTap: _selectedStreetId == null
              ? null
              : () async {
                  // Load buildings for selected street
                  if (_buildings.isEmpty &&
                      _selectedStreetId != null) {
                    await _loadBuildingsForSelectedStreet();
                  }

                  if (_buildings.isNotEmpty) {
                    showDialog(
                      context: context,
                      builder: (BuildContext context) {
                        return SelectionDialog(
                          title: 'Выберите номер дома',
                          showSearchField: true,
                          options: _buildings
                              .map((b) => b['name'] as String)
                              .toList(),
                          selectedOptions: _selectedBuilding,
                          onSelectionChanged: (Set<String> selected) {
                            if (selected.isNotEmpty) {
                              final selectedBuildingName =
                                  selected.first;
                              final buildingIndex = _buildings
                                  .indexWhere(
                                    (b) =>
                                        b['name'] ==
                                        selectedBuildingName,
                                  );
                              int? buildingId;
                              if (buildingIndex >= 0) {
                                buildingId =
                                    _buildings[buildingIndex]['id']
                                        as int?;
                              }
                              // 🔧 BUGFIX: Используем Future.microtask() чтобы убрать фокус ПОСЛЕ закрытия диалога
                              // Это предотвращает автоматический скролл к сфокусированному TextField
                              Future.microtask(() {
                                FocusManager.instance.primaryFocus?.unfocus();
                                _priceFocusNode.unfocus();
                              });
                              setState(() {
                                _selectedBuilding = selected;
                                _selectedBuildingId = buildingId;
                                _buildingController.text =
                                    selectedBuildingName;
                              });
                            }
                          },
                          allowMultipleSelection: false,
                        );
                      },
                    );
                  }
                },
        ),

        // Карты здесь нет нарочно: это старая копия секции адреса, на
        // экране она не используется. Карта живёт в _buildAddressSection.

      ],
    );
  }

  /// Секция контактных данных: блок-заголовок «Ваши контактные
  /// данные» и пять текстовых полей — контактное лицо, email,
  /// два телефона и ссылка на чат (Max). Поле WhatsApp
  /// закомментировано в исходнике, сохраняем идентичность.
  ///
  /// Все контроллеры (`_contactNameController`, `_emailController`
  /// и т.д.) и `_fieldErrors` живут в State — методу они доступны
  /// напрямую.
  Widget _buildContactsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Ваши контактные данные',
          style: TextStyle(color: textPrimary, fontSize: 16),
        ),
        const SizedBox(height: 18),

        _buildTextField(
          label: 'Контактное лицо*',
          hint: 'Александр',
          fieldKey: 'contactName',
          controller: _contactNameController,
        ),
        const SizedBox(height: 9),

        _buildTextField(
          label: 'Электронная почта*',
          hint: 'AlexAlex@mail.ru',
          fieldKey: 'email',
          keyboardType: TextInputType.emailAddress,
          controller: _emailController,
        ),
        const SizedBox(height: 9),

        _buildTextField(
          label: 'Номер телефона 1*',
          hint: '+7 949 456 65 56',
          fieldKey: 'phone1',
          keyboardType: TextInputType.phone,
          controller: _phone1Controller,
        ),
        const SizedBox(height: 9),

        _buildTextField(
          label: 'Номер телефона 2',
          hint: '+7 949 456 65 56',
          fieldKey: 'phone2',
          keyboardType: TextInputType.phone,
          controller: _phone2Controller,
        ),
        const SizedBox(height: 9),

        _buildTextField(
          label: 'Ссылка на ваш чат в Max',
          hint: 'https://Namename',
          fieldKey: 'telegram',
          controller: _telegramController,
        ),
        const SizedBox(height: 9),

        // _buildTextField(
        //   label: 'Ссылка на ваш whatsapp',
        //   hint: 'https://whatsapp/Namename',
        //   controller: _whatsappController,
        // ),
      ],
    );
  }

  /// Секция публикации: закомментированный блок «Вам предложат
  /// цену» (оставлен как исторический артефакт), затем либо
  /// кнопка-заглушка с индикатором загрузки во время публикации
  /// (`_isPublishing == true`), либо обычная кнопка
  /// «Опубликовать» / «Обновить» (в зависимости от режима).
  ///
  /// Под блоком — отступ 32px до нижнего края скролла.
  Widget _buildSubmitSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ============ Special attribute: "Вам предложат цену" ============
        // СКРЫТО НА ЭКРАНЕ - логика отправки остается в _collectFormData()
        // и _publishAdvert(), но UI не отображается
        // GestureDetector и checkbox для 1048 удалены из build()
        // _buildButton(
        //   'Предпросмотр',
        //   onPressed: () {
        //     Navigator.push(
        //       context,
        //       MaterialPageRoute(
        //         builder: (context) =>
        //             const PublicationTariffScreen(),
        //       ),
        //     );
        //   },
        //   isPrimary: _selectedAction == 'preview',
        // ),
        // const SizedBox(height: 10),
        if (_isPublishing)
          Column(
            children: [
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.grey,
                    minimumSize: const Size.fromHeight(51),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(5),
                    ),
                  ),
                  onPressed: null,
                  icon: const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      valueColor: AlwaysStoppedAnimation<Color>(
                        Colors.white,
                      ),
                      strokeWidth: 2,
                    ),
                  ),
                  label: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _isEditMode
                            ? 'Обновление объявления...'
                            : 'Публикация объявления...',
                        style: const TextStyle(color: Colors.white),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _publishingProgress,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          )
        else
          _buildButton(
            _isEditMode ? 'Обновить' : 'Опубликовать',
            onPressed: _publishAdvert,
            isPrimary: _selectedAction == 'publish',
          ),
        const SizedBox(height: 32),
      ],
    );
  }
}