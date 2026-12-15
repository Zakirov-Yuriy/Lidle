import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lidle/blocs/listings/listings_bloc.dart';
import 'package:lidle/blocs/listings/listings_event.dart';
import 'package:lidle/constants.dart';
import 'package:lidle/core/logger.dart';
import 'package:lidle/models/catalog_model.dart' as catalog_models;
import 'package:lidle/pages/full_category_screen/real_estate_listings_screen.dart';
import 'package:lidle/widgets/dialogs/cities_filter_dialog.dart';
import 'package:lidle/pages/full_category_screen/full_category_screen.dart';
import 'package:lidle/pages/full_category_screen/universal_browse_category_screen.dart';
import 'package:lidle/services/api_service.dart';
import 'package:lidle/services/selected_city_service.dart';

class FiltersScreen extends StatefulWidget {
  static const routeName = '/filters';

  const FiltersScreen({super.key, this.query, this.priceMin, this.priceMax});

  /// Что человек набрал в строке поиска на главной.
  ///
  /// ЗАЧЕМ. Экран фильтров открывается прямо из этой строки, и если
  /// человек искал «квартиры», раздел «Недвижимость» должен подставиться
  /// сам: заставлять его выбирать то, что он уже написал, незачем.
  final String? query;

  /// Цена, уже заданная на предыдущем экране (задача 109, 14.12.2026).
  /// Подставляется в поля, чтобы человек не набирал её заново.
  final int? priceMin;
  final int? priceMax;

  @override
  State<FiltersScreen> createState() => _FiltersScreenState();
}

enum DateSort { newest, oldest }

enum PriceSort { expensive, cheap }

enum AccountKind { all, private, business }

class _FiltersScreenState extends State<FiltersScreen> {
  /// Подпись-заглушка выбора места.
  ///
  /// Раньше она была самим «городом»: пустой выбор означал город с названием
  /// «Выберете город», это название уезжало в фильтр выдачи, и экран искал
  /// объявления в несуществующем городе, то есть показывал пустой список
  /// (01.10.2026, задача 24). Теперь это только подпись, а место хранится в
  /// SelectedCityService вместе с номером.
  static const String _cityPlaceholder = 'Выберете город';

  Set<String> _selectedCity = {_cityPlaceholder};
  Set<String> _selectedCategories = {}; // «Выберите категорию»

  /// Номер выбранного раздела. Нужен карте: по названию она ничего найти
  /// не может, а раньше тут оставалось только название.
  int? _catalogId;
  int? _categoryId;
  DateSort? _dateSort = DateSort.newest;
  PriceSort? _priceSort;
  AccountKind _account = AccountKind.all; // 👈 По умолчанию кнопка "Все" нажата

  /*
   * ЦЕНА ОТ И ДО (задача 109, 14.12.2026).
   *
   * Цена это НЕ характеристика объявления, а его собственное поле, и
   * отбор по ней сервер умеет давно: `filters[price][min]` и
   * `filters[price][max]` в `GET /v1/adverts`. Заводить ради неё атрибут
   * в админке не нужно, и не надо: тогда у каждой категории пришлось бы
   * держать свой, а цена есть у всех.
   *
   * Пустое поле значит «без ограничения»: можно указать только «от»,
   * только «до» или обе границы.
   */
  final TextEditingController _priceFrom = TextEditingController();
  final TextEditingController _priceTo = TextEditingController();

  @override
  void dispose() {
    _priceFrom.dispose();
    _priceTo.dispose();
    super.dispose();
  }

  /// Число из поля цены. Пробелы и всё нечисловое выбрасываем: человек
  /// пишет «1 500 000», а серверу нужно 1500000.
  int? _cena(TextEditingController pole) {
    final tolkoTsifry = pole.text.replaceAll(RegExp(r'[^0-9]'), '');

    if (tolkoTsifry.isEmpty) return null;

    return int.tryParse(tolkoTsifry);
  }
  List<Map<String, dynamic>> _cities = [];
  bool _showCategoryError = false;  // 🔴 Показывать ошибку валидации категории

