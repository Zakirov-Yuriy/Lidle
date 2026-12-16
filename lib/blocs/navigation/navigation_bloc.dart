import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'navigation_event.dart';
import 'navigation_state.dart';
import '../../services/token_service.dart';
import '../../pages/auth/sign_in_screen.dart';
import '../../pages/profile_dashboard/profile_dashboard.dart';
import '../../pages/favorites_screen.dart';
import '../../pages/add_listing/add_listing_screen.dart';
import '../../pages/add_listing/category_selection_screen.dart';
import '../../pages/my_purchases_screen.dart'; // Import MyPurchasesScreen
import '../../pages/products/cart_screen.dart';
import '../../pages/messages/messages_page.dart'; // Import MessagesPage
import '../../pages/home_page.dart';
import '../../widgets/navigation/perehod_po_menyu.dart';

/// Bloc для управления состоянием навигации.
/// Обрабатывает события навигации и управляет переходами между страницами.
class NavigationBloc extends Bloc<NavigationEvent, NavigationState> {
  /// Текущий выбранный индекс в BottomNavigation
  int _currentNavigationIndex = 0;

  /// Сохраняет текущий индекс в качестве предыдущего перед изменением
  int _previousNavigationIndex = 0;

  /// Конструктор NavigationBloc.
  /// Инициализирует Bloc с начальным состоянием NavigationInitial.
  NavigationBloc() : super(const NavigationInitial()) {
    on<ChangeNavigationIndexEvent>(_onChangeNavigationIndex);
    on<NavigateToProfileEvent>(_onNavigateToProfile);
    on<NavigateToHomeEvent>(_onNavigateToHome);
    on<NavigateToFavoritesEvent>(_onNavigateToFavorites);
    on<NavigateToAddListingEvent>(_onNavigateToAddListing);
    on<NavigateToCategorySelectionEvent>(_onNavigateToCategorySelection);
    on<NavigateToMyPurchasesEvent>(
      _onNavigateToMyPurchases,
    ); // Handle new event
    on<NavigateToMessagesEvent>(_onNavigateToMessages);
    on<SelectNavigationIndexEvent>(_onSelectNavigationIndex);
  }

  /// Возвращает текущий индекс навигации
  int get currentNavigationIndex => _currentNavigationIndex;

  /// Возвращает предыдущий индекс навигации
  int get previousNavigationIndex => _previousNavigationIndex;

  /// Обработчик события изменения индекса навигации.
  /// Изменяет выбранный индекс навигации.
  void _onChangeNavigationIndex(
    ChangeNavigationIndexEvent event,
    Emitter<NavigationState> emit,
  ) {
    emit(NavigationIndexChanged(event.index));
  }

  /// Обработчик события навигации к профилю.
  /// Проверяет авторизацию пользователя и выполняет соответствующий переход.
  Future<void> _onNavigateToProfile(
    NavigateToProfileEvent event,
    Emitter<NavigationState> emit,
  ) async {
    emit(const NavigationToProfile());

    // Проверяем, авторизован ли пользователь
    final token = TokenService.currentToken;
    if (token != null && token.isNotEmpty) {
      // Пользователь авторизован - переходим в профиль
      _navigateToProfile();
    } else {
      // Пользователь не авторизован - переходим на вход
      _navigateToSignIn();
    }
  }

  /// Обработчик события навигации к домашней странице.
  void _onNavigateToHome(
    NavigateToHomeEvent event,
    Emitter<NavigationState> emit,
  ) {
    emit(const NavigationToHome());
    _navigateToHome();
  }

  /// Обработчик события навигации к избранному.
  void _onNavigateToFavorites(
    NavigateToFavoritesEvent event,
    Emitter<NavigationState> emit,
  ) {
    emit(const NavigationToFavorites());
    _navigateToFavorites();
  }

  /// Обработчик события навигации к выбору категории объявления.
  void _onNavigateToCategorySelection(
    NavigateToCategorySelectionEvent event,
    Emitter<NavigationState> emit,
  ) {
    emit(const NavigationToCategorySelection());
    _navigateToCategorySelection();
  }

  /// Обработчик события навигации к добавлению объявления.
  void _onNavigateToAddListing(
    NavigateToAddListingEvent event,
    Emitter<NavigationState> emit,
  ) {
    emit(const NavigationToAddListing());
    _navigateToAddListing();
  }

