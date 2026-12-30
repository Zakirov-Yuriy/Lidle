import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:shimmer/shimmer.dart';
import 'package:lidle/widgets/components/favorite_heart.dart';
import 'package:lidle/widgets/skeletons/listing_card_skeleton.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:lidle/models/map_point.dart';
import 'package:lidle/widgets/common/location_map_card.dart';
import 'package:lidle/widgets/common/share_icons_row.dart';
import 'package:lidle/widgets/common/share_action_button.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lidle/constants.dart';
import 'package:lidle/services/store_menu_service.dart';
import 'package:lidle/models/products/store_filters.dart';
import 'package:lidle/services/store_filters_service.dart';
import 'package:lidle/pages/full_category_screen/store_filter_sheet.dart';
import 'package:lidle/widgets/navigation/open_my_store.dart';
import 'package:lidle/widgets/navigation/nav_metrics.dart';
import 'package:lidle/models/home_models.dart';
import 'package:lidle/widgets/components/header.dart';
import 'package:lidle/widgets/cards/listing_card.dart';
import 'package:lidle/widgets/dialogs/report_user_dialog.dart';
import 'package:lidle/blocs/connectivity/connectivity_bloc.dart';
import 'package:lidle/blocs/connectivity/connectivity_state.dart';
import 'package:lidle/blocs/connectivity/connectivity_event.dart';
import 'package:lidle/widgets/no_internet_screen.dart';
import 'package:lidle/services/api_service.dart';
import 'package:lidle/services/token_service.dart';
import 'package:lidle/services/user_service.dart';
import 'package:lidle/widgets/components/custom_error_snackbar.dart';
import 'package:lidle/core/cache/cache_service.dart';
import 'package:lidle/core/cache/cache_keys.dart';
import 'package:lidle/core/config/app_config.dart';

// Navigation targets used by bottom navigation
import 'package:lidle/pages/home_page.dart';
import 'package:lidle/pages/add_listing/add_listing_screen.dart';
import 'package:lidle/pages/add_listing/category_selection_screen.dart';
import 'package:lidle/pages/my_purchases_screen.dart';
import 'package:lidle/pages/products/cart_screen.dart';
import 'package:lidle/pages/messages/messages_page.dart';
import 'package:lidle/pages/profile_dashboard/profile_dashboard.dart';
import 'package:lidle/pages/full_category_screen/full_category_screen.dart';
import 'package:lidle/pages/full_category_screen/seller_qr_screen.dart';
import 'package:lidle/pages/full_category_screen/company_reviews_screen.dart';
import 'package:lidle/widgets/dialogs/company_review_dialog.dart';
import 'package:lidle/core/logger.dart';

// Профиль продавца: контакты (звонок), чат, избранное.
import 'package:lidle/widgets/dialogs/phone_dialog.dart';
import 'package:lidle/pages/messages/chat_page.dart';
import 'package:lidle/models/message_model.dart';
import 'package:lidle/widgets/navigation/perehod_po_menyu.dart';
import 'package:lidle/widgets/share/okno_podelitsya.dart';

// ============================================================
// "Экран профиля продавца"
// ============================================================

const String shoppingCartAsset = 'assets/BottomNavigation/shopping-cart-01.png';

class SellerProfileScreen extends StatefulWidget {
  static const String routeName = "/seller-profile";

  /// СВОЯ витрина открывается под отдельным именем (16.12.2026).
  ///
  /// Имя у маршрута одно на всех продавцов, и по нему нельзя отличить свою
  /// витрину от чужой. Нижнему меню это нужно: вернуться по значку магазина
  /// оно должно на СВОЮ витрину, а попав на чужую, увело бы человека не туда.
  static const String myRouteName = "/my-store";

  final String sellerName;
  final ImageProvider sellerAvatar;

  /// URL аватарки продавца в виде строки (для передачи в дочерние экраны).
  /// Может быть http-ссылкой или путём к ассету.
  final String? sellerAvatarUrl;
  final String? userId;
  final String? sellerRegistrationDate;

  /// Id объявления, с которого пользователь перешёл в магазин. Нужен, чтобы
  /// клик по внешней ссылке менеджера (Telegram/MAX) регистрировал «Контакт»
  /// по этому объявлению (source: 'manager_link'). Может быть null, если экран
  /// открыт не из объявления (избранное, дашборд) — тогда контакт не считаем.
  final String? advertId;

  /*
   * РАЗДЕЛ, НА КОТОРОМ ОТКРЫТЬ ВИТРИНУ (задача 105, 08.12.2026).
   *
   * Человек искал «стеллажи», нажал на кучу меток и выбрал «Смотреть
   * все». Он ждёт стеллажи, а не всю витрину целиком, поэтому лента
   * разделов открывается сразу на нужной категории.
   */
  final int? categoryId;

  const SellerProfileScreen({
    super.key,
    required this.sellerName,
    required this.sellerAvatar,
    this.sellerAvatarUrl,
    this.userId,
    this.sellerRegistrationDate,
    this.advertId,
    this.categoryId,
  });

  @override
  State<SellerProfileScreen> createState() => _SellerProfileScreenState();
}

class _SellerProfileScreenState extends State<SellerProfileScreen> {
  /// Сколько звёзд горит в блоке «Оставить оценку продавцу».
  ///
  /// Ноль, а не пять (18.09.2026): это МОЯ оценка, и пока я её не поставил,
  /// гореть нечему. Раньше здесь всегда светились пять звёзд, и человек,
  /// ничего не оценивавший, видел свою несуществующую пятёрку.
  int selectedStars = 0;
  int _selectedIndex = 0;

  /// Поиск по витрине продавца (17.09.2026).
  ///
  /// Отбор делает сервер: на странице продавца лежит только то, что успело
  /// приехать, и отбирать на клиенте значит отвечать «ничего не найдено» по
  /// неполному списку. Запрос уходит не на каждую букву, а через паузу после
  /// последней: иначе слово из шести букв это шесть запросов.
  final TextEditingController _searchController = TextEditingController();
  Timer? _searchDebounce;
  String _searchQuery = '';

  /// Фильтр витрины (17.09.2026).
  ///
  /// Состав панели приходит с сервера и относится к ЭТОМУ продавцу: его точки,
  /// его разделы, его бренды. Держим его здесь, чтобы повторное открытие
  /// панели не ходило за тем же ответом.
  StoreFilterOptions? _filterOptions;

  /// Разделы продавца для ленты под поиском (18.09.2026).
  ///
  /// Берём из того же ответа, что и панель фильтров: сервер уже считает,
  /// в каких разделах у ЭТОГО продавца что-то лежит. Второй источник тех же
  /// разделов однажды разошёлся бы с фильтром.
  bool _categoriesLoading = false;
  late StoreFilterSelection _filter = widget.categoryId == null
      ? const StoreFilterSelection()
      : StoreFilterSelection(categoryId: widget.categoryId);
  bool _filterLoading = false;

  /// Номера последних запросов витрины (17.09.2026).
  ///
  /// Ответы приходят не в том порядке, в каком уходили: человек успевает
  /// стереть слово раньше, чем вернётся выдача по нему. Без этих номеров
  /// поздний ответ ложится поверх правильного, и на витрине на миг оказывается
  /// не то, что человек сейчас спрашивает.
  int _listingsRequest = 0;
  int _productsRequest = 0;

  /// Идёт ли запрос товаров.
  ///
  /// Объявления и товары приезжают разными ручками, и объявления часто уже
  /// лежат в памяти. Без этого признака витрина показывала сначала одни
  /// объявления, а через миг перестраивалась целиком: товары встают первыми,
  /// и вся сетка прыгала. Поэтому ждём оба списка и до тех пор показываем
  /// скелет.
  bool _productsLoading = false;

  /// Снимок ПОЛНОЙ витрины (без поиска).
  ///
  /// Человек ищет «куртки», потом жмёт крестик и ждёт увидеть ровно то, что
  /// уже видел минуту назад. Заново грузить незачем: список лежит здесь же,
  /// показываем его сразу, а свежий тихо подъезжает следом и заменяет его,
  /// когда придёт.
  List<Map<String, dynamic>>? _fullListings;
  List<Listing>? _fullProducts;

  /// Развёрнута ли карточка владельца (аватар, информация, оценка, кнопки).
  ///
  /// Только для своего магазина и только на время этого захода: владелец
  /// открывает экран ради витрины, поэтому по умолчанию карточка свёрнута.
  bool _ownerCardExpanded = false;
  List<Map<String, dynamic>> _sellerListings = [];
  bool _isLoading = false;
  String? _error;

  /// Ключ памяти для товаров продавца: при повторном заходе на экран они
  /// показываются сразу, а не после скелета.
  static String _productsCacheKey(String userId) => 'seller_products_$userId';

  /// Товары продавца (15.09.2026).
  ///
  /// Отдельным полем и отдельным запросом: объявления приезжают из ручки
  /// объявлений, товары лежат в своей таблице и в её выдачу не попадают.
  /// До этого дня продавец с полной витриной выглядел здесь человеком без
  /// единого товара.
  ///
  /// Готовыми `Listing`, а не словарями: разбор товара в карточку ленты уже
  /// написан один раз в `ApiService`, и повторять его здесь значит завести
  /// второе место, где товар превращается в карточку.
  List<Listing> _sellerProducts = const [];

  // ── Данные профиля продавца (GET /v1/users/{id}) ──────────────────────
  bool _profileLoading = false;
  String? _companyName; // название компании продавца (GET /companies/{id})
  String? _description; // поле description (профильное about)
  String? _addressText; // собранная строка регион/город
  String? _registrationDate; // дата регистрации (created_at, формат дд.мм.гггг)

  /// Точка компании на карте (задача 71, 27.11.2026).
  ///
  /// Приходит отдельным полем `point` из `GET /companies/{id}`, считается по
  /// адресу компании. Пусто значит, что адрес не заполнен или не нашёлся на
  /// карте, и тогда блока с картой нет совсем: пустая карта хуже её
  /// отсутствия.
  MapPoint? _companyPoint;

  /// Средний чек продавца (18.09.2026).
  ///
  /// Считает сервер по ВЫДАННЫМ заказам: обещанное и полученное это разные
  /// вещи, а средний чек должен говорить о втором. Пусто — выданных заказов
  /// ещё не было, и тогда строки на экране нет вовсе: «Средний чек: 0 ₽»
  /// читается как «тут всё даром», а не как «продаж пока не было».
  String? _averageBill;

  /// Логотип КОМПАНИИ продавца (18.09.2026).
  ///
  /// Экран открывают из разных мест, и снаружи ему передавали то логотип
  /// точки, то аватар самого человека: в магазине показывалось лицо
  /// продавца вместо вывески. Теперь аватар магазина берётся ТОЛЬКО отсюда,
  /// а нет логотипа — рисуется общая заглушка.
  ///
  /// `widget.sellerAvatarUrl` для самой вывески больше не используется: он
  /// остаётся у дочерних экранов, которым передаётся дальше.
  String? _companyImage;

  /// Оценка продавца и число публичных отзывов (18.09.2026).
  ///
  /// До этого дня рядом с датой регистрации стояла зашитая в код пятёрка: она
  /// не менялась ни у кого и ничего не значила. Считает оценку сервер, по тем
  /// же отзывам, что показывает список «Все отзывы», иначе строка и список
  /// разошлись бы в числах.
  double? _sellerRating;
  int _sellerReviewsCount = 0;
  bool _isWishlisted = false; // подписан ли текущий пользователь
  int? _wishlistId; // id записи избранного (для отписки)
  bool _subscribing = false; // идёт запрос подписки/отписки
  List<String> _phones = [];
  List<String> _telegrams = [];
  List<String> _maxes = [];

  /// Ссылки компании на сайт и соцсети: `{type, title, url}`.
  ///
  /// Telegram и MAX сюда НЕ попадают, хотя сервер отдаёт их в том же списке:
  /// у них на экране свои колонки, и показать их дважды значит сбить с толку.
  List<Map<String, String>> _links = [];

  // Единая секция «Информация» (Описание + Расположение + Контакты).
  // По умолчанию свёрнута.
  bool _infoExpanded = false;

