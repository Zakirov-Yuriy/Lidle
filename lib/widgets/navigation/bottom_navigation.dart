// ============================================================
// "Виджет: Нижняя навигация"
// ============================================================

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lidle/constants.dart';
import 'package:lidle/google_play_build.dart';
import 'package:lidle/services/cart_service.dart';
import 'package:lidle/pages/my_purchases_screen.dart';
import 'package:lidle/pages/messages/messages_page.dart';
import 'package:lidle/pages/home_page.dart';
import 'package:lidle/pages/favorites_screen.dart';
import 'package:lidle/pages/add_listing/category_selection_screen.dart';
import 'package:lidle/pages/profile_dashboard/profile_dashboard.dart';
import 'package:lidle/pages/profile_menu/settings/contact_data/contact_data_screen.dart';
import 'package:lidle/pages/profile_menu/settings/contact_data/company_contact_data_screen.dart';
import 'package:lidle/pages/auth/okno_pochta_i_parol.dart';
import 'package:lidle/services/bezopasnost_service.dart';
import 'package:lidle/services/api_service.dart';
import 'package:lidle/services/store_menu_service.dart';
import 'package:lidle/services/token_service.dart';
import 'package:lidle/pages/full_category_screen/seller_profile_screen.dart';
import 'package:lidle/widgets/navigation/open_my_store.dart';
import 'package:lidle/widgets/navigation/perehod_po_menyu.dart';
import 'package:lidle/widgets/navigation/nav_metrics.dart';
import 'package:lidle/widgets/components/custom_error_snackbar.dart';
import 'package:lidle/widgets/dialogs/fill_contacts_dialog.dart';
import 'package:lidle/blocs/messages/messages_bloc.dart';
import 'package:lidle/blocs/messages/messages_state.dart';
import 'package:lidle/blocs/auth/auth_bloc.dart';
import 'package:lidle/blocs/auth/auth_state.dart';
import 'package:lidle/core/logger.dart';

class BottomNavigation extends StatelessWidget {
  final ValueChanged<int>? onItemSelected;

  /// Своё действие для иконки корзины (14.09.2026).
  ///
  /// Обычно корзина ведёт в «Мои покупки» — экран с выбором «к товарам» или
  /// «мои заказы». Но на самой витрине человек уже среди товаров, и лишний
  /// перевалочный экран ему не нужен: оттуда корзина открывает корзину.
  final VoidCallback? onCartTap;

  const BottomNavigation({super.key, this.onItemSelected, this.onCartTap});

