import 'dart:async';
// ============================================================
// "Виджет: Главная страница приложения"
// ============================================================

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../constants.dart';
import '../widgets/components/lidle_title_spans.dart';
import '../models/home_models.dart';
import '../widgets/components/header.dart';
import '../widgets/components/search_bar.dart' as custom_widgets;
import '../widgets/cards/category_card.dart';
import '../widgets/cards/listing_card.dart';
import '../widgets/skeletons/category_card_skeleton.dart';
import '../widgets/skeletons/listing_card_skeleton.dart';
import '../widgets/navigation/bottom_navigation.dart';
import '../blocs/listings/listings_bloc.dart';
import '../blocs/listings/listings_state.dart';
import '../blocs/listings/listings_event.dart';
import '../core/config/app_config.dart';
import '../blocs/navigation/navigation_bloc.dart';
import '../blocs/navigation/navigation_state.dart';
import '../blocs/navigation/navigation_event.dart';
import '../blocs/auth/auth_bloc.dart';
import '../blocs/auth/auth_state.dart';
import '../pages/filters_screen.dart';
import '../pages/full_category_screen/full_category_screen.dart';
import '../pages/full_category_screen/real_estate_listings_screen.dart';
import 'profile_menu/profile_menu_screen.dart';
import '../pages/auth/sign_in_screen.dart';
import '../main.dart'; // Для доступа к routeObserver
import 'package:lidle/widgets/components/favorite_heart.dart';
import 'package:lidle/core/logger.dart';
import 'package:lidle/services/companies_search_service.dart';
import 'package:lidle/services/token_service.dart';
import 'package:lidle/services/wishlist_service.dart';
import 'package:lidle/widgets/components/custom_error_snackbar.dart';
import 'package:lidle/pages/full_category_screen/seller_profile_screen.dart';
import 'package:lidle/widgets/map/map_preview_card.dart';
import 'package:lidle/widgets/share/okno_podelitsya.dart';
import 'package:lidle/pages/scanner/pokupka_skanerom.dart';
import 'package:lidle/features/cart/presentation/pages/cart_screen.dart';

/// `HomePage` - это StatefulWidget, который отображает главную страницу
/// приложения с использованием Bloc для управления состоянием.
class HomePage extends StatefulWidget {
  /// Конструктор для `HomePage`.
  const HomePage({super.key});

  static const String routeName = '/home'; // Добавлена константа routeName

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> 
    with WidgetsBindingObserver, RouteAware, AutomaticKeepAliveClientMixin {
  /// Контроллер для сохранения позиции скролла
  late ScrollController _scrollController;
  
  /// Глобальное хранилище позиции скролла
  static double _globalScrollPosition = 0.0;
  
  /// Защита от двойного клика на кнопку поделиться
  bool _isShareInProgress = false;
  
  /*
   * Пауза между догрузками страниц при прокрутке.
   *
   * Было три секунды. Человек долистывал до конца и ждал: объявления
   * будто кончились, хотя они просто ещё не пришли. Секунды достаточно,
   * чтобы не сыпать запросами, и незаметно при листании (14.12.2026).
   */
  static const Duration _loadMoreDebounce = Duration(seconds: 1);
  
  /// Время последней загрузки следующей страницы
  DateTime? _lastLoadMoreTime;

  /// Следит за прокруткой после возврата с объявления (задача 116).
  Timer? _vozvratProkrutki;

  /*
   * ЛЕНТА, КОТОРУЮ ЧЕЛОВЕК ВИДЕЛ, КОГДА УХОДИЛ (задача 116, 14.12.2026).
   *
   * Храним её ЗДЕСЬ, на экране, а не только в блоке. Блок запоминает
   * последнее состояние ленты, какое бы оно ни было, а на этом же блоке
   * работают и другие экраны: пока человек смотрел объявление, в блок
   * успевала лечь короткая лента, и возврат доставал её вместо полной.
   * В логе это и было видно: «в ленте 12 объявлений», а прокрутка стояла
   * на 4352 точках.
   *
   * Экран же знает ровно то, что показывал сам.
   */
  static ListingsLoaded? _lentaPriUhode;

  /// 💾 Сохранять страницу в памяти при навигации
  @override
  bool get wantKeepAlive => true;

  /// Ключ блока карты: живёт столько же, сколько экран.
  final GlobalKey _klyuchKarty = GlobalKey();

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);
    
    // Инициализируем ScrollController
    _scrollController = ScrollController();
    
    // 🔄 Кеширование: загружаем данные только если их ещё нет и нет ошибок
    final currentState = context.read<ListingsBloc>().state;

    // 🚀 ОПТИМИЗАЦИЯ: Отложить загрузку после отрисовки UI
    // Это позволяет показать скелетоны немедленно вместо замороженного экрана
    if (currentState is ListingsInitial || currentState is ListingsError) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        context.read<ListingsBloc>().add(LoadListingsEvent());
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    
    // 📍 Подписываемся на RouteObserver для отслеживания маршрутов
    routeObserver.subscribe(this, ModalRoute.of(context) as PageRoute<dynamic>);
    
    // Восстанавливаем позицию скролла при возврате на эту страницу
    _vernutProkrutku();
  }

  @override
  void deactivate() {
    // Отписываемся от RouteObserver при деактивации
    routeObserver.unsubscribe(this);
    super.deactivate();
  }

  @override
  void didPopNext() {
    // Вызывается когда экран вернулся на передний план (Navigator.pop был вызван)
    super.didPopNext();
    // log.d('⬅️ Вернулись на HomePage');

    final bloc = context.read<ListingsBloc>();

    // ПОИСК НЕ ТЕРЯЕМ (11.11.2026).
    //
    // Было так: человек искал «дом», открывал объявление, возвращался назад и
    // видел обычную ленту, хотя слово в строке поиска осталось. Причина ниже:
    // возврат восстанавливает ленту из кэша и просит её обновить, а про
    // поиск не знает ничего.
    //
    // Если выдача ещё цела, не трогаем её вовсе. Если нет, повторяем поиск, а
    // не подменяем его лентой.
    final activeSearch = _searchQuery.trim();

    if (activeSearch.isNotEmpty) {
      if (bloc.state is! ListingsSearchResults) {
        // Карточка объявления работает на этом же блоке и, открываясь,
        // затирает выдачу своим состоянием. Поэтому берём её из блока
        // целиком, а не просим сервер заново: иначе человек видит скелетон,
        // потом чужую ленту и только через секунду свои результаты.
        final saved = bloc.lastSearchState;

        if (saved != null && saved.query.trim() == activeSearch) {
          bloc.emit(saved);
        } else {
          bloc.add(SearchListingsEvent(query: activeSearch));
        }
      }

      _vernutProkrutku();

      return;
    }

    /*
     * ЛЕНТА ВОЗВРАЩАЕТСЯ ТОЙ ЖЕ, ЧТО БЫЛА (задача 116, 14.12.2026).
     *
     * Было так: возврат поднимал ленту ИЗ КЕША, а в кеш попадает только
     * первая порция объявлений, догруженные страницы туда не пишутся.
     * Человек долистывал до сотни объявлений, открывал одно, возвращался,
     * и лента оказывалась вдвое короче. Дальше мы просили прокрутку встать
     * на прежнее место, а вставать там было уже не на что: прокрутка
     * упиралась в новый конец списка, и человека выбрасывало наверх.
     *
     * Вдобавок через полсекунды уходил запрос за свежей лентой, и она
     * снова менялась под ногами.
     *
     * Теперь блок держит последнее показанное состояние ленты целиком, со
     * всеми догруженными страницами. Возврат поднимает его как есть, без
     * похода на сервер, и прокрутка встаёт ровно туда, где человек был.
     *
     * За свежестью идём только если показывать нечего.
     */
    final sejchas = bloc.state;
    final dlinaSejchas =
        sejchas is ListingsLoaded ? sejchas.listings.length : 0;

    // Берём ту ленту, которую сами же показывали. Если её нет, подойдёт
    // последняя, какую помнит блок.
    final savedFeed = _lentaPriUhode ?? bloc.lastFeedState;

    if (savedFeed != null) {
      // Возвращаем, если на экране сейчас НЕ лента или она короче прежней.
      // Короче значит, что её кто-то подменил, пока человек смотрел
      // объявление, и прокрутке просто некуда будет встать.
      if (sejchas is! ListingsLoaded ||
          dlinaSejchas < savedFeed.listings.length) {
        bloc.emit(savedFeed);
      }

      _vernutProkrutku();

      return;
    }

    // 🟢 СЛОЙ 1: Восстанавливаем ИЗ КЕША (если доступны данные)
    // Даже если API не отвечает, пользователь видит кешированные данные
    final cachedState = bloc.restoreCachedData();
    
    if (cachedState != null) {
      // ✅ Есть кеш - восстанавливаем сразу (избегаем состояния ListingsLoading)
      // log.d('✅ Восстановлены кешированные данные');
      bloc.emit(cachedState);
      
      // 🔄 Помимо восстановления из кеша, стараемся загрузить свежие данные в фоне
      // Через небольшую задержку, чтобы дать UI отрисоваться
      WidgetsBinding.instance.addPostFrameCallback((_) {
        Future.delayed(const Duration(milliseconds: 500), () {
          // Отправляем событие загрузки в фоне БЕЗ forceRefresh
          // Это позволит BLoC загружать фазу 2 в фоне, если данные устарели
          bloc.add(LoadListingsEvent());
        });
      });
    } else {
      // ❌ Нет кеша - проверяем текущее состояние
      final currentState = bloc.state;
      
      if (currentState is ListingsLoading) {
        log.w('⚠️ ListingsBloc ещё загружает (нет кеша)');
      } else if (currentState is ListingsError) {
        log.w('⚠️ ListingsBloc в состоянии ошибки (нет кеша)');
        // Попытаемся перезагрузить
        WidgetsBinding.instance.addPostFrameCallback((_) {
          bloc.add(LoadListingsEvent());
        });
      }
    }
    
    // 📍 Восстанавливаем позицию скролла
    _vernutProkrutku();
  }

  /*
   * ВОЗВРАТ ПРОКРУТКИ НА ПРЕЖНЕЕ МЕСТО (задача 116, 14.12.2026).
   *
   * Одного прыжка после первого кадра мало. Список строится лениво, и на
   * первом кадре его высота ещё меньше настоящей: прыжок зажимается по
   * текущему концу списка, и человек оказывается не там, где был.
   *
   * Поэтому пробуем трижды, с паузами, и каждый раз не дальше конца
   * списка. Как только попали куда просили, прекращаем.
   */
  void _vernutProkrutku() {
    if (_globalScrollPosition <= 0) return;

    final cel = _globalScrollPosition;

    _vozvratProkrutki?.cancel();

    var popytok = 0;

    void proverit() {
      popytok++;

      if (!mounted || !_scrollController.hasClients) return;

      /*
       * ЧЕЛОВЕК УЖЕ ЛИСТАЕТ САМ: ОТСТУПАЕМ (15.12.2026).
       *
       * Нашёл Саша: он возвращался на главную системной кнопкой «назад» и
       * сразу тянул ленту, а она «застревала», и приходилось дёргать её
       * несколько раз.
       *
       * Причина была здесь. Три секунды после возврата мы возвращали
       * прокрутку на запомненное место, если она ушла больше чем на
       * полсотни точек. Палец у экрана уже был, человек тянул, уходил
       * дальше полусотни, и мы честно дёргали ленту обратно под его
       * пальцем.
       *
       * Поэтому как только список двигает человек, а не мы, подгонку
       * прекращаем совсем: своё место он уже нашёл сам.
       */
      final napravlenie = _scrollController.position.userScrollDirection;

      if (napravlenie != ScrollDirection.idle) {
        _vozvratProkrutki?.cancel();

        return;
      }

      final predel = _scrollController.position.maxScrollExtent;
      final seychas = _scrollController.position.pixels;
      final kuda = cel > predel ? predel : cel;

      // Ушли от нужного места больше чем на полсотни точек: ставим обратно.
      // Полсотни, а не ноль, чтобы не мешать человеку, который уже листает
      // сам.
      if ((seychas - kuda).abs() > 50) {
        _scrollController.jumpTo(kuda);
      }

    }

    /*
     * СЛЕДИМ ДВЕ СЕКУНДЫ, А НЕ ОДИН РАЗ.
     *
     * Список строится лениво, данные догружаются, и состояние ленты может
     * прийти ещё раз уже после возврата. Любая такая перестройка роняет
     * прокрутку в начало, и один прыжок после первого кадра её не держит.
     *
     * Поэтому проверяем каждые 120 миллисекунд в течение двух секунд и
     * возвращаем, если нас опять унесло. Человеку это не мешает: пока он
     * сам не тронул список, он стоит там же, а если тронул, расхождение
     * меньше полусотни точек и мы ничего не делаем.
     */
    _vozvratProkrutki = Timer.periodic(
      const Duration(milliseconds: 120),
      (t) {
        // Окно подгонки сокращено с трёх секунд примерно до полутора
        // (15.12.2026): дольше держать ленту незачем, а мешать человеку
        // тем дольше, чем дольше окно.
        if (!mounted || popytok > 12) {
          t.cancel();

          return;
        }

        /*
         * ЛЕНТУ НЕ ДАЁМ ПОДМЕНИТЬ, ПОКА ВОЗВРАЩАЕМСЯ (задача 116).
         *
         * Короткая лента приходит уже ПОСЛЕ возврата: в журнале это видно
         * как «Лента укоротилась: было 60, стало 12». Прокрутка в этот
         * момент честно встаёт на место, а вставать уже некуда, и человека
         * выносит наверх.
         *
         * Поэтому полторы секунды после возврата держим свою ленту: пришло
         * что-то короче, ставим обратно. Окно общее с подгонкой прокрутки:
         * как только человек тронул ленту сам, оба перестают работать.
         */
        final svoya = _lentaPriUhode;

        if (svoya != null && mounted) {
          final sejchas = context.read<ListingsBloc>().state;

          final korotkaya = sejchas is! ListingsLoaded ||
              sejchas.listings.length < svoya.listings.length;

          if (korotkaya) {
            context.read<ListingsBloc>().emit(svoya);
          }
        }

        proverit();
      },
    );

    WidgetsBinding.instance.addPostFrameCallback((_) => proverit());
  }

  /*
   * Уходим с экрана: запоминаем, где человек стоял (задача 116).
   *
   * Раньше это делала только карточка объявления, через `onBeforeNavigate`.
   * Но с главной уходят и по другим кнопкам, и тогда позиция оставалась от
   * прошлого раза.
   */
  @override
  void didPushNext() {
    super.didPushNext();

    if (_scrollController.hasClients) {
      _globalScrollPosition = _scrollController.position.pixels;
    }

    final sostoyanie = context.read<ListingsBloc>().state;

    if (sostoyanie is ListingsLoaded && sostoyanie.listings.isNotEmpty) {
      _lentaPriUhode = sostoyanie;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Сохраняем позицию скролла перед паузой
    if (state == AppLifecycleState.paused) {
      if (_scrollController.hasClients) {
        _globalScrollPosition = _scrollController.position.pixels;
        log.d('💾 Сохранена позиция скролла при паузе: $_globalScrollPosition');
      }
    }
  }

  @override
  void dispose() {
    _vozvratProkrutki?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    
    // 💾 Сохраняем позицию скролла в глобальной переменной
    if (_scrollController.hasClients) {
      _globalScrollPosition = _scrollController.position.pixels;
      log.d('💾 Сохранена глобальная позиция скролла при dispose: $_globalScrollPosition');
    }
    _scrollController.dispose();
    super.dispose();
  }

  /// Что сейчас введено в поиске. Нужно, чтобы обновление ленты не сбрасывало
  /// поиск: в строке осталось слово, а выдача менялась на обычную ленту
  /// (24.09.2026).
  String _searchQuery = '';

  /// Метод для обработки pull-to-refresh.
  /// Перезагружает данные объявлений и категорий с флагом forceRefresh=true.
  Future<void> _onRefresh() async {
    final query = _searchQuery.trim();

    if (query.isNotEmpty) {
      // В поиске что-то введено: повторяем поиск, а не возвращаем ленту.
      context.read<ListingsBloc>().add(SearchListingsEvent(query: query));
    } else {
      context.read<ListingsBloc>().add(LoadListingsEvent(forceRefresh: true));
    }

    // Небольшая задержка для имитации загрузки и показа индикатора
    await Future.delayed(const Duration(seconds: 1));
  }

  /// Открыть сканер покупок.
  ///
  /// ВОЗВРАЩАЕТ, ЧТО ДЕЛАТЬ ДАЛЬШЕ. Человек нажал «В корзину», значит ведём
  /// его туда. Товар не нашёлся и он захотел поискать по названию, значит
  /// подставляем код в строку поиска: может быть, тот же товар есть под
  /// другим именем.
  Future<void> _otkrytSkaner() async {
    final itog = await PokupkaSkanerom.otkryt(context);

    if (itog == null || !mounted) return;

    if (itog == 'cart') {
      Navigator.pushNamed(context, CartScreen.routeName);

      return;
    }

    setState(() => _searchQuery = itog);

    context.read<ListingsBloc>().add(SearchListingsEvent(query: itog));
  }

  /// Метод для поделиться приложением.
  /// Открывает системное меню поделиться с текстом приложения и ссылкой.
  Future<void> _shareApp() async {
    _isShareInProgress = true;
    try {
      /*
       * СВОЁ ОКНО ВМЕСТО СИСТЕМНОГО (задача 133, 30.12.2026).
       *
       * Карточки здесь нет, это приглашение в приложение: внутрь Лидле
       * уйдёт обычное сообщение со ссылкой. Зато знакомого, который уже
       * здесь, можно позвать прямо из переписки.
       */
      await OknoPodelitsya.pokazat(
        context,
        tekst: 'Присоединяйся к ЛИДЛЕ!\n\n'
            'Удобный маркетплейс для покупки и продажи автомобилей, '
            'недвижимости и товаров.\n\n'
            '${AppConfig().websiteUrl}',
        tekstVnutr: 'Присоединяйся к ЛИДЛЕ',
        ssylka: AppConfig().websiteUrl,
      );
    } catch (e) {
      // Обработка ошибок при поделиться
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Не удалось поделиться приложением'),
          duration: Duration(seconds: 2),
        ),
      );
    } finally {
      // Даём небольшую задержку перед сбросом флага
      await Future.delayed(const Duration(milliseconds: 500));
      _isShareInProgress = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context); // 💾 Требуется для AutomaticKeepAliveClientMixin
    return BlocBuilder<AuthBloc, AuthState>(
      builder: (context, authState) {
        // Если пользователь не авторизован, показываем экран входа
        return BlocListener<NavigationBloc, NavigationState>(
          listener: (context, state) {
            /*
             * «НА ГЛАВНУЮ» ОТСЮДА НЕ ВЫПОЛНЯЕМ (16.12.2026).
             *
             * Мы и так на главной. Старый обработчик делал
             * `pushReplacementNamed('/')`, то есть создавал ЕЩЁ ОДНУ
             * главную поверх прежней. Прежняя при этом оставалась жить, со
             * своей лентой, своими подписками и своей нативной картой.
             *
             * В журнале это видно как три подряд «Блок карты создан» без
             * единого «уничтожен». Отсюда и замирания, и вылеты.
             */
            if (state is NavigationToHome) return;

            if (state is NavigationToProfile ||
                state is NavigationToFavorites ||
                state is NavigationToAddListing ||
                state is NavigationToMyPurchases ||
                state is NavigationToMessages ||
                state is NavigationToSignIn) {
              context.read<NavigationBloc>().executeNavigation(context);
            }
          },
          child: BlocBuilder<NavigationBloc, NavigationState>(
            builder: (context, navigationState) {
              return BlocBuilder<ListingsBloc, ListingsState>(
                builder: (context, listingsState) {
                  return Scaffold(
                    extendBody: true,
                    /*
                     * КЛАВИАТУРА НЕ ТРОГАЕТ ЛЕНТУ (23.12.2026).
                     *
                     * Человек набирал слово в поиске, и приложение вставало
                     * намертво: Android показывал «LIDLE isn't responding».
                     * Поймала Анна на слове «стеллажи».
                     *
                     * Причина в том, что клавиатура уменьшает видимую часть
                     * экрана, а главная при этом пересчитывает ВСЮ ленту: она
                     * лежит в прокрутке одним куском, и карточки в ней живут
                     * все сразу, до двух сотен, вместе с блоком карты. Каждое
                     * появление клавиатуры заставляло пересобрать их заново, и
                     * главный поток не успевал ответить системе.
                     *
                     * Лента от клавиатуры и не должна меняться: строка поиска
                     * стоит наверху, клавиатура её не закрывает.
                     */
                    resizeToAvoidBottomInset: false,
                    backgroundColor: primaryBackground,
                    body: SafeArea(
                      bottom: false,
                      child: Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(
                              bottom: 10,
                              right: 23,
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                const Header(),
                                Padding(
                                  padding: const EdgeInsets.only(top: 10.0),
                                  child: GestureDetector(
                                    onTap: () {
                                      // Защита от двойного клика
                                      if (_isShareInProgress) return;
                                      
                                      // Разрешаем делиться приложением всем пользователям
                                      _shareApp();
                                    },
                                    child: SvgPicture.asset(
                                      'assets/home_page/share_outlined.svg',
                                      width: 24,
                                      height: 24,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(
                              left: 7.0,
                              right: 11.0,
                            ),
                            child: custom_widgets.SearchBarWidget(
                              // Сканер покупок (просьба Александра
                              // 31.12.2026): собрать корзину в настоящем
                              // магазине, наводя камеру на ценники.
                              onBarcodePressed: _otkrytSkaner,
                              onSearchChanged: (query) {
                                _searchQuery = query;

                                if (query.isNotEmpty) {
                                  context.read<ListingsBloc>().add(
                                    SearchListingsEvent(query: query),
                                  );
                                } else {
                                  context.read<ListingsBloc>().add(
                                    ResetFiltersEvent(),
                                  );
                                }
                              },
                              onSettingsPressed: () async {
                                // Проверяем авторизацию перед фильтрами
                                if (authState is! AuthAuthenticated) {
                                  Navigator.pushNamed(
                                    context,
                                    SignInScreen.routeName,
                                  );
                                  return;
                                }
                                /*
                                 * Поисковое слово уезжает в фильтры
                                 * (задача 100, 04.12.2026): человек искал
                                 * «квартиры», значит раздел подставится
                                 * сам, а не будет спрошен заново.
                                 */
                                await Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => FiltersScreen(
                                      query: _searchQuery.trim().isEmpty
                                          ? null
                                          : _searchQuery.trim(),
                                    ),
                                  ),
                                );
                              },
                              onMenuPressed: () {
                                // Проверяем авторизацию перед профилем
                                if (authState is! AuthAuthenticated) {
                                  Navigator.pushNamed(
                                    context,
                                    SignInScreen.routeName,
                                  );
                                } else {
                                  Navigator.pushNamed(
                                    context,
                                    ProfileMenuScreen.routeName,
                                  );
                                }
                              },
                            ),
                          ),
                          Expanded(
                            child: RefreshIndicator(
                              onRefresh: _onRefresh,
                              color: accentColor,
                              backgroundColor: formBackground,
                              child: NotificationListener<ScrollNotification>(
                                onNotification: (ScrollNotification scrollInfo) {
                                  /*
                                   * ЗАПРОС СТРАНИЦЫ ПОСЛЕ КАДРА, А НЕ ВНУТРИ
                                   * НЕГО (23.12.2026).
                                   *
                                   * Отсюда мы просим у блока следующую
                                   * страницу, а блок тут же отвечает новым
                                   * состоянием, и экран начинает
                                   * перестраиваться прямо посреди
                                   * раскладки. Flutter на это ругается
                                   * «Build scheduled during frame», а
                                   * вдобавок каждое такое событие стоит
                                   * лишней пересборки всей ленты.
                                   *
                                   * Ждём конца кадра: сама проверка
                                   * остаётся прежней, меняется только
                                   * момент, в который уходит событие.
                                   */
                                  void poprositStranicu(dynamic sobytie) {
                                    WidgetsBinding.instance
                                        .addPostFrameCallback((_) {
                                      if (!mounted) return;

                                      context.read<ListingsBloc>().add(sobytie);
                                    });
                                  }

                                  // 🔍 Проверяем достигнут ли конец списка
                                  // Используем небольшой threshold (50px) вместо точного == для надежности
                                  final isNearEnd = scrollInfo.metrics.pixels >=
                                      (scrollInfo.metrics.maxScrollExtent - 100);

                                  if (isNearEnd) {
                                    final state = context.read<ListingsBloc>().state;
                                    
                                    // Поисковая выдача листается так же, как
                                    // лента (11.11.2026). Раньше поиск брал
                                    // только первую страницу и упирался в
                                    // конец, хотя на сайте выдача полная.
                                    if (state is ListingsSearchResults) {
                                      final now = DateTime.now();
                                      final shouldLoadMore =
                                          _lastLoadMoreTime == null ||
                                              now.difference(_lastLoadMoreTime!) >=
                                                  _loadMoreDebounce;

                                      if (state.hasMore &&
                                          !state.isLoadingMore &&
                                          shouldLoadMore) {
                                        _lastLoadMoreTime = now;
                                        poprositStranicu(
                                          const LoadMoreSearchResultsEvent(),
                                        );
                                      }

                                      return false;
                                    }

                                    if (state is ListingsLoaded) {
                                      // Спрашиваем у состояния, есть ли ещё
                                      // что добирать. Раньше здесь стояло
                                      // «меньше 500 штук», и когда лента
                                      // упиралась в потолок, экран каждые три
                                      // секунды перезапрашивал одну и ту же
                                      // страницу впустую.
                                      final canLoadMore = state.hasMore &&
                                          state.listings.length <
                                              ListingsBloc.homeFeedLimit;

                                      // ⏱️ Добавляем дебоунс на загрузку (минимум 3 секунды между запросами)
                                      final now = DateTime.now();
                                      final shouldLoadMore = _lastLoadMoreTime == null ||
                                          now.difference(_lastLoadMoreTime!) >= _loadMoreDebounce;
                                      
                                      if (canLoadMore && shouldLoadMore) {
                                        log.d('📥 Конец достигнут, загружаем еще... (текущих: ${state.listings.length})');
                                        _lastLoadMoreTime = now;
                                        poprositStranicu(LoadNextPageEvent());
                                      }
                                    }
                                  }
                                  return false;
                                },
                                child: PageStorage(
                                  bucket: PageStorageBucket(),
                                  /*
                                   * ЛЕНТА СТРОИТСЯ ПО МЕРЕ ПРОКРУТКИ
                                   * (23.12.2026).
                                   *
                                   * Было: обычная прокрутка с колонкой
                                   * внутри, а карточки в ней жили ВСЕ сразу,
                                   * до двух сотен. Любое движение экрана,
                                   * хоть появление клавиатуры, хоть приход
                                   * новой страницы, заставляло пересобрать
                                   * их все, и приложение вставало намертво.
                                   * Поймала Анна на слове «стеллажи».
                                   *
                                   * Стало: та же прокрутка, но собранная из
                                   * кусков, и сетка карточек создаёт только
                                   * то, что человек вот-вот увидит.
                                   *
                                   * ПОВЕДЕНИЕ НЕ МЕНЯЕТСЯ. Порядок блоков
                                   * тот же: разделы, карта, лента. Подгрузка
                                   * следующих страниц та же, возврат на
                                   * прежнее место тот же, вся лента так же
                                   * листается до конца.
                                   */
                                  child: CustomScrollView(
                                    key: const PageStorageKey<String>('home_page_scroll'),
                                    controller: _scrollController,
                                    physics: const AlwaysScrollableScrollPhysics(),
                                    slivers: [
                                      /*
                                       * РАЗДЕЛЫ ПРЯЧУТСЯ НА ВРЕМЯ ПОИСКА
                                       * (задача 105, 08.12.2026).
                                       *
                                       * Человек начал искать сам, значит
                                       * подсказывать ему разделы уже
                                       * поздно: «Предложения на ЛИДЛЕ» с
                                       * каруселью только отодвигают вниз
                                       * то, ради чего он сюда пришёл.
                                       *
                                       * Не рывком, а съездом вверх, под
                                       * строку поиска: блок сжимается от
                                       * нижнего края, поэтому выглядит
                                       * так, будто уезжает под неё.
                                       */
                                      SliverToBoxAdapter(
                                        child: AnimatedSize(
                                          duration:
                                              const Duration(milliseconds: 220),
                                          curve: Curves.easeOut,
                                          alignment: Alignment.bottomCenter,
                                          child: _searchQuery.trim().isEmpty
                                              ? _buildCategoriesSection(
                                                  listingsState,
                                                  authState,
                                                )
                                              : const SizedBox(
                                                  width: double.infinity,
                                                  height: 0,
                                                ),
                                        ),
                                      ),

                                      /*
                                       * Карта объявлений (задача 100,
                                       * 03.12.2026).
                                       *
                                       * Стоит между разделами и лентой:
                                       * человек сначала видит, ЧТО есть
                                       * рядом, и только потом листает
                                       * список. Поиск с этого же экрана
                                       * сужает карту, пустой показывает
                                       * всю площадку.
                                       */
                                      // Ключ закрепляет блок карты за своим
                                      // состоянием (16.12.2026): без него
                                      // перестройка главной могла создать его
                                      // заново, а вместе с ним и нативную
                                      // карту, самый дорогой объект в
                                      // приложении.
                                      SliverToBoxAdapter(
                                        child: MapPreviewCard(
                                          key: _klyuchKarty,
                                          query: _searchQuery,
                                          otkuda: 'главная',
                                        ),
                                      ),

                                      ..._lentaSliverami(
                                        listingsState,
                                        authState,
                                      ),
                                      const SliverToBoxAdapter(
                                        child: SizedBox(height: 10),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    bottomNavigationBar: BottomNavigation(
                      onItemSelected: (index) {
                        // Авторизация проверяется внутри BottomNavigation
                        if (index == 3) {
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
                  );
                },
              );
            },
          ),
        );
      },
    );
  }

  /// Приватный метод для построения секции категорий.
  /// Включает заголовок "Предложения на LIDLE", кнопку "Смотреть все"
  /// и горизонтальный список карточек категорий.
  Widget _buildCategoriesSection(ListingsState state, AuthState authState) {
    // Обработка ListingsInitial - показываем skeleton loading
    if (state is ListingsInitial) {
      return Column(
        children: [
          Padding(
            /*
             * ПОЛЯ КАК У ЗАГРУЖЕННОГО БЛОКА (задача 105, 08.12.2026).
             *
             * Скелетон стоял с полями 12 и 15, а живой заголовок с 12, 25,
             * 10 и 10. Из-за этого при загрузке экран дёргался: заголовок
             * подпрыгивал, карусель уезжала вверх, и всё это на глазах.
             * Скелетон обязан занимать РОВНО столько же места, сколько
             * займёт содержимое, иначе он не успокаивает, а дёргает.
             */
            padding: const EdgeInsets.only(
              left: 12,
              right: 25,
              top: 10,
              bottom: 10,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text.rich(
                    TextSpan(children: getCategoriesTitleSpans()),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                TextButton(
                  onPressed: () {},
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text(
                    viewAll,
                    style: TextStyle(
                      color: activeIconColor,
                      fontSize: 16,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 5.0),
            child: SizedBox(
              height: 85,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: 6,
                itemBuilder: (context, index) {
                  return const CategoryCardSkeleton();
                },
              ),
            ),
          ),
        ],
      );
    }

    if (state is ListingsLoading) {
      return Column(
        children: [
          Padding(
            /*
             * ПОЛЯ КАК У ЗАГРУЖЕННОГО БЛОКА (задача 105, 08.12.2026).
             *
             * Скелетон стоял с полями 12 и 15, а живой заголовок с 12, 25,
             * 10 и 10. Из-за этого при загрузке экран дёргался: заголовок
             * подпрыгивал, карусель уезжала вверх, и всё это на глазах.
             * Скелетон обязан занимать РОВНО столько же места, сколько
             * займёт содержимое, иначе он не успокаивает, а дёргает.
             */
            padding: const EdgeInsets.only(
              left: 12,
              right: 25,
              top: 10,
              bottom: 10,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text.rich(
                    TextSpan(children: getCategoriesTitleSpans()),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                TextButton(
                  onPressed: () {},
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text(
                    viewAll,
                    style: TextStyle(
                      color: activeIconColor,
                      fontSize: 16,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 5.0),
            child: SizedBox(
              height: 85,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: 6, // Показываем 6 skeleton карточек
                itemBuilder: (context, index) {
                  return const CategoryCardSkeleton();
                },
              ),
            ),
          ),
        ],
      );
    }

    // Не загрузилось — показываем ТО ЖЕ, что при загрузке (16.09.2026).
    //
    // Красный восклицательный знак с кнопкой «Повторить» человек видел чаще,
    // чем саму главную. Он всё равно ничего не чинит этой кнопкой: связь
    // возвращается сама, а приложение теперь повторяет попытку само, с
    // нарастающей паузой. Поэтому здесь скелетоны и одна спокойная строка
    // внизу, без красного.
    if (state is ListingsError) {
      return Column(
        children: [
          Padding(
            /*
             * ПОЛЯ КАК У ЗАГРУЖЕННОГО БЛОКА (задача 105, 08.12.2026).
             *
             * Скелетон стоял с полями 12 и 15, а живой заголовок с 12, 25,
             * 10 и 10. Из-за этого при загрузке экран дёргался: заголовок
             * подпрыгивал, карусель уезжала вверх, и всё это на глазах.
             * Скелетон обязан занимать РОВНО столько же места, сколько
             * займёт содержимое, иначе он не успокаивает, а дёргает.
             */
            padding: const EdgeInsets.only(
              left: 12,
              right: 25,
              top: 10,
              bottom: 10,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text.rich(
                    TextSpan(children: getCategoriesTitleSpans()),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 5.0),
            child: SizedBox(
              height: 85,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: 6,
                itemBuilder: (context, index) {
                  return const CategoryCardSkeleton();
                },
              ),
            ),
          ),
          const _WaitingForConnection(),
          const SizedBox(height: 12),
        ],
      );
    }

    final categories = (state is ListingsLoaded)
        ? state.categories
        : (state is ListingsSearchResults)
        ? state.categories
        : <Category>[];

    // Отфильтруем категории, исключив служебную карточку «Смотреть все».
    //
    // Раньше здесь стояла проверка по словам в названии, и она выбрасывала
    // из списка настоящий каталог «Работа и вакансии ВСЕХ сфере
    // специальностях»: в слове «всех» есть подстрока «все». Опознаём
    // карточку по явному признаку.
    final filteredCategories = categories.where((cat) => !cat.isViewAll).toList();

    // Ограничиваем до 3 категорий
    final displayCategories = filteredCategories.length > 4
        ? filteredCategories.sublist(0, 4)
        : filteredCategories.toList();

    // Добавляем «Смотреть все» в конец, если карточка есть в исходном списке.
    final viewAllCategory = categories.firstWhere(
      (cat) => cat.isViewAll,
      orElse: () => Category(title: '', color: Colors.grey, imagePath: ''),
    );
    if (viewAllCategory.title.isNotEmpty) {
      displayCategories.add(viewAllCategory);
    }

    return AnimatedOpacity(
      opacity: displayCategories.isNotEmpty ? 1.0 : 0.5,
      duration: const Duration(milliseconds: 300),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.only(
              left: 12,
              right: 25,
              top: 10,
              bottom: 10,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text.rich(
                    TextSpan(children: getCategoriesTitleSpans()),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.pushNamed(
                    context,
                    FullCategoryScreen.routeName,
                  ),
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text(
                    viewAll,
                    style: TextStyle(
                      color: activeIconColor,
                      fontSize: 16,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ),
              ],
            ),
          ),
          // const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.only(bottom: 5.0),
            child: SizedBox(
              height: 85,
              child: displayCategories.isEmpty
                  ? Center(
                      child: Text(
                        'Категории не загружены',
                        style: TextStyle(color: Colors.grey[500], fontSize: 14),
                      ),
                    )
                  : ListView.builder(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      itemCount: displayCategories.length,
                      itemBuilder: (context, index) {
                        final category = displayCategories[index];
                        return AnimatedScale(
                          scale: 1.0,
                          duration: Duration(milliseconds: 200 + (index * 50)),
                          child: CategoryCard(
                            category: category,
                            onTap: () {
                              // Неавторизованный пользователь может просматривать
                              // категории. Отдельно обрабатываем только служебную
                              // карточку «Смотреть все»: по явному признаку, а не
                              // по словам в названии — иначе каталог со словом
                              // «всех» открывал бы не тот экран.
                              if (category.isViewAll) {
                                // log.d('📍 Navigating to FullCategoryScreen');
                                Navigator.pushNamed(
                                  context,
                                  FullCategoryScreen.routeName,
                                );
                              } else {
                                // log.d();

                                // Если это основной каталог, передаем catalogId
                                // Если это подкатегория, передаем categoryId
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (context) =>
                                        RealEstateListingsScreen(
                                          categoryId: category.isCatalog
                                              ? null
                                              : category.id,
                                          catalogId: category.isCatalog
                                              ? category.id
                                              : null,
                                          categoryName: category.title,
                                          catalogName: category.isCatalog ? category.title : null, // 🎯 Если это каталог, передаём его название
                                        ),
                                  ),
                                );
                              }
                            },
                          ),
                        );
                      },
                    ),
            ),
          ),
        ],
      ),
    );
  }

  /// Приватный метод для построения секции последних объявлений.
  /// Включает заголовок "Самое новое" и адаптивную сетку карточек объявлений.
  /// Подпись «лента по вашему городу» и кнопка сброса (задача 70).
  ///
  /// Город берётся из профиля, а человек мог указать его когда-то и забыть.
  /// Без подписи выдача выглядит просто странной: «почему у меня всё из
  /// Мариуполя». Сбрасывать надо там же, где виден результат, а не в глубине
  /// настроек, поэтому кнопка стоит прямо над лентой. На сайте она уже есть,
  /// и логика теперь одинаковая.
  /// Сердечко на карточке компании: подписка на магазин (24.09.2026).
  ///
  /// Хранится там же, где избранные магазины экрана «Моё избранное»
  /// (`/me/wishlist` с `user_id`), поэтому отмеченное здесь видно и там.
  Future<void> _toggleCompanyWishlist(CompanySearchItem company) async {
    final token = TokenService.currentToken;

    if (token == null || token.isEmpty) {
      SnackBarHelper.showAuthRequired(
        context,
        'Войдите в свой профиль, чтобы добавлять магазины в избранное',
      );

      return;
    }

    final wasAdded = company.isWishlisted;

    // Сердечко закрашиваем сразу, ответ сервера догоняет: иначе нажатие
    // выглядит как «не сработало».
    setState(() {
      company.isWishlisted = !wasAdded;
    });

    try {
      if (wasAdded) {
        final id = company.wishlistId;

        if (id != null) {
          await WishlistService.removeFromWishlist(advertId: id, token: token);
        }

        company.wishlistId = null;
      } else {
        final response = await WishlistService.addToWishlist(
          companyId: company.userId,
          token: token,
        );

        company.wishlistId = (response['wishlist_id'] as num?)?.toInt();
      }
    } catch (e) {
      log.e('❌ Избранное магазина: $e');

      if (mounted) {
        setState(() => company.isWishlisted = wasAdded);
      }
    }
  }

  /// Нажали на карточку компании в результатах поиска: открываем её витрину
  /// (задача 28, 24.09.2026).
  void _openCompany(CompanySearchItem company) {
    final url = company.image;

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SellerProfileScreen(
          sellerName: company.name,
          sellerAvatar: url != null && url.startsWith('http')
              ? NetworkImage(url) as ImageProvider
              : const AssetImage('assets/profile_dashboard/default-photo.svg'),
          sellerAvatarUrl: url,
          userId: '${company.userId}',
        ),
      ),
    );
  }

  /// Подпись над лентой: по какому городу она собрана и как это изменить.
  ///
  /// «Сбросить» больше не стирает город в профиле (24.09.2026): человек просто
  /// смотрит объявления всех городов, а свой адрес сохраняет. Поэтому и вернуть
  /// его можно тут же.
  Widget _buildFeedCityNotice({String? cityName, bool allCities = false}) {
    final text = allCities
        ? 'Показываем объявления всех городов'
        : 'Сначала показываем ваш город: $cityName';

    return Padding(
      // Подпись относится к заголовку «Самое новое» и стоит к нему
      // вплотную (08.12.2026, задача 105): своего отступа сверху у неё
      // больше нет.
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 0),
      child: Row(
        children: [
          const Icon(Icons.place_outlined, size: 16, color: textSecondary),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(color: textSecondary, fontSize: 13),
            ),
          ),
          GestureDetector(
            onTap: () {
              context
                  .read<ListingsBloc>()
                  .add(ResetFeedCityEvent(allCities: !allCities));
            },
            behavior: HitTestBehavior.opaque,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: Text(
                allCities ? 'Мой город' : 'Сбросить',
                style: const TextStyle(
                  color: accentColor,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLatestSection(ListingsState state, AuthState authState) {
    /*
     * ЗДЕСЬ БОЛЬШЕ НЕ ПЕРЕЗАГРУЖАЕМ ЛЕНТУ (23.12.2026).
     *
     * Было так: пока открыта карточка объявления, блок переходит в
     * «объявление загружено», и главная под ней просила у сервера ОБЫЧНУЮ
     * ленту. При возврате это затирало поисковую выдачу: в строке поиска
     * оставалось слово, а под ней стояла лента, будто ничего не искали.
     *
     * Особенно заметно было на системной кнопке «назад» внизу экрана: она
     * показывает главную ещё до того, как возврат доведён до конца, запрос
     * успевает уйти и приходит уже поверх восстановленной выдачи. Поймала
     * Анна на слове «талаковка».
     *
     * Теперь состояние карточки обрабатывается там же, где и остальные
     * чужие состояния: главная показывает то, что показывала до ухода,
     * и ничего не просит у сервера. Эта ветка оставлена на случай, если
     * сюда всё же придут с таким состоянием, и просто рисует ожидание.
     */
    if (state is AdvertLoaded) {
      // Показываем индикатор загрузки
      return Padding(
        padding: const EdgeInsets.only(bottom: 110.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                latestTitle,
                style: const TextStyle(
                  color: textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 50),
                child: const CircularProgressIndicator(),
              ),
            ),
          ],
        ),
      );
    }

    // Обработка ListingsInitial
    if (state is ListingsInitial) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 110.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                latestTitle,
                style: const TextStyle(
                  color: textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            /*
             * МЕСТО ПОД СТРОКУ О ГОРОДЕ (задача 105, 08.12.2026).
             *
             * У загруженной ленты между заголовком и карточками стоит
             * подпись «Сначала показываем ваш город». В скелетоне её не
             * было, и в момент загрузки вся сетка подпрыгивала вверх на
             * высоту этой строки.
             */
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 0),
              child: SizedBox(
                height: 21,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    height: 13,
                    width: 220,
                    decoration: BoxDecoration(
                      color: secondaryBackground,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, constraints) {
                final itemWidth = (constraints.maxWidth - 12 - 12 - 9) / 2;
                double tileHeight = 263;
                if (itemWidth < 170) tileHeight = 275;
                if (itemWidth < 140) tileHeight = 300;

                return GridView.builder(
                  padding: const EdgeInsets.only(left: 12, right: 12),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    crossAxisSpacing: 9,
                    mainAxisSpacing: 0,
                    mainAxisExtent: tileHeight,
                  ),
                  itemCount: 6,
                  itemBuilder: (context, index) {
                    return const ListingCardSkeleton();
                  },
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                );
              },
            ),
          ],
        ),
      );
    }

    if (state is ListingsLoading) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 110.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                latestTitle,
                style: const TextStyle(
                  color: textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            /*
             * МЕСТО ПОД СТРОКУ О ГОРОДЕ (задача 105, 08.12.2026).
             *
             * У загруженной ленты между заголовком и карточками стоит
             * подпись «Сначала показываем ваш город». В скелетоне её не
             * было, и в момент загрузки вся сетка подпрыгивала вверх на
             * высоту этой строки.
             */
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 0),
              child: SizedBox(
                height: 21,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    height: 13,
                    width: 220,
                    decoration: BoxDecoration(
                      color: secondaryBackground,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, constraints) {
                final itemWidth = (constraints.maxWidth - 12 - 12 - 9) / 2;
                double tileHeight = 263;
                if (itemWidth < 170) tileHeight = 275;
                if (itemWidth < 140) tileHeight = 300;

                return GridView.builder(
                  padding: const EdgeInsets.only(left: 12, right: 12),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    crossAxisSpacing: 9,
                    mainAxisSpacing: 0,
                    mainAxisExtent: tileHeight,
                  ),
                  itemCount: 6, // Показываем 6 skeleton карточек
                  itemBuilder: (context, index) {
                    return const ListingCardSkeleton();
                  },
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                );
              },
            ),
          ],
        ),
      );
    }

    // Не загрузилось — скелетоны вместо красной ошибки (16.09.2026),
    // объяснение выше, в блоке категорий.
    if (state is ListingsError) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              latestTitle,
              style: const TextStyle(
                color: textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, constraints) {
              final itemWidth = (constraints.maxWidth - 24 - 9) / 2;
              double tileHeight = 330;
              if (itemWidth < 160) tileHeight = 315;
              if (itemWidth < 140) tileHeight = 300;

              return GridView.builder(
                padding: const EdgeInsets.only(left: 12, right: 12),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  crossAxisSpacing: 9,
                  mainAxisSpacing: 0,
                  mainAxisExtent: tileHeight,
                ),
                itemCount: 4,
                itemBuilder: (context, index) {
                  return const ListingCardSkeleton();
                },
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
              );
            },
          ),
          const _WaitingForConnection(),
          const SizedBox(height: 110),
        ],
      );
    }

    /*
     * ЗАГРУЖЕННАЯ ЛЕНТА И ПОИСКОВАЯ ВЫДАЧА ПЕРЕЕХАЛИ (23.12.2026).
     *
     * Они рисуются кусками, в `_lentaSliverami`: карточки должны
     * создаваться по мере прокрутки, а не все сразу. Сюда такое состояние
     * больше не приходит, лёгкие состояния выше возвращаются раньше.
     */
    return const SizedBox.shrink();
  }

  /// Высота плитки объявления.
  ///
  /// Раньше её считал `LayoutBuilder` по ширине своей области. Теперь сетка
  /// лежит прямо в прокрутке, и мерить нечего: ширина области равна ширине
  /// экрана, числа те же самые.
  double _vysotaPlitki(BuildContext context) {
    final shirinaEkrana = MediaQuery.sizeOf(context).width;
    final shirinaPlitki = (shirinaEkrana - 12 - 12 - 9) / 2;

    double vysota = 263;

    if (shirinaPlitki < 170) vysota = 275;
    if (shirinaPlitki < 140) vysota = 300;

    return vysota;
  }

  /*
   * ЛЕНТА КУСКАМИ (23.12.2026).
   *
   * ЗАЧЕМ. Вся лента лежала в одной колонке, и карточки в ней существовали
   * все разом, до двух сотен. Любое движение экрана пересобирало их целиком:
   * появилась клавиатура, пришла новая страница, прокрутился список. На
   * слове «стеллажи» приложение из-за этого встало намертво, и Android
   * показал «LIDLE isn't responding». Поймала Анна 23.12.2026.
   *
   * ЧТО ИЗМЕНИЛОСЬ ДЛЯ ЧЕЛОВЕКА. Ничего. Те же блоки в том же порядке, та же
   * подгрузка следующих страниц, тот же возврат на прежнее место, вся лента
   * так же листается до конца. Разница только в том, КОГДА создаётся
   * карточка: раньше все сразу, теперь та, до которой человек долистал.
   *
   * ЧТО ВАЖНО ПРИ ПРАВКАХ. Куски прокрутки это не обычные виджеты: каждый
   * должен быть слайвером. Обычный виджет заворачивается в
   * `SliverToBoxAdapter`, сетка карточек это `SliverGrid`, а отступы по краям
   * даёт `SliverPadding`.
   */
  List<Widget> _lentaSliverami(ListingsState state, AuthState authState) {
    /*
     * Загрузка, пустое состояние и ошибка это несколько скелетонов и строка
     * текста. Их по-прежнему собирает `_buildLatestSection`: там нечего
     * растягивать на куски, и переписывать её ради шести плиток незачем.
     */
    if (state is ListingsInitial ||
        state is ListingsLoading ||
        state is ListingsError) {
      return [
        SliverToBoxAdapter(child: _buildLatestSection(state, authState)),
      ];
    }

    /*
     * ЧУЖОЕ СОСТОЯНИЕ ЛЕНТУ НЕ СТИРАЕТ (задача 116, 14.12.2026).
     *
     * Карточка объявления работает на ЭТОМ ЖЕ блоке: открываясь, она шлёт
     * `LoadAdvertEvent`, и блок переходит сначала в «загружаю», потом в
     * «объявление загружено». Главная в этот момент оставалась без
     * объявлений, список схлопывался, и прокрутка падала в начало ещё до
     * того, как человек нажал «назад».
     *
     * Поэтому при чужом состоянии показываем свою последнюю ленту. Она
     * всё равно под карточкой не видна, зато список не разбирается и не
     * собирается заново.
     */
    /*
     * ПОД КАРТОЧКОЙ ЛЕЖИТ ТО ЖЕ, ЧТО ЧЕЛОВЕК ОСТАВИЛ (23.12.2026).
     *
     * Если он искал, то выдача по его слову, а не обычная лента. Иначе
     * возврат системной кнопкой «назад» показывал ленту при заполненной
     * строке поиска: главная успевала нарисоваться раньше, чем возврат
     * восстанавливал выдачу.
     *
     * Берём сохранённую выдачу у самого блока: она там лежит целиком, со
     * всеми догруженными страницами, и просить сервер заново не нужно.
     */
    final bloc = context.read<ListingsBloc>();
    final iskomoe = _searchQuery.trim();

    final ListingsSearchResults? sohranennyyPoisk =
        (iskomoe.isNotEmpty && bloc.lastSearchState?.query.trim() == iskomoe)
            ? bloc.lastSearchState
            : null;

    // Поисковое состояние отдельной переменной: внутри замыканий ниже на
    // сужение типа по `state is ...` полагаться не стоит.
    final ListingsSearchResults? searchState = state is ListingsSearchResults
        ? state
        : sohranennyyPoisk;

    final listings = (state is ListingsLoaded)
        ? state.listings
        : (state is ListingsSearchResults)
            ? state.searchResults
            : (state is ListingsFiltered)
                ? state.filteredListings
                : (searchState?.searchResults ??
                    _lentaPriUhode?.listings ??
                    <Listing>[]);

    // Компании и магазины, найденные по той же строке (задача 28,
    // 24.09.2026): человек ищет «ZAC» и должен увидеть саму компанию.
    final companies = (searchState != null && iskomoe.isNotEmpty)
        ? searchState.companies
        : const <CompanySearchItem>[];

    final vysotaPlitki = _vysotaPlitki(context);

    final setkaPlitok = SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: 2,
      crossAxisSpacing: 9,
      mainAxisSpacing: 0,
      mainAxisExtent: vysotaPlitki,
    );

    /*
     * ПОИСКОВАЯ ВЫДАЧА ПРИХОДИТ ГОТОВОЙ (14.12.2026).
     *
     * Приложение ничего не отсеивает. Порядок выдачи считает СЕРВЕР и
     * присылает уже разложенным: сначала совпавшие по разделу, потом по
     * заголовку, потом то, что находится в названном МЕСТЕ, и только потом
     * совпадения по описанию и продавцу.
     *
     * Отсев в приложении был ошибкой, и видно это стало на запросе
     * «мариуполь»: сервер находил 196 объявлений, из них по разделу или
     * заголовку совпадало девять, а остальные 187 это объявления, которые
     * просто находятся в Мариуполе, то есть ровно то, что человек и искал.
     */
    final searchQuery = searchState?.query.trim() ?? '';

    return [
      if (companies.isNotEmpty) ...[
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              'Компании и магазины',
              style: TextStyle(
                color: textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 10)),
        // Плитками по две в ряд, как объявления (24.09.2026). Размеры ровно
        // те же, что у плитки объявления ниже: карточки стоят в одном списке
        // и обязаны быть одинаковыми.
        SliverPadding(
          padding: const EdgeInsets.only(left: 12, right: 12),
          sliver: SliverGrid(
            gridDelegate: setkaPlitok,
            delegate: SliverChildBuilderDelegate(
              (context, index) => _CompanySearchCard(
                company: companies[index],
                onTap: () => _openCompany(companies[index]),
                onWishlist: () => _toggleCompanyWishlist(companies[index]),
              ),
              childCount: companies.length,
            ),
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 18)),
      ],
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(
            latestTitle,
            style: const TextStyle(
              color: textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w600,
              /*
               * ВЫСОТА СТРОКИ ВПЛОТНУЮ К БУКВАМ (08.12.2026, задача 105).
               *
               * Зазор между заголовком и подписью про город делали не
               * отступы, их там три точки, а запас строки.
               */
              height: 1.05,
            ),
          ),
        ),
      ),
      /*
       * ПОДПИСЬ ПРО ГОРОД ЕСТЬ И ПРИ ПОИСКЕ (задача 105, 08.12.2026).
       *
       * Раньше она рисовалась только у обычной ленты, а поиск это другое
       * состояние, и подпись пропадала вместе с кнопкой «Сбросить».
       */
      if (state is ListingsLoaded &&
          (state.feedCityName != null || state.feedAllCities))
        SliverToBoxAdapter(
          child: _buildFeedCityNotice(
            cityName: state.feedCityName,
            allCities: state.feedAllCities,
          ),
        )
      else if (searchState != null &&
          (searchState.feedCityName != null || searchState.feedAllCities))
        SliverToBoxAdapter(
          child: _buildFeedCityNotice(
            cityName: searchState.feedCityName,
            allCities: searchState.feedAllCities,
          ),
        ),
      const SliverToBoxAdapter(child: SizedBox(height: 10)),
      /*
       * НИЧЕГО НЕ НАШЛОСЬ (задача 105, 08.12.2026).
       *
       * Чаще всего это значит, что искали в своём городе, а там этого нет.
       * Поэтому и говорим про город: строкой выше стоит «Сбросить», которым
       * человек раздвинет поиск на всю страну.
       */
      if (searchQuery.isNotEmpty && listings.isEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 24, 12, 40),
            child: Text(
              searchState != null && searchState.feedAllCities
                  ? 'По запросу ничего не нашлось'
                  : 'В вашем городе по запросу ничего не нашлось',
              style: const TextStyle(color: textMuted, fontSize: 14),
            ),
          ),
        )
      else
        SliverPadding(
          padding: const EdgeInsets.only(left: 12, right: 12),
          sliver: SliverGrid(
            gridDelegate: setkaPlitok,
            delegate: SliverChildBuilderDelegate(
              (context, index) => ListingCard(
                listing: listings[index],
                countImpression: true,
                onBeforeNavigate: () {
                  // 💾 Сохраняем позицию прокрутки перед переходом.
                  if (_scrollController.hasClients) {
                    _globalScrollPosition = _scrollController.position.pixels;
                  }
                },
              ),
              childCount: listings.length,
            ),
          ),
        ),
      // Подвал ПОИСКОВОЙ выдачи (11.11.2026): кружок, пока догружается
      // следующая страница. Без него непонятно, это весь результат или лента
      // опять обрезана. Строки «Это всё, что нашлось» здесь намеренно нет
      // (задача 105, просьба заказчика): конец выдачи человек и так видит.
      if (searchState != null && searchState.isLoadingMore)
        const SliverToBoxAdapter(
          child: Center(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: SizedBox(
                width: 26,
                height: 26,
                child: CircularProgressIndicator(
                  strokeWidth: 2.4,
                  color: accentColor,
                ),
              ),
            ),
          ),
        ),
      // 🔘 Кнопка «Показать больше» при полной ленте. В поиске её нет: она
      // уводит в общий каталог и теряет запрос.
      if (searchState == null && listings.length >= 24)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(
              left: 12,
              right: 12,
              top: 20,
              bottom: 0,
            ),
            child: SizedBox(
              width: double.infinity,
              height: 50,
              child: OutlinedButton(
                onPressed: () {
                  if (_scrollController.hasClients) {
                    _globalScrollPosition = _scrollController.position.pixels;
                    log.d(
                      '💾 Сохранена позиция перед навигацией: $_globalScrollPosition',
                    );
                  }

                  Navigator.pushNamed(context, FullCategoryScreen.routeName);
                },
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: accentColor, width: 1.5),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                // Текст в одну строку с подгонкой размера: на узких экранах
                // уменьшается, чтобы влез без переноса.
                child: const FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    'Показать больше 100 тыс. объявлений',
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(
                      color: accentColor,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      // Запас снизу под нижнее меню: раньше его давал отступ всей колонки.
      const SliverToBoxAdapter(child: SizedBox(height: 110)),
    ];
  }
}

/// Спокойная строка «связи нет, сами повторим» под скелетонами главной.
///
/// Появляется не сразу: короткий провал связи лечится повторной попыткой за
/// пару секунд, и сообщать о нём человеку незачем. Если через три секунды
/// главная всё ещё пуста, честно говорим, что ждём связь, и продолжаем
/// пробовать сами. Кнопки «Повторить» здесь намеренно нет: она перекладывает
/// на человека работу, которую приложение делает само.
class _WaitingForConnection extends StatefulWidget {
  const _WaitingForConnection();

  @override
  State<_WaitingForConnection> createState() => _WaitingForConnectionState();
}

class _WaitingForConnectionState extends State<_WaitingForConnection> {
  bool _visible = false;

  Timer? _timer;

  @override
  void initState() {
    super.initState();

    _timer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _visible = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      opacity: _visible ? 1 : 0,
      duration: const Duration(milliseconds: 250),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(
                strokeWidth: 1.6,
                valueColor: AlwaysStoppedAnimation<Color>(Colors.white38),
              ),
            ),
            const SizedBox(width: 10),
            const Text(
              'Обновляем ленту, связь слабая',
              style: TextStyle(color: Colors.white38, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}

/// Карточка компании в результатах поиска (задача 28, 24.09.2026).
///
/// Выглядит как строка магазина: вывеска, название, город и описание. По
/// нажатию открывается витрина продавца, та же, что из объявления.
class _CompanySearchCard extends StatelessWidget {
  const _CompanySearchCard({
    required this.company,
    required this.onTap,
    required this.onWishlist,
  });

  final CompanySearchItem company;
  final VoidCallback onTap;
  final VoidCallback onWishlist;

  @override
  Widget build(BuildContext context) {
    // Вёрстка повторяет ListingCard: те же пропорции картинки, то же
    // скругление и то же сердечко без подложки (24.09.2026).
    return LayoutBuilder(
      builder: (context, constraints) {
        final cardHeight = constraints.maxHeight;
        final cardWidth = constraints.maxWidth;
        final scale = cardHeight / 263;

        final imageProportion = cardWidth < 140 ? 0.50 : 0.58;
        final imageHeight = cardHeight * imageProportion;

        final about = company.about;
        final city = company.city;
        final image = company.image;

        return GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: double.infinity,
                height: imageHeight,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(5 * scale),
                        child: image == null || image.isEmpty
                            ? Container(
                                color: formBackground,
                                alignment: Alignment.center,
                                child: Text(
                                  company.name.substring(0, 1).toUpperCase(),
                                  style: TextStyle(
                                    color: textSecondary,
                                    fontSize: 34 * scale,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              )
                            : Image.network(image, fit: BoxFit.cover),
                      ),
                    ),
                    Positioned(
                      right: 6,
                      top: 6,
                      child: FavoriteHeart(
                        key: const ValueKey('company-card-favorite-heart'),
                        isFavorited: company.isWishlisted,
                        onTap: onWishlist,
                        outlineColor: textPrimary,
                        padding: EdgeInsets.zero,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(height: 8 * scale),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      company.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: textPrimary,
                        fontSize: 14 * scale,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (city != null) ...[
                      SizedBox(height: 3 * scale),
                      Text(
                        city,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: textSecondary, fontSize: 13 * scale),
                      ),
                    ],
                    if (about != null) ...[
                      SizedBox(height: 3 * scale),
                      // Две строки и троеточие. Ни Expanded, ни Flexible:
                      // они отдавали тексту всю оставшуюся высоту, он резался
                      // по ней без многоточия, а снизу оставался пустой провал
                      // до строки с количеством (24.09.2026).
                      Text(
                        about,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: textSecondary,
                          fontSize: 12 * scale,
                          height: 1.25,
                        ),
                      ),
                    ],
                    SizedBox(height: 3 * scale),
                    Text(
                      company.advertsCount > 0
                          ? 'Объявлений: ${company.advertsCount}'
                          : 'Пока без объявлений',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: textSecondary, fontSize: 12 * scale),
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
}