  /// Раскрыт ли подблок жалобы внутри «Информации» (18.09.2026). Свёрнут по
  /// умолчанию: жалоба нужна редко, а место занимала бы всегда.
  bool _complaintExpanded = false;
  // Блок «Поделиться компанией» по умолчанию свёрнут (как остальные секции).
  bool _shareExpanded = false;

  /// TTL кеша объявлений и товаров продавца (12.10.2026: было 5 минут).
  ///
  /// Полчаса, потому что кэш больше не единственный источник: показав его,
  /// экран тут же тихо идёт за свежим и обновляется сам. Короткий срок при
  /// такой схеме только заставляет человека смотреть на скелетон там, где
  /// показывать было что.
  static const _cacheTtl = Duration(minutes: 30);

  /// По сколько страниц витрины запрашивать за раз (12.10.2026).
  ///
  /// Четыре это середина между «по одной в очередь», как было, и «все сразу».
  /// По одной человек ждёт минутами, все сразу у продавца с сотней страниц
  /// означают сотню одновременных запросов.
  static const int _advertsPageBatch = 4;

  /// TTL кеша карточки продавца (название/описание/адрес/контакты компании).
  /// Данные компании меняются редко, поэтому держим дольше; при изменении
  /// данных компании кеш инвалидируется адресно (см. invalidateInfoCache).
  static const _infoCacheTtl = Duration(minutes: 30);

  /// Сбросить кэш объявлений продавца (например, после pull-to-refresh).
  static void invalidateCache(String userId) =>
      AppCacheService().invalidate(CacheKeys.sellerProfileKey(userId));

  /// Сбросить кэш карточки продавца (инфо о компании + избранное).
  /// Вызывается после изменения данных компании, чтобы при следующем
  /// открытии экрана данные подтянулись заново.
  static void invalidateInfoCache(String userId) =>
      AppCacheService().invalidate(CacheKeys.sellerInfoKey(userId));

  /// Генерирует URL страницы компании продавца для шаринга/QR.
  /// Домен берём из конфига по окружению (dev.lidle.io на dev, lidle.io на
  /// prod), а путь — /companies/{id}, как у бэкенда (GET /companies/{id} и его
  /// qr_code). Старый путь /ru/users/{id}/advertisements давал 404.
  String _generateSellerProfileUrl() {
    final domain = AppConfig().documentDomain;
    final userId = widget.userId;
    if (userId == null || userId.isEmpty) {
      // Если нет userId, возвращаем главную страницу сайта.
      return domain;
    }
    return '$domain/companies/$userId';
  }

  @override
  void initState() {
    super.initState();
    // На своей витрине подсвечен пункт магазина, а не «Главная»: экран открыт
    // из нижнего меню именно им.
    if (_isOwnProfile) {
      _selectedIndex = 6;
    }
    _isLoading = true;
    _productsLoading = widget.userId != null && widget.userId!.isNotEmpty;

    _loadSellerListings();
    _loadSellerProducts();
    _loadSellerProfile();
    _loadStoreCategories();
  }

  /// Разделы витрины для ленты под поиском (18.09.2026).
  ///
  /// Тот же ответ, что у панели фильтров, поэтому и запоминаем его в
  /// `_filterOptions`: панель, открытая потом, второй раз за ним не пойдёт.
  Future<void> _loadStoreCategories() async {
    final userId = widget.userId;

    if (userId == null || userId.isEmpty) return;
    if (_filterOptions != null || _categoriesLoading) return;

    setState(() => _categoriesLoading = true);

    final options = await StoreFiltersService.load(
      userId: userId,
      token: TokenService.currentToken,
    );

    if (!mounted) return;

    setState(() {
      _categoriesLoading = false;
      if (options != null) _filterOptions = options;
    });
  }

  /// Выбрать раздел витрины лентой под поиском.
  ///
  /// Меняем ровно одно условие фильтра, остальные оставляем: человек мог
  /// отобрать бренд или цену панелью, и лента разделов не должна это стирать.
  void _pickStoreCategory(int? categoryId) {
    if (_filter.categoryId == categoryId) return;

    setState(() {
      _filter = categoryId == null
          ? _filter.copyWith(clearCategory: true)
          : _filter.copyWith(categoryId: categoryId);

      _sellerListings = [];
      _sellerProducts = const [];
      _isLoading = true;
      _productsLoading = true;
      _error = null;
    });

    _loadSellerListings(forceRefresh: true);
    _loadSellerProducts();
  }

  /// Лента разделов продавца: «Все» и то, в чём у него действительно есть
  /// товары или объявления.
  ///
  /// Устроена и выглядит как лента разделов на витрине товаров: это одно и то
  /// же действие, и двум одинаковым лентам незачем вести себя по-разному.
  Widget _buildStoreCategories() {
    final categories = _filterOptions?.categories ?? const [];

    if (categories.isEmpty) return const SizedBox.shrink();

    /*
     * ПОДВОДИМ ЛЕНТУ К ВЫБРАННОМУ РАЗДЕЛУ (задача 105, 08.12.2026).
     *
     * Витрина открывается сразу на нужной категории, когда в неё пришли
     * с карты. Но «Стеллажи» в этой ленте двадцать вторые по счёту, и
     * человек видел ленту с начала: выбранного раздела не видно вовсе,
     * и выходит, что выдача отобрана неизвестно чем.
     *
     * СЧИТАЕМ СДВИГ САМИ, а не просим карту прокрутиться к виджету.
     * Первый заход так и был сделан, через `Scrollable.ensureVisible`, и
     * не сработал: горизонтальный список строит только то, что видно на
     * экране, а нужной кнопки там ещё нет, значит и подводить не к чему.
     *
     * Поэтому складываем ширины кнопок до нужной: ширина надписи плюс
     * поля и зазор. Меряем тем же шрифтом, которым рисуем.
     *
     * Делаем это ОДИН РАЗ, при первом показе: дальше человек крутит
     * ленту сам, и дёргать её под ним нельзя.
     */
    if (widget.categoryId != null && !_razdelPokazan) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _razdelPokazan) return;
        if (!_razdelyScroll.hasClients) return;

        _razdelPokazan = true;

        var sdvig = _shirinaKnopki('Все');
        var nashli = false;

        for (final c in categories) {
          if (c.id == widget.categoryId) {
            nashli = true;

            break;
          }

          sdvig += _shirinaKnopki(c.name);
        }

        if (!nashli) return;

        // Оставляем немного места слева: так видно, что лента
        // продолжается и назад.
        final kuda = (sdvig - 60).clamp(
          0.0,
          _razdelyScroll.position.maxScrollExtent,
        );