  /// Обработчик события навигации к Моим покупкам.
  ///
  /// Гостя сюда пускаем наравне со всеми (28.09.2026). До этого его уводили в
  /// корзину: считалось, что покупок у него нет, раз нет учётной записи. На
  /// деле покупки у него есть, просто хранятся на телефоне, и человек,
  /// оформивший заказ, попадал в пустую корзину и решал, что заказ пропал.
  /// Экран покупок сам решает, что показать гостю.
  void _onNavigateToMyPurchases(
    NavigateToMyPurchasesEvent event,
    Emitter<NavigationState> emit,
  ) {
    emit(const NavigationToMyPurchases());
    _navigateToMyPurchases();
  }

  /// Обработчик события навигации к сообщениям.
  void _onNavigateToMessages(
    NavigateToMessagesEvent event,
    Emitter<NavigationState> emit,
  ) {
    emit(const NavigationToMessages());
    _navigateToMessages();
  }

  /// Обработчик события выбора элемента навигации.
  /// Проверяет авторизацию для защищенных разделов.
  /// Избранное (индекс 1) доступно всем пользователям.
  Future<void> _onSelectNavigationIndex(
    SelectNavigationIndexEvent event,
    Emitter<NavigationState> emit,
  ) async {
    // Сохраняем предыдущий индекс перед изменением
    _previousNavigationIndex = _currentNavigationIndex;
    _currentNavigationIndex = event.index;

    // Индексы: 0 - Домой, 1 - Избранное, 2 - Добавить, 3 - Мои покупки, 4 - Сообщения, 5 - Профиль
    // Проверяем авторизацию
    final token = TokenService.currentToken;
    final isAuthenticated = token != null && token.isNotEmpty;

    switch (event.index) {
      case 0:
        // Домой всегда доступен
        emit(const NavigationToHome());
        _navigateToHome();
        break;
      case 1:
        // 🎏 Избранное доступно ВСЕМ (авторизованным и неавторизованным)
        emit(const NavigationToFavorites());
        _navigateToFavorites();
        break;
      case 3:
        // 🛒 Значок корзины ведёт в «Мои покупки» ВСЕХ, включая гостя
        // (28.09.2026).
        //
        // До этого гостя уводили в саму корзину: считалось, что показывать
        // ему нечего, раз заказы не привязаны к учётной записи. Это было
        // неверно: заказы у гостя есть, они лежат на телефоне, и человек,
        // оформивший покупку, попадал в пустую корзину и решал, что заказ
        // пропал. Экран покупок сам разбирается, что показать.
        emit(const NavigationToMyPurchases());
        _navigateToMyPurchases();
        break;
      case 2:
      case 4:
      case 5:
        // Остальные разделы требуют авторизацию
        if (isAuthenticated) {
          switch (event.index) {
            case 2:
              emit(const NavigationToCategorySelection());
              _navigateToCategorySelection();
              break;
            case 4: // Сообщения
              emit(const NavigationToMessages());
              _navigateToMessages();
              break;
            case 5: // Профиль
              emit(const NavigationToProfile());
              _navigateToProfile();
              break;
          }
        } else {
          // Не авторизован - навигация на sign_in убрана
          // Снэкбар показывается в bottom_navigation.dart
        }
        break;
      case 6:
        // 🏪 Свой магазин. Экран открывает сама нижняя панель: ей известны имя
        // и id продавца, а блоку нет. Здесь только запоминаем индекс, иначе
        // сработал бы общий случай ниже и человека увело бы на главную.
        break;
      default:
        // Для других - пока на home
        emit(const NavigationToHome());
        _navigateToHome();
    }
  }

  /// Приватный метод для навигации к профилю.
  /// Используется для выполнения перехода на страницу профиля.
  void _navigateToProfile() {
    // Навигация будет выполнена в UI через BlocListener
  }

  /// Приватный метод для навигации к странице входа.
  /// Используется для выполнения перехода на страницу авторизации.
  void _navigateToSignIn() {
    // Навигация будет выполнена в UI через BlocListener
  }

  /// Приватный метод для навигации к домашней странице.
  /// Используется для выполнения перехода на главную страницу.
  void _navigateToHome() {
    // Навигация будет выполнена в UI через BlocListener
  }

  /// Приватный метод для навигации к избранному.
  void _navigateToFavorites() {
    // Навигация будет выполнена в UI через BlocListener
  }

  /// Приватный метод для навигации к выбору категории объявления.
  void _navigateToCategorySelection() {
    // Навигация будет выполнена в UI через BlocListener
  }

  /// Приватный метод для навигации к добавлению объявления.
  void _navigateToAddListing() {
    // Навигация будет выполнена в UI через BlocListener
  }

  /// Приватный метод для навигации к Моим покупкам.
  void _navigateToMyPurchases() {
    // Навигация будет выполнена в UI через BlocListener
  }