  @override
  void initState() {
    super.initState();

    // Цена с предыдущего экрана (задача 109).
    if (widget.priceMin != null) _priceFrom.text = widget.priceMin.toString();
    if (widget.priceMax != null) _priceTo.text = widget.priceMax.toString();
    // Города загружаются динамически с API
    _cities = [];

    // Показываем то место, которое человек уже выбрал.
    //
    // Раньше экран всегда открывался с «Выберете город», хотя место было
    // выбрано и выдача шла по нему: подпись врала (01.10.2026, задача 24).
    final place = SelectedCityService().place;

    if (place.isAll) {
      _selectedCity = {};
    } else if (place.name.trim().isNotEmpty) {
      _selectedCity = {place.name.trim()};
    } else {
      /*
       * ГОРОД ИЗ ПРОФИЛЯ ТОЖЕ (правка 04.12.2026).
       *
       * Человек мог не выбирать город руками: тогда в выборе пусто, а
       * лента всё равно идёт по городу из профиля, с подписью «Сначала
       * показываем ваш город». Экран фильтров при этом открывался с
       * «Выберете город», то есть врал.
       */
      final svoy = SelectedCityService().homeCityName;

      if (svoy.trim().isNotEmpty) {
        _selectedCity = {svoy.trim()};
      }
    }

    _podskazatRazdel();
  }

  /*
   * РАЗДЕЛ ПО ПОИСКОВОМУ СЛОВУ (задача 100, 04.12.2026).
   *
   * Искал «квартиры» значит, скорее всего, ему нужна недвижимость.
   * Угадывать по словарю слов мы не стали: спрашиваем сервер, в каких
   * разделах по этому слову вообще что-то есть, и берём первый, то есть
   * тот, где таких объявлений больше всего.
   *
   * Ничего не искал, значит раздел не подставляем: пусть выбирает сам.
   */
  Future<void> _podskazatRazdel() async {
    final q = (widget.query ?? '').trim();

    if (q.isEmpty) return;

    try {
      final ids = await ApiService.mapCatalogs(q: q);

      if (!mounted || ids.isEmpty) return;

      final response = await ApiService.getCatalogs();

      if (!mounted) return;

      final catalog = response.data.cast<catalog_models.Catalog?>().firstWhere(
            (c) => c != null && c.id == ids.first,
            orElse: () => null,
          );

      if (catalog == null || !mounted) return;

      setState(() {
        _catalogId = catalog.id;
        _selectedCategories = {catalog.name};
        _showCategoryError = false;
      });
    } catch (e) {
      log.d('Фильтры: раздел по запросу не подобрался: $e');
    }
  }

  void _reset() async {
    setState(() {
      // Пустой выбор это и есть «все регионы»: подпись поля берётся из
      // пустоты множества (см. hint ниже) и совпадает с тем, что уходит в
      // SelectedCityService строкой ниже. Поставить тут заглушку «Выберете
      // город» значило бы показывать одно, а искать другое.
      _selectedCity = {};
      _selectedCategories = {};
      _categoryId = null;
      _catalogId = null;
      _dateSort = DateSort.newest;
      _priceSort = null;
      _account = AccountKind.all; // 👈 При сбросе тоже выбираем "Все"
      _showCategoryError = false;  // 🔴 Очистить ошибку при сбросе
    });

    // Сброс это «все регионы», а не Мариуполь.
    //
    // Раньше здесь в настройки писался жёстко зашитый «г. Мариуполь. ДНР»:
    // человек в другом городе нажимал «Сбросить» и получал чужой город.
    SelectedCityService().setAllRegions(isFromFiltersScreen: true);
  }