        _razdelyScroll.animateTo(
          kuda,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOut,
        );
      });
    }

    return SizedBox(
      height: 44,
      child: ListView(
        controller: _razdelyScroll,
        scrollDirection: Axis.horizontal,
        children: [
          _storeCategoryChip(null, 'Все'),
          ...categories.map((c) => _storeCategoryChip(c.id, c.name)),
        ],
      ),
    );
  }

  /// Ширина кнопки раздела: надпись плюс поля по четырнадцать и зазор
  /// справа в восемь. Ровно так она и собрана в `_storeCategoryChip`.
  double _shirinaKnopki(String text) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    return painter.width + 28 + 8;
  }

  /// Лента разделов витрины: по ней подводим список к выбранному.
  final ScrollController _razdelyScroll = ScrollController();

  /// Подвели ли уже. Второй раз не трогаем: человек крутит ленту сам.
  bool _razdelPokazan = false;

  Widget _storeCategoryChip(int? categoryId, String label) {
    final isSelected = _filter.categoryId == categoryId;

    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: GestureDetector(
        onTap: () => _pickStoreCategory(categoryId),
        child: Center(
          child: Container(
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: isSelected ? activeIconColor : formBackground,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: isSelected ? Colors.white : textSecondary,
                fontSize: 14,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,

                // Высота строки ровно в кегль: у Roboto над буквами остаётся
                // воздух, из-за которого текст кажется поднятым.
                height: 1.0,
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Товары продавца. Молча: если ручка недоступна, страница открывается
  /// прежним образом, с одними объявлениями.
  /// [silent] = true — обновление в фоне: скелет не показываем, на экране
  /// остаётся то, что уже видит человек.
  Future<void> _loadSellerProducts({bool silent = false}) async {
    final userId = widget.userId;

    if (userId == null || userId.isEmpty) {
      if (mounted && _productsLoading) {
        setState(() => _productsLoading = false);
      }

      return;
    }

    final requestId = ++_productsRequest;
    final query = _searchQuery;

    var quiet = silent;

    // Товары с прошлого захода: показываем сразу, запрос всё равно уходит и
    // заменит их, когда придёт.
    if (query.isEmpty && _sellerProducts.isEmpty) {
      final cached =
          AppCacheService().get<List<Listing>>(_productsCacheKey(userId));

      if (cached != null) {
        _fullProducts = cached;
        quiet = true;

        setState(() {
          _sellerProducts = cached;
          _productsLoading = false;
        });
      }
    }

    if (!quiet && mounted && !_productsLoading) {
      setState(() => _productsLoading = true);
    }

    final products = await ApiService.getSellerProducts(
      userId: userId,
      token: TokenService.currentToken,
      search: query,
      filterQuery: _filter.toProductsQuery(),
    );

    // Пока ходили за ответом, спросить могли уже другое.
    if (!mounted || requestId != _productsRequest) return;

    // Полную витрину запоминаем: по крестику она понадобится сразу, а при
    // следующем заходе на экран покажется без скелета.
    if (query.isEmpty) {
      _fullProducts = products;

      AppCacheService().set<List<Listing>>(
        _productsCacheKey(userId),
        products,
        ttl: _cacheTtl,
      );
    }

    setState(() {
      _sellerProducts = products;
      _productsLoading = false;
    });
  }

  /// Безопасное приведение к int (для wishlist_id, приходящего как num).
  /// Сумма так, как её читают: «1 200 ₽». Пусто — сервер не прислал числа
  /// или прислал ноль, и показывать тут нечего.
  ///
  /// Разряды разделяем пробелами: «12000» без них приходится пересчитывать
  /// глазами, а строка нужна для беглого взгляда.
  String? _money(dynamic value) {
    final number = value is num ? value : num.tryParse('${value ?? ''}');

    if (number == null || number <= 0) return null;

    final digits = number.round().toString();
    final buffer = StringBuffer();

    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(' ');

      buffer.write(digits[i]);
    }

    return '$buffer ₽';
  }

  int? _asInt(dynamic v) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v);
    return null;
  }

  /// true — если открыт СОБСТВЕННЫЙ профиль текущего пользователя.
  /// Только в этом случае показываем подсказку «Заполните поля» и ведём
  /// на экран редактирования контактных данных (чужие профили не трогаем).
  bool get _isOwnProfile {
    final me = UserService.getLocal('userId')?.toString().trim();
    final viewing = widget.userId?.trim();
    return me != null &&
        me.isNotEmpty &&
        viewing != null &&
        viewing.isNotEmpty &&
        me == viewing;
  }

  /// Открывает экран «Контактные данные» для заполнения профиля.
  /// После возврата перечитывает профиль, чтобы подсказка исчезла, если
  /// пользователь заполнил поля.
  void _openContactDataEditor() {
    Navigator.of(context).pushNamed('/contact_data').then((_) {
      if (mounted) _loadSellerProfile();
    });
  }

  /// Маскирует номер телефона для показа в профиле: оставляет только код
  /// страны и код оператора (например «+7 949»), остальное скрывает
  /// звёздочками — «+7 949 ***-**-**». Реальный номер пользователь получает
  /// по кнопке «Позвонить».
  String _maskPhone(String raw) {
    final digits = raw.replaceAll(RegExp(r'\D'), '');
    // Отбрасываем код страны (7/8), если номер полной длины.
    final rest = (digits.startsWith('7') || digits.startsWith('8')) &&
            digits.length > 10
        ? digits.substring(1)
        : digits;
    final code = rest.length >= 3 ? rest.substring(0, 3) : '';
    return code.isNotEmpty ? '+7 $code ***-**-**' : '+7 ***-**-**';
  }

  /// Строит внешнюю ссылку мессенджера из сохранённого значения. Значение может
  /// быть уже готовой ссылкой (`https://t.me/...`, `https://max.ru/...`), либо
  /// юзернеймом (`@user` или `user`). Для MAX база `https://max.ru/`, для
  /// Телеграма — `https://t.me/`.
  String _messengerUrl(String raw, {required bool isMax}) {
    final v = raw.trim();
    if (v.startsWith('http://') || v.startsWith('https://')) return v;
    final username = v.startsWith('@') ? v.substring(1) : v;
    return isMax ? 'https://max.ru/$username' : 'https://t.me/$username';
  }

  /// Открывает ссылку менеджера (Telegram/MAX) и регистрирует «Контакт» по
  /// объявлению (source: 'manager_link'), если экран открыт из объявления.
  /// Регистрация некритична: ошибки глушатся внутри saveAdvertContact, а сам
  /// переход по ссылке не блокируется ответом аналитики.
  Future<void> _openMessenger(String raw, {required bool isMax}) async {
    await _openExternal(_messengerUrl(raw, isMax: isMax));
  }

  /// Открыть внешнюю ссылку и зарегистрировать «Контакт».
  ///
  /// Общая для мессенджеров и для ссылок на сайт и соцсети: переход по любой
  /// из них это одно и то же действие человека — он пошёл к продавцу.
  /// Регистрация некритична: ошибки глушатся внутри saveAdvertContact, а сам
  /// переход не ждёт ответа аналитики.
  Future<void> _openExternal(String url) async {
    final advId = int.tryParse(widget.advertId ?? '');
    if (advId != null) {
      ApiService.saveAdvertContact(advId, source: 'manager_link');
    }

    try {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (e) {
      log.d('Не удалось открыть ссылку: $e');
    }
  }

  /// Применяет данные карточки продавца из map (кеш или свежий ответ) в state.
  void _applyProfileMap(Map<String, dynamic> m) {
    _companyName = m['companyName'] as String?;
    _description = m['description'] as String?;
    _addressText = m['addressText'] as String?;
    _companyPoint = MapPoint.fromJson(m['point']);
    _registrationDate = m['registrationDate'] as String?;
    _averageBill = m['averageBill'] as String?;
    _companyImage = m['companyImage'] as String?;
    _sellerRating = (m['sellerRating'] as num?)?.toDouble();
    _sellerReviewsCount = _asInt(m['sellerReviewsCount']) ?? 0;
    selectedStars = _asInt(m['myRating']) ?? 0;
    _isWishlisted = m['isWishlisted'] == true;
    _wishlistId = _asInt(m['wishlistId']);
    _phones = List<String>.from((m['phones'] as List?) ?? const []);
    _telegrams = List<String>.from((m['telegrams'] as List?) ?? const []);
    _maxes = List<String>.from((m['maxes'] as List?) ?? const []);
    _links = _readLinks(m['links']);
  }

  /// Разбор списка ссылок из ответа сервера или из кеша.
  ///
  /// Формат один и тот же, поэтому и разбор один: две копии разошлись бы, и
  /// из кеша приезжало бы не то, что с сервера.
  List<Map<String, String>> _readLinks(dynamic raw) {
    final out = <Map<String, String>>[];

    if (raw is! List) return out;

    for (final item in raw) {
      if (item is! Map) continue;

      final type = '${item['type'] ?? ''}'.trim();
      final url = '${item['url'] ?? ''}'.trim();
      final title = '${item['title'] ?? ''}'.trim();

      if (type.isEmpty || url.isEmpty) continue;

      // Мессенджеры пропускаем: у них свои колонки выше.
      if (type == 'telegram' || type == 'max') continue;

      out.add({'type': type, 'title': title.isEmpty ? type : title, 'url': url});
    }

    return out;
  }

  /// Сохраняет текущее состояние карточки продавца в кеш.
  void _cacheProfileMap() {
    final userId = widget.userId;
    if (userId == null || userId.isEmpty) return;
    AppCacheService().set<Map<String, dynamic>>(
      CacheKeys.sellerInfoKey(userId),
      {
        'companyName': _companyName,
        'description': _description,
        'addressText': _addressText,
        'point': _companyPoint?.toJson(),
        'registrationDate': _registrationDate,
        'averageBill': _averageBill,
        'companyImage': _companyImage,
        'sellerRating': _sellerRating,
        'sellerReviewsCount': _sellerReviewsCount,
        'myRating': selectedStars,
        'isWishlisted': _isWishlisted,
        'wishlistId': _wishlistId,
        'phones': _phones,
        'telegrams': _telegrams,
        'maxes': _maxes,
        'links': _links,
      },
      ttl: _infoCacheTtl,
      persist: true,
    );
  }

  /// Загружает профиль продавца.
  /// Описание, расположение и контакты берём из КОМПАНИИ продавца
  /// (GET /companies/{id}), а не из личного профиля пользователя.
  /// Признак избранного (is_wishlisted / wishlist_id) и дату регистрации
  /// по-прежнему читаем из GET /v1/users/{id}.
  ///
  /// Кеширование: при обычном открытии экрана данные берутся из кеша
  /// (мгновенно, без обращения к API). Запрос к API идёт только если кеша
  /// нет / он устарел (TTL) или [forceRefresh] = true (pull-to-refresh).
  /// Кеш карточки инвалидируется адресно при изменении данных компании.
  Future<void> _loadSellerProfile({bool forceRefresh = false}) async {
    final id = int.tryParse(widget.userId ?? '');
    if (id == null) return;

    // 1) Пытаемся отдать из кеша, чтобы не грузить каждый раз.
    if (!forceRefresh) {
      final cached = AppCacheService().get<Map>(CacheKeys.sellerInfoKey(id.toString()));
      if (cached != null) {
        if (!mounted) return;
        setState(() {
          _applyProfileMap(Map<String, dynamic>.from(cached));
          _profileLoading = false;
        });
        return;
      }
    }

    setState(() => _profileLoading = true);
    try {
      final token = TokenService.currentToken;
      // Параллельно: пользователь (избранное + дата) и компания (инфо).
      final results = await Future.wait([
        ApiService.getUserProfile(userId: id, token: token),
        ApiService.get('/companies/$id', token: token),
      ]);

      final userData = results[0];
      final companyResp = results[1];
      // Тело компании: {success, data:{...}}.
      final companyData = (companyResp['data'] is Map)
          ? Map<String, dynamic>.from(companyResp['data'] as Map)
          : <String, dynamic>{};

      // ── Данные компании: название, описание, адрес, контакты ──────────
      final nameRaw = companyData['name'];
      final companyName = (nameRaw is String && nameRaw.trim().isNotEmpty)
          ? nameRaw.trim()
          : null;

      final bill = _money(companyData['average_bill']);

      final imageRaw = companyData['image'];
      final companyImage = (imageRaw is String && imageRaw.trim().isNotEmpty)
          ? imageRaw.trim()
          : null;

      // Оценка продавца и число отзывов (18.09.2026). Считает сервер.
      final ratingRaw = companyData['rating'];
      final rating = ratingRaw is num
          ? ratingRaw.toDouble()
          : double.tryParse('${ratingRaw ?? ''}');
      final reviewsCount = _asInt(companyData['reviews_count']) ?? 0;

      // Моя собственная оценка этому продавцу: ею зажигаются звёзды в блоке
      // «Оставить оценку». Нет отзыва — ноль, и ни одна звезда не горит.
      final mine = companyData['my_review'];
      final myRating =
          mine is Map ? (_asInt(mine['rating']) ?? 0) : 0;

      final aboutRaw = companyData['about'];
      final desc = (aboutRaw is String && aboutRaw.trim().isNotEmpty)
          ? aboutRaw.trim()
          : null;

      // Адрес компании: собираем строку из названий регион/город/улица/дом
      // (поля *_name из GET /companies/{id}). Дом добавляем без дедупликации,
      // чтобы номер вроде "1" не отсекался при совпадении с названием выше.
      final parts = <String>[];
      final address = companyData['address'];
      if (address is Map) {
        for (final key in [
          'main_region_name',
          'region_name',
          'city_name',
          'street_name',
        ]) {
          final v = address[key];
          if (v != null) {
            final name = v.toString().trim();
            if (name.isNotEmpty && !parts.contains(name)) parts.add(name);
          }
        }
        final building = address['building_name'];
        if (building != null) {
          final name = building.toString().trim();
          if (name.isNotEmpty) parts.add(name);
        }
      }
      final addr = parts.isNotEmpty ? parts.join(', ') : null;

      // Точка компании на карте (задача 71, 27.11.2026). Считает сервер по
      // тому же адресу, что собран строкой выше.
      final companyPoint = MapPoint.fromJson(companyData['point']);

      // Контакты компании. Списки приходят плоскими (pluck): телефоны —
      // строки, telegrams/maxes — строки-юзернеймы. На всякий случай
      // поддерживаем и формат объектов {phone/username}.
      List<String> extract(dynamic list, String key) {
        final out = <String>[];
        if (list is List) {
          for (final e in list) {
            final v = (e is Map) ? e[key] : e;
            if (v != null && v.toString().trim().isNotEmpty) {
              out.add(v.toString().trim());
            }
          }
        }
        return out;
      }

      final phones = extract(companyData['phones'], 'phone');
      final telegrams = extract(companyData['telegrams'], 'username');
      final maxes = extract(companyData['maxes'], 'username');

      // Ссылки на сайт и соцсети. Приходят одним списком вместе с
      // мессенджерами, мессенджеры отсеиваются при разборе.
      final links = _readLinks(companyData['links']);

      // ── Данные пользователя: избранное и дата регистрации ─────────────
      final createdRaw = userData['created_at'];
      final registrationDate =
          (createdRaw is String && createdRaw.trim().isNotEmpty)
              ? createdRaw.trim()
              : null;
      final isWishlisted = userData['is_wishlisted'] == true;
      final wishlistId = _asInt(userData['wishlist_id']);

      if (!mounted) return;
      setState(() {
        _companyName = companyName;
        _description = desc;
        _addressText = addr;
        _companyPoint = companyPoint;
        _registrationDate = registrationDate;
        _averageBill = bill;
        _companyImage = companyImage;
        _sellerRating = rating;
        _sellerReviewsCount = reviewsCount;
        selectedStars = myRating;
        _isWishlisted = isWishlisted;
        _wishlistId = wishlistId;
        _phones = phones;
        _telegrams = telegrams;
        _maxes = maxes;
        _links = links;
        _profileLoading = false;
      });

      // 2) Сохраняем свежие данные в кеш для следующих открытий экрана.
      _cacheProfileMap();
    } catch (e) {
      log.w('❌ SellerProfileScreen: ошибка загрузки профиля: $e');
      if (mounted) setState(() => _profileLoading = false);
    }
  }

  /// Подписаться / отписаться от продавца (избранное компаний).
  /// POST /me/wishlist/add {user_id} — добавить; после добавления перечитываем
  /// профиль, чтобы получить wishlist_id для последующей отписки.
  /// DELETE /me/wishlist/destroy/{wishlist_id} — удалить.
  Future<void> _toggleSubscription() async {
    if (_subscribing) return;

    final token = TokenService.currentToken;
    if (token == null || token.isEmpty) {
      SnackBarHelper.showAuthRequired(
        context,
        'Войдите в профиль, чтобы подписаться на продавца',
        avatarUrl: widget.sellerAvatarUrl,
      );
      return;
    }

    final id = int.tryParse(widget.userId ?? '');
    if (id == null) {
      SnackBarHelper.showError(context, 'Ошибка: ID продавца не найден');
      return;
    }

    // Оптимистично переключаем состояние сразу (как на главном экране) —
    // без лоадера. При ошибке откатываем.
    final wasWishlisted = _isWishlisted;
    final prevWishlistId = _wishlistId;
    setState(() {
      _isWishlisted = !wasWishlisted;
      _subscribing = true;
    });

    try {
      if (!wasWishlisted) {
        await ApiService.post('/me/wishlist/add', {'user_id': id}, token: token);
        // Ответ добавления не содержит id записи — перечитываем профиль.
        final data = await ApiService.getUserProfile(userId: id, token: token);
        final wid = _asInt(data['wishlist_id']);
        if (!mounted) return;
        setState(() {
          _wishlistId = wid;
          _subscribing = false;
        });
        _cacheProfileMap(); // синхронизируем избранное в кеше
      } else {
        // Нужен id записи избранного; если его нет — перечитываем профиль.
        int? wid = prevWishlistId;
        if (wid == null) {
          final data = await ApiService.getUserProfile(userId: id, token: token);
          wid = _asInt(data['wishlist_id']);
        }
        if (wid != null) {
          await ApiService.delete('/me/wishlist/destroy/$wid', token: token);
        }
        if (!mounted) return;
        setState(() {
          _wishlistId = null;
          _subscribing = false;
        });
        _cacheProfileMap(); // синхронизируем избранное в кеше
      }
    } catch (e) {
      log.w('❌ SellerProfileScreen: ошибка подписки: $e');
      if (!mounted) return;
      // Откат оптимистичного переключения.
      setState(() {
        _isWishlisted = wasWishlisted;
        _wishlistId = prevWishlistId;
        _subscribing = false;
      });
      _cacheProfileMap(); // возвращаем прежнее состояние избранного в кеш
      SnackBarHelper.showError(context, 'Не удалось изменить подписку');
    }
  }

  /// «Позвонить» — показывает диалог с телефонами продавца.
  void _callSeller() {
    final token = TokenService.currentToken;
    if (token == null || token.isEmpty) {
      SnackBarHelper.showAuthRequired(
        context,
        'Войдите в профиль, чтобы позвонить продавцу',
        avatarUrl: widget.sellerAvatarUrl,
      );
      return;
    }
    if (_phones.isEmpty) {
      SnackBarHelper.showWarning(context, 'У продавца не указан номер телефона');
      return;
    }
    showDialog(
      context: context,
      builder: (_) => PhoneDialog(phoneNumbers: _phones),
    );
  }

  /// «Написать» — открывает чат с продавцом (без привязки к объявлению).
  void _writeSeller() {
    final token = TokenService.currentToken;
    if (token == null || token.isEmpty) {
      SnackBarHelper.showAuthRequired(
        context,
        'Войдите в профиль, чтобы написать продавцу',
        avatarUrl: widget.sellerAvatarUrl,
      );
      return;
    }
    final userId = widget.userId;
    if (userId == null || userId.isEmpty) {
      SnackBarHelper.showWarning(context, 'Информация о продавце недоступна');
      return;
    }
    final message = Message(
      senderName: widget.sellerName,
      senderAvatar: widget.sellerAvatarUrl,
      lastMessageTime: 'сейчас',
      unreadCount: 0,
      isInternal: true,
      isCompany: false,
      userId: userId,
    );
    Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => ChatPage(message: message)),
    );
  }

  /// Запомнить витрину продавца.
  ///
  /// Выдачу поиска НЕ запоминаем: это ответ на одно слово, а не витрина, и
  /// при следующем заходе он показался бы вместо неё.
  void _cacheListings(
    String userId,
    String query,
    List<Map<String, dynamic>> listings,
  ) {
    if (query.isNotEmpty) {
      return;
    }

    AppCacheService().set<List<Map<String, dynamic>>>(
      CacheKeys.sellerProfileKey(userId),
      listings,
      ttl: _cacheTtl,
    );
  }

  /// Ответ сервера в вид, который понимает `Listing.fromJson`.
  ///
  /// Вынесено отдельно (12.10.2026): теперь страницы приходят не одной кучей,
  /// а порциями, и разбирать их надо в нескольких местах.
  ///
  /// Берём только активные объявления: на витрине продавца неактивным и
  /// архивным делать нечего.
  List<Map<String, dynamic>> _mapAdverts(List<dynamic> data) => data
      .whereType<Map<String, dynamic>>()
      .where((item) => (item['status'] as Map<String, dynamic>?)?['id'] == 1)
      .map((item) {
        // ВАЖНО: `Listing.fromJson` читает 'image', а не 'imagePath'.
        final thumbnail = item['thumbnail'] as String?;

        return <String, dynamic>{
          'id': item['id']?.toString() ?? '',
          'image': thumbnail ?? '',
          'images': thumbnail != null && thumbnail.isNotEmpty
              ? [thumbnail]
              : <String>[],
          'title': item['name'] ?? '',
          'price': item['price']?.toString() ?? '0',
          'address': item['address'] ?? '',
          'date': item['date'] ?? '',
          'characteristics': {},
          'sellerName': widget.sellerName,
          'userId': widget.userId,
          // Аватарку передаём строкой: `MiniPropertyDetailsScreen` читает это
          // поле через `Listing.fromJson` как `sellerAvatar`.
          'sellerAvatar': widget.sellerAvatarUrl,
          'description': null,
          'isFavorited': item['is_wishlisted'] ?? false,
          /*
           * ПОКАЗАТЕЛИ ПОД КАРТОЧКОЙ (23.12.2026).
           *
           * На витрине продавца значки стояли пустыми: просмотры, переходы,
           * отзывы, избранное и «поделились» были без чисел. Сервер их
           * отдаёт, терялись они здесь: этот список собирается руками, поле
           * за полем, и пяти показателей в нём просто не было.
           *
           * Это уже третье место, где они терялись при ручной пересборке
           * карточки, см. mob_pokazateli-kartochki.md. Имена ключей берём с
           * сервера как есть, включая разнобой: просмотры он отдаёт как
           * views_count, а переходы как click_count.
           */
          'views_count': item['views_count'] ?? 0,
          'click_count': item['click_count'] ?? 0,
          'share_count': item['share_count'] ?? 0,
          'comments_count': item['comments_count'] ?? 0,
          'favorites_count': item['favorites_count'] ?? 0,
        };
      })
      .toList();

  /// Загружает объявления продавца из API по userId.
  /// При повторном открытии экрана возвращает данные из кэша мгновенно.
  /// [forceRefresh] = true — игнорирует кэш и запрашивает заново (pull-to-refresh).
  /// [silent] = true — обновление в фоне: скелет не показываем, на экране
  /// остаётся то, что уже видит человек.
  Future<void> _loadSellerListings({
    bool forceRefresh = false,
    bool silent = false,
  }) async {
    // Если нет userId, не загружаем
    if (widget.userId == null || widget.userId!.isEmpty) {
      setState(() {
        _sellerListings = [];
        _isLoading = false;
      });
      return;
    }

    final userId = widget.userId!;
    final requestId = ++_listingsRequest;

    // Слово запоминаем на момент отправки: к приходу ответа в поле может
    // стоять уже другое, и тогда этот ответ не нужен вовсе.
    final query = _searchQuery;

    // Кэш только для полной витрины: результат поиска в него не кладём и из
    // него не берём, иначе следующий запрос отдал бы прошлую выдачу.
    if (!forceRefresh && query.isEmpty) {
      final cachedList = AppCacheService().get<List<Map<String, dynamic>>>(
        CacheKeys.sellerProfileKey(userId),
      );
      if (cachedList != null) {
        _fullListings = cachedList;

        setState(() {
          _sellerListings = cachedList;
          _isLoading = false;
        });

        // Кэш показываем мгновенно, но он мог устареть: объявление добавили,
        // сняли, поменяли цену. Поэтому следом тихо идём за свежим, БЕЗ
        // скелетона, и витрина обновляется сама, когда ответ придёт
        // (12.10.2026).
        _loadSellerListings(forceRefresh: true, silent: true);

        return;
      }
    }

    log.d('✅ SellerProfileScreen: загрузка с API');
    log.d('   userId: $userId');

    if (!silent) {
      setState(() {
        _isLoading = true;
        _error = null;
      });
    }

    try {
      // ✅ Неавторизованный пользователь может просмотреть объявления продавца
      // Токен опциональный — API обработает запрос без авторизации
      final token = TokenService.currentToken;

      // Первую страницу показываем СРАЗУ, остальные догружаем следом
      // (12.10.2026).
      //
      // Раньше экран ждал, пока приедут ВСЕ страницы, и брал их строго по
      // одной: сервер отдаёт по тридцать объявлений, и у продавца с восемью
      // сотнями это двадцать семь запросов в очередь. Всё это время человек
      // смотрел на скелетон и обоснованно считал, что экран завис.
      //
      // Теперь витрина появляется после первого ответа, а остальные страницы
      // дополняют её на глазах. Пачками по несколько штук, а не все разом: у
      // продавца с сотней страниц сотня одновременных запросов положила бы и
      // телефон, и сервер.
      Map<String, dynamic> bodyForPage(int page) => <String, dynamic>{
            'sort': ['new'],
            'page': page,
            if (query.isNotEmpty) 'search': query,
            ..._filter.toAdvertsBody(),
          };

      final firstResponse = await ApiService.getWithBody(
        '/users/$userId/adverts',
        bodyForPage(1),
        token: token,
      );

      if (!mounted || requestId != _listingsRequest) return;

      final meta = firstResponse['meta'] as Map<String, dynamic>?;
      final lastPage = (meta?['last_page'] as num?)?.toInt() ?? 1;

      var listings = _mapAdverts(firstResponse['data'] as List<dynamic>? ?? []);

      if (listings.isEmpty && lastPage <= 1) {
        if (query.isEmpty && _filter.isEmpty) {
          _fullListings = const [];
        }

        setState(() {
          _sellerListings = const [];
          _isLoading = false;
        });

        return;
      }

      // Скелетон снимаем здесь, на первой же странице.
      //
      // В ТИХОМ режиме этого не делаем: на экране уже лежит витрина из кэша,
      // и подменять её тридцатью объявлениями первой страницы значит показать
      // человеку, как список сначала съёжился, а потом вырос обратно. Тихое
      // обновление заменяет витрину один раз, когда соберёт все страницы.
      if (!silent) {
        if (query.isEmpty && _filter.isEmpty) {
          _fullListings = listings;
          _cacheListings(userId, query, listings);
        }

        setState(() {
          _sellerListings = listings;
          _isLoading = false;
        });
      }

      for (int page = 2; page <= lastPage; page += _advertsPageBatch) {
        final batch = <Future<Map<String, dynamic>>>[];

        for (int p = page;
            p < page + _advertsPageBatch && p <= lastPage;
            p++) {
          batch.add(
            ApiService.getWithBody(
              '/users/$userId/adverts',
              bodyForPage(p),
              token: token,
            ),
          );
        }

        final responses = await Future.wait(batch);

        // Пока шла пачка, человек мог набрать слово в поиске или уйти с
        // экрана. Тогда эти страницы уже не к месту.
        if (!mounted || requestId != _listingsRequest) return;

        final more = <Map<String, dynamic>>[];

        for (final response in responses) {
          more.addAll(_mapAdverts(response['data'] as List<dynamic>? ?? []));
        }

        if (more.isEmpty) {
          continue;
        }

        listings = [...listings, ...more];

        if (!silent) {
          if (query.isEmpty && _filter.isEmpty) {
            _fullListings = listings;

            // Кэш пишем по ходу, а не только в конце (12.10.2026). Человек
            // часто уходит с экрана раньше, чем догрузятся все страницы, и
            // при записи только в конце кэша не оставалось вовсе: при
            // следующем заходе снова скелетон. Половина витрины в кэше лучше,
            // чем ничего, тем более что следующий заход всё равно тихо
            // обновит её целиком.
            _cacheListings(userId, query, listings);
          }

          setState(() => _sellerListings = listings);
        }
      }

      log.d('✅ Трансформировано ${listings.length} объявлений');

      _cacheListings(userId, query, listings);
    } catch (e) {
      if (!mounted || requestId != _listingsRequest) return;

      // Фоновое обновление молчит: на экране уже есть витрина, и менять её на
      // сообщение об ошибке из-за неудачного тихого запроса нельзя.
      if (silent) {
        log.d('Фоновое обновление витрины не удалось: $e');

        return;
      }

      setState(() {
        _error = 'Ошибка при загрузке объявлений: ${e.toString()}';
        _isLoading = false;
      });
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    _razdelyScroll.dispose();
    super.dispose();
  }

  /// Новый запрос из поля поиска.
  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 450), () {
      // Экран могли закрыть, пока шла пауза.
      if (!mounted) return;

      final query = value.trim();

      // Одна буква ничего не значит: сервер такой запрос всё равно отклонит.
      final normalized = query.length >= 2 ? query : '';

      if (normalized == _searchQuery) return;

      // Старую выдачу убираем сразу: иначе между запросами на витрине
      // остаётся ответ на прошлое слово.
      setState(() {
        _searchQuery = normalized;
        _sellerListings = [];
        _sellerProducts = const [];
        _isLoading = true;
        _productsLoading = true;
        _error = null;
      });

      _loadSellerListings(forceRefresh: true);
      _loadSellerProducts();
    });
  }

  /// Крестик в поле поиска: возвращаем всю витрину.
  void _clearSearch() {
    _searchDebounce?.cancel();
    _searchController.clear();

    if (_searchQuery.isEmpty) return;

    // Витрину, которую человек уже видел до поиска, показываем сразу: она
    // лежит в памяти экрана, и гонять его через скелет ради того же самого
    // списка незачем. Свежий приедет следом и заменит её молча.
    final known = _fullListings != null || _fullProducts != null;

    setState(() {
      _searchQuery = '';
      _sellerListings = _fullListings ?? [];
      _sellerProducts = _fullProducts ?? const [];
      _isLoading = !known;
      _productsLoading = !known;
      _error = null;
    });

    _loadSellerListings(forceRefresh: true, silent: known);
    _loadSellerProducts(silent: known);
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<ConnectivityBloc, ConnectivityState>(
      listener: (context, connectivityState) {
        // Когда интернет восстановлен - перезагружаем объявления продавца
        if (connectivityState is ConnectedState) {
          // ⏳ Добавляем задержку для стабилизации соединения
          Future.delayed(const Duration(milliseconds: 500), () {
            if (mounted && widget.userId != null) {
              _SellerProfileScreenState.invalidateCache(widget.userId!);
              _SellerProfileScreenState.invalidateInfoCache(widget.userId!);
              _loadSellerListings(forceRefresh: true);
              _loadSellerProducts();
              _loadSellerProfile(forceRefresh: true);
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
      backgroundColor: primaryBackground,
      bottomNavigationBar: _buildBottomNavigation(),
      body: SafeArea(
        // RefreshIndicator позволяет пользователю свайпом вниз
        // принудительно обновить список (сбрасывает кэш для этого продавца)
        child: RefreshIndicator(
          color: activeIconColor,
          onRefresh: () async {
            if (widget.userId != null) {
              _SellerProfileScreenState.invalidateCache(widget.userId!);
              _SellerProfileScreenState.invalidateInfoCache(widget.userId!);
            }
            await Future.wait([
              _loadSellerListings(forceRefresh: true),
              _loadSellerProducts(),
              _loadSellerProfile(forceRefresh: true),
            ]);
          },
          child: SingleChildScrollView(
            // AlwaysScrollable нужен, чтобы RefreshIndicator работал
            // даже когда контент меньше экрана
            physics: const AlwaysScrollableScrollPhysics(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  // Отступ под логотипом уменьшен: строка «Назад» висела от
                  // него слишком далеко (17.09.2026).
                  padding: const EdgeInsets.only(bottom: 8.0, left: 8),
                  child: const Header(),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 25),
                  child: Column(
                    children: [
                      _buildHeader(),

                      // Свой магазин можно свернуть до одной витрины.
                      //
                      // Владельцу его собственные данные не новость: он видит
                      // их каждый раз, когда заходит проверить товары, и
                      // прокручивает мимо. Покупателю наоборот, поэтому для
                      // чужого магазина ничего не сворачивается.
                      if (_isOwnProfile) _buildOwnerCardToggle(),

                      if (!_isOwnProfile || _ownerCardExpanded) ...[
                        const SizedBox(height: 0),
                        _buildSellerInfo(),

                        // Блоки прижаты друг к другу (правка заказчика
                        // 18.09.2026): на экране было больше воздуха, чем
                        // содержимого, и витрина продавца начиналась почти за
                        // краем экрана.
                        const SizedBox(height: 12),
                        _buildInfoSection(),

                        _buildRateSeller(),

                        const SizedBox(height: 6),
                        _buildShareCompanySection(),

                        const SizedBox(height: 2),
                        _buildCallWriteButtons(),
                      ],

                      // Со свёрнутой карточкой владельца между кнопкой и
                      // витриной оставался отступ от развёрнутого вида, и
                      // строки висели далеко друг от друга.
                      // Вдвое меньше, чем было (правка заказчика 18.09.2026):
                      // между кнопками, поиском и заголовком витрины стояли
                      // отступы в два-три раза больше, чем между самими
                      // блоками карточки.
                      SizedBox(
                        height: _isOwnProfile && !_ownerCardExpanded ? 6 : 12,
                      ),
                      _buildSearchField(),

                      // Лента разделов продавца (18.09.2026): «Все» и то, в
                      // чём у него есть товары.
                      _buildStoreCategories(),

                      const SizedBox(height: 7),
                      Row(children: [_buildListingsTitle()]),
                      const SizedBox(height: 8),

                      _buildListingsGrid(),

                      // Карточка жалобы отсюда убрана 18.09.2026: она
                      // переехала внутрь секции «Информация», под контакты.
                      const SizedBox(height: 40),
                    ],
                  ),
                ),
              ],
            ),
          ), // SingleChildScrollView
        ), // RefreshIndicator
      ), // SafeArea
    );
        },
      ),
    );
  }

  /// Кнопка «свернуть/развернуть» карточку владельца.
  ///
  /// По умолчанию карточка свёрнута: продавец заходит сюда смотреть витрину,
  /// а не своё описание.
  Widget _buildOwnerCardToggle() {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => setState(() => _ownerCardExpanded = !_ownerCardExpanded),
        child: Padding(
          // Сверху вдвое меньше, чем снизу: это и есть внешний отступ шапки,
          // строка «Назад» стояла от неё далеко.
          padding: const EdgeInsets.only(top: 3, bottom: 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  _ownerCardExpanded
                      ? 'Скрыть данные магазина'
                      : 'Показать данные магазина',
                  style: const TextStyle(
                    color: textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Icon(
                _ownerCardExpanded
                    ? Icons.keyboard_arrow_up
                    : Icons.keyboard_arrow_down,
                color: textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Row(
      children: [
        GestureDetector(
          onTap: () => Navigator.pop(context),
          child: Row(
            children: [
              const Icon(
                Icons.arrow_back_ios,
                color: activeIconColor,
                size: 16,
              ),
              const SizedBox(
                width: 4,
              ), // Небольшой отступ между иконкой и текстом
              const Text(
                'Назад',
                style: TextStyle(
                  color: activeIconColor,
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
        const Spacer(),

        IconButton(
          // Значок прижат к правому краю блока: свои поля кнопки отодвигали
          // его от края, и он выбивался из общей линии экрана. Площадь
          // нажатия осталась прежней по высоте и уходит влево, а не вправо.
          padding: EdgeInsets.zero,
          alignment: Alignment.centerRight,
          // Высота кнопки урезана вдвое по запасу над значком: строка шапки
          // становится ниже, и пустое место под ней уменьшается.
          constraints: const BoxConstraints(minWidth: 40, minHeight: 32),
          icon: SvgPicture.asset(
            'assets/home_page/share_outlined.svg',
            width: 23,
            height: 23,
            colorFilter: const ColorFilter.mode(Colors.white, BlendMode.srcIn),
          ),
          onPressed: _shareSellerProfile,
        ),
      ],
    );
  }

  /// Измеряет ширину набора текстовых спанов в одну строку (для адаптива).
  double _measureSpanWidth(List<InlineSpan> spans) {
    final tp = TextPainter(
      text: TextSpan(children: spans),
      maxLines: 1,
      textDirection: TextDirection.ltr,
    )..layout();
    return tp.width;
  }

  /// Строка «На ЛИДЛЕ LIDLE c ДАТА · Оценка: ⭐ 5».
  /// Адаптив: если не помещается по ширине — «LIDLE» уменьшается с 10 до 7,
  /// а если и тогда не влезает — «LIDLE» скрывается совсем.
  Widget _buildRegistrationRow() {
    const double fs = 13; // размер остального текста
    final date = _registrationDate ?? widget.sellerRegistrationDate ?? '';

    // «Хвост» строки: «Оценка: ⭐ 4.8 (12)» или «Оценок пока нет».
    //
    // Число приходит с сервера (18.09.2026). Раньше здесь стояла зашитая
    // пятёрка, одинаковая у всех: строка выглядела как оценка, а оценкой не
    // была. Пока отзывов нет, честнее сказать об этом словами, чем показать
    // ноль звёзд, который читается как «плохой продавец».
    final hasRating = _sellerReviewsCount > 0 && _sellerRating != null;

    final ratingText = hasRating ? 'Оценка: ' : 'Оценок пока нет';
    final ratingValue = hasRating
        ? ' ${_sellerRating!.toStringAsFixed(1)} ($_sellerReviewsCount)'
        : '';
    const double starSize = 16;
    const double gap = 10;

    // Спаны даты без «LIDLE».
    const prefixSpan = TextSpan(
      text: 'На ЛИДЛЕ ',
      style: TextStyle(color: textSecondary, fontSize: fs),
    );
    // Полная дата («дд.мм.гггг») и компактная — только год («гггг»).
    // На узких экранах, где полная дата не помещается и обрезается
    // многоточием, показываем просто год: «c 2026».
    final year = date.contains('.') ? date.split('.').last : date;
    final dateSpanFull = TextSpan(
      text: ' c $date',
      style: const TextStyle(color: textSecondary, fontSize: fs),
    );
    final dateSpanYear = TextSpan(
      text: ' c $year',
      style: const TextStyle(color: textSecondary, fontSize: fs),
    );
    TextSpan lidleSpan(double size) => TextSpan(
          text: 'LIDLE',
          style: TextStyle(color: activeIconColor, fontSize: size),
        );

    return LayoutBuilder(
      builder: (context, constraints) {
        // Доступная ширина = вся ширина строки минус фиксированный «хвост».
        final tailWidth = _measureSpanWidth([
              TextSpan(
                text: ratingText,
                style: const TextStyle(color: textSecondary, fontSize: fs),
              ),
              TextSpan(
                text: ratingValue,
                style: const TextStyle(color: textPrimary, fontSize: fs),
              ),
            ]) +
            (hasRating ? starSize : 0) +
            gap +
            2; // небольшой запас
        final available = constraints.maxWidth - tailWidth;

        // Приоритет (от самого полного к компактному):
        //  1) полная дата + «LIDLE» (размер 10→7),
        //  2) полная дата без «LIDLE»,
        //  3) год + «LIDLE» (размер 10→7),
        //  4) год без «LIDLE» (крайний случай очень узкого экрана).
        // Берём первый вариант, который помещается по ширине.
        final candidates = <List<InlineSpan>>[
          for (final size in [10.0, 9.0, 8.0, 7.0])
            [prefixSpan, lidleSpan(size), dateSpanFull],
          [prefixSpan, dateSpanFull],
          for (final size in [10.0, 9.0, 8.0, 7.0])
            [prefixSpan, lidleSpan(size), dateSpanYear],
          [prefixSpan, dateSpanYear],
        ];
        List<InlineSpan> chosen = [prefixSpan, dateSpanYear];
        for (final candidate in candidates) {
          if (_measureSpanWidth(candidate) <= available) {
            chosen = candidate;
            break;
          }
        }

        return Row(
          children: [
            Flexible(
              child: Text.rich(
                TextSpan(children: chosen),
                overflow: TextOverflow.ellipsis,
                maxLines: 1,
              ),
            ),
            const SizedBox(width: gap),
            Text(
              ratingText,
              style: const TextStyle(color: textSecondary, fontSize: fs),
            ),
            if (hasRating) ...[
              const Icon(Icons.star, color: Colors.amber, size: starSize),
              Text(
                ratingValue,
                style: const TextStyle(color: textPrimary, fontSize: fs),
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _buildSellerInfo() {
    return Column(
      children: [
        Row(
          children: [
            // ТОЛЬКО логотип компании (правка заказчика 18.09.2026).
            //
            // Раньше экран рисовал картинку, переданную снаружи, а там в
            // зависимости от места оказывался то логотип точки, то аватар
            // самого человека, и в магазине висело лицо владельца. Запасным
            // вариантом аватар тоже не годится: нет логотипа — пусть стоит
            // заглушка, это честнее, чем подменять вывеску человеком.
            _buildSellerAvatar(_companyImage),
            const SizedBox(width: 16),
            // Expanded — чтобы блок имени/даты был ограничен по ширине
            // и корректно работал адаптив (иначе строка уходит за экран).
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    // Показываем название КОМПАНИИ продавца. Пока данные
                    // компании грузятся — НЕ показываем имя пользователя
                    // (чтобы не мелькало старое значение), оставляем пусто.
                    // Имя продавца используем лишь как крайний вариант, когда
                    // загрузка завершилась, а названия у компании нет.
                    (_companyName != null && _companyName!.isNotEmpty)
                        ? _companyName!
                        : (_profileLoading ? '' : widget.sellerName),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: textPrimary,
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  _buildRegistrationRow(),

                  // Средний чек (18.09.2026). Стоит рядом с оценкой: и то и
                  // другое отвечает на один вопрос, чего ждать от продавца.
                  if (_averageBill != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Средний чек: ${_averageBill!}',
                      style: const TextStyle(
                        color: textSecondary,
                        fontSize: 13,
                      ),
                    ),
                  ],

                  const SizedBox(height: 6),
                  const Text(
                    "Проверенный продавец",
                    style: TextStyle(color: Colors.greenAccent, fontSize: 14),
                  ),
                ],
              ),
            ),
          ],
        ),

        // Кнопка "Подписаться на продавца" временно СКРЫТА: пользуемся
        // иконкой избранного (сердечко в блоке оценки продавца).
        // Чтобы вернуть кнопку — поменяй visible: false на visible: true.
        Visibility(
          visible: false,
          child: Column(
            children: [
              const SizedBox(height: 15),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(
                      color: _isWishlisted ? textSecondary : Colors.lightBlue,
                    ),
                    backgroundColor:
                        _isWishlisted ? Colors.lightBlue.withValues(alpha: 0.12) : null,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  onPressed: _subscribing ? null : _toggleSubscription,
                  child: _subscribing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor:
                                AlwaysStoppedAnimation<Color>(Colors.lightBlue),
                          ),
                        )
                      : Text(
                          _isWishlisted
                              ? "Вы подписаны"
                              : "Подписаться на продавца",
                          style: TextStyle(
                            color: _isWishlisted ? textPrimary : Colors.lightBlue,
                            fontSize: 15,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Универсальная сворачиваемая секция (Описание/Расположение/Контакты).
  Widget _buildCollapsibleSection({
    required String title,
    required bool expanded,
    required VoidCallback onToggle,
    required Widget child,
    IconData? leadingIcon,
    // Если true — секция не заполнена: рядом с заголовком показываем красную
    // подсказку «Заполните поля», а тап по секции ведёт на [onFillTap]
    // (экран редактирования), а не раскрывает/сворачивает секцию.
    bool showFillHint = false,
    VoidCallback? onFillTap,
  }) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: secondaryBackground,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            // Пока поле не заполнено — тап ведёт на заполнение данных.
            onTap: showFillHint ? onFillTap : onToggle,
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              // Отступы шапки ужаты (правка заказчика 18.09.2026): свёрнутая
              // секция это одна строка, а занимала она высоту с кнопку.
              padding: const EdgeInsets.fromLTRB(18, 10, 14, 10),
              child: Row(
                children: [
                  // Необязательная иконка слева от заголовка секции.
                  if (leadingIcon != null) ...[
                    Icon(leadingIcon, color: textSecondary, size: 18),
                    const SizedBox(width: 8),
                  ],
                  Text(
                    title,
                    style: const TextStyle(
                      color: textPrimary,
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  // Красная подсказка о незаполненном поле. Если текст не
                  // помещается по ширине — FittedBox пропорционально уменьшает
                  // его, чтобы он влез в одну строку.
                  if (showFillHint) ...[
                    const SizedBox(width: 8),
                    const Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Заполните поля',
                          maxLines: 1,
                          style: TextStyle(
                            color: Colors.red,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                  ] else
                    const Spacer(),
                  // Иконка секции — как в исходном виде (обычный шеврон).
                  Icon(
                    expanded
                        ? Icons.keyboard_arrow_up
                        : Icons.keyboard_arrow_down,
                    color: textSecondary,
                  ),
                ],
              ),
            ),
          ),
          // Раскрытие доступно только для заполненных секций.
          if (expanded && !showFillHint)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
              child: SizedBox(width: double.infinity, child: child),
            ),
        ],
      ),
    );
  }

  /// Единая секция «Информация»: внутри три подблока — Описание,
  /// Расположение и Контакты (данные берутся из КОМПАНИИ продавца).
  Widget _buildInfoSection() {
    final descEmpty = (_description ?? '').trim().isEmpty;
    final addrEmpty = (_addressText ?? '').trim().isEmpty;
    final hasContacts = _phones.isNotEmpty ||
        _telegrams.isNotEmpty ||
        _maxes.isNotEmpty ||
        _links.isNotEmpty;
    // Подсказка «Заполните поля» — только для собственного профиля и только
    // когда все три блока пустые.
    final allEmpty = descEmpty && addrEmpty && !hasContacts;
    final showHint = _isOwnProfile && !_profileLoading && allEmpty;

    return _buildCollapsibleSection(
      title: 'Информация',
      leadingIcon: Icons.info_outline,
      expanded: _infoExpanded,
      onToggle: () => setState(() => _infoExpanded = !_infoExpanded),
      showFillHint: showHint,
      onFillTap: _openContactDataEditor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildInfoSubHeader('Описание'),
          const SizedBox(height: 6),
          _buildDescriptionContent(),
          const SizedBox(height: 16),
          _buildInfoSubHeader('Расположение',
              leadingIcon: Icons.location_on_outlined),
          const SizedBox(height: 6),
          _buildLocationContent(),
          const SizedBox(height: 16),
          _buildInfoSubHeader('Контакты'),
          const SizedBox(height: 6),
          _buildContactsContent(),

          // Жалоба на продавца в самом низу, под контактами (18.09.2026).
          // Чужому продавцу, а не себе: на своей странице жаловаться не на
          // кого.
          if (!_isOwnProfile) ...[
            const SizedBox(height: 16),
            _buildComplaintBlock(),
          ],
        ],
      ),
    );
  }

  /// Заголовок подблока внутри секции «Информация».
  Widget _buildInfoSubHeader(String title, {IconData? leadingIcon}) {
    return Row(
      children: [
        if (leadingIcon != null) ...[
          Icon(leadingIcon, color: textSecondary, size: 16),
          const SizedBox(width: 6),
        ],
        Text(
          title,
          style: const TextStyle(
            color: textPrimary,
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  Widget _buildDescriptionContent() {
    return Text(
      _profileLoading && _description == null
          ? 'Загрузка...'
          : (_description ?? 'Описание отсутствует'),
      style: const TextStyle(color: textSecondary, fontSize: 15, height: 1.4),
    );
  }

  Widget _buildLocationContent() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _profileLoading && _addressText == null
              ? 'Загрузка...'
              : (_addressText ?? 'Не указано'),
          style: const TextStyle(color: textPrimary, fontSize: 15),
        ),

        /*
         * КАРТА С МЕСТОМ КОМПАНИИ (задача 71, 27.11.2026).
         *
         * Последний из трёх видов точек по постановке: объявление, товар,
         * компания. Блок устроен тем же виджетом, что и в карточке
         * объявления, поэтому ведёт себя так же: стоит неподвижно, по
         * нажатию раскрывается во весь экран.
         *
         * Своего заголовка и адреса под картой не рисует: заголовок
         * «Расположение» и строка адреса уже стоят здесь же, выше.
         */
        if (_companyPoint != null) ...[
          const SizedBox(height: 10),
          LocationMapCard(
            point: _companyPoint,
            address: _addressText ?? '',
            height: 160,
            showTitle: false,
            showAddress: false,
            // Нажатие открывает карту этой компании: её точки и всё, что
            // она опубликовала (задача 103).
            kartaVydachi: true,
            ownerId: int.tryParse(widget.userId ?? ''),
          ),
        ],
      ],
    );
  }

  Widget _buildContactsContent() {
    final hasAny = _phones.isNotEmpty ||
        _telegrams.isNotEmpty ||
        _maxes.isNotEmpty ||
        _links.isNotEmpty;

    // Показываем только два последних номера.
    final visiblePhones =
        _phones.length > 2 ? _phones.sublist(_phones.length - 2) : _phones;

    Widget contactLabel(String text) => Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text(
            text,
            style: const TextStyle(color: textSecondary, fontSize: 13),
          ),
        );

    Widget contactValue(String text, {bool link = false}) => Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(
            text,
            style: TextStyle(
              color: link ? activeIconColor : textPrimary,
              fontSize: 15,
            ),
          ),
        );

    // Колонка мессенджера (Телеграм / MAX): метка + кликабельные значения.
    // По клику открываем внешнюю ссылку и регистрируем «Контакт» по объявлению
    // (source: 'manager_link').
    Widget messengerColumn(String label, List<String> values,
            {required bool isMax}) =>
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            contactLabel(label),
            for (final v in values)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _openMessenger(v, isMax: isMax),
                child: contactValue(v, link: true),
              ),
          ],
        );

    if (!hasAny) {
      return Text(
        _profileLoading ? 'Загрузка...' : 'Контакты не указаны',
        style: const TextStyle(color: textSecondary, fontSize: 15),
      );
    }

    final children = <Widget>[];
    if (visiblePhones.isNotEmpty) {
      children.add(contactLabel('Номер'));
      for (final p in visiblePhones) {
        // Показываем номер замаскированным (+7 949 ***-**-**).
        // Реальный номер доступен по кнопке «Позвонить».
        children.add(contactValue(_maskPhone(p)));
      }
    }
    // Телеграм и MAX — в две колонки рядом (как на макете).
    if (_telegrams.isNotEmpty || _maxes.isNotEmpty) {
      children.add(const SizedBox(height: 6));
      children.add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _telegrams.isNotEmpty
                  ? messengerColumn('Телеграм', _telegrams, isMax: false)
                  : const SizedBox.shrink(),
            ),
            Expanded(
              child: _maxes.isNotEmpty
                  ? messengerColumn('MAX', _maxes, isMax: true)
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      );
    }

    // Сайт и соцсети. Идут после мессенджеров и в один столбец: адреса
    // длинные, и в две колонки они обрезались бы до неузнаваемости.
    if (_links.isNotEmpty) {
      children.add(const SizedBox(height: 6));

      for (final link in _links) {
        children.add(contactLabel(link['title'] ?? ''));
        children.add(
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _openExternal(link['url'] ?? ''),
            child: contactValue(link['url'] ?? '', link: true),
          ),
        );
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );
  }

  /// Поделиться профилем продавца (16.10.2026).
  ///
  /// Один метод на значок в шапке и на кнопку в ряду действий: текст и
  /// ссылка должны быть одни и те же, где бы человек ни нажал.
  void _shareSellerProfile() {
    final profileUrl = _generateSellerProfileUrl();

    /*
     * СВОЁ ОКНО ВМЕСТО СИСТЕМНОГО (задача 133, 30.12.2026).
     *
     * КАРТОЧКИ У ПРОФИЛЯ НЕТ: сервер знает объявление, товар, бронь,
     * отклик и предложение цены, а продавца среди них нет. Поэтому внутрь
     * Лидле уйдёт обычное сообщение со ссылкой, а не карточка. Выдумывать
     * для профиля вид, которого сервер не понимает, значит получить отказ
     * при отправке.
     */
    OknoPodelitsya.pokazat(
      context,
      tekst: 'Профиль продавца: ${widget.sellerName}\n\n'
          'Присоединяйся к LIDLE!\n\n'
          'Удобный маркетплейс для покупки и продажи автомобилей, '
          'недвижимости и товаров.\n\n'
          '$profileUrl',
      tekstVnutr: 'Профиль продавца: ${widget.sellerName}',
      ssylka: profileUrl,
    );
  }

  /// Кнопки «Позвонить» (зелёная), «Написать» (синяя) и «Поделиться».
  Widget _buildCallWriteButtons() {
    return Row(
      children: [
        Expanded(
          child: ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF4CAF50),
              foregroundColor: Colors.white,
              elevation: 0,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed: _callSeller,
            child: const Text(
              'Позвонить',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: activeIconColor,
              foregroundColor: Colors.white,
              elevation: 0,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed: _writeSeller,
            child: const Text(
              'Написать',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
            ),
          ),
        ),
        const SizedBox(width: 12),
        // Поделиться продавцом (16.10.2026). Высота 48 — под соседние
        // кнопки: у них вертикальные поля по 14 плюс строка текста.
        ShareActionButton(
          onTap: _shareSellerProfile,
          color: activeIconColor,
          size: 48,
        ),
      ],
    );
  }

  Widget _buildRateSeller() {
    return Container(
      width: double.infinity,

      // Ужато 18.09.2026 дважды: между заголовком, звёздами и «Все отзывы»
      // было по полтора десятка точек, и блок из трёх строк занимал треть
      // экрана. Теперь отступы держат текст, а не наоборот.
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
      margin: const EdgeInsets.only(bottom: 4),
      decoration: BoxDecoration(
        color: secondaryBackground,
        borderRadius: BorderRadius.circular(5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  selectedStars > 0
                      ? "Изменить оценку продавцу"
                      : "Оставить оценку продавцу",
                  style: const TextStyle(
                    color: textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              // Сердечко = добавить/убрать продавца из избранного.
              // Мгновенное переключение без лоадера (как на главном экране);
              // сам запрос идёт в фоне, при ошибке состояние откатывается.
              FavoriteHeart(
                key: const ValueKey('seller-favorite-heart'),
                isFavorited: _isWishlisted,
                onTap: _toggleSubscription,
                outlineColor: textSecondary,
                size: 28,
                padding: EdgeInsets.zero,
              ),
            ],
          ),
          // const SizedBox(height: 7),
          // const Text(
          //   "Вы можете оставить оценку продавцу это поднимет его рейтинг.",
          //   style: TextStyle(color: textSecondary, fontSize: 16),
          // ),
          // const SizedBox(height: 11),

          // const Text(
          //   "Оценка:",
          //   style: TextStyle(color: textPrimary, fontSize: 16),
          // ),
          // const SizedBox(height: 6),

          const SizedBox(height: 2),
          Row(
            children: List.generate(
              5,
              (index) => GestureDetector(
                behavior: HitTestBehavior.opaque,
                // Тап по звезде открывает диалог отзыва с этой оценкой.
                onTap: () => _openCompanyReviewDialog(index + 1),
                child: Icon(
                  Icons.star,
                  color: index < selectedStars ? Colors.amber : Colors.grey,
                  size: 28,
                ),
              ),
            ),
          ),
          // Ссылка «Все отзывы» → экран со списком отзывов компании (продавца).
          if (_companyIdForReviews != null) ...[
            const SizedBox(height: 2),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => CompanyReviewsScreen(
                      companyId: _companyIdForReviews!,
                      companyName: (_companyName != null && _companyName!.trim().isNotEmpty)
                          ? _companyName!.trim()
                          : widget.sellerName,
                    ),
                  ),
                );
              },
              child: const Text(
                'Все отзывы',
                style: TextStyle(
                  color: activeIconColor,
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Id компании (пользователя) для экрана отзывов; null, если id неизвестен.
  int? get _companyIdForReviews => int.tryParse(widget.userId ?? '');

  /// Тап по звезде: открыть диалог отзыва на продавца с выбранной оценкой.
  /// После успешной отправки открываем экран «Отзывы», где новый отзыв уже
  /// подгружается с сервера.
  Future<void> _openCompanyReviewDialog(int rating) async {
    final companyId = _companyIdForReviews;
    if (companyId == null) {
      SnackBarHelper.showWarning(context, 'Информация о продавце недоступна');
      return;
    }

    // Отзыв на свою же компанию бэк отклоняет (422), поэтому диалог не
    // открываем и сразу объясняем причину — как на сайте.
    if (_isOwnProfile) {
      SnackBarHelper.showWarning(
        context,
        'Нельзя оставить отзыв на самого себя',
      );
      return;
    }

    final token = TokenService.currentToken;
    if (token == null || token.isEmpty) {
      SnackBarHelper.showAuthRequired(
        context,
        'Войдите в профиль, чтобы оставить отзыв продавцу',
        avatarUrl: widget.sellerAvatarUrl,
      );
      return;
    }

    // Подсветим выбранную звезду сразу, пока открыт диалог.
    setState(() => selectedStars = rating);

    final sent = await showCompanyReviewDialog(
      context: context,
      companyId: companyId,
      title: widget.sellerName,
      initialRating: rating,
      token: token,
    );

    if (!mounted || sent != true) return;

    // Перечитываем профиль: оценка продавца теперь другая, и строка вверху
    // должна показать новое среднее, а не то, с которым экран открыли
    // (18.09.2026).
    _loadSellerProfile();

    // Открываем список отзывов, чтобы пользователь сразу увидел свой отзыв.
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CompanyReviewsScreen(
          companyId: companyId,
          companyName: (_companyName != null && _companyName!.trim().isNotEmpty)
                          ? _companyName!.trim()
                          : widget.sellerName,
        ),
      ),
    );
  }

  /// Блок «Поделиться компанией» (как на макете): заголовок, подпись и ряд
  /// иконок для шаринга ссылки на профиль продавца.
  Widget _buildShareCompanySection() {
    // В свёрнутом виде показываем сразу ряд иконок (чтобы поделиться можно было
    // без раскрытия). По тапу на шеврон блок раскрывается и ПОД иконками
    // появляется текст-подсказка. Иконки видны всегда.
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 4),
      decoration: BoxDecoration(
        color: secondaryBackground,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Заголовок + шеврон (раскрывает/сворачивает текст-подсказку).
          InkWell(
            onTap: () => setState(() => _shareExpanded = !_shareExpanded),
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              // Ужато 18.09.2026, как у остальных секций.
              padding: const EdgeInsets.fromLTRB(18, 8, 14, 4),
              child: Row(
                children: [
                  const Text(
                    'Поделиться компанией',
                    style: TextStyle(
                      color: textPrimary,
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  Icon(
                    _shareExpanded
                        ? Icons.keyboard_arrow_up
                        : Icons.keyboard_arrow_down,
                    color: textSecondary,
                  ),
                ],
              ),
            ),
          ),
          // Иконки шаринга — видны всегда (и свёрнуто, и раскрыто).
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 6),
            child: _buildShareIconsRow(),
          ),
          // Кнопка «Поделиться» — открывает экран с QR и информацией о
          // продавце (аналог экрана QR объявления).
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
            child: SizedBox(
              width: double.infinity,
              height: 44,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: activeIconColor,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => SellerQrScreen(
                        sellerName: widget.sellerName,
                        sellerUrl: _generateSellerProfileUrl(),
                      ),
                    ),
                  );
                },
                icon: SvgPicture.asset(
                  'assets/home_page/share_outlined.svg',
                  width: 20,
                  height: 20,
                  colorFilter: const ColorFilter.mode(
                    Colors.white,
                    BlendMode.srcIn,
                  ),
                ),
                label: const Text(
                  'Поделиться',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
          // Текст-подсказка — только когда блок раскрыт, под иконками.
          if (_shareExpanded)
            const Padding(
              padding: EdgeInsets.fromLTRB(18, 0, 18, 18),
              child: Text(
                'Отправьте ссылку друзьям или в соцсети удобным для вас способом',
                style:
                    TextStyle(color: textSecondary, fontSize: 14, height: 1.35),
              ),
            ),
        ],
      ),
    );
  }

  /// Ряд иконок шаринга: всегда в одну строку. Размер плитки считаем из
  /// доступной ширины, чтобы иконки динамически уменьшались и все помещались
  /// (иначе последняя, MAX, переносилась на новую строку).
  /// Ряд иконок «Поделиться». Вид и поведение вынесены в общий виджет
  /// ShareIconsRow, чтобы на карточке объявления был ровно такой же блок.
  Widget _buildShareIconsRow() {
    return ShareIconsRow(
      url: _generateSellerProfileUrl(),
      text: 'Профиль продавца ${widget.sellerName} на LIDLE',
    );
  }

  /// Поиск по витрине продавца.
  ///
  /// Стоит над заголовком витрины, а не в шапке экрана: ищет он только у этого
  /// продавца, и в шапке его путали бы с поиском по всему приложению.
  /// Открыть панель фильтра.
  ///
  /// Состав спрашиваем один раз за заход: он относится к этому продавцу и за
  /// минуту не меняется. Пока состав едет, показываем кружок прямо на значке,
  /// чтобы нажатие не выглядело пустым.
  Future<void> _openFilter() async {
    final userId = widget.userId;

    if (userId == null || userId.isEmpty) return;

    if (_filterOptions == null) {
      setState(() => _filterLoading = true);

      final options = await StoreFiltersService.load(
        userId: userId,
        categoryId: _filter.categoryId,
        token: TokenService.currentToken,
      );

      if (!mounted) return;

      setState(() {
        _filterLoading = false;
        _filterOptions = options;
      });

      if (options == null || options.isEmpty) {
        SnackBarHelper.showWarning(
          context,
          'У этого продавца пока нечего фильтровать',
        );

        return;
      }
    }

    final options = _filterOptions;

    if (options == null || !mounted) return;

    final result = await showModalBottomSheet<StoreFilterSelection>(
      context: context,
      backgroundColor: primaryBackground,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.9,
      ),
      builder: (_) => StoreFilterSheet(
        options: options,
        selection: _filter,
        onCategoryChanged: (categoryId) async {
          final fresh = await StoreFiltersService.load(
            userId: userId,
            categoryId: categoryId,
            token: TokenService.currentToken,
          );

          if (fresh != null && mounted) {
            // Запоминаем: панель могут закрыть и открыть заново, и второй раз
            // ходить за тем же ответом не за чем.
            _filterOptions = fresh;
          }

          return fresh;
        },
      ),
    );

    if (result == null || !mounted) return;

    setState(() {
      _filter = result;
      _sellerListings = [];
      _sellerProducts = const [];
      _isLoading = true;
      _productsLoading = true;
      _error = null;
    });

    _loadSellerListings(forceRefresh: true);
    _loadSellerProducts();
  }

  /// Значок фильтра внутри поля поиска, у правого края.
  ///
  /// Отдельной кнопкой рядом с полем он выбивался из строки: поиск и фильтр это
  /// одно действие «найти в этом магазине», и разносить их незачем.
  Widget _buildFilterButton() {
    final count = _filter.count;

    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: _filterLoading ? null : _openFilter,
      child: Padding(
        padding: const EdgeInsets.only(right: 4),
        child: _filterLoading
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: [
                  SvgPicture.asset(
                    settingsIconAsset,
                    height: 22,
                    width: 22,
                    colorFilter: ColorFilter.mode(
                      count > 0 ? activeIconColor : Colors.white,
                      BlendMode.srcIn,
                    ),
                  ),
                  // Число выбранных условий: иначе человек, закрывший панель,
                  // не поймёт, почему витрина короче обычного.
                  if (count > 0)
                    Positioned(
                      top: -8,
                      right: -10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: activeIconColor,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        constraints: const BoxConstraints(minWidth: 16),
                        alignment: Alignment.center,
                        child: Text(
                          '$count',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
      ),
    );
  }

  Widget _buildSearchField() {
    return TextField(
      controller: _searchController,
      onChanged: _onSearchChanged,
      textInputAction: TextInputAction.search,
      onSubmitted: (value) {
        _searchDebounce?.cancel();
        _onSearchChanged(value);
      },
      style: const TextStyle(color: Colors.white, fontSize: 15),
      decoration: InputDecoration(
        hintText: 'Поиск по магазину',
        hintStyle: const TextStyle(color: textSecondary, fontSize: 15),
        prefixIcon: const Icon(Icons.search, color: textSecondary, size: 20),
        // Справа в поле два действия: очистить набранное и открыть фильтр.
        //
        // Крестик слушает само поле, а не состояние экрана: иначе он появлялся
        // бы только после паузы, вместе с запросом на сервер.
        suffixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
        suffixIcon: Padding(
          padding: const EdgeInsets.only(right: 10, left: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: _searchController,
                builder: (context, value, _) => value.text.isEmpty
                    ? const SizedBox.shrink()
                    : GestureDetector(
                        onTap: _clearSearch,
                        behavior: HitTestBehavior.opaque,
                        child: const Padding(
                          padding: EdgeInsets.only(right: 10),
                          child: Icon(
                            Icons.close,
                            color: textSecondary,
                            size: 20,
                          ),
                        ),
                      ),
              ),
              _buildFilterButton(),
            ],
          ),
        ),
        filled: true,
        fillColor: secondaryBackground,
        isDense: true,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }

  Widget _buildListingsTitle() {
    // Пока списки едут, вместо заголовка стоит полоска: текст зависит от того,
    // есть ли у продавца товары, и написанный раньше времени он менялся бы на
    // глазах.
    if (_isLoading || _productsLoading) {
      return Shimmer.fromColors(
        baseColor: const Color(0xFF374B5C),
        highlightColor: const Color(0xFF4A5C6A),
        child: Container(
          width: 220,
          height: 18,
          decoration: BoxDecoration(
            color: const Color(0xFF4A5C6A),
            borderRadius: BorderRadius.circular(4),
          ),
        ),
      );
    }

    // Заголовок называет то, что под ним лежит (15.09.2026). У продавца с
    // витриной здесь стоят и объявления, и товары, и подпись «Объявления
    // продавца» над товарами читалась бы как ошибка.
    return Text(
      _sellerProducts.isEmpty
          ? 'Объявления продавца'
          : 'Объявления и товары продавца',
      style: const TextStyle(
        color: textPrimary,
        fontSize: 17,
        fontWeight: FontWeight.w600,
      ),
    );
  }

  /// Сетка-заглушка на время загрузки.
  ///
  /// Кружок посреди пустого места сдвигал всё, что под ним, и экран прыгал на
  /// каждый поиск. Скелет занимает столько же места, сколько займут карточки,
  /// поэтому высота страницы не меняется.
  Widget _buildListingsSkeleton() {
    return GridView.builder(
      itemCount: 4,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 15,
        crossAxisSpacing: 8,
        childAspectRatio: 0.70,
      ),
      itemBuilder: (_, __) => const ListingCardSkeleton(),
    );
  }

  Widget _buildListingsGrid() {
    // Ждём оба списка сразу: объявления и товары приезжают разными ручками, и
    // показать сначала одни объявления значит перестроить всю сетку через миг,
    // когда приедут товары. Они встают первыми, и прыгает вся страница.
    if (_isLoading || _productsLoading) {
      return _buildListingsSkeleton();
    }

    // Если была ошибка
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 40),
          child: Column(
            children: [
              const Icon(Icons.error_outline, color: Colors.red, size: 48),
              const SizedBox(height: 16),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.red),
              ),
            ],
          ),
        ),
      );
    }

    // Объявления и товары в ОДНОЙ сетке (15.09.2026).
    //
    // Не двумя списками с заголовками: для покупателя это одна витрина одного
    // продавца, и делить её по тому, в какой таблице вещь лежит у нас, значит
    // объяснять человеку устройство базы.
    //
    // Товары идут первыми: их продавец завёл осознанно через кабинет, тогда
    // как объявления часто приезжают пачкой из фида.
    final items = <Listing>[
      ..._sellerProducts,
      ..._sellerListings.map(Listing.fromJson),
    ];

    if (items.isEmpty) {
      // Пустой поиск и пустая витрина это разные вещи: во втором случае
      // «Объявления отсутствуют» верно, а в первом человек решил бы, что у
      // продавца вообще ничего нет.
      final message = _searchQuery.isEmpty
          ? 'Объявления отсутствуют'
          : 'По запросу ничего не нашлось';

      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 40),
          child: Column(
            children: [
              Icon(
                _searchQuery.isEmpty ? Icons.inbox : Icons.search_off,
                color: Colors.grey,
                size: 48,
              ),
              const SizedBox(height: 16),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(color: textSecondary),
              ),
            ],
          ),
        ),
      );
    }

    return GridView.builder(
      itemCount: items.length,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 15,
        crossAxisSpacing: 8,
        childAspectRatio: 0.70,
      ),
      // Ключ на карточку: без него при смене выдачи Flutter переиспользует
      // готовые карточки и на миг показывает в них прошлое содержимое.
      itemBuilder: (_, i) => ListingCard(
        key: ValueKey(
          '${items[i].isProduct ? 'product' : 'advert'}_${items[i].id}',
        ),
        listing: items[i],
      ),
    );
  }

  /// Жалоба на продавца: подблок внутри секции «Информация» (18.09.2026).
  ///
  /// Раньше это была отдельная карточка в самом низу страницы, под витриной.
  /// Заказчик перенёс её сюда, под контакты, и попросил сворачивать: жалоба
  /// нужна редко, а место занимала всегда.
  ///
  /// Свой заголовок со стрелкой, как у соседних подблоков, но нажимается вся
  /// строка: человек целится в надпись, а не в стрелку.
  Widget _buildComplaintBlock() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: () =>
              setState(() => _complaintExpanded = !_complaintExpanded),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Оставить жалобу на продавца',
                    style: TextStyle(
                      color: textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Icon(
                  _complaintExpanded
                      ? Icons.keyboard_arrow_up
                      : Icons.keyboard_arrow_down,
                  color: textSecondary,
                ),
              ],
            ),
          ),
        ),
        if (_complaintExpanded) ...[
          const SizedBox(height: 6),
          Text.rich(
            TextSpan(
              text:
                  'Вы можете оставить жалобу на продавца в случае нарушения им ',
              style: const TextStyle(color: textSecondary, fontSize: 15),
              children: const [
                TextSpan(
                  text: 'правил',
                  style: TextStyle(color: Colors.blue, fontSize: 15),
                ),
                TextSpan(
                  text: '.',
                  style: TextStyle(color: textSecondary, fontSize: 15),
                ),
              ],
            ),
          ),
          const SizedBox(height: 7),
          GestureDetector(
            onTap: () {
              final token = TokenService.currentToken;

              if (token == null || token.isEmpty) {
                // Неавторизованный пользователь не может оставить жалобу.
                SnackBarHelper.showAuthRequired(
                  context,
                  'Войдите в свой профиль или создайте новый, чтобы продолжить',
                );

                return;
              }

              final userId =
                  widget.userId != null ? int.tryParse(widget.userId!) : null;

              if (userId == null) {
                SnackBarHelper.showError(
                  context,
                  'Ошибка: ID продавца не найден',
                );

                return;
              }

              showDialog(
                context: context,
                builder: (BuildContext context) {
                  return ReportUserDialog(
                    userId: userId,
                    userName: widget.sellerName,
                  );
                },
              );
            },
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.start,
              children: [
                Text(
                  'Пожаловаться',
                  style: TextStyle(color: Colors.red, fontSize: 16),
                ),
                SizedBox(width: 3),
                Icon(
                  Icons.arrow_forward_ios_rounded,
                  color: Colors.red,
                  size: 16,
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildNavItem(String iconPath, int index, int currentSelected) {
    final isSelected = currentSelected == index;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(50),
        onTap: () {
          final wasNavigated = _navigateToScreen(index);
          // Обновляем индекс только если навигация была успешна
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

  Widget _buildCenterAdd(int index, int currentSelected) {
    final isSelected = currentSelected == index;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(50),
        onTap: () {
          final wasNavigated = _navigateToScreen(index);
          // Обновляем индекс только если навигация была успешна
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
              _buildNavItem(shoppingCartAsset, 3, _selectedIndex),
              _buildNavItem(messageIconAsset, 4, _selectedIndex),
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
        // Домик: возвращаемся к уже открытой главной, а не
        // подменяем этот экран второй её копией (16.12.2026).
        perejtiPoMenyu(context, routeName, glavnaya: true);
        break;
      case 1:
        routeName = FullCategoryScreen.routeName;
        perejtiPoMenyu(context, routeName, podmenoy: true);
        break;
      case 2:
        routeName = CategorySelectionScreen.routeName;
        perejtiPoMenyu(context, routeName, podmenoy: true);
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
        perejtiPoMenyu(context, routeName, podmenoy: true);
        break;
      case 4:
        routeName = MessagesPage.routeName;
        perejtiPoMenyu(context, routeName, podmenoy: true);
        break;
      case 5:
        routeName = ProfileDashboard.routeName;
        perejtiPoMenyu(context, routeName, podmenoy: true);
        break;
      case 6:
        // Свой магазин. Экрану нужны имя, аватарка и id продавца, поэтому
        // открывается своим маршрутом, а не по имени.
        //
        // Если человек уже стоит на своей витрине, второй такой же экран
        // сверху не открываем.
        if (!_isOwnProfile) {
          openMyStore(context);
        }

        return true;
      default:
        return false;
    }

    return true; // Навигация успешна
  }

  /// Вспомогательный метод для безопасного отображения аватара продавца
  /// Поддерживает: сетевые изображения (PNG, JPG), локальные ассеты и SVG файлы
  /// При ошибке загрузки сетевого изображения показывает дефолтную SVG аватарку
  Widget _buildSellerAvatar(String? avatarUrl) {
    final defaultAvatar = 'assets/profile_dashboard/default-photo.svg';

    // Если нет аватарки или URL пуст - показываем дефолтную SVG
    if (avatarUrl == null || avatarUrl.isEmpty) {
      return _buildDefaultAvatarContainer();
    }

    // Для SVG файлов используем SvgPicture
    if (avatarUrl.endsWith('.svg')) {
      return Container(
        width: 76,
        height: 76,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: formBackground,
        ),
        child: ClipOval(
          child: SvgPicture.asset(
            avatarUrl,
            fit: BoxFit.cover,
            placeholderBuilder: (context) => Container(
              color: formBackground,
            ),
          ),
        ),
      );
    }

    // Для сетевых изображений с fallback на дефолтную аватарку
    if (avatarUrl.startsWith('http')) {
      return ClipOval(
        child: SizedBox(
          width: 76,
          height: 76,
          child: Image.network(
            avatarUrl,
            fit: BoxFit.cover,
            errorBuilder: (context, error, stackTrace) {
              log.w('❌ Failed to load avatar from: $avatarUrl, using default');
              return _buildDefaultAvatarContainer();
            },
            loadingBuilder: (context, child, loadingProgress) {
              if (loadingProgress == null) return child;
              return Container(
                color: formBackground,
                child: Center(
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      Colors.grey.shade600,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      );
    }

    // Для локальных растровых изображений (PNG, JPG)
    return ClipOval(
      child: SizedBox(
        width: 76,
        height: 76,
        child: Image.asset(
          avatarUrl,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) {
            log.w('❌ Failed to load local avatar from: $avatarUrl, using default');
            return _buildDefaultAvatarContainer();
          },
        ),
      ),
    );
  }

  /// Вспомогательный метод для отображения дефолтной аватарки
  Widget _buildDefaultAvatarContainer() {
    const defaultAvatar = 'assets/profile_dashboard/default-photo.svg';
    return Container(
      width: 76,
      height: 76,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: formBackground,
      ),
      child: ClipOval(
        child: SvgPicture.asset(
          defaultAvatar,
          fit: BoxFit.cover,
          placeholderBuilder: (context) => Container(
            color: formBackground,
          ),
        ),
      ),
    );
  }
}