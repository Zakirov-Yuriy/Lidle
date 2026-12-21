// ============================================================
// "Виджет: Экран контактных данных КОМПАНИИ"
// ============================================================
// Отдельный от пользователя экран. Скалярные поля компании
// (название/описание/email/телефон/адрес) сохраняются на
// /me/settings/company/*, множественные контакты — на
// /me/settings/company/{phones|emails|telegrams|maxes}. Загрузка текущих
// значений: GET /companies/{userId} (скаляры + адрес с названиями) плюс
// index-эндпоинты контактов (для id, нужных при обновлении).
// У компании НЕТ поля «Фамилия» — это личное поле пользователя.
//
// ─────────────────────────────────────────────────────────────
// ПОЛЯ МАКЕТА 11.09.2026 (изображения, направление работы, график,
// ссылки, языки уведомлений, валюта расчёта). Поле «Ваша страна» убрано
// 16.09.2026: оно ни к чему не было подключено.
//
// Они добавлены на экран, но НИКУДА НЕ СОХРАНЯЮТСЯ: логику каждого из них
// ещё не назвали, ручек на сервере под них нет. Значение живёт в состоянии
// экрана, нажатие честно говорит, что поле не подключено, а не открывает
// форму, которую никто не согласовывал.
//
// Старые поля не тронуты: их загрузка, сохранение и кеш работают как
// работали.
//
// ССЫЛКИ (11.09.2026). Отдельных полей «Telegram» и «Max» на этом экране
// больше НЕТ: они переехали в «Ссылки», к сайту и соцсетям, и сохраняются
// оттуда. Здесь только показываем список и кнопку «Добавить ещё». Оставить
// их и тут значило бы, что кнопка «Сохранить» на этом экране затирает
// ссылки, заведённые на соседнем.
//
// На сервере Telegram и MAX по-прежнему лежат в своих таблицах: на их id
// ссылается публикация объявления. Ручка ссылок прячет это и отдаёт один
// список.
// ─────────────────────────────────────────────────────────────
// ============================================================

import 'package:flutter/material.dart';
import 'package:lidle/widgets/forms/phone_prefix.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shimmer/shimmer.dart'; // 🧨 Импорт для skeleton loader
import 'package:lidle/constants.dart';
import 'package:lidle/pages/profile_menu/settings/contact_data/company_choice_dialog.dart';
import 'package:lidle/pages/profile_menu/settings/contact_data/company_links_screen.dart';
import 'package:lidle/pages/profile_menu/settings/contact_data/company_work_direction_screen.dart';
import 'package:lidle/pages/profile_menu/settings/contact_data/company_work_schedule_screen.dart';
import 'package:lidle/widgets/components/header.dart';
import 'package:lidle/widgets/components/profile_image.dart';
import 'package:lidle/widgets/dialogs/selection_dialog.dart';
// Поиск населённого пункта одним полем (упрощение адреса, 24.09.2026).
import 'package:lidle/widgets/dialogs/place_search_dialog.dart';
import 'package:lidle/services/places_service.dart';
import 'package:lidle/widgets/forms/required_fields.dart';
import 'package:lidle/services/company_contact_service.dart';
import 'package:lidle/services/user_service.dart';
import 'package:lidle/services/token_service.dart';
import 'package:lidle/services/address_service.dart';
import 'package:lidle/services/api_service.dart';
import 'package:lidle/core/cache/cache_service.dart';
import 'package:lidle/core/cache/cache_keys.dart';
import 'package:lidle/core/cache/screen_cache_manager.dart';
import 'package:lidle/core/logger.dart';

/// Регулярка для обнаружения ссылок (http/https/ftp, www., t.me/, домены с
/// популярными TLD). Используется для запрета ссылок в поле «Описание компании».
final RegExp _linkRegExp = RegExp(
  r'(https?:\/\/|ftp:\/\/|www\.|t\.me\/|[a-zA-Zа-яА-Я0-9\-]+\.(ru|рф|com|net|org|io|me|info|biz|ua|su|co|app|site|online|shop|store|link|xyz|top|club|dev|tech))',
  caseSensitive: false,
);

bool _hasLink(String text) => _linkRegExp.hasMatch(text);

/// Форматтер, запрещающий ввод/вставку ссылок в реальном времени.
class _NoLinksInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    return _hasLink(newValue.text) ? oldValue : newValue;
  }
}

class CompanyContactDataScreen extends StatefulWidget {
  static const routeName = '/company_contact_data';

  const CompanyContactDataScreen({super.key});

  @override
  State<CompanyContactDataScreen> createState() =>
      _CompanyContactDataScreenState();
}