  /*
   * «ПОКАЗАТЬ» ТЕПЕРЬ ПОКАЗЫВАЕТ (задача 100, 04.12.2026).
   *
   * До этой правки кнопка просто закрывала экран: в коде на её месте
   * стояло «TODO: применить фильтры». То есть человек выбирал раздел,
   * сортировку и тип продавца, нажимал, и не происходило ровно ничего.
   *
   * Теперь выбранное уходит в два места сразу. Лента на главной получает
   * раздел и поисковое слово, чтобы после возврата список совпадал с
   * картой. А поверх открывается карта с теми же фильтрами, включая
   * сортировку и «частное лицо или бизнес», которых лента пока не умеет.
   *
   * КАТЕГОРИЯ БОЛЬШЕ НЕ ОБЯЗАТЕЛЬНА. Раньше без неё экран не закрывался
   * вовсе, хотя «покажи всё, что рядом» это нормальный запрос.
   */
  void _submit() async {
    final query = (widget.query ?? '').trim();

    // Лента: раздел и слово. Сортировку и тип продавца выдача пока не
    // принимает, поэтому в ленту уходит то, что она понимает.
    final bloc = context.read<ListingsBloc>();

    if (_categoryId != null) {
      bloc.add(FilterListingsByCategoryEvent(categoryId: '$_categoryId'));
    } else if (query.isNotEmpty) {
      bloc.add(SearchListingsEvent(query: query));
    }

    /*
     * ЭКРАН ФИЛЬТРОВ НЕ ЗАКРЫВАЕМ (14.12.2026, задача 109).
     *
     * Раньше здесь стоял `pop()`: фильтры закрывались, и поверх главной
     * открывалась выдача. Человек нажимал «назад» и попадал на главный
     * экран, а не обратно к своим фильтрам, и набирал цену заново.
     *
     * Теперь выдача открывается ПОВЕРХ фильтров, и «назад» возвращает к
     * ним, со всем, что человек уже выбрал.
     */
    final navigator = Navigator.of(context);

    /*
     * «ПОКАЗАТЬ» ВЕДЁТ В СПИСОК, А НЕ НА КАРТУ (задача 105, 08.12.2026).
     *
     * До этого кнопка открывала карту: так было сделано в задаче 100,
     * когда карта только появилась и была главным ответом на «покажи».
     * Александр попросил иначе, и это правильнее: человек, собравший
     * фильтр из раздела, города, порядка и типа продавца, хочет ВИДЕТЬ
     * объявления, а не точки. Карта осталась на главном экране и в
     * кнопке «Список» наоборот.
     *
     * Город сюда не передаём: его экран списка берёт из общего выбора,
     * `SelectedCityService`, куда наш выбор уже записан.
     */
    await navigator.push(
      MaterialPageRoute(
        builder: (_) => RealEstateListingsScreen(
          categoryId: _categoryId,
          catalogId: _categoryId == null ? _catalogId : null,
          categoryName:
              _selectedCategories.isEmpty ? null : _selectedCategories.first,
          catalogName:
              _selectedCategories.isEmpty ? null : _selectedCategories.first,
          search: query.isEmpty ? null : query,
          seller: switch (_account) {
            AccountKind.private => 'private',
            AccountKind.business => 'business',
            AccountKind.all => null,
          },
          sortDate: switch (_dateSort) {
            DateSort.oldest => 'old',
            DateSort.newest => 'new',
            null => null,
          },
          sortPrice: switch (_priceSort) {
            PriceSort.expensive => 'expensive',
            PriceSort.cheap => 'cheap',
            null => null,
          },
          // Цена от и до (задача 109).
          priceMin: _cena(_priceFrom),
          priceMax: _cena(_priceTo),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: primaryBackground,
      body: SafeArea(
        child: SingleChildScrollView(
          // padding: const EdgeInsets.symmetric(horizontal: 31),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Padding(
              //   padding: const EdgeInsets.only(
              //     left: 72.0,
              //     top: 44.0,
              //     bottom: 35.0,
              //   ),
              //   child: Row(
              //     children: [SvgPicture.asset(logoAsset, height: logoHeight)],
              //   ),
              // ),

              // ШАПКА: X  |  Фильтры   |  Сбросить
              Padding(
                padding: const EdgeInsets.only(left: 25.0, right: 25.0),
                child: Row(
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 6.0),
                      child: IconButton(
                        onPressed: () => Navigator.maybePop(context),
                        icon: const Icon(Icons.close, color: Colors.white),
                        style: IconButton.styleFrom(
                          minimumSize: Size.zero,
                          padding: EdgeInsets.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        // splashRadius: 18,
                      ),
                    ),

                    const Text(
                      'Фильтры',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: _reset,
                      style: TextButton.styleFrom(
                        foregroundColor: const Color(0xFF60A5FA),
                        padding: EdgeInsets.zero,
                        minimumSize: Size.zero,
                      ),
                      child: const Text(
                        'Сбросить',
                        style: TextStyle(fontSize: 16),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),

              // Категории + тег "Недвижимость"
              Padding(
                padding: const EdgeInsets.only(left: 25.0, right: 25.0),
                child: const Text(
                  'Категории',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              /*
               * ЧЕТЫРЕ ТОЧКИ ДО ПОЛОСЫ И ЧЕТЫРЕ ПОСЛЕ (15.12.2026, просьба
               * заказчика). Пустой блок тегов не должен добавлять отступ:
               * когда категория не выбрана, рисовать его незачем, иначе
               * между словом и полосой набегает вдвое больше.
               *
               * У самой полосы высота задана: у Divider она по умолчанию
               * шестнадцать точек, и линия висит посреди этой пустоты. Без
               * height: 1 никакие отступы рядом не помогут.
               */
              const SizedBox(height: 4),
              if (_selectedCategories.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.only(left: 25.0, right: 25.0),
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: _selectedCategories
                        .map((category) => _GreyTag(text: category))
                        .toList(),
                  ),
                ),
                const SizedBox(height: 4),
              ],
              const Divider(color: Color(0xFF474747), height: 1),

              // Выбор города
              const SizedBox(height: 4),
              Padding(
                padding: const EdgeInsets.only(left: 25.0, right: 25.0),
                child: _buildDropdown(
                  label: 'Выберете город',
                  // Пустой выбор это «все регионы»: так его оставляет
                  // одноимённый пункт диалога.
                  hint: _selectedCity.isEmpty
                      ? 'Все регионы'
                      : _selectedCity.join(', '),
                  icon: const Icon(
                    Icons.keyboard_arrow_right_outlined,
                    color: textSecondary,
                  ),
                  onTap: () {
                    // ✅ Новый диалог загружает города с API
                    showDialog(
                      context: context,
                      builder: (BuildContext context) {
                        return CitiesFilterDialog(
                          title: 'Выберете город',
                          selectedCities: _selectedCity,
                          onSelectionChanged: (Set<String> selected) {
                            setState(() {
                              _selectedCity = selected;
                            });
                          },
                        );
                      },
                    );
                  },
                ),
              ),
              const SizedBox(height: 8),

              // Выбор категории
              Padding(
                padding: const EdgeInsets.only(left: 25.0, right: 25.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildDropdown(
                      label: 'Выберите категорию',
                      hint: _selectedCategories.isEmpty
                          ? 'Выберите категорию'
                          : _selectedCategories.join(', '),
                      icon: const Icon(
                        Icons.keyboard_arrow_right_outlined,
                        color: textSecondary,
                      ),
                      onTap: () {
                        // 🎯 Переход на экран выбора категорий из full_category_screen
                        // с передачей выбранного города через Service
                        // Заглушку и пустой выбор городом не считаем: иначе
                        // дальше уедет фильтр по несуществующему городу, а на
                        // пустом множестве `first` вообще падает. Пустым выбор
                        // становится после пункта «Все регионы».
                        final selectedCity =
                            _selectedCity.isEmpty ? '' : _selectedCity.first;
                        final hasCity = selectedCity.isNotEmpty &&
                            selectedCity != _cityPlaceholder;

                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            // Метка экранов выбора категории для фильтра: по
                            // ней выбор закрывает за собой свои экраны и
                            // человек возвращается сюда (задача 109,
                            // 14.12.2026).
                            settings: const RouteSettings(
                              name: marshrutVyboraKategorii,
                            ),
                            builder: (context) => FullCategoryScreen(
                              isFromFiltersScreen: true,
                              preSelectedCity: hasCity ? selectedCity : null,
                              onCategorySelected: (categoryName, categoryId) {
                                // После выбора категории и подкатегории,
                                // вернёмся с выбранной категорией.
                                //
                                // НОМЕР ТОЖЕ ЗАПОМИНАЕМ (04.12.2026): по
                                // одному названию карта ничего найти не
                                // может, а раньше номер здесь терялся.
                                setState(() {
                                  _selectedCategories = {categoryName};
                                  _categoryId = categoryId;
                                  _catalogId = null;
                                  _showCategoryError = false;
                                });
                              },
                            ),
                          ),
                        );
                      },
                    ),
                    // 🔴 Сообщение об ошибке
                    if (_showCategoryError)
                      Padding(
                        padding: const EdgeInsets.only(top: 8.0),
                        child: Text(
                          'Выберите категорию',
                          style: TextStyle(
                            color: Color(0xFFFF4444),
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),

              // Сортировка
              Padding(
                padding: const EdgeInsets.only(left: 25.0, right: 25.0),
                child: const Text(
                  'Сортировка',
                  style: TextStyle(color: Colors.white, fontSize: 15),
                ),
              ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.only(left: 25.0, right: 25.0),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: _ChoiceButton(
                            text: 'Новые',
                            selected: _dateSort == DateSort.newest,
                            onTap: () =>
                                setState(() => _dateSort = DateSort.newest),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _ChoiceButton(
                            text: 'Старое',
                            selected: _dateSort == DateSort.oldest,
                            onTap: () =>
                                setState(() => _dateSort = DateSort.oldest),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: _ChoiceButton(
                            text: 'Дорогие',
                            selected: _priceSort == PriceSort.expensive,
                            onTap: () => setState(
                              () => _priceSort = PriceSort.expensive,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _ChoiceButton(
                            text: 'Дешевые',
                            selected: _priceSort == PriceSort.cheap,
                            onTap: () =>
                                setState(() => _priceSort = PriceSort.cheap),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              const Divider(color: Color(0xFF474747)),
              // const SizedBox(height: 14),

              // Частное лицо / Бизнес
              Padding(
                padding: const EdgeInsets.only(left: 25.0, right: 25.0),
                child: const Text(
                  'Частное лицо / Бизнес',
                  style: TextStyle(color: Colors.white, fontSize: 15),
                ),
              ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.only(left: 25.0, right: 25.0),
                child: Row(
                  children: [
                    Flexible(
                      flex: 1,
                      child: _ToggleButton(
                        text: 'Все',
                        selected: _account == AccountKind.all,
                        onTap: () => setState(() => _account = AccountKind.all),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      flex: 2,
                      child: _ToggleButton(
                        text: 'Частное лицо',
                        selected: _account == AccountKind.private,
                        onTap: () =>
                            setState(() => _account = AccountKind.private),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      flex: 2,
                      child: _ToggleButton(
                        text: 'Бизнес',
                        selected: _account == AccountKind.business,
                        onTap: () =>
                            setState(() => _account = AccountKind.business),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 12),
              // Полоса между блоком «Частное лицо / Бизнес» и ценой убрана
              // по просьбе заказчика (15.12.2026): экран стал плотнее.

              // Цена, от и до (задача 109, 14.12.2026)
              Padding(
                padding: const EdgeInsets.only(left: 25.0, right: 25.0),
                child: const Text(
                  'Цена',
                  style: TextStyle(color: Colors.white, fontSize: 15),
                ),
              ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.only(left: 25.0, right: 25.0),
                child: Row(
                  children: [
                    Expanded(
                      child: _PriceField(
                        controller: _priceFrom,
                        hint: 'от',
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _PriceField(
                        controller: _priceTo,
                        hint: 'до',
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),

      /*
       * Кнопка «Показать» внизу.
       *
       * Отступ от низа тот же, что у кнопки «Применить» на экране фильтров
       * выдачи (15.12.2026, просьба заказчика): десять точек плюс системный
       * отступ под полосу жестов. Было сорок три, и кнопка висела заметно
       * выше, чем на соседнем экране.
       */
      bottomNavigationBar: Padding(
        padding: EdgeInsets.fromLTRB(
          25,
          0,
          25,
          10 + MediaQuery.of(context).padding.bottom,
        ),
        child: SizedBox(
          height: 52,
          width: double.infinity,
          child: ElevatedButton(
            // ✅ Кнопка всегда активна
            onPressed: _submit,
            style: ElevatedButton.styleFrom(
              backgroundColor: activeIconColor,  // Всегда голубая
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              textStyle: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w500,
              ),
            ),
            child: const Text('Показать'),
          ),
        ),
      ),
    );
  }

  Widget _buildDropdown({
    required String label,
    required String hint,
    VoidCallback? onTap,
    String? subtitle,
    Widget? icon,
    bool showChangeText = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: textPrimary, fontSize: 16)),
        const SizedBox(height: 9),
        GestureDetector(
          onTap: onTap,
          child: Container(
            height: subtitle != null ? 60 : 45,
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12.0),
            decoration: BoxDecoration(
              color: formBackground,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: subtitle != null
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              hint,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color.fromARGB(255, 255, 255, 255),
                                fontSize: 14,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              subtitle,
                              style: const TextStyle(
                                color: Color(0xFF7A7A7A),
                                fontSize: 10,
                              ),
                            ),
                          ],
                        )
                      : Text(
                          hint,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color.fromARGB(255, 255, 255, 255),
                            fontSize: 14,
                          ),
                        ),
                ),
                if (showChangeText)
                  Text(
                    'Изменить',
                    style: TextStyle(
                      color: Colors.blue, // Синий цвет
                      fontSize: 14, // Размер 14
                    ),
                  ),
                if (icon != null) icon,
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/* ========================= helpers ========================= */

class _GreyTag extends StatelessWidget {
  final String text;
  const _GreyTag({required this.text});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 129,
      height: 35,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xFF868686),
          borderRadius: BorderRadius.circular(5),
        ),
        alignment: Alignment.center,
        child: Text(
          text,
          style: const TextStyle(color: Color(0xFF232E3C), fontSize: 14),
        ),
      ),
    );
  }
}

// class _PickField extends StatelessWidget {
//   final String label;
//   final VoidCallback onTap;
//   const _PickField({required this.label, required this.onTap});

//   @override
//   Widget build(BuildContext context) {
//     return InkWell(
//       onTap: onTap,
//       borderRadius: BorderRadius.circular(8),
//       child: Container(
//         height: 48,
//         decoration: BoxDecoration(
//           color: secondaryBackground,
//           borderRadius: BorderRadius.circular(8),
//         ),
//         padding: const EdgeInsets.symmetric(horizontal: 14),
//         child: Row(
//           children: [
//             Expanded(
//               child: Text(
//                 label,
//                 style: const TextStyle(color: Colors.white70, fontSize: 14),
//                 overflow: TextOverflow.ellipsis,
//               ),
//             ),
//             const Icon(Icons.chevron_right, color: Colors.white60),
//           ],
//         ),
//       ),
//     );
//   }
// }

class _ChoiceButton extends StatelessWidget {
  final String text;
  final bool selected;
  final VoidCallback onTap;

  const _ChoiceButton({
    required this.text,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final bg = selected ? activeIconColor : Colors.transparent;
    final fg = selected ? Colors.white : Colors.white70;
    final border = selected
        ? Border.all(color: Colors.transparent)
        : Border.all(color: const Color(0x80FFFFFF));

    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        height: 35,
        // padding: const EdgeInsets.symmetric(horizontal: 2),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(5),
          border: border,
        ),
        alignment: Alignment.center,
        child: Text(
          text,
          style: TextStyle(
            color: fg,
            fontSize: 15,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

class _ToggleButton extends StatelessWidget {
  final String text;
  final bool selected;
  final VoidCallback onTap;

  const _ToggleButton({
    required this.text,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return _ChoiceButton(text: text, selected: selected, onTap: onTap);
  }
}

/// Поле ввода цены: только цифры, подпись «от» или «до» (задача 109).
class _PriceField extends StatelessWidget {
  const _PriceField({required this.controller, required this.hint});

  final TextEditingController controller;
  final String hint;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      style: const TextStyle(color: Colors.white, fontSize: 15),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(color: textMuted, fontSize: 15),
        filled: true,
        fillColor: formBackground,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }
}