  @override
  Widget build(BuildContext context) {
    // 🔐 Слушаем состояние авторизации
    return BlocBuilder<AuthBloc, AuthState>(
      builder: (context, authState) {
        // 🟢 Если пользователь не авторизован, не загружаем сообщения
        final isAuthenticated = authState is AuthAuthenticated;
        
        return BlocBuilder<MessagesBloc, MessagesState>(
          builder: (context, messagesState) {
            // 📊 Подсчитываем непрочитанные сообщения только если авторизованы
            int unreadCount = 0;
            if (isAuthenticated && messagesState is MessagesLoaded) {
              if (messagesState.totalUnread > 0) {
                unreadCount = messagesState.totalUnread; // авторитетное число с бэка
              } else {
                for (final msg in messagesState.mainMessages) {
                  final count = msg['unreadCount'];
                  if (count is int) unreadCount += count;
                  else if (count is String) unreadCount += int.tryParse(count) ?? 0;
                }
              }
            } else if (!isAuthenticated) {
              log.d('🟦 BottomNav: Пользователь НЕ авторизован, бейдж не показывается');
            } else {
              log.d('🟦 BottomNav: ⏰ ${DateTime.now().millisecondsSinceEpoch % 100000} State is not MessagesLoaded: ${messagesState.runtimeType}');
            }

        final currentRoute = ModalRoute.of(context)?.settings.name;

        int getSelectedIndex() {
          switch (currentRoute) {
            case HomePage.routeName:
            case '/': // home property в main.dart использует "/"
              return 0;
            case FavoritesScreen.routeName:
              return 1;
            case CategorySelectionScreen.routeName:
              return 2;
            case MyPurchasesScreen.routeName:
              return 3;
            case MessagesPage.routeName:
              return 4;
            case ProfileDashboard.routeName:
              return 5;
            // Своя витрина и чужая различаются именем (16.12.2026): значок
            // магазина горит только на своей.
            case SellerProfileScreen.myRouteName:
              return 6;
            default:
              return -1; // На дочерних экранах все иконки белые
          }
        }

        final selectedIndex = getSelectedIndex();

        // Пункт «Мой магазин». Гостю он не нужен, у вошедшего спрашиваем один
        // раз, есть ли на витрине хоть что-то. Ответ из прошлого запуска
        // поднимается сразу, поэтому пункт не «прыгает» при каждом открытии.
        if (isAuthenticated) {
          StoreMenuService.restore();
          StoreMenuService.ensureChecked();
        } else {
          StoreMenuService.reset();
        }

        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, bottomNavPaddingBottom),
            child: Container(
              height: bottomNavHeight,
              decoration: BoxDecoration(
                color: bottomNavBackground,
                borderRadius: BorderRadius.circular(37.5),
                boxShadow: const [],
              ),
              child: ValueListenableBuilder<bool>(
                valueListenable: StoreMenuService.hasStore,
                builder: (context, showStore, _) {
                  // Семь значков в тот же кружок не влезают по ширине, поэтому
                  // с появлением магазина отступы вокруг каждого уменьшаются.
                  // Высота панели при этом не меняется.
                  final double gap =
                      navItemGap(context, showStore: showStore);

                  return Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _buildNavItem(context, homeIconAsset, 0, selectedIndex, 0,
                      gap: gap),
                  _buildNavItem(context, heartIconAsset, 1, selectedIndex, 0,
                      gap: gap),
                  _buildCenterAdd(context, 2, selectedIndex, gap: gap),
                  // Корзина. Была скрыта «до появления раздела покупок»:
                  // товаров в приложении не существовало, и вести было некуда.
                  // Раздел появился 03.09.2026 — витрина, корзина, оформление
                  // и заказы, — поэтому пункт открыт.
                  //
                  // Индекс 3 сохранён намеренно: навигация в _navigateToScreen
                  // идёт по номеру, и сдвиг сломал бы остальные пункты.
                  //
                  // Со значком: сколько позиций лежит в корзине (14.09.2026).
                  // Тот же механизм, что у непрочитанных сообщений. Число
                  // берётся из общего состояния корзины, которое обновляется
                  // на любой ответ сервера, — отдельных запросов меню не
                  // делает.
                  //
                  // В сборке для Google Play иконки корзины нет
                  // (20.09.2026, см. `lib/google_play_build.dart`).
                  // Индекс 3 при этом никому не отдаём: остальные пункты
                  // ходят по своим номерам и сдвиг сломал бы переходы.
                  if (!kGooglePlayBuild)
                    ValueListenableBuilder<int>(
                      valueListenable: CartService.itemsCount,
                      builder: (context, count, _) => _buildNavItem(
                        context,
                        shoppingCartIconAsset,
                        3,
                        selectedIndex,
                        count,
                        gap: gap,
                      ),
                    ),
                  // 💬 Передаем количество непрочитанных для иконки сообщений
                  _buildNavItem(
                      context, messageIconAsset, 4, selectedIndex, unreadCount,
                      gap: gap),
                  // 🏪 Свой магазин — сразу после сообщений. Пункт есть только
                  // у продавца, у которого на витрине уже что-то лежит.
                  if (showStore)
                    _buildNavItem(context, storeIconAsset, 6, selectedIndex, 0,
                        gap: gap),
                  _buildNavItem(context, userIconAsset, 5, selectedIndex, 0,
                      gap: gap),
                ],
                  );
                },
              ),
            ),
          ),
        );
            },
        );
      },
    );
  }

  Widget _buildNavItem(
    BuildContext context,
    String iconPath,
    int index,
    int currentSelected,
    int unreadCount, {
    double gap = 13.5,
  }) {
    final isSelected = currentSelected == index;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(50),
        onTap: () {
          // Корзина с подменённым действием никуда не переходит по номеру:
          // экран сам решил, что показать.
          if (index == 3 && onCartTap != null) {
            onCartTap!();
            onItemSelected?.call(index);

            return;
          }

          final wasNavigated = _navigateToScreen(context, index);

          // Корзину панель уводит сама и callback не зовёт (17.09.2026).
          //
          // Экраны в своих `onItemSelected` для этого пункта шлют событие
          // «Мои покупки», и оно ложилось ПОВЕРХ уже открытого экрана. У
          // вошедшего это было незаметно, оба раза открывались покупки, а у
          // гостя корзина открывалась и тут же скрывалась под покупками.
          // Отсюда и жалоба: «нажимаю корзину, попадаю в покупки».
          //
          // Со своим магазином (6) ровно то же самое: панель уже открыла
          // витрину, а экраны про этот пункт не знают и увели бы человека на
          // главную.
          //
          // ГЛАВНАЯ (0) ТЕПЕРЬ ТОЖЕ ЗДЕСЬ (16.12.2026).
          //
          // Панель сама возвращает человека на уже открытую главную. А
          // экраны в своём `onItemSelected` для этого пункта шлют событие
          // «на главную», и оно выполняло ВТОРОЙ переход, старым способом:
          // `pushReplacementNamed('/')`, то есть создавало ЕЩЁ ОДНУ главную
          // поверх прежней.
          //
          // В журнале это видно как три подряд «Блок карты создан» без
          // единого «уничтожен»: три живые главные, и у каждой своя нативная
          // карта. Отсюда и тормоза, и вылеты.
          if (index == 0 || index == 3 || index == 6) return;

          // Вызываем callback только если навигация была успешна
          if (wasNavigated) {
            onItemSelected?.call(index);
          }
        },
        child: Stack(
          children: [
            Padding(
              // По вертикали отступ прежний: высота панели не должна меняться
              // от того, есть у человека магазин или нет.
              padding: EdgeInsets.symmetric(horizontal: gap, vertical: 13.5),
              child: Image.asset(
                iconPath,
                width: 28,
                height: 28,
                color: isSelected ? activeIconColor : inactiveIconColor,
              ),
            ),
            // Значок с числом: непрочитанные сообщения и позиции в корзине.
            //
            // Корзина (индекс 3) сюда добавлена 15.09.2026. Число ей
            // передавали и раньше, но рисовался значок только у сообщений, и
            // счётчик корзины в нижнем меню не появлялся никогда. Заметили,
            // когда с витрины убрали корзину из шапки и её работа целиком
            // перешла вниз.
            if ((index == 4 || index == 3) && unreadCount > 0)
              Positioned(
                top: 0,
                right: 0,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: activeIconColor,
                      width: 1.5,
                    ),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
                  alignment: Alignment.center,
                  child: Text(
                    unreadCount > 99 ? '99+' : unreadCount.toString(),
                    style: TextStyle(
                      color: activeIconColor,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildCenterAdd(
    BuildContext context,
    int index,
    int currentSelected, {
    double gap = 13.5,
  }) {
    final isSelected = currentSelected == index;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(50),
        onTap: () => _handleAddTap(context, index),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: gap, vertical: 13.5),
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

  /// Нажатие на «плюс» (создание объявления).
  ///
  /// Сначала спрашиваем у бэка, заполнены ли обязательные контактные данные
  /// (GET /me/adverts/can-create). Если нет — вместо выбора категории ведём
  /// пользователя на экран контактных данных и подсказываем, какие поля надо
  /// заполнить. Если да — обычный переход к созданию объявления.
  Future<void> _handleAddTap(BuildContext context, int index) async {
    // Проверка авторизации (как для остальных защищённых экранов).
    final token = TokenService.currentToken;
    final isAuthorized = token != null && token.isNotEmpty;
    if (!isAuthorized) {
      SnackBarHelper.showAuthRequired(
        context,
        'Войдите в свой профиль или создайте новый, чтобы продолжить',
      );
      return;
    }

    bool canCreate = true;
    List<dynamic> missing = const [];
    try {
      final resp = await ApiService.get('/me/adverts/can-create', token: token);
      canCreate = resp['can_create'] == true;
      missing = (resp['missing'] as List?) ?? const [];
    } catch (_) {
      // Если проверка не удалась (нет сети и т.п.) — не блокируем: пусть
      // работает как раньше, финальную защиту даёт бэк при публикации (422).
      canCreate = true;
    }

    if (!context.mounted) return;

    if (!canCreate) {
      /*
       * ПОЧТА РАЗБИРАЕТСЯ ПЕРВОЙ И СВОИМ ОКНОМ (22.12.2026).
       *
       * Раньше на любую нехватку показывалось одно окно «Заполните
       * контактные данные» с текстом про информацию о себе, а по кнопке
       * человека вели на экран досбора почты. Для того, у кого почта
       * настоящая, но не подтверждена, это был тупик: экран умеет работать
       * только со служебным адресом, и сервер отвечал «У аккаунта уже
       * указана почта». На проде так застряли 11 человек. Нашёл Александр.
       *
       * Теперь: не хватает почты, показываем окно именно про почту, где
       * человек подтверждает её кодом или исправляет опечатку в адресе.
       */
      final needsEmail = missing.any((m) =>
          m is Map && m['field']?.toString() == 'user.email_confirm');

      if (needsEmail) {
        final svedeniya = await BezopasnostService.svedeniya();

        if (!context.mounted) return;

        final gotovo = await pokazatPochtuIParol(
          context,
          nuzhnaPochta: svedeniya?.pochta == null,
          sposob: svedeniya?.sposobNazvanie ?? 'почту',
          tekushchayaPochta: svedeniya?.pochtaPodtverzhdena == false
              ? svedeniya?.pochta
              : null,
        );

        // Почту приняли: сразу ведём дальше, второй раз нажимать «плюс»
        // человека заставлять незачем.
        if (gotovo && context.mounted) {
          Navigator.of(context).pushNamed(CategorySelectionScreen.routeName);
          onItemSelected?.call(index);
        }

        return;
      }

      // Дальше дело в контактах компании: прежнее окно и прежний путь.
      final shouldFill = await showDialog<bool>(
        context: context,
        builder: (_) => const FillContactsDialog(),
      );
      if (shouldFill != true) return;
      if (!context.mounted) return;

      // По префиксу поля решаем, на какой экран вести. Сейчас гейтинг завязан
      // только на контакты компании (company.*), поэтому обычно ведём на экран
      // контактов компании. Если вдруг прилетит user.* — на экран пользователя.
      final hasCompanyMissing = missing.any((m) =>
          m is Map &&
          (m['field']?.toString().startsWith('company.') ?? false));
      final route = hasCompanyMissing
          ? CompanyContactDataScreen.routeName
          : ContactDataScreen.routeName;
      Navigator.of(context).pushNamed(route);
      return;
    }

    // Всё заполнено — обычный переход к выбору категории / созданию объявления.
    Navigator.of(context).pushNamed(CategorySelectionScreen.routeName);
    onItemSelected?.call(index);
  }

  /// Переходит на экран с индексом [index].
  /// Возвращает [true] если навигация была успешна, [false] если авторизация отклонена.
  bool _navigateToScreen(BuildContext context, int index) {
    // Проверяем авторизацию для защищенных экранов
    final token = TokenService.currentToken;
    final isAuthorized = token != null && token.isNotEmpty;
    
    // Индексы защищённых экранов: 2 (категории), 4 (сообщения), 5 (профиль).
    //
    // Раздел товаров (3) намеренно ОТКРЫТ гостю: покупка без регистрации
    // предусмотрена вёрсткой и подтверждена заказчиком, а витрину и корзину
    // за вход не спрячешь — иначе гостевой заказ невозможен в принципе.
    // Личное внутри раздела (список своих заказов) спрашивает вход само.
    const protectedScreens = {2, 4, 5, 6};
    
    if (protectedScreens.contains(index) && !isAuthorized) {
      // Показываем плашку авторизации
      SnackBarHelper.showAuthRequired(
        context,
        'Войдите в свой профиль или создайте новый, чтобы продолжить',
      );
      return false; // Навигация отклонена
    }

    final String routeName;
    switch (index) {
      case 0:
        routeName = HomePage.routeName;
        break;
      case 1:
        routeName = FavoritesScreen.routeName;
        break;
      case 2:
        routeName = CategorySelectionScreen.routeName;
        break;
      case 3:
        // «Мои покупки» открываются у ВСЕХ, включая гостя (28.09.2026).
        //
        // До этого гостя уводили отсюда прямо в корзину: считалось, что на
        // экране покупок ему показывать нечего. Это оказалось неверно. Заказы
        // у гостя есть, они лежат на телефоне, и человек, только что купивший
        // товар, попадал в пустую корзину и решал, что заказ пропал.
        //
        // Экран покупок сам разбирается, кто перед ним: у гостя он показывает
        // его покупки и его заказы, только без стороны продавца.
        routeName = MyPurchasesScreen.routeName;
        break;
      case 4:
        routeName = MessagesPage.routeName;
        break;
      case 5:
        routeName = ProfileDashboard.routeName;
        break;
      case 6:
        // Свой магазин. Открывается своим маршрутом: экрану нужны имя,
        // аватарка и id продавца, а по имени маршрута их не передать.
        openMyStore(context);

        return true;
      default:
        return false;
    }

    /*
     * ВОЗВРАЩАЕМСЯ К ОТКРЫТОМУ ЭКРАНУ, А НЕ ОТКРЫВАЕМ КОПИЮ
     * (16.12.2026).
     *
     * Так было: `pushNamed` на каждое нажатие. Человек идёт с главной в
     * сообщения и обратно на главную, и в стопке уже три экрана, причём
     * вторая главная создана заново. Лента грузится с нуля и прыгает наверх,
     * хотя человек листал её пять минут, а механизм возврата на место в
     * `home_page.dart` не срабатывает: он рассчитан на возврат назад, а не на
     * появление новой копии.
     *
     * Дальше росло и ломалось: за несколько минут в стопке набиралось два
     * десятка живых экранов со своими подписками, таймерами и картинками.
     * Отсюда замирания на десяток секунд и «Приложение не отвечает».
     *
     * Стало: если такой экран уже открыт, возвращаемся к нему. Главная при
     * этом остаётся той же самой, со своей лентой и своим местом прокрутки,
     * а стопка перестаёт расти.
     */
    // Само правило живёт в `perehod_po_menyu.dart`: нижнее меню нарисовано в
    // приложении пять раз, и одинаковое поведение держим в одном месте.
    //
    // ГЛАВНАЯ ОСОБАЯ. Она лежит в самом низу стопки и имени `/home` не имеет:
    // приложение открывает её как стартовый экран, а не по маршруту.
    perejtiPoMenyu(context, routeName, glavnaya: index == 0);

    return true; // Навигация успешна
  }
}