class _CompanyContactDataScreenState extends State<CompanyContactDataScreen>
    with RequiredFieldsMixin {
  /// Обновление экрана, который уже закрыли, просто ничего не делает.
  ///
  /// Экран тянет данные с сервера и обновляется по мере ответов. Пока назад
  /// возвращала только маленькая стрелка, уйти раньше ответа получалось редко.
  /// Теперь назад возвращает и заголовок, уходить стали быстрее, и ответ
  /// приходил уже в закрытый экран: Flutter ругался «setState() called after
  /// dispose()».
  ///
  /// Проверку ставим в одном месте, а не перед каждым вызовом: вызовов здесь
  /// больше десятка, и однажды кто-нибудь добавит новый без проверки.
  @override
  void setState(VoidCallback fn) {
    if (!mounted) return;

    super.setState(fn);
  }

  late TextEditingController _nameController;
  late TextEditingController _aboutController;
  late TextEditingController _emailController;
  late TextEditingController _phone1Controller;
  late TextEditingController _phone2Controller;

  /// Узлы фокуса телефонов: по ним подставляется код +7 (16.10.2026).
  late FocusNode _phone1Focus;
  late FocusNode _phone2Focus;

  bool _isLoading = false;
  String? _errorMessage;

  // Длина «Описание компании» для счётчика (лимит бэкенда max:250).
  static const int _aboutMaxLength = 250;
  int _aboutLength = 0;

  int? _userId;

  int? _phone1Id;
  int? _phone2Id;
  int? _emailId;

  // Область / город.
  Set<String> _selectedRegion = {};
  Set<String> _selectedCity = {};
  int? _selectedRegionId;
  int? _selectedCityId;

  /// Выбран город-регион: Москва, Санкт-Петербург, Севастополь (24.09.2026).
  /// В справочнике это регионы, а городами внутри них лежат внутригородские
  /// округа. Города нет, пока не выбрана улица: округ берётся из неё.
  int? _selectedPlaceRegionId;
  List<Map<String, dynamic>> _regions = [];
  List<Map<String, dynamic>> _cities = [];
  final Map<String, int> _lastCitiesSearchResults = {};

  // Улица / дом (необязательный точный адрес).
  Set<String> _selectedStreet = {};
  Set<String> _selectedBuilding = {};
  int? _selectedStreetId;
  int? _selectedBuildingId;
  List<Map<String, dynamic>> _streets = [];
  List<Map<String, dynamic>> _buildings = [];
  final Map<String, int> _lastStreetsSearchResults = {};

  // ── Поля макета 11.09.2026 ──
  //
  // Пока только хранятся на экране. Как только назовут логику каждого, здесь
  // же появятся загрузка и сохранение.

  /// Фотография компании: ссылка с сервера. Пусто — ещё не загружали.
  ///
  /// Это НЕ аватарка владельца. Аватарка живёт у пользователя и меняется на
  /// экране «Смена фотографии»; здесь снимок компании, который видят
  /// покупатели на витрине и в карточке магазина.
  String? _companyImage;

  /// Идёт загрузка снимка на сервер.
  bool _isUploadingImage = false;

  /// Направления работы: номера отмеченных категорий и их названия.
  ///
  /// Названия держим рядом с номерами, чтобы строка на экране не ходила за
  /// деревом категорий ради двух слов.
  List<int> _workDirectionIds = [];
  List<String> _workDirectionNames = [];

  /// График работы: рабочие дни, время и признак работы без перерыва.
  List<int> _workDays = [];
  String? _workStart;
  String? _workEnd;
  bool _workNoBreak = false;

  /// Как график выглядит в строке: «Пн, Вт, Ср · 09:00 – 18:00».
  /// Пусто — график не задавали.
  String? get _workScheduleTitle {
    final parts = <String>[];

    if (_workDays.length == 7) {
      parts.add('Без выходных');
    } else if (_workDays.isNotEmpty) {
      const short = ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'];

      parts.add(
        (_workDays.toList()..sort())
            .where((d) => d >= 1 && d <= 7)
            .map((d) => short[d - 1])
            .join(', '),
      );
    }

    if (_workStart != null || _workEnd != null) {
      // Показываем и половину: человек мог задать только начало, и прятать
      // это значит делать вид, что он ничего не выбирал.
      parts.add('${_workStart ?? '—'} – ${_workEnd ?? '—'}');
    }

    return parts.isEmpty ? null : parts.join(' · ');
  }

  /// Ссылки компании: сайт, соцсети, Telegram и MAX одним списком.
  ///
  /// Заводятся на отдельном экране «Ссылки». Здесь только показываем: пока
  /// ни одной нет, строка предлагает «Выбрать», дальше идёт список и
  /// «Добавить ещё» под ним.
  List<CompanyLink> _links = [];

  /// Названия типов по коду: «telegram» → «Telegram». Приходят с сервера
  /// вместе со ссылками, чтобы не держать вторую копию списка соцсетей.
  Map<String, String> _linkTitles = {};

  /// Язык уведомлений: отдельно для клиентов и для сотрудников. Храним код,
  /// названия берём из справочника сервера.
  String? _clientLocale;
  String? _staffLocale;

  /// Валюта расчёта, код по ISO: `RUB`, `USD`.
  String? _currency;

  /// Справочники валют и языков. Грузятся вместе с данными компании, чтобы
  /// диалог открывался сразу, без ожидания сети.
  List<CompanyChoiceOption> _currencyOptions = [];
  List<CompanyChoiceOption> _localeOptions = [];

  String _optionTitle(List<CompanyChoiceOption> options, String? code) {
    for (final option in options) {
      if (option.code == code) return option.title;
    }

    return '';
  }

  static const bgColor = Color(0xFF243241);

  // Фон полей ввода. Тот же, что на экране фильтров (dynamic_filter):
  // поле должно быть темнее подложки, иначе на экране не видно, где кончается
  // подпись и начинается ввод.
  static const fieldColor = formBackground;
  static const accentColor = Color(0xFF00B7FF);
  static const hintColor = Colors.white54;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController();
    _aboutController = TextEditingController();
    _emailController = TextEditingController();
    _phone1Controller = TextEditingController();
    _phone2Controller = TextEditingController();

    // Код +7 в пустом поле телефона (16.10.2026).
    _phone1Focus = PhonePrefix.node(_phone1Controller);
    _phone2Focus = PhonePrefix.node(_phone2Controller);
    _aboutController.addListener(() {
      if (_aboutLength != _aboutController.text.length) {
        setState(() => _aboutLength = _aboutController.text.length);
      }
    });

    // Подсветка обязательных полей гаснет сама, как только поле заполнено
    // (16.09.2026).
    watchRequired(_aboutController, 'about');
    watchRequired(_nameController, 'name');
    watchRequired(_emailController, 'email');
    watchRequired(_phone1Controller, 'phone1');

    _loadRegions();

    // 💾 Кеширование как на экране пользователя (contact_data):
    // если кеш свежий — мгновенно восстанавливаем поля из локального хранилища
    // (без скелетона) и тихо обновляем данные с бэка в фоне; иначе — обычная
    // загрузка со скелетоном.
    if (!_shouldRefreshCompanyData() && _restoreCompanyFromCache()) {
      _loadCompanyData(silent: true);
    } else {
      _loadCompanyData();
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _aboutController.dispose();
    _emailController.dispose();
    _phone1Focus.dispose();
    _phone2Focus.dispose();
    _phone1Controller.dispose();
    _phone2Controller.dispose();
    super.dispose();
  }

  int? _asId(dynamic v) =>
      v is int ? v : (v is num ? v.toInt() : int.tryParse('$v'));

  /// Возвращает id текущего пользователя (компания 1 к 1 с пользователем).
  Future<int?> _resolveUserId(String token) async {
    if (_userId != null) return _userId;
    // Сначала из локального хранилища (быстро), иначе с бэка (/me).
    final localId = _asId(UserService.getLocal('userId'));
    if (localId != null) {
      _userId = localId;
      return _userId;
    }
    try {
      final profile = await UserService.getProfile(token: token);
      _userId = profile.id;
    } catch (e) {
      log.d('❌ Не удалось получить id пользователя: $e');
    }
    return _userId;
  }

  /// Загружает регионы (для отображения/выбора области).
  Future<void> _loadRegions() async {
    try {
      final token = TokenService.currentToken;
      final regions = await ApiService.getRegions(token: token);
      if (mounted) setState(() => _regions = regions);
      log.d('✅ Загружено регионов: ${regions.length}');
    } catch (e) {
      log.d('❌ Ошибка загрузки регионов: $e');
      Future.delayed(const Duration(seconds: 3), () {
        if (mounted) _loadRegions();
      });
    }
  }

  /// Извлекает список {id, value} из ответа index-эндпоинта контактов.
  List<Map<String, dynamic>> _extractList(
    Map<String, dynamic> resp,
    String valueKey,
  ) {
    final data = resp['data'];
    final out = <Map<String, dynamic>>[];
    if (data is List) {
      for (final item in data) {
        if (item is Map) {
          out.add({
            'id': _asId(item['id']),
            'value': (item[valueKey] ?? '').toString(),
          });
        }
      }
    }
    return out;
  }

  /// Загружает данные компании с бэка.
  /// [silent] = true — фоновое обновление: НЕ показываем скелетон (данные уже
  /// восстановлены из кеша), просто тихо обновляем поля и id контактов.
  Future<void> _loadCompanyData({int retryCount = 0, bool silent = false}) async {
    setState(() {
      if (!silent) _isLoading = true;
      _errorMessage = null;
    });

    try {
      final token = TokenService.currentToken;
      if (token == null) {
        setState(() {
          _errorMessage = 'Токен не найден';
          _isLoading = false;
        });
        return;
      }

      final userId = await _resolveUserId(token);
      if (userId == null) {
        setState(() {
          _errorMessage = 'Не удалось определить пользователя';
          _isLoading = false;
        });
        return;
      }

      // Скаляры + адрес (id и названия) компании.
      final profile =
          await CompanyContactService.getCompanyProfile(userId: userId, token: token);
      final data = (profile['data'] is Map)
          ? Map<String, dynamic>.from(profile['data'] as Map)
          : <String, dynamic>{};
      final address = (data['address'] is Map)
          ? Map<String, dynamic>.from(data['address'] as Map)
          : <String, dynamic>{};

      // Множественные контакты (для id, нужных при обновлении).
      final phones =
          _extractList(await CompanyContactService.getPhones(token: token), 'phone');
      final emails =
          _extractList(await CompanyContactService.getEmails(token: token), 'email');
      // Справочники валют и языков. Тянем здесь же, чтобы диалог открывался
      // сразу, без ожидания сети под пальцем.
      await _loadPreferences(token);

      if (!mounted) return;

      // Название / описание.
      final name = (data['name'] ?? '').toString();
      final about = (data['about'] ?? '').toString();

      // Фотография компании: готовая ссылка с сервера или пусто.
      final companyImage = (data['image'] ?? '').toString();

      // Направления работы: сервер отдаёт номер и название каждого.
      final directionIds = <int>[];
      final directionNames = <String>[];

      for (final raw in (data['work_directions'] as List? ?? const [])) {
        if (raw is! Map) continue;

        final id = int.tryParse('${raw['id']}');
        final name = '${raw['name'] ?? ''}'.trim();

        if (id == null || name.isEmpty) continue;

        directionIds.add(id);
        directionNames.add(name);
      }

      // График работы: `{start, end, days}` или пусто.
      final schedule = (data['work_schedule'] is Map)
          ? Map<String, dynamic>.from(data['work_schedule'] as Map)
          : <String, dynamic>{};

      final workStart = '${schedule['start'] ?? ''}'.trim();
      final workEnd = '${schedule['end'] ?? ''}'.trim();
      final workNoBreak = schedule['no_break'] == true;

      // Ссылки: сервер отдаёт тип, название типа и адрес одним списком, куда
      // входят и Telegram с MAX.
      final links = <CompanyLink>[];
      final linkTitles = <String, String>{};

      for (final raw in (data['links'] as List? ?? const [])) {
        if (raw is! Map) continue;

        final type = '${raw['type'] ?? ''}'.trim();
        final url = '${raw['url'] ?? ''}'.trim();
        final title = '${raw['title'] ?? ''}'.trim();

        if (type.isEmpty || url.isEmpty) continue;

        links.add(CompanyLink(type: type, url: url));

        if (title.isNotEmpty) linkTitles[type] = title;
      }

      final workDays = <int>[];

      for (final raw in (schedule['days'] as List? ?? const [])) {
        final day = int.tryParse('$raw');

        if (day != null && day >= 1 && day <= 7) workDays.add(day);
      }

      // Email: приоритет коллекции, иначе скаляр company_contacts.
      String email = (data['email'] ?? '').toString();
      if (emails.isNotEmpty) {
        _emailId = emails.first['id'] as int?;
        if ((emails.first['value'] as String).isNotEmpty) {
          email = emails.first['value'] as String;
        }
      }

      // Телефон 1: приоритет коллекции, иначе скаляр.
      String phone1 = (data['phone'] ?? '').toString();
      if (phones.isNotEmpty) {
        _phone1Id = phones.first['id'] as int?;
        if ((phones.first['value'] as String).isNotEmpty) {
          phone1 = phones.first['value'] as String;
        }
      }
      if (phone1.isNotEmpty && !phone1.startsWith('+')) phone1 = '+$phone1';

      // Телефон 2: второй элемент коллекции.
      String phone2 = '';
      if (phones.length > 1) {
        _phone2Id = phones[1]['id'] as int?;
        phone2 = phones[1]['value'] as String;
        if (phone2.isNotEmpty && !phone2.startsWith('+')) phone2 = '+$phone2';
      }

      // Telegram и MAX отдельно больше не читаем: они приходят в общем
      // списке ссылок, вместе с сайтом и соцсетями.

      // Адрес: id и названия прямо из ответа.
      final regionName = (address['main_region_name'] ?? '').toString();
      final cityName = (address['city_name'] ?? '').toString();
      final streetName = (address['street_name'] ?? '').toString();
      final buildingName = (address['building_name'] ?? '').toString();
      final regionId = _asId(address['main_region_id']);
      final cityId = _asId(address['city_id']);
      final streetId = _asId(address['street_id']);
      final buildingId = _asId(address['building_id']);

      setState(() {
        _nameController.text = name;
        _aboutController.text = about;
        _aboutLength = about.length;
        _companyImage = companyImage.isEmpty ? null : companyImage;
        _workDirectionIds = directionIds;
        _workDirectionNames = directionNames;
        _workDays = workDays;
        _workStart = workStart.isEmpty ? null : workStart;
        _workEnd = workEnd.isEmpty ? null : workEnd;
        _workNoBreak = workNoBreak;
        _links = links;
        _linkTitles = linkTitles;
        _emailController.text = email;
        _phone1Controller.text = phone1;
        _phone2Controller.text = phone2;

        if (regionName.isNotEmpty) {
          _selectedRegion = {regionName};
          _selectedRegionId = regionId;
        }
        if (cityName.isNotEmpty) {
          _selectedCity = {cityName};
          _selectedCityId = cityId;
          if (cityId != null) _lastCitiesSearchResults[cityName] = cityId;
        }

        // Города в адресе нет, а область есть: так выглядит адрес в Москве,
        // Петербурге и Севастополе, где сам регион и есть населённый пункт.
        // Ставим сразу, не дожидаясь ответа сервера: иначе «Сохранить» в
        // первые секунды ругалось бы на незаполненный город (24.09.2026).
        if (cityId == null && regionId != null && regionName.isNotEmpty) {
          _selectedPlaceRegionId = regionId;
          _selectedCity = {regionName};
        }

        if (streetName.isNotEmpty && streetId != null) {
          _selectedStreet = {streetName};
          _selectedStreetId = streetId;
          _streets = [
            {'name': streetName, 'id': streetId},
          ];
          _lastStreetsSearchResults[streetName] = streetId;
          if (buildingName.isNotEmpty && buildingId != null) {
            _selectedBuilding = {buildingName};
            _selectedBuildingId = buildingId;
            _buildings = [
              {'name': buildingName, 'id': buildingId},
            ];
          }
        }

        _isLoading = false;
      });

      // Успешная загрузка с бэка — отмечаем время для кеша экрана.
      ScreenCacheManager.companyContactDataLastLoadTime = DateTime.now();

      // Список городов области больше не нужен (24.09.2026): населённый пункт
      // ищется по всей стране, поле заполнено сохранённым городом.
      //
      // Город-регион определяем ДО кеша: иначе в кеш ушёл бы пустой город, и
      // форма подачи объявления подставила бы пустой населённый пункт.
      await _detectRegionCity();

      // Кэшируем адрес/телефон компании для подстановки при создании объявления.
      await _cacheCompanyDefaults();
    } catch (e) {
      const maxRetries = 2;
      const retryDelayMs = 2000;
      if (retryCount < maxRetries) {
        log.d('⚠️ Сбой загрузки компании (попытка ${retryCount + 1}), повтор...');
        await Future.delayed(const Duration(milliseconds: retryDelayMs));
        await _loadCompanyData(retryCount: retryCount + 1, silent: silent);
      } else {
        setState(() {
          _errorMessage = 'Ошибка загрузки: ${e.toString()}';
          _isLoading = false;
        });
        log.d('❌ Сбой загрузки данных компании: $e');
      }
    }
  }

  /// Чего ещё не хватает для публикации объявления, по мнению сервера.
  ///
  /// Возвращает подписи незаполненных полей. Пустой список значит, что плюс
  /// откроет создание объявления, а не плашку.
  Future<List<String>> _missingForPublish(String token) async {
    try {
      final resp = await ApiService.get('/me/adverts/can-create', token: token);

      if (resp['can_create'] == true) return const [];

      return ((resp['missing'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) => '${m['label'] ?? m['field'] ?? ''}'.trim())
          .where((label) => label.isNotEmpty)
          .toList();
    } catch (e) {
      // Проверка не ответила: молчим, это подсказка, а не препятствие.
      log.d('Проверка перед публикацией не ответила: $e');

      return const [];
    }
  }

  /// Сохранить/обновить одиночный контакт (телефон/почта/мессенджер) компании.
  /// Возвращает текст ошибки или null при успехе.
  Future<String?> _saveSingle({
    required String value,
    required int? existingId,
    required Future<Map<String, dynamic>> Function() create,
    required Future<Map<String, dynamic>> Function(int) update,
    required String label,
    void Function(int?)? onId,
  }) async {
    final v = value.trim();
    if (v.isEmpty) return null;
    try {
      final resp = existingId != null ? await update(existingId) : await create();
      if (resp['success'] == false) {
        return resp['message']?.toString() ?? '$label: ошибка сохранения';
      }
      // После создания подхватываем новый id (для последующих обновлений).
      if (existingId == null && onId != null) {
        final data = resp['data'];
        if (data is List && data.isNotEmpty && data.first is Map) {
          onId(_asId((data.first as Map)['id']));
        } else if (data is Map && data['data'] is List) {
          final inner = data['data'] as List;
          if (inner.isNotEmpty && inner.first is Map) {
            onId(_asId((inner.first as Map)['id']));
          }
        }
      }
      log.d('✅ $label компании сохранён');
      return null;
    } catch (e) {
      log.d('❌ Ошибка сохранения $label компании: $e');
      return '$label: не удалось сохранить';
    }
  }

  /// Кэширует адрес и телефон КОМПАНИИ в локальное хранилище под company-ключами.
  /// Эти значения подставляются при создании объявления (dynamic_filter),
  /// поскольку объявление выставляет компания. Ключи отдельные от пользовательских
  /// ('region'/'city'/'phone2'), чтобы не пересекаться с личными контактами.
  Future<void> _cacheCompanyDefaults() async {
    final regionName = _selectedRegion.isNotEmpty ? _selectedRegion.first : '';
    final cityName = _selectedCity.isNotEmpty ? _selectedCity.first : '';
    await UserService.saveLocal('companyRegion', regionName);
    await UserService.saveLocal('companyCity', cityName);
    await UserService.saveLocal('companyRegionId', _selectedRegionId?.toString() ?? '');
    await UserService.saveLocal('companyCityId', _selectedCityId?.toString() ?? '');
    await UserService.saveLocal('companyPhone2', _phone2Controller.text.trim());

    // Улица и номер дома компании (для подстановки в форму объявления).
    final streetName = _selectedStreet.isNotEmpty ? _selectedStreet.first : '';
    final buildingName = _selectedBuilding.isNotEmpty ? _selectedBuilding.first : '';
    await UserService.saveLocal('companyStreet', streetName);
    await UserService.saveLocal('companyStreetId', _selectedStreetId?.toString() ?? '');
    await UserService.saveLocal('companyBuilding', buildingName);
    await UserService.saveLocal('companyBuildingId', _selectedBuildingId?.toString() ?? '');

    // Остальные поля формы компании — для мгновенного восстановления экрана
    // из кеша (без скелетона) при повторном открытии.
    await UserService.saveLocal('companyName', _nameController.text.trim());
    await UserService.saveLocal('companyAbout', _aboutController.text);
    await UserService.saveLocal('companyEmail', _emailController.text.trim());
    await UserService.saveLocal('companyPhone1', _phone1Controller.text.trim());
    // Telegram и MAX в кеш экрана больше не кладём: они переехали в
    // «Ссылки» и приходят вместе с ними.
  }

  /// Кеш экрана компании считается устаревшим, если прошло больше 10 минут
  /// с последней загрузки с бэка (или её ещё не было).
  static const Duration _companyDataCacheDuration = Duration(minutes: 10);

  bool _shouldRefreshCompanyData() {
    final last = ScreenCacheManager.companyContactDataLastLoadTime;
    if (last == null) return true;
    return DateTime.now().difference(last).inMinutes >=
        _companyDataCacheDuration.inMinutes;
  }

  /// Мгновенно восстанавливает поля формы из локального кеша (без скелетона).
  /// Возвращает true, если в кеше были какие-то данные компании.
  bool _restoreCompanyFromCache() {
    final name = UserService.getLocal('companyName') as String? ?? '';
    final about = UserService.getLocal('companyAbout') as String? ?? '';
    final email = UserService.getLocal('companyEmail') as String? ?? '';
    final phone1 = UserService.getLocal('companyPhone1') as String? ?? '';
    final phone2 = UserService.getLocal('companyPhone2') as String? ?? '';

    final regionName = UserService.getLocal('companyRegion') as String? ?? '';
    final cityName = UserService.getLocal('companyCity') as String? ?? '';
    final regionIdStr = UserService.getLocal('companyRegionId') as String? ?? '';
    final cityIdStr = UserService.getLocal('companyCityId') as String? ?? '';
    final streetName = UserService.getLocal('companyStreet') as String? ?? '';
    final streetIdStr = UserService.getLocal('companyStreetId') as String? ?? '';
    final buildingName = UserService.getLocal('companyBuilding') as String? ?? '';
    final buildingIdStr = UserService.getLocal('companyBuildingId') as String? ?? '';

    // Если кеш пуст (первый вход) — сообщаем, что восстанавливать нечего.
    final hasAnything = [
      name, about, email, phone1, phone2, regionName, cityName,
    ].any((s) => s.isNotEmpty);
    if (!hasAnything) return false;

    setState(() {
      _nameController.text = name;
      _aboutController.text = about;
      _aboutLength = about.length;
      _emailController.text = email;
      _phone1Controller.text = phone1;
      _phone2Controller.text = phone2;

      if (regionName.isNotEmpty) {
        _selectedRegion = {regionName};
        _selectedRegionId =
            regionIdStr.isNotEmpty ? int.tryParse(regionIdStr) : null;
      }
      if (cityName.isNotEmpty) {
        _selectedCity = {cityName};
        _selectedCityId = cityIdStr.isNotEmpty ? int.tryParse(cityIdStr) : null;
      }

      // Города нет, а область есть: Москва и подобные.
      if (_selectedCityId == null &&
          _selectedRegionId != null &&
          regionName.isNotEmpty) {
        _selectedPlaceRegionId = _selectedRegionId;
        _selectedCity = {regionName};
      }

      if (streetName.isNotEmpty) {
        final sid = streetIdStr.isNotEmpty ? int.tryParse(streetIdStr) : null;
        _selectedStreet = {streetName};
        _selectedStreetId = sid;
        if (sid != null) {
          _streets = [
            {'name': streetName, 'id': sid},
          ];
        }
        if (buildingName.isNotEmpty) {
          final bid =
              buildingIdStr.isNotEmpty ? int.tryParse(buildingIdStr) : null;
          _selectedBuilding = {buildingName};
          _selectedBuildingId = bid;
          if (bid != null) {
            _buildings = [
              {'name': buildingName, 'id': bid},
            ];
          }
        }
      }

      _isLoading = false;
    });

    _detectRegionCity();

    return true;
  }

  /// Москва, Санкт-Петербург, Севастополь: в справочнике это регионы, а
  /// городами внутри них лежат внутригородские округа (24.09.2026). У такого
  /// адреса в поле показываем сам регион, а улицу ищем по всему региону.
  /// Спрашиваем у сервера: по названию этого не понять.
  Future<void> _detectRegionCity() async {
    final regionId = _selectedRegionId;
    final regionName = _selectedRegion.isEmpty ? '' : _selectedRegion.first;

    if (regionId == null || regionName.isEmpty) return;

    final isRegionCity = await PlacesService.isRegionCity(regionId, regionName);

    if (!mounted) return;

    // null значит «сервер не ответил»: ничего не трогаем.
    if (isRegionCity == null) return;

    if (!isRegionCity) {
      // Обычная область: признак снимаем, если он остался от прошлого адреса.
      if (_selectedPlaceRegionId != null) {
        setState(() => _selectedPlaceRegionId = null);
      }

      return;
    }

    setState(() {
      _selectedPlaceRegionId = regionId;
      // В поле стоит «Москва», а не округ, которого человек не выбирал.
      _selectedCity = {regionName};
    });
  }

  Future<void> _saveCompanyData() async {
    // Сначала обязательные поля (16.09.2026).
    //
    // Ровно этот набор проверяет сервер, когда решает, можно ли публиковать
    // объявление. Раньше пустое поле просто молчало, и человек жал «Сохранить»,
    // не понимая, чего от него хотят. Теперь пустые поля обводятся красным, а
    // экран прокручивается к самому верхнему из них.
    final missing = await findMissingRequired([
      RequiredField(
        name: 'about',
        label: 'Описание компании',
        filled: _aboutController.text.trim().isNotEmpty,
      ),
      RequiredField(
        name: 'name',
        label: 'Название компании',
        filled: _nameController.text.trim().isNotEmpty,
      ),
      RequiredField(
        name: 'city',
        label: 'Ваш город или посёлок',
        filled: _selectedCityId != null || _selectedPlaceRegionId != null,
      ),
      RequiredField(
        name: 'email',
        label: 'Электронная почта',
        filled: _emailController.text.trim().isNotEmpty,
      ),
      RequiredField(
        name: 'phone1',
        label: 'Номер телефона 1',
        filled: _phone1Controller.text.trim().isNotEmpty,
      ),
    ]);

    if (!mounted) return;

    if (missing.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(requiredMessage(missing)),
          backgroundColor: Colors.red,
        ),
      );

      return;
    }

    if (_hasLink(_aboutController.text)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('В поле «Описание компании» нельзя добавлять ссылки'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }
    if (_aboutController.text.length > _aboutMaxLength) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('«Описание компании»: не более 250 символов'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final token = TokenService.currentToken;
      if (token == null) {
        setState(() {
          _errorMessage = 'Токен не найден';
          _isLoading = false;
        });
        return;
      }

      final name = _nameController.text.trim();
      final about = _aboutController.text;
      final email = _emailController.text.trim();
      final phone1 = _phone1Controller.text.trim();
      final phone2 = _phone2Controller.text.trim();

      final errors = <String>[];

      // Название компании (скаляр).
      // Ошибку не проглатываем: если бэк отклонил значение, человек должен
      // увидеть причину, иначе поле «просто не сохраняется» без объяснений.
      try {
        final resp =
            await CompanyContactService.changeName(name: name, token: token);
        if (resp['success'] == false) {
          errors.add(resp['message']?.toString() ?? 'Название компании: ошибка');
        }
      } catch (e) {
        log.d('❌ Ошибка сохранения названия компании: $e');
        errors.add('Название компании: не удалось сохранить');
      }

      // Описание компании (скаляр). Шлём всегда, в т.ч. пустое (очистка).
      try {
        final resp =
            await CompanyContactService.changeAbout(about: about, token: token);
        if (resp['success'] == false) {
          errors.add(resp['message']?.toString() ?? 'Описание: ошибка');
        }
      } catch (e) {
        log.d('❌ Ошибка сохранения описания компании: $e');
        errors.add('Описание: не удалось сохранить');
      }

      // Email: скаляр company_contacts + коллекция (для витрины компании).
      if (email.isNotEmpty) {
        try {
          await CompanyContactService.changeEmail(email: email, token: token);
        } catch (e) {
          log.d('❌ Ошибка сохранения email компании (скаляр): $e');
        }
        final err = await _saveSingle(
          value: email,
          existingId: _emailId,
          create: () => CompanyContactService.addEmail(email: email, token: token),
          update: (id) =>
              CompanyContactService.updateEmail(id: id, email: email, token: token),
          label: 'Email',
          onId: (id) => _emailId = id,
        );
        if (err != null) errors.add(err);
      }

      // Телефон 1: скаляр + коллекция (первый элемент).
      //
      // Порядок в коллекции — по возрастанию id, то есть первым приходит
      // добавленный первым. Поля формы раскладываются позиционно, поэтому
      // «Телефон 1» и «Телефон 2» остаются на своих местах после перезагрузки.
      if (phone1.isNotEmpty) {
        try {
          await CompanyContactService.changePhone(phone: phone1, token: token);
        } catch (e) {
          log.d('❌ Ошибка сохранения телефона компании (скаляр): $e');
        }
        final err = await _saveSingle(
          value: phone1,
          existingId: _phone1Id,
          create: () => CompanyContactService.addPhone(phone: phone1, token: token),
          update: (id) =>
              CompanyContactService.updatePhone(id: id, phone: phone1, token: token),
          label: 'Телефон 1',
          onId: (id) => _phone1Id = id,
        );
        if (err != null) errors.add(err);
      }

      // Телефон 2: коллекция (второй элемент).
      if (phone2.isNotEmpty) {
        final err = await _saveSingle(
          value: phone2,
          existingId: _phone2Id,
          create: () => CompanyContactService.addPhone(phone: phone2, token: token),
          update: (id) =>
              CompanyContactService.updatePhone(id: id, phone: phone2, token: token),
          label: 'Телефон 2',
          onId: (id) => _phone2Id = id,
        );
        if (err != null) errors.add(err);
      }

      // Адрес: шлём выбранный город, бэк выведет подрегион и область.
      //
      // Неудачу здесь больше не проглатываем (17.09.2026). Раньше ошибка
      // уходила только в лог, экран писал «Сохранено», а область с городом не
      // сохранялись. Публикация объявления продолжала требовать их заполнить,
      // и человек ходил по кругу: заполнил, сохранил, снова «Заполните данные
      // компании».
      if (_selectedCityId != null || _selectedPlaceRegionId != null) {
        try {
          final resp = await CompanyContactService.changeAddress(
            cityId: _selectedCityId,
            regionId: _selectedPlaceRegionId,
            streetId: _selectedStreetId,
            buildingId: _selectedBuildingId,
            token: token,
          );
          if (resp['success'] == false) {
            errors.add(
              'Адрес: ${resp['message']?.toString() ?? 'не удалось сохранить'}',
            );
          }
        } catch (e) {
          log.d('❌ Ошибка сохранения адреса компании: $e');
          errors.add('Адрес: не удалось сохранить, попробуйте ещё раз');
        }
      }

      // Telegram и MAX здесь больше не сохраняются: они переехали на экран
      // «Ссылки» и уходят на сервер оттуда, вместе с сайтом и соцсетями.
      // Оставить сохранение и тут значило бы, что кнопка «Сохранить» на этом
      // экране затирает ссылки, заведённые на соседнем.

      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = null;
      });

      // Обновляем кэш адреса/телефона компании для создания объявления.
      await _cacheCompanyDefaults();

      // Данные компании изменились — сбрасываем кэш карточки продавца, чтобы
      // на экране профиля продавца при следующем открытии подтянулись новые
      // название/описание/адрес/контакты (а не старые из кэша).
      final ownId = await _resolveUserId(token);
      if (ownId != null) {
        AppCacheService().invalidate(CacheKeys.sellerInfoKey(ownId.toString()));
      }

      if (errors.isEmpty) {
        // Спрашиваем сервер, хватает ли данных для публикации (17.09.2026).
        //
        // Экран знает свои поля, но решает не он: проверка перед созданием
        // объявления смотрит и на карточку компании, и на списки контактов.
        // Пока мы её не спрашивали, человек видел «Сохранено», жал плюс и
        // получал ту же плашку «Заполните данные компании», не понимая, чего
        // от него хотят.
        final stillMissing = await _missingForPublish(token);

        if (!mounted) return;

        if (stillMissing.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('✅ Контактные данные компании сохранены'),
              duration: Duration(seconds: 2),
            ),
          );
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Сохранено, но для публикации объявления не хватает: '
                '${stillMissing.join(', ')}',
              ),
              backgroundColor: Colors.orange,
              duration: const Duration(seconds: 5),
            ),
          );
        }
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Сохранено, но: ${errors.join('; ')}'),
            backgroundColor: Colors.orange,
            duration: const Duration(seconds: 4),
          ),
        );
      }
    } catch (e) {
      setState(() {
        _errorMessage = 'Ошибка сохранения: ${e.toString()}';
        _isLoading = false;
      });
      log.d('❌ Ошибка в _saveCompanyData: $e');
    }
  }

  // ─────────────────────────────────────────────
  // Адресные дропдауны (регион → город → улица → дом)
  // ─────────────────────────────────────────────

  Future<void> _loadCitiesForSelectedRegion() async {
    if (_selectedRegionId == null) return;
    String? searchQuery;
    if (_selectedRegion.isNotEmpty) {
      final regionName = _selectedRegion.first.trim();
      if (regionName.length >= 3) {
        searchQuery =
            regionName.length > 50 ? regionName.substring(0, 50) : regionName;
      }
    }
    if (searchQuery == null) return;
    try {
      final token = TokenService.currentToken;
      final response = await AddressService.searchAddresses(
        query: searchQuery,
        token: token,
        types: ['city'],
        filters: {'main_region_id': _selectedRegionId},
      );
      final uniqueCities = <String, int>{};
      for (final result in response.data) {
        if (result.main_region?.id == _selectedRegionId && result.city != null) {
          uniqueCities[result.city!.name] = result.city!.id;
          _lastCitiesSearchResults[result.city!.name] = result.city!.id;
        }
      }
      if (mounted) {
        setState(() {
          _cities = uniqueCities.entries
              .map((e) => {'name': e.key, 'id': e.value})
              .toList();
          _cities.sort(
              (a, b) => (a['name'] as String).compareTo(b['name'] as String));
        });
      }
    } catch (e) {
      log.d('❌ Ошибка предзагрузки городов: $e');
    }
  }

  /// Поиск улиц по городу. С 24.09.2026 не вызывается: улицу выбирает общий
  /// диалог поиска, он умеет и города-регионы.
  // ignore: unused_element
  Future<List<String>> _searchStreetsAPI(String query) async {
    if (_selectedCityId == null) return [];
    if (query.trim().length < 3) return [];
    try {
      final token = TokenService.currentToken;
      final response = await AddressService.searchAddresses(
        query: query.trim(),
        token: token,
        types: ['street'],
        filters: {'city_id': _selectedCityId},
      );
      final streets = <String>[];
      for (final result in response.data) {
        if (result.city?.id == _selectedCityId && result.street != null) {
          streets.add(result.street!.name);
          _lastStreetsSearchResults[result.street!.name] = result.street!.id;
        }
      }
      return streets;
    } catch (e) {
      log.d('❌ Ошибка поиска улиц: $e');
      return [];
    }
  }

  Future<void> _loadStreetsForSelectedCity() async {
    if (_selectedCityId == null) return;
    String? searchQuery;
    if (_selectedCity.isNotEmpty) {
      final cleaned = _selectedCity.first.trim();
      if (cleaned.length >= 3) {
        searchQuery = cleaned.length > 50 ? cleaned.substring(0, 50) : cleaned;
      }
    }
    if (searchQuery == null) return;
    try {
      final token = TokenService.currentToken;
      final response = await AddressService.searchAddresses(
        query: searchQuery,
        token: token,
        types: ['street'],
        filters: {'city_id': _selectedCityId},
      );
      final uniqueStreets = <String, int>{};
      for (final result in response.data) {
        if (result.city?.id == _selectedCityId && result.street != null) {
          uniqueStreets[result.street!.name] = result.street!.id;
          _lastStreetsSearchResults[result.street!.name] = result.street!.id;
        }
      }
      if (mounted) {
        setState(() {
          _streets = uniqueStreets.entries
              .map((e) => {'name': e.key, 'id': e.value})
              .toList();
        });
      }
    } catch (e) {
      log.d('❌ Ошибка загрузки улиц: $e');
    }
  }

  Future<void> _loadBuildingsForSelectedStreet() async {
    if (_selectedStreetId == null) return;
    String? searchQuery;
    if (_selectedStreet.isNotEmpty) {
      final cleaned = _selectedStreet.first.trim();
      if (cleaned.length >= 3) {
        searchQuery = cleaned.length > 50 ? cleaned.substring(0, 50) : cleaned;
      }
    }
    if (searchQuery == null) return;
    try {
      final token = TokenService.currentToken;
      final response = await AddressService.searchAddresses(
        query: searchQuery,
        token: token,
        types: ['building'],
        filters: {'street_id': _selectedStreetId},
      );
      final uniqueBuildings = <String, int>{};
      for (final result in response.data) {
        if (result.street?.id == _selectedStreetId && result.building != null) {
          uniqueBuildings[result.building!.name] = result.building!.id;
        }
      }
      if (mounted) {
        setState(() {
          _buildings = uniqueBuildings.entries
              .map((e) => {'name': e.key, 'id': e.value})
              .toList();
        });
      }
    } catch (e) {
      log.d('❌ Ошибка загрузки домов: $e');
    }
  }

  // ─────────────────────────────────────────────
  // UI helpers
  // ─────────────────────────────────────────────

  /// 🧨 Skeleton loader для экрана контактных данных компании.
  /// Показывает структуру формы во время загрузки (как на contact_data).
  Widget _buildSkeletonFields() {
    return Shimmer.fromColors(
      baseColor: const Color(0xFF2F4456),
      highlightColor: const Color(0xFF3F5567),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Описание компании
          _skeletonLabel(),
          _skeletonField(),
          const SizedBox(height: 8),

          // Название компании
          _skeletonLabel(),
          _skeletonField(),
          const SizedBox(height: 8),

          // Область
          _skeletonLabel(),
          _skeletonField(),
          const SizedBox(height: 8),

          // Город
          _skeletonLabel(),
          _skeletonField(),
          const SizedBox(height: 8),

          // Улица
          _skeletonLabel(),
          _skeletonField(),
          const SizedBox(height: 8),

          // Номер дома
          _skeletonLabel(),
          _skeletonField(),
          const SizedBox(height: 8),

          // Email
          _skeletonLabel(),
          _skeletonField(),
          const SizedBox(height: 8),

          // Телефон 1
          _skeletonLabel(),
          _skeletonField(),
          const SizedBox(height: 8),

          // Телефон 2
          _skeletonLabel(),
          _skeletonField(),
          const SizedBox(height: 8),

          // Ссылки
          _skeletonLabel(),
          _skeletonField(),
          const SizedBox(height: 24),

          // Кнопка сохранения
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 25),
            child: Container(
              height: 47,
              decoration: BoxDecoration(
                color: const Color(0xFF2F4456),
                borderRadius: BorderRadius.circular(6),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Skeleton для лейбла (подпись поля).
  Widget _skeletonLabel() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(25, 14, 25, 6),
      child: Container(
        height: 14,
        width: 120,
        decoration: BoxDecoration(
          color: const Color(0xFF2F4456),
          borderRadius: BorderRadius.circular(4),
        ),
      ),
    );
  }

  /// Skeleton для поля ввода.
  Widget _skeletonField() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 25),
      child: Container(
        height: 48,
        decoration: BoxDecoration(
          color: const Color(0xFF2F4456),
          borderRadius: BorderRadius.circular(6),
        ),
      ),
    );
  }

  /// Подпись поля. `required: true` ставит красную звёздочку: видно заранее,
  /// без чего объявление не опубликуется (16.09.2026).
  Widget _label(String text, {String? note, bool required = false}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(25, 14, 25, 6),
      child: Text.rich(
        TextSpan(
          text: text,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.w400,
          ),
          children: [
            if (required)
              const TextSpan(
                text: ' *',
                style: TextStyle(color: Color(0xFFE5484D), fontSize: 16),
              ),
            if (note != null)
              TextSpan(
                text: '  $note',
                style: const TextStyle(
                  color: Colors.white54,
                  fontSize: 13,
                  fontWeight: FontWeight.w400,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _field(
    TextEditingController controller,
    String hint, {
    List<TextInputFormatter>? inputFormatters,
    FocusNode? focusNode,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 25),
      child: Container(
        height: 48,
        decoration: BoxDecoration(
          color: fieldColor,
          borderRadius: BorderRadius.circular(6),
        ),
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: TextField(
          controller: controller,
          focusNode: focusNode,
          inputFormatters: inputFormatters,
          style: const TextStyle(color: Colors.white, fontSize: 14),
          decoration: InputDecoration(
            border: InputBorder.none,
            hintText: hint.isEmpty ? null : hint,
            hintStyle: const TextStyle(color: hintColor),
          ),
        ),
      ),
    );
  }

  /// Поле «Описание компании» с ограничением 250 символов и счётчиком.
  Widget _aboutField() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 25),
      child: Container(
        decoration: BoxDecoration(
          color: fieldColor,
          borderRadius: BorderRadius.circular(6),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            TextField(
              controller: _aboutController,
              maxLines: 3,
              minLines: 1,
              inputFormatters: [
                _NoLinksInputFormatter(),
                LengthLimitingTextInputFormatter(_aboutMaxLength),
              ],
              style: const TextStyle(color: Colors.white, fontSize: 14),
              decoration: const InputDecoration(
                border: InputBorder.none,
                hintText: 'Опишите вашу компанию',
                hintStyle: TextStyle(color: hintColor),
              ),
            ),
            Text(
              '$_aboutLength/$_aboutMaxLength',
              style: TextStyle(
                color: _aboutLength >= _aboutMaxLength
                    ? Colors.orangeAccent
                    : Colors.white38,
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────
  // Поля макета 11.09.2026.
  //
  // Ни одно из них пока ничего не сохраняет. Нажатие говорит об этом прямо:
  // открыть форму, логику которой ещё не назвали, значит показать человеку
  // выбор, который никуда не денется.
  // ─────────────────────────────────────────────────────────────

  /// Открыть «Выбор категории» и сохранить то, что человек отметил.
  ///
  /// Сохраняем сразу, а не по общей кнопке «Сохранить», как и фотографию:
  /// направления лежат в своей ручке, и отложенная отправка означала бы, что
  /// на экране видно одно, а на сервере другое.
  Future<void> _openWorkDirections() async {
    final choice = await Navigator.push<WorkDirectionChoice>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            CompanyWorkDirectionScreen(chosen: _workDirectionIds),
      ),
    );

    if (choice == null || !mounted) return;

    setState(() {
      _workDirectionIds = choice.ids;
      _workDirectionNames = choice.names;
    });

    try {
      await CompanyContactService.changeWorkDirections(
        categoryIds: choice.ids,
        token: TokenService.currentToken,
      );

      await _invalidateSellerCache();
    } catch (e) {
      log.d('❌ Не удалось сохранить направления работы: $e');

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Не удалось сохранить направления: $e')),
      );
    }
  }

  /// Открыть «График работы» и сохранить выбранное время.
  ///
  /// Сохраняем сразу по возвращении, как направления и фотографию: график
  /// лежит в своей ручке, и откладывать отправку до общей кнопки значит
  /// показывать на экране то, чего на сервере нет.
  Future<void> _openWorkSchedule() async {
    final choice = await Navigator.push<WorkScheduleChoice>(
      context,
      MaterialPageRoute(
        builder: (_) => CompanyWorkScheduleScreen(
          days: _workDays,
          start: _workStart,
          end: _workEnd,
          noBreak: _workNoBreak,
        ),
      ),
    );

    if (choice == null || !mounted) return;

    setState(() {
      _workDays = choice.days;
      _workStart = choice.start;
      _workEnd = choice.end;
      _workNoBreak = choice.noBreak;
    });

    try {
      await CompanyContactService.changeWorkSchedule(
        days: choice.days,
        start: choice.start,
        end: choice.end,
        noBreak: choice.noBreak,
        token: TokenService.currentToken,
      );

      await _invalidateSellerCache();
    } catch (e) {
      log.d('❌ Не удалось сохранить график работы: $e');

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Не удалось сохранить график: $e')),
      );
    }
  }

  /// Справочники валют и языков. Молча пропускаем ошибку: без них экран
  /// работает, просто три строки не откроются, и ругаться на это при каждом
  /// заходе незачем.
  Future<void> _loadPreferences(String? token) async {
    try {
      final response =
          await CompanyContactService.getPreferences(token: token);

      final data = (response['data'] is Map)
          ? Map<String, dynamic>.from(response['data'] as Map)
          : <String, dynamic>{};

      List<CompanyChoiceOption> read(String key, {bool withNote = false}) {
        final out = <CompanyChoiceOption>[];

        for (final raw in (data[key] as List? ?? const [])) {
          if (raw is! Map) continue;

          final code = '${raw['code'] ?? ''}'.trim();
          final title = '${raw['title'] ?? ''}'.trim();

          if (code.isEmpty || title.isEmpty) continue;

          out.add(CompanyChoiceOption(
            code: code,
            title: title,
            // Код валюты приписываем серым, как на макете: «Российский рубль
            // (RUB)». У языков кода в макете нет.
            note: withNote ? '($code)' : null,
          ));
        }

        return out;
      }

      final chosen = (data['chosen'] is Map)
          ? Map<String, dynamic>.from(data['chosen'] as Map)
          : <String, dynamic>{};

      String? code(dynamic value) {
        final text = '${value ?? ''}'.trim();

        return text.isEmpty ? null : text;
      }

      if (!mounted) return;

      setState(() {
        _currencyOptions = read('currencies', withNote: true);
        _localeOptions = read('locales');
        _currency = code(chosen['currency']);
        _clientLocale = code(chosen['client_locale']);
        _staffLocale = code(chosen['staff_locale']);
      });
    } catch (e) {
      log.d('❌ Не удалось загрузить справочники компании: $e');
    }
  }

  Future<void> _pickCurrency() => _pickPreference(
        title: 'Укажите валюту расчёта',
        options: _currencyOptions,
        selected: _currency,
        apply: (code) => _currency = code,
        send: (code) => CompanyContactService.changePreferences(
          currency: code,
          token: TokenService.currentToken,
        ),
      );

  Future<void> _pickClientLocale() => _pickPreference(
        title: 'Язык уведомлений',
        subtitle: '(клиентов)',
        options: _localeOptions,
        selected: _clientLocale,
        apply: (code) => _clientLocale = code,
        send: (code) => CompanyContactService.changePreferences(
          clientLocale: code,
          token: TokenService.currentToken,
        ),
      );

  Future<void> _pickStaffLocale() => _pickPreference(
        title: 'Язык уведомлений',
        subtitle: '(сотрудников)',
        options: _localeOptions,
        selected: _staffLocale,
        apply: (code) => _staffLocale = code,
        send: (code) => CompanyContactService.changePreferences(
          staffLocale: code,
          token: TokenService.currentToken,
        ),
      );

  /// Общая часть трёх диалогов: показать, применить, отправить.
  ///
  /// Отправляем сразу, как фотографию, направления и график: поля лежат в
  /// своей ручке, и откладывать до общей кнопки значит показывать на экране
  /// то, чего на сервере нет.
  Future<void> _pickPreference({
    required String title,
    String? subtitle,
    required List<CompanyChoiceOption> options,
    required String? selected,
    required void Function(String code) apply,
    required Future<void> Function(String code) send,
  }) async {
    if (options.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Справочник ещё не загрузился')),
      );

      return;
    }

    final code = await showCompanyChoiceDialog(
      context,
      title: title,
      subtitle: subtitle,
      options: options,
      selected: selected,
    );

    if (code == null || !mounted) return;

    setState(() => apply(code));

    try {
      await send(code);
      await _invalidateSellerCache();
    } catch (e) {
      log.d('❌ Не удалось сохранить настройку компании: $e');

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Не удалось сохранить: $e')),
      );
    }
  }

  /// Сбросить кеш карточки продавца.
  ///
  /// Карточка держит данные компании полчаса, поэтому после правки её надо
  /// толкнуть, иначе человек меняет ссылку и видит на своей карточке старую,
  /// думая, что ничего не сохранилось.
  ///
  /// Нужно КАЖДОМУ полю, которое сохраняется сразу, а не по общей кнопке:
  /// фотографии, направлениям, графику, языкам и ссылкам. У общей кнопки
  /// «Сохранить» такой сброс уже есть.
  Future<void> _invalidateSellerCache() async {
    final token = TokenService.currentToken;

    if (token == null) return;

    final ownId = await _resolveUserId(token);

    if (ownId == null) return;

    AppCacheService().invalidate(CacheKeys.sellerInfoKey(ownId.toString()));
  }

  /// Фотография компании.
  ///
  /// Пока снимка нет — плитка «Добавить изображение» с пояснением прямо на
  /// ней: человек должен понимать, что снимок увидят его клиенты, ДО того,
  /// как выберет его.
  ///
  /// Снимок есть — он и стоит на этом месте, а сменить его даёт фотоаппарат в
  /// правом нижнем углу. Тот же приём и тот же значок, что в карточках
  /// товаров, доставки и сотрудников.
  Widget _imagesBlock() {
    final image = _companyImage;

    return Padding(
      padding: const EdgeInsets.fromLTRB(25, 10, 25, 0),
      child: GestureDetector(
        onTap: _isUploadingImage ? null : _showImageSourceSheet,
        child: Stack(
          children: [
            Container(
              height: 150,
              width: double.infinity,
              decoration: BoxDecoration(
                color: fieldColor,
                borderRadius: BorderRadius.circular(6),
              ),
              clipBehavior: Clip.antiAlias,
              child: image == null
                  ? _imagePlaceholder()
                  : buildProfileImage(
                      image,
                      width: double.infinity,
                      height: 150,
                      fit: BoxFit.cover,
                    ),
            ),

            // Пока снимок уходит на сервер, закрываем плитку: повторное
            // нажатие в этот момент загрузило бы второй файл поверх первого.
            if (_isUploadingImage)
              Positioned.fill(
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Center(
                    child: CircularProgressIndicator(color: accentColor),
                  ),
                ),
              ),

            // Фотоаппарат показываем только когда снимок есть: на пустой
            // плитке уже написано, что делать.
            if (image != null && !_isUploadingImage)
              Positioned(
                right: 8,
                bottom: 8,
                child: GestureDetector(
                  onTap: _showImageSourceSheet,
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Icon(Icons.photo_camera_outlined,
                        color: Colors.white, size: 18),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _imagePlaceholder() {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: const [
        Icon(Icons.add_circle_outline, color: Colors.white54, size: 30),
        SizedBox(height: 10),
        Text(
          'Добавить изображение',
          style: TextStyle(color: Colors.white54, fontSize: 15),
        ),
        SizedBox(height: 6),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 24),
          child: Text(
            'Эти изображения будут видны и будут доступны вашим клиентам',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white38,
              fontSize: 13,
              height: 1.3,
            ),
          ),
        ),
      ],
    );
  }

  /// Откуда взять снимок: камера или галерея.
  ///
  /// Ровно то же окно, что при смене фотографии профиля, вплоть до значков:
  /// два разных окна под одно и то же действие человек воспримет как разные
  /// вещи.
  void _showImageSourceSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF232E3C),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
      builder: (BuildContext sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Spacer(),
                  Padding(
                    padding: const EdgeInsets.only(right: 13),
                    child: IconButton(
                      icon: const Icon(Icons.close, color: Colors.white),
                      onPressed: () => Navigator.of(sheetContext).pop(),
                    ),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(left: 30),
                child: Column(
                  children: [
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
                        Navigator.of(sheetContext).pop();
                        _pickCompanyImage(ImageSource.camera);
                      },
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: SvgPicture.asset(
                        'assets/showImageSourceActionSheet/image-01.svg',
                      ),
                      title: const Text(
                        'Загрузить фотографию',
                        style: TextStyle(color: Colors.white),
                      ),
                      onTap: () {
                        Navigator.of(sheetContext).pop();
                        _pickCompanyImage(ImageSource.gallery);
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

  /// Выбрать снимок и сразу отправить его на сервер.
  ///
  /// Сразу, а не по кнопке «Сохранить», как и аватарка: файл заливается
  /// отдельной ручкой, и отложенная загрузка означала бы, что человек видит
  /// на экране снимок, которого на сервере ещё нет.
  Future<void> _pickCompanyImage(ImageSource source) async {
    /*
     * СНИМОК СЖИМАЕМ ПРИ ВЫБОРЕ (21.12.2026).
     *
     * Было: брали файл как есть. Камера телефона отдаёт снимок на двенадцать
     * мегапикселей и на пять-шесть мегабайт, а сервер принимает два. Человек
     * фотографировал вывеску и получал отказ «поле image должно быть не
     * больше 2048 килобайт», хотя ничего необычного не делал. Поймал
     * Александр 21.12.2026.
     *
     * Полторы тысячи точек по длинной стороне это с запасом для вывески
     * компании: крупнее она нигде не показывается.
     */
    final picked = await ImagePicker().pickImage(
      source: source,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 85,
    );

    if (picked == null || !mounted) return;

    setState(() => _isUploadingImage = true);

    try {
      final token = TokenService.currentToken;

      final url = await CompanyContactService.uploadImage(
        filePath: picked.path,
        token: token,
      );

      if (!mounted) return;

      setState(() {
        _companyImage = url.isEmpty ? _companyImage : url;
        _isUploadingImage = false;
      });

      // Карточка «Ваш магазин» в кабинете берёт снимок отсюда же: без этого
      // она показывала бы прежний до следующего захода.
      if (url.isNotEmpty) {
        await UserService.saveLocal('companyImage', url);
      }

      await _invalidateSellerCache();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Фотография компании обновлена')),
        );
      }
    } catch (e) {
      log.d('❌ Не удалось загрузить фото компании: $e');

      if (!mounted) return;

      setState(() => _isUploadingImage = false);

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Не удалось загрузить фото: $e')),
      );
    }
  }

  /// Строка выбора: значение и шеврон. Пусто — показываем подсказку.
  Widget _pickerRow(String? value, String hint, VoidCallback onTap) {
    final filled = value != null && value.isNotEmpty;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 25),
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          height: 48,
          decoration: BoxDecoration(
            color: fieldColor,
            borderRadius: BorderRadius.circular(6),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  filled ? value : hint,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: filled ? Colors.white : hintColor,
                    fontSize: 14,
                  ),
                ),
              ),
              const Icon(Icons.chevron_right, color: Colors.white54, size: 22),
            ],
          ),
        ),
      ),
    );
  }

  /// Ссылки: список заведённого и «Добавить ещё» под ним.
  ///
  /// Пока ни одной ссылки нет, показываем строку «Выбрать»: пустой список с
  /// подписью «Добавить ещё» выглядит так, будто что-то потерялось.
  Widget _linksBlock() {
    if (_links.isEmpty) {
      return _pickerRow(null, 'Выбрать', _openLinks);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final link in _links)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: GestureDetector(
              onTap: _openLinks,
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 25),
                child: Container(
                  height: 48,
                  decoration: BoxDecoration(
                    color: fieldColor,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      // Название типа слева: без него в списке из семи
                      // адресов не разобрать, где сайт, а где TikTok.
                      SizedBox(
                        width: 82,
                        child: Text(
                          _linkTitles[link.type] ?? link.type,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white54,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          link.url,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(25, 0, 25, 0),
          child: GestureDetector(
            onTap: _openLinks,
            child: const Text(
              'Добавить ещё',
              style: TextStyle(color: accentColor, fontSize: 15),
            ),
          ),
        ),
      ],
    );
  }

  /// Открыть экран «Ссылки».
  ///
  /// Сохраняет он сам: сервер проверяет каждую ссылку, и об ошибке человек
  /// должен узнать, пока поля перед глазами. Сюда возвращается уже принятый
  /// сервером список.
  Future<void> _openLinks() async {
    final links = await Navigator.push<List<CompanyLink>>(
      context,
      MaterialPageRoute(builder: (_) => const CompanyLinksScreen()),
    );

    if (links == null || !mounted) return;

    setState(() => _links = links);

    await _invalidateSellerCache();
  }

  /// Черта между смысловыми частями экрана, как на макете.
  Widget _divider() {
    return const Padding(
      padding: EdgeInsets.only(top: 22),
      child: Divider(color: Colors.white12, height: 1),
    );
  }

  /// Выбор области. В форме не используется с 24.09.2026, оставлено на случай
  /// отката: область выводится по населённому пункту.
  // ignore: unused_element
  Widget _buildRegionDropdown() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 25),
      child: GestureDetector(
        onTap: () {
          if (_regions.isEmpty) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Области загружаются...')),
            );
            return;
          }
          showDialog(
            context: context,
            builder: (BuildContext context) {
              return SelectionDialog(
                title: 'Выберите область',
                options: _regions.map((r) => r['name'] as String).toList(),
                selectedOptions: _selectedRegion,
                allowMultipleSelection: false,
                onSelectionChanged: (Set<String> selected) {
                  if (selected.isNotEmpty) {
                    final selectedRegionName = selected.first;
                    final regionIndex = _regions
                        .indexWhere((r) => r['name'] == selectedRegionName);
                    int? regionId;
                    if (regionIndex >= 0) {
                      regionId = _regions[regionIndex]['id'] as int?;
                    }
                    setState(() {
                      _selectedRegion = selected;
                      _selectedRegionId = regionId;
                      _selectedCity.clear();
                      _selectedCityId = null;
                      _cities.clear();
                      _selectedStreet.clear();
                      _selectedStreetId = null;
                      _streets.clear();
                      _selectedBuilding.clear();
                      _selectedBuildingId = null;
                      _buildings.clear();
                    });
                    if (regionId != null) _loadCitiesForSelectedRegion();
                  }
                },
              );
            },
          );
        },
        child: Container(
          height: 48,
          decoration: BoxDecoration(
            color: fieldColor,
            borderRadius: BorderRadius.circular(6),
          ),
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  _selectedRegion.isEmpty
                      ? 'Выберите область'
                      : _selectedRegion.first,
                  style: TextStyle(
                    color:
                        _selectedRegion.isEmpty ? Colors.white54 : Colors.white,
                    fontSize: 14,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const Icon(Icons.keyboard_arrow_down_rounded,
                  color: Colors.white54),
            ],
          ),
        ),
      ),
    );
  }

  /// Населённый пункт компании: поиск по всей стране (24.09.2026). Область
  /// человек не выбирает, она приходит вместе с найденным городом.
  Widget _buildCityDropdown() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 25),
      child: GestureDetector(
        onTap: _pickCityPlace,
        child: Container(
          height: 48,
          decoration: BoxDecoration(
            color: fieldColor,
            borderRadius: BorderRadius.circular(6),
          ),
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  _selectedCity.isEmpty
                      ? 'Найдите свой город или посёлок'
                      : _selectedCity.first,
                  style: TextStyle(
                    color:
                        _selectedCity.isEmpty ? Colors.white54 : Colors.white,
                    fontSize: 14,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const Icon(Icons.search, color: Colors.white54),
            ],
          ),
        ),
      ),
    );
  }

  /// Выбор населённого пункта поиском. Улицу и дом сбрасываем: они были от
  /// прошлого города.
  Future<void> _pickCityPlace() async {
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

    setState(() {
      _selectedCity = {picked.name};
      // Москва и подобные: в справочнике это регион, города там нет. Округ
      // подставится из улицы, а без улицы адрес останется «Москва».
      _selectedPlaceRegionId = picked.isRegion ? picked.id : null;
      _selectedCityId = picked.isRegion ? null : picked.id;
      if (!picked.isRegion) {
        _lastCitiesSearchResults[picked.name] = picked.id;
      }

      // Область без района: именно она показывается как область компании.
      // Пустую тоже проставляем, иначе осталась бы область прошлого города.
      final regionName = picked.mainRegionName ?? '';
      _selectedRegion = regionName.isEmpty ? <String>{} : {regionName};
      _selectedRegionId = picked.mainRegionId ?? picked.regionId;

      _selectedStreet.clear();
      _selectedStreetId = null;
      _streets.clear();
      _selectedBuilding.clear();
      _selectedBuildingId = null;
      _buildings.clear();
    });

    if (_selectedCityId != null) {
      await _loadStreetsForSelectedCity();
    }
  }

  /// Улица: внутри города, а у города-региона (Москва) по всему региону.
  /// Округ приходит вместе с улицей и запоминается городом.
  Future<void> _pickStreetPlace() async {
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

    setState(() {
      _selectedStreet = {picked.name};
      _selectedStreetId = picked.id;
      _streets = <Map<String, dynamic>>[
        {'name': picked.name, 'id': picked.id},
      ];
      _lastStreetsSearchResults[picked.name] = picked.id;

      if (placeRegionId != null && picked.cityId != null) {
        _selectedCityId = picked.cityId;
      }

      _selectedBuilding.clear();
      _selectedBuildingId = null;
      _buildings.clear();
    });
  }

  /// Улица: доступна, когда выбран город или город-регион (Москва).
  /// Необязательна: в сёлах улиц в справочнике нет.
  Widget _buildStreetDropdown() {
    final enabled = _selectedCityId != null || _selectedPlaceRegionId != null;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 25),
      child: GestureDetector(
        onTap: enabled ? _pickStreetPlace : null,
        child: Container(
          height: 48,
          decoration: BoxDecoration(
            color: enabled ? fieldColor : const Color(0xFF2F4456),
            borderRadius: BorderRadius.circular(6),
          ),
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  _selectedStreet.isEmpty
                      ? 'Найдите улицу, если она есть'
                      : _selectedStreet.first,
                  style: TextStyle(
                    color: _selectedStreet.isEmpty
                        ? Colors.white54
                        : (enabled ? Colors.white : Colors.white38),
                    fontSize: 14,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Icon(
                Icons.search,
                color: enabled ? Colors.white54 : Colors.white24,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBuildingDropdown() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 25),
      child: GestureDetector(
        onTap: _selectedStreetId == null
            ? null
            : () async {
                if (_buildings.isEmpty) {
                  await _loadBuildingsForSelectedStreet();
                }
                if (!mounted) return;
                if (_buildings.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                        content: Text('Дома по этой улице не найдены')),
                  );
                  return;
                }
                showDialog(
                  context: context,
                  builder: (BuildContext context) {
                    return SelectionDialog(
                      title: 'Выберите номер дома',
                      showSearchField: true,
                      options:
                          _buildings.map((b) => b['name'] as String).toList(),
                      selectedOptions: _selectedBuilding,
                      allowMultipleSelection: false,
                      onSelectionChanged: (Set<String> selected) {
                        if (selected.isNotEmpty) {
                          final selectedBuildingName = selected.first;
                          final idx = _buildings.indexWhere(
                              (b) => b['name'] == selectedBuildingName);
                          int? buildingId;
                          if (idx >= 0) {
                            buildingId = _buildings[idx]['id'] as int?;
                          }
                          setState(() {
                            _selectedBuilding = selected;
                            _selectedBuildingId = buildingId;
                          });
                        }
                      },
                    );
                  },
                );
              },
        child: Container(
          height: 48,
          decoration: BoxDecoration(
            color:
                _selectedStreetId == null ? const Color(0xFF2F4456) : fieldColor,
            borderRadius: BorderRadius.circular(6),
          ),
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  _selectedBuilding.isEmpty
                      ? 'Выберите номер дома'
                      : _selectedBuilding.first,
                  style: TextStyle(
                    color: _selectedBuilding.isEmpty
                        ? Colors.white54
                        : (_selectedStreetId == null
                            ? Colors.white38
                            : Colors.white),
                    fontSize: 14,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Icon(Icons.keyboard_arrow_down_rounded,
                  color: _selectedStreetId == null
                      ? Colors.white24
                      : Colors.white54),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: bgColor,
      body: SafeArea(
        child: SingleChildScrollView(
          physics: const ScrollPhysics(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ───── Header ─────
              Padding(
                padding: const EdgeInsets.only(bottom: 20, right: 23),
                child: Row(children: const [Header()]),
              ),

              // ───── Back row (адаптивный заголовок) ─────
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 25),
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: () => Navigator.pop(context),
                      child: const Icon(Icons.arrow_back_ios,
                          color: Colors.white, size: 16),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      // Заголовок возвращает назад так же, как стрелка.
                      // Нажатие на нём самом, а не на всей строке: справа
                      // стоит кнопка «Назад», и общая кнопка накрыла бы её.
                      child: GestureDetector(
                        onTap: () => Navigator.pop(context),
                        behavior: HitTestBehavior.opaque,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: const Text(
                            'Контактные данные компании',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text(
                        'Назад',
                        style: TextStyle(color: accentColor, fontSize: 16),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 16),

              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 25),
                child: Text(
                  'Здесь вы указываете контактные данные вашей компании. Они '
                  'будут видны в объявлениях и в вашем магазине.',
                  style: TextStyle(
                    color: Colors.white54,
                    fontSize: 16,
                    height: 1.4,
                  ),
                ),
              ),

              const SizedBox(height: 10),

              if (_errorMessage != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 25),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.red.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      _errorMessage!,
                      style: const TextStyle(color: Colors.red, fontSize: 14),
                    ),
                  ),
                ),

              if (_isLoading)
                // 🧨 Skeleton loader вместо простого индикатора загрузки —
                // заранее показываем структуру формы (как на contact_data).
                _buildSkeletonFields()
              else ...[
                // Изображения стоят первыми, как на макете: экран начинается
                // с того, что человек увидит на витрине.
                _imagesBlock(),

                _label('Описание компании', required: true),
                requiredBox(
                  name: 'about',
                  filled: _aboutController.text.trim().isNotEmpty,
                  child: _aboutField(),
                ),

                _label('Название компании', required: true),
                requiredBox(
                  name: 'name',
                  filled: _nameController.text.trim().isNotEmpty,
                  child: _field(_nameController, 'Введите название компании'),
                ),

                _label('Направление работы'),
                _pickerRow(
                  _workDirectionNames.isEmpty
                      ? null
                      : _workDirectionNames.join(', '),
                  'Выбрать',
                  _openWorkDirections,
                ),

                _label('График работы'),
                _pickerRow(_workScheduleTitle, 'Выбрать', _openWorkSchedule),

                _divider(),

                // Поле «Ваша страна» убрано 16.09.2026: оно ни к чему не было
                // подключено и только занимало место. Поле «Ваша область»
                // убрано 24.09.2026: адрес начинается с населённого пункта, а
                // область сервер выводит по нему сам.
                _label('Ваш город или посёлок', required: true),
                requiredBox(
                  name: 'city',
                  filled: _selectedCityId != null || _selectedPlaceRegionId != null,
                  message: 'Выберите город или посёлок',
                  child: _buildCityDropdown(),
                ),

                _label('Улица', note: '(Виден в вашем магазине)'),
                _buildStreetDropdown(),

                _label('Номер дома', note: '(Физический адрес компании)'),
                _buildBuildingDropdown(),

                _label('Электронная почта',
                    note: '(Скрыта от пользователей)', required: true),
                requiredBox(
                  name: 'email',
                  filled: _emailController.text.trim().isNotEmpty,
                  child: _field(_emailController, 'Введите почту компании'),
                ),

                _label('Номер телефона 1', required: true),
                requiredBox(
                  name: 'phone1',
                  filled: _phone1Controller.text.trim().isNotEmpty,
                  child: _field(
                    _phone1Controller,
                    'Введите номер телефона',
                    // Код +7 подставляется при входе в пустое поле
                    // (16.10.2026).
                    focusNode: _phone1Focus,
                  ),
                ),

                _label('Номер телефона 2'),
                _field(
                  _phone2Controller,
                  'Введите',
                  focusNode: _phone2Focus,
                ),

                // Telegram и Max отдельными полями больше нет: они переехали
                // в «Ссылки» вместе с сайтом и соцсетями. Два места для
                // одного и того же значения разошлись бы в первый же день.
                _label('Ссылки'),
                _linksBlock(),

                _divider(),

                _label('Язык уведомлений', note: '(клиентов)'),
                _pickerRow(
                  _optionTitle(_localeOptions, _clientLocale),
                  'Выбрать',
                  _pickClientLocale,
                ),

                _label('Язык уведомлений', note: '(сотрудников)'),
                _pickerRow(
                  _optionTitle(_localeOptions, _staffLocale),
                  'Выбрать',
                  _pickStaffLocale,
                ),

                _divider(),

                _label('Укажите валюту расчёта'),
                _pickerRow(
                  _optionTitle(_currencyOptions, _currency),
                  'Выбрать',
                  _pickCurrency,
                ),

                const SizedBox(height: 24),

                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 25),
                  child: SizedBox(
                    width: double.infinity,
                    height: 47,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: accentColor,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(5),
                        ),
                      ),
                      onPressed: _isLoading ? null : _saveCompanyData,
                      child: const Text(
                        'Сохранить',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 32),
            ],
          ),
        ),
      ),
    );
  }
}