  /// Приватный метод для навигации к корзине.
  void _navigateToCart() {
    // Навигация будет выполнена в UI через BlocListener
  }

  /// Приватный метод для навигации к сообщениям.
  void _navigateToMessages() {
    // Навигация будет выполнена в UI через BlocListener
  }

  /*
   * ОДИН ПЕРЕХОД НА ОДНО НАЖАТИЕ (16.12.2026).
   *
   * Так было: одно нажатие на «Профиль» открывало ТРИ экрана профиля подряд.
   * В журнале это видно дословно: в стопке лежит
   * `/profile-dashboard | /profile-dashboard | /profile-dashboard`.
   *
   * Почему так выходило. Нижняя панель открывает экран сама, а кроме того
   * блок навигации рассылает состояние «иду в профиль» ВСЕМ открытым
   * экранам, и каждый из них просит выполнить переход ещё раз. Экранов в
   * стопке два или три, вот и переходов столько же.
   *
   * Стало: помним, по какому состоянию переход уже выполнен, и повтор
   * пропускаем. Первый, кто откликнулся, делает дело, остальные молчат.
   * Поведение кнопок при этом прежнее: человек по-прежнему попадает туда же,
   * куда попадал, просто одним экраном, а не стопкой одинаковых.
   */
  NavigationState? _perehodVypolnen;

  /// Метод для выполнения навигации с учетом контекста.
  /// [context] - BuildContext для выполнения навигации.
  void executeNavigation(BuildContext context) {
    if (identical(_perehodVypolnen, state)) return;

    _perehodVypolnen = state;

    if (state is NavigationToProfile) {
      _executeProfileNavigation(context);
    } else if (state is NavigationToHome) {
      _executeHomeNavigation(context);
    } else if (state is NavigationToFavorites) {
      _executeFavoritesNavigation(context);
    } else if (state is NavigationToAddListing) {
      _executeAddListingNavigation(context);
    } else if (state is NavigationToCategorySelection) {
      _executeCategorySelectionNavigation(context);
    } else if (state is NavigationToMyPurchases) {
      _executeMyPurchasesNavigation(context); // Handle MyPurchases navigation
    } else if (state is NavigationToCart) {
      _executeCartNavigation(context);
    } else if (state is NavigationToMessages) {
      _executeMessagesNavigation(context);
    // NavigationToSignIn удалён - переход на sign_in_screen убран
    }
  }

  /// Выполняет навигацию к профилю или странице входа.
  Future<void> _executeProfileNavigation(BuildContext context) async {
    final token = TokenService.currentToken;
    if (!context.mounted) return;

    if (token != null && token.isNotEmpty) {
      perejtiPoMenyu(context, ProfileDashboard.routeName);
    } else {
      Navigator.of(context).pushNamedAndRemoveUntil(
        SignInScreen.routeName,
        (route) => route.settings.name == '/' || route.isFirst,
      );
    }
  }

  /// Выполняет навигацию к домашней странице.
  void _executeHomeNavigation(BuildContext context) {
    perejtiPoMenyu(context, HomePage.routeName, glavnaya: true);
  }

  /// Выполняет навигацию к избранному.
  void _executeFavoritesNavigation(BuildContext context) {
    perejtiPoMenyu(context, FavoritesScreen.routeName);
  }

  /// Выполняет навигацию к экрану входа.
  void _executeSignInNavigation(BuildContext context) {
    Navigator.of(context).pushNamedAndRemoveUntil(
      SignInScreen.routeName,
      (route) => route.settings.name == '/' || route.isFirst,
    );
  }

  /// Выполняет навигацию к добавлению объявления.
  void _executeAddListingNavigation(BuildContext context) {
    perejtiPoMenyu(context, AddListingScreen.routeName);
  }

  /// Выполняет навигацию к выбору категории объявления.
  void _executeCategorySelectionNavigation(BuildContext context) {
    perejtiPoMenyu(context, CategorySelectionScreen.routeName);
  }

  /// Выполняет навигацию к Моим покупкам.
  void _executeMyPurchasesNavigation(BuildContext context) {
    perejtiPoMenyu(context, MyPurchasesScreen.routeName);
  }

  /// Выполняет навигацию к корзине.
  ///
  /// Открываем тот же экран, что и значок корзины на витрине, и с тем же
  /// поведением: все позиции отмечены сразу, чтобы человек мог оформить
  /// заказ одним нажатием.
  void _executeCartNavigation(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const CartScreen(selectAllOnOpen: true),
      ),
    );
  }

  /// Выполняет навигацию к сообщениям.
  void _executeMessagesNavigation(BuildContext context) {
    perejtiPoMenyu(context, MessagesPage.routeName);
  }
}
