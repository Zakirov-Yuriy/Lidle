// ============================================================
// "Главная функция и корневой виджет приложения"
// ============================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:lidle/app/di/injection_container.dart';
import 'package:lidle/pages/add_listing/published_screen.dart';
import 'package:lidle/pages/profile_dashboard/my_listings/new_listing_notifier.dart';
import 'package:workmanager/workmanager.dart';
import 'package:lidle/services/background_message_service.dart';
import 'package:lidle/services/background_ai_status_service.dart';
import 'package:lidle/services/websocket_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lidle/hive_service.dart';
import 'package:lidle/services/cart_service.dart';
import 'package:lidle/services/map_service.dart';
import 'package:lidle/core/logger.dart';
import 'package:lidle/core/config/app_config.dart';
import 'package:lidle/blocs/auth/auth_bloc.dart';
import 'package:lidle/blocs/auth/auth_state.dart';
import 'package:lidle/blocs/auth/auth_event.dart';
import 'package:lidle/services/push_router.dart';
import 'package:lidle/services/podpis_avtora.dart';
import 'package:lidle/services/pomoshchnik_service.dart';
import 'package:lidle/services/stek_marshrutov.dart';
import 'package:lidle/widgets/assistant/sloy_pomoshchnika.dart';
import 'package:lidle/services/token_service.dart';
import 'package:lidle/pages/auth/sign_in_screen.dart';
import 'package:lidle/pages/home_page.dart';
import 'package:lidle/blocs/listings/listings_bloc.dart';
import 'package:lidle/blocs/navigation/navigation_bloc.dart';
import 'package:lidle/blocs/profile/profile_bloc.dart';
import 'package:lidle/blocs/password_recovery/password_recovery_bloc.dart';
import 'package:lidle/blocs/messages/messages_bloc.dart';
import 'package:lidle/blocs/company_messages/company_messages_bloc.dart';
import 'package:lidle/features/cart/presentation/bloc/cart_bloc.dart';
import 'package:lidle/blocs/catalog/catalog_bloc.dart';
import 'package:lidle/blocs/devices/devices_bloc.dart';
import 'package:lidle/blocs/wishlist/wishlist_bloc.dart';
import 'package:lidle/blocs/connectivity/connectivity_bloc.dart';
import 'package:lidle/blocs/connectivity/connectivity_state.dart';
import 'package:lidle/blocs/connectivity/connectivity_event.dart';
import 'package:lidle/services/device_info_service.dart';
import 'package:lidle/services/notification_service.dart';
import 'package:lidle/services/message_polling_service.dart';
import 'package:lidle/services/ai_completion_service.dart';
import 'package:lidle/services/badge_service.dart';
import 'package:lidle/core/cache/cache_service.dart';
import 'package:lidle/core/cache/cache_keys.dart';
import 'package:lidle/widgets/no_internet_screen.dart';
import 'package:path_provider/path_provider.dart';
import 'constants.dart';
import 'package:lidle/app/routes.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:lidle/services/push_service.dart';
import 'package:lidle/services/auth_service.dart';
import 'package:lidle/pages/auth/social_email_screen.dart';
import 'package:lidle/pages/profile_menu/settings/privacy_settings/napominanie_parolya.dart';
import 'dart:async';                                              // ← добавить
  

// RouteObserver для отслеживания навигации
final RouteObserver<ModalRoute<void>> routeObserver =
    RouteObserver<ModalRoute<void>>();
// ── Добавить рядом с routeObserver ──────────────
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

/// Запускает наблюдатели за ИИ-обработкой фида ТОЛЬКО если у пользователя есть
/// подключённый CRM-фид. Без фида следить не за чем.
///
/// Раньше на Android соединение жило в отдельном foreground-сервисе, который
/// висел с постоянным уведомлением «Слежу за ИИ-обработкой» и держал связь
/// даже у закрытого приложения. Сервис убран: Google Play считает удержание
/// соединения ради уведомлений неправильным использованием фонового сервиса
/// и отказывает в публикации. Уведомления при закрытом приложении теперь
/// доставляет Firebase, а соединение нужно только пока приложение открыто.
Future<void> _startFeedWatchersIfHasFeed() async {
  if (!await AiCompletionService.userHasFeed()) return;

  AiCompletionService.instance.start();
  WebSocketService().start();
}

// ============================================================
//  Callback Dispatcher для фоновых задач workmanager'а
// Эта функция вызывается в изолированном контексте (вне UI потока)
// ============================================================
@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    try {
      if (task == 'backgroundMessageCheck') {
        // Вызываем функцию проверки сообщений для фонового контекста
        final messagesOk = await backgroundMessageCheck();
        // 🤖 В том же цикле проверяем статус ИИ-обработки объявлений и, если
        // ИИ только что завершил обработку (all_done), показываем локальное
        // уведомление — оно приходит даже когда приложение закрыто.
        await backgroundAiStatusCheck();
        return messagesOk;
      }
      return false;
    } catch (e, st) {
      // log.e('❌ Background task ошибка: $e\n$st');
      return false;
    }
  });
}

// ============================================================
//  Главная функция
// Выполняет асинхронную инициализацию необходимых сервисов.
// ============================================================

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 🔧 ИНИЦИАЛИЗАЦИЯ: Загружаем конфигурацию из .env файла
  // Это определяет окружение (dev/prod) для всех API endpoints
  try {
    await dotenv.load(fileName: '.env');
    final environment = dotenv.env['APP_ENVIRONMENT'] ?? 'prod';

    // 🔍 ДЕБАГ: Выводим что прочитали из .env
    // log.w('🔍 DEBUG: APP_ENVIRONMENT из .env = "$environment"');
    // log.w('🔍 DEBUG: Все переменные .env: ${dotenv.env}');

    await AppConfig.initialize(environmentValue: environment);
    // log.i('✅ AppConfig инициализирован: ${AppConfig().environment.value}');
    // log.i('   API URL: ${AppConfig().apiBaseUrl}');
    // log.i('   WebSocket URL: ${AppConfig().wsUrl}');
    // log.i('   Images URL: ${AppConfig().imageBaseUrl}');
  } catch (e, st) {
    // log.e('❌ AppConfig инициализация ошибка: $e\n$st');
    // Используем production по умолчанию если .env не найден
    await AppConfig.initialize(environmentValue: 'prod');
    // log.w('⚠️ Использован fallback - production сервер');
  }

  // 🗺 ИНИЦИАЛИЗАЦИЯ: карты Яндекса (задача 71, 26.11.2026).
  //
  // Ключ отдаётся один раз на всё приложение, и только после чтения .env:
  // он лежит там же, рядом с настройками окружения. Если ключа нет или он
  // не подошёл, служба остаётся выключенной, и блоки с картой просто не
  // рисуются. Приложение от этого не падает.
  await MapService.init();

  // 🌙 ИНИЦИАЛИЗАЦИЯ: Workmanager для фоновых задач
  // Инициализируем callback dispatcher для обработки фоновых задач
  try {
    await Workmanager().initialize(
      callbackDispatcher,
      isInDebugMode: false, // Set to true for debug logging
    );
  } catch (e) {
    log.w('⚠️ Workmanager инициализация ошибка: $e');
  }

  // 🔔 ИНИЦИАЛИЗАЦИЯ: Firebase — доставка уведомлений при закрытом
  // приложении. Настройки берутся из android/app/google-services.json.
  //
  // Обработчик фоновых сообщений (onBackgroundMessage) намеренно НЕ
  // регистрируем. Он поднимает отдельный служебный движок Flutter, в
  // котором заново регистрируются все плагины, и VK ID при повторной
  // инициализации падает с «You've already initialized VKID». А нужды в
  // нём нет: уведомление при закрытом приложении показывает сама система,
  // данные из него читаются уже после запуска приложения.
  //
  // Ошибку глушим: без уведомлений приложение должно работать.
  try {
    await Firebase.initializeApp();
  } catch (e) {
    log.w('⚠️ Firebase инициализация ошибка: $e');
  }

  // 🚀 ОПТИМИЗАЦИЯ #1: Быстрая инициализация Hive (обязательна для кеша)
  // Инициализируем ДО runApp(), но максимально быстро без лишних задержек
  try {
    if (kIsWeb) {
      await Hive.initFlutter();
    } else {
      final appDocumentDir = await getApplicationDocumentsDirectory();
      await Hive.initFlutter(appDocumentDir.path);
    }
    await HiveService.init();

    // Чем человек подписывал комментарии в прошлый раз и есть ли у него
    // компания (17.12.2026). Поднимаем из памяти сразу, чтобы переключатель
    // в диалоге отзыва не появлялся с задержкой на ответ сервера.
    PodpisAvtora.podnyat();

    // 🔒 SECURITY МИГРАЦИЯ: Переносим старые токены из Hive в secure storage
    // Это критическая операция - должна выполниться ДО первого использования токенов
    await HiveService.migrateTokensToSecureStorage();

    // Токен гостевой корзины. Достаём сразу после Hive и до первых запросов:
    // без него человек, закрывший приложение, нашёл бы пустую корзину, потому
    // что сервер опознаёт гостевую корзину только по этому токену.
    await CartService.restoreToken();

    // Состав корзины подтягиваем В ФОНЕ, не задерживая запуск: он нужен
    // счётчикам на карточках товара, а не первому кадру. Если сеть недоступна,
    // приложение просто откроется без счётчиков, а не встанет на splash.
    unawaited(CartService.sync());

    // 🔧 DEPENDENCY INJECTION: Инициализируем Service Locator
    // Регистрируем все BLoCs, Services и Utilities
    // Это должно быть ПОСЛЕ Hive и ДО первого использования сервисов
    await setupServiceLocator();
  } catch (e) {
    // Продолжаем работу даже если Hive не инициализирован
    log.w('⚠️ Hive инициализация ошибка: $e');
  }

  // � ОПТИМИЗАЦИЯ #2: DeviceInfoService инициализируется асинхронно в фоне
  // Это не блокирует холодный старт (~50-80ms экономия)
  // Инициализация запускается без await, работает параллельно с UI отрисовкой
  DeviceInfoService.initialize().catchError((e) {
    log.w('⚠️ DeviceInfoService инициализация ошибка: $e');
  });

  // 🔔 ИНИЦИАЛИЗАЦИЯ: NotificationService для локальных пуш-уведомлений
  // Инициализируется без await, работает в фоне
  NotificationService().initialize().catchError((e) {
    log.w('⚠️ NotificationService инициализация ошибка: $e');
  });

  // 🔔 ИНИЦИАЛИЗАЦИЯ: Восстанавливаем бейдж на иконке приложения из кеша
  // Если были непрочитанные сообщения до перезагрузки, они будут показаны на иконке
  _restoreBadgeOnStartup().catchError((e) {
    log.w('⚠️ Восстановление бейджа ошибка: $e');
  });

  // 📩 ИНИЦИАЛИЗАЦИЯ: Загружаем сохранённые ID сообщений из хранилища
  // для восстановления Polling состояния после рестарта приложения
  MessagePollingService().loadLastMessageIds().catchError((e) {
    log.w('⚠️ MessagePollingService загрузка ID ошибка: $e');
  });

  // Отображение от края до края (05.10.2026).
  //
  // Google Play в рекомендациях пишет, что оно «может работать не у всех
  // пользователей». Причина в том, что мы красили системные полосы цветом
  // через statusBarColor и systemNavigationBarColor, а начиная с Android 15
  // система эти свойства не слушает: приложение и так рисуется под полосами,
  // а краска просто игнорируется. На одних телефонах выходило как задумано,
  // на других полосы оставались чужого цвета.
  //
  // Просим режим явно и делаем полосы прозрачными: фон под ними рисует само
  // приложение. Содержимое не уедет под них, экраны обёрнуты в SafeArea
  // (встречается 231 раз).
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: Brightness.light,
      // Без этого система подкладывает под полосу навигации свою полупрозрачную
      // подложку, и низ экрана выглядит грязнее, чем задумано.
      systemNavigationBarContrastEnforced: false,
      systemStatusBarContrastEnforced: false,
    ),
  );

  runApp(const LidleApp());
}

// ============================================================
//  Обёртка для отображения экрана отсутствия интернета
// ============================================================

class AppWrapper extends StatefulWidget {
  const AppWrapper({super.key});

  @override
  State<AppWrapper> createState() => _AppWrapperState();
}

class _AppWrapperState extends State<AppWrapper> {
  StreamSubscription? _newListingSubscription;   // ← добавить

  @override
  void initState() {                              // ← добавить весь блок
    super.initState();

    // 🔔 Подключаем уведомления и при обычном запуске, а не только сразу
    // после входа.
    //
    // Токен устройства выдаёт Firebase, и он меняется: при переустановке
    // приложения, очистке данных и иногда сам по себе. Старый после этого
    // мёртв, Google на него отвечает NOT_FOUND. Раньше регистрация висела
    // только на переходе «вошёл в аккаунт», поэтому у человека с уже
    // сохранённой сессией новый токен на сервер не уезжал никогда: вход не
    // повторялся, подписка на обновление токена жила внутри init(), а init()
    // не вызывался. Уведомления тихо переставали приходить навсегда.
    //
    // Если пользователь не авторизован, init() сам ничего не отправит и
    // просто отложит регистрацию до входа.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (TokenService.currentToken != null) {
        PushService.instance.init();

        // Приложение построено и сессия прочитана: можно открывать экран по
        // уведомлению, которым приложение и запустили. До этой секунды
        // переход некуда делать, поэтому `PushRouter` его откладывает.
        PushRouter.markReady();
      }
    });

    _newListingSubscription =
        NewListingNotifier.instance.onNewListing.listen((advert) {
      navigatorKey.currentState?.push(
        MaterialPageRoute(builder: (_) => PublishedScreen(advert: advert)),
      ).then((_) {
        // Очищаем последнее уведомление после того как PublishedScreen закрывается
        NewListingNotifier.instance.clearLastNotification();
      });
    });
  }

  @override
  void dispose() {                                // ← добавить весь блок
    _newListingSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<ConnectivityBloc, ConnectivityState>(
    // ... дальше всё без изменений
      builder: (context, state) {
        // Показываем экран отсутствия интернета или несоответствия типа подключения
        if (state is DisconnectedState) {
          return NoInternetScreen(
            onRetry: () {
              // Проверяем соединение снова
              context.read<ConnectivityBloc>().add(
                const CheckConnectivityEvent(),
              );
            },
            reason: state.reason,
            availableTypes: state.availableTypes,
            preferredType: state.preferredType,
          );
        }

        // Показываем основное приложение при наличии соединения
        return const HomePage();
      },
    );
  }
}

// ============================================================
//  Корневой виджет приложения
// ============================================================

class LidleApp extends StatelessWidget {
  /// Конструктор для LidleApp.
  const LidleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        // 🔐 Auth BLoC - с инициализацией проверки статуса
        BlocProvider<AuthBloc>(
          create: (_) => sl<AuthBloc>()..add(const CheckAuthStatusEvent()),
        ),
        // 🏠 Navigation BLoC
        BlocProvider<NavigationBloc>(
          create: (_) => sl<NavigationBloc>(),
        ),
        // 📋 Listings BLoC
        BlocProvider<ListingsBloc>(
          create: (_) => sl<ListingsBloc>(),
        ),
        // 👤 Profile BLoC
        BlocProvider<ProfileBloc>(
          create: (_) => sl<ProfileBloc>(),
        ),
        // 🔐 Password Recovery BLoC
        BlocProvider<PasswordRecoveryBloc>(
          create: (_) => sl<PasswordRecoveryBloc>(),
        ),
        // 💬 Messages BLoC
        BlocProvider<MessagesBloc>(
          create: (_) => sl<MessagesBloc>(),
        ),
        // 🏢 Company Messages BLoC
        BlocProvider<CompanyMessagesBloc>(
          create: (_) => sl<CompanyMessagesBloc>(),
        ),
        // 🛒 Cart BLoC
        BlocProvider<CartBloc>(
          create: (_) => sl<CartBloc>(),
        ),
        // 🏢 Catalog BLoC
        BlocProvider<CatalogBloc>(
          create: (_) => sl<CatalogBloc>(),
        ),
        // 📱 Devices BLoC
        BlocProvider<DevicesBloc>(
          create: (_) => sl<DevicesBloc>(),
        ),
        // ❤️ Wishlist BLoC
        BlocProvider<WishlistBloc>(
          create: (_) => sl<WishlistBloc>(),
        ),
        // 📡 Connectivity BLoC
        BlocProvider<ConnectivityBloc>(
          create: (_) => sl<ConnectivityBloc>(),
        ),
      ],
      child: BlocListener<AuthBloc, AuthState>(
        listener: (context, state) {
          // Управляем TokenService в зависимости от состояния авторизации
          if (state is AuthAuthenticated) {
            // Пользователь авторизован — запускаем фоновое обновление токена
            sl<TokenService>().init(context);

            // 🎏 Синхронизируем локальное избранное с серверным при авторизации
            context.read<WishlistBloc>().add(const SyncLocalWishlistOnAuthEvent());

            // � Загружаем сообщения для бейджа в bottom_navigation (на ЛЮБОМ экране)
            // Это обеспечивает показ бейджа сразу после авторизации без открытия messages_page
            context.read<MessagesBloc>().loadMessagesFromAPI();

            // 🔔 Подключаем устройство к пуш-уведомлениям. Именно здесь, а не
            // при запуске: токен устройства привязывается к аккаунту, и без
            // авторизации отправлять его некуда.
            PushService.instance.init();

            // Теперь переход по уведомлению есть кому принять: если человек
            // открыл приложение нажатием на пуш и попал на вход, нужный экран
            // откроется сразу после входа.
            PushRouter.markReady();

            // �🔔 Запускаем систему мониторинга новых сообщений (FOREGROUND timer)
            sl<MessagePollingService>().startPolling(
              interval: const Duration(seconds: 15),
            );

            // 🤖 Наблюдатель за завершением ИИ-обработки объявлений из фида и
            // WebSocket/foreground-сервис запускаем ТОЛЬКО если у пользователя
            // есть подключённый фид. Если пользователь не заливал фид, следить
            // не за чем и постоянное уведомление «Слежу за ИИ-обработкой»
            // показывать не нужно.
            _startFeedWatchersIfHasFeed();

            // 🌙 Запускаем BACKGROUND задачу для проверки сообщений
            // Эта задача запускается периодически даже когда приложение свернуто
            Workmanager().registerPeriodicTask(
              'check-messages',
              'backgroundMessageCheck',
              frequency: const Duration(minutes: 15),
              initialDelay: const Duration(seconds: 30),
            );

            log.d('🌙 Запущена фоновая задача проверки сообщений');

            // 📧 Соцвход без почты (16.09.2026). ВК отдаёт её не всегда, и
            // тогда у человека служебный адрес vk_123@social.lidle.io: письма
            // не дойдут, объявление не опубликуется. Просим настоящую почту
            // сразу после входа, пока человек помнит, что он только что вошёл.
            //
            // Следующим кадром, а не прямо здесь: мы внутри обработчика
            // состояния, и навигация из него спорит с переходом, который
            // делает сам экран входа.
            if (AuthService.needsEmail) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!AuthService.needsEmail) return;

                navigatorKey.currentState?.push(
                  MaterialPageRoute(
                    builder: (_) => const SocialEmailScreen(),
                  ),
                );
              });
            } else {
              // 🔑 Напоминание придумать пароль (21.12.2026). Только тем, кто
              // вошёл через соцсеть и прожил у нас три дня: без пароля они не
              // войдут с компьютера и не восстановят доступ. Показывается один
              // раз, решает об этом сам помощник внутри.
              //
              // Не вместе с просьбой указать почту: два окна подряд это уже
              // допрос, да и пароль без почты всё равно задать нельзя.
              WidgetsBinding.instance.addPostFrameCallback((_) {
                final ekran = navigatorKey.currentContext;

                if (ekran == null) return;

                NapominanieParolya.proverit(ekran);
              });
            }
          } else if (state is AuthLoggedOut || state is AuthTokenExpired) {
            // Пользователь вышел или токен истёк — останавливаем таймер
            sl<TokenService>().dispose();

            // 🔔 Останавливаем мониторинг новых сообщений (FOREGROUND)
            sl<MessagePollingService>().stopPolling();

            // 🔕 Отвязываем устройство от уведомлений, чтобы следующему
            // пользователю этого телефона не приходили чужие сообщения.
            PushService.instance.unregister();

            // Отложенный переход больше не его: следующий вход начнётся с
            // чистого листа.
            PushRouter.reset();

            // Чужая компания следующему человеку на этом телефоне не нужна.
            PodpisAvtora.sbros();

            // Разговор с помощником тоже чужой: там могли быть свои брони,
            // объявления и переписка с продавцом.
            RazgovorPomoshchnika.sbros();

            // 🤖 Останавливаем наблюдатель за ИИ-обработкой.
            AiCompletionService.instance.stop();

            // 🔌 Отключаем WebSocket.
            WebSocketService().stop();

            // 🌙 Отменяем BACKGROUND задачу
            Workmanager().cancelByTag('check-messages');
            // log.d('🌙 Отменена фоновая задача проверки сообщений');
          }

          // При истечении токена — перенаправляем на экран входа
          if (state is AuthTokenExpired) {
            // Закрываем все экраны и открываем SignIn
            Navigator.of(
              context,
              rootNavigator: true,
            ).pushNamedAndRemoveUntil(SignInScreen.routeName, (route) => false);
            // Показываем уведомление пользователю
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Сессия истекла. Пожалуйста, войдите снова.'),
                backgroundColor: Colors.orange,
                duration: Duration(seconds: 4),
              ),
            );
          }
        },
        child: MaterialApp(
          title: appTitle,
          debugShowCheckedModeBanner: false,
          navigatorKey: navigatorKey,   // ← добавить эту строку
          theme: ThemeData(
            fontFamily: 'Roboto',
            brightness: Brightness.dark,

            // Всплывающие сообщения внизу экрана: белый текст на тёмном.
            //
            // Так было: цвет текста брался у Material по умолчанию, а он
            // рассчитан на светлую подложку. Мы же почти везде передаём свой
            // тёмный фон, и получался тёмно-серый текст на тёмно-синем —
            // «Товар в корзине» приходилось разглядывать. Поймали
            // 14.09.2026.
            //
            // Лечим ТЕМОЙ, а не по месту: сообщений в приложении больше
            // четырёхсот, и править их поштучно значит пропустить половину и
            // развести десять оттенков.
            snackBarTheme: const SnackBarThemeData(
              backgroundColor: secondaryBackground,
              contentTextStyle: TextStyle(
                color: Colors.white,
                fontSize: 14,
                height: 1.35,
              ),

              // Кнопка внутри сообщения («Отменить», «Перейти») — фирменным
              // синим: белым она сливалась бы с текстом.
              actionTextColor: activeIconColor,
            ),

            /*
             * КРУЖОК ЗАГРУЗКИ ВЕЗДЕ ОДНОГО ЦВЕТА (14.12.2026).
             *
             * Так было: цвет брался у Material по умолчанию, то есть
             * сиреневый. На главном экране кружку цвет задавали руками, и
             * он был наш синий, а на экране фильтров и во многих других
             * местах рядом крутился сиреневый. Разных кружков в приложении
             * полторы сотни, править их поштучно значит пропустить
             * половину. Нашла Анна 14.12.2026.
             *
             * Задаём ТЕМОЙ. Кружки, которым цвет назначен по месту
             * осознанно (белый на синей кнопке, серый в подписи про слабую
             * связь), остаются как были: тема их не перебивает.
             */
            progressIndicatorTheme: const ProgressIndicatorThemeData(
              color: accentColor,
              circularTrackColor: Colors.transparent,
            ),
          ),
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          supportedLocales: const [Locale('en', ''), Locale('ru', '')],
          // Второй наблюдатель ведёт список открытых экранов (16.12.2026):
          // по нему нижнее меню возвращается к уже открытому экрану вместо
          // того, чтобы плодить копии.
          navigatorObservers: [routeObserver, StekMarshrutov.instance],
          /*
           * Слой помощника поверх всех экранов (задача 122, 17.12.2026).
           *
           * Стоит ЗДЕСЬ, над навигатором, а не на каждом экране по месту:
           * экранов у нас около сотни, и класть кнопку по одной значит
           * забыть половину и ещё раз забыть при добавлении нового экрана.
           *
           * Отсюда же слой слышит прокрутку любого списка в приложении и
           * умеет прятать кнопку, пока человек листает.
           */
          builder: (context, home) {
            if (home == null) {
              return ErrorWidget(Exception('Unknown error'));
            }

            return SloyPomoshchnika(child: home);
          },

          // Production home с обёрткой для проверки интернета
          home: const AppWrapper(),
          // home: const PublishedScreen(),
          // home: const PropertyDetailsScreen(),
          routes: AppRoutes.routes,
        ),
      ),
    );
  }
}

// ============================================================
//  Вспомогательная функция: Восстановить бейдж при запуске
// ============================================================
/// Восстанавливает количество непрочитанных сообщений на иконке приложения
/// при запуске из кешированных данных.
/// 
/// Это гарантирует, что если пользователь закрыл приложение с 5 непрочитанными
/// сообщениями, при следующем запуске ба увидит бейдж "5" на иконке приложения,
/// пока сообщения не будут загружены с сервера.
Future<void> _restoreBadgeOnStartup() async {
  try {
    log.d('🔔 Восстановление бейджа при запуске приложения...');
    
    // Получаем кешированные сообщения
    final cached = AppCacheService().get<Map<String, dynamic>>(CacheKeys.messagesData);
    
    if (cached == null) {
      log.d('ℹ️ Кеш сообщений пуст, бейдж не требуется на этом этапе');
      return;
    }
    
    final mainMessages = cached['main'] as List? ?? [];
    
    if (mainMessages.isEmpty) {
      log.d('ℹ️ Нет кешированных сообщений');
      return;
    }
    
    // Рассчитываем общее количество непрочитанных
    int totalUnread = 0;
    for (final msg in mainMessages) {
      final count = (msg as Map)['unreadCount'];
      final unreadInt = count is int ? count : int.tryParse(count.toString()) ?? 0;
      totalUnread += unreadInt;
    }
    
    if (totalUnread > 0) {
      log.i('🔔 Восстановлено $totalUnread непрочитанных сообщений на иконке приложения');
      await BadgeService().updateBadgeCount(totalUnread);
    } else {
      log.d('ℹ️ Нет непрочитанных сообщений в кеше');
    }
  } catch (e, st) {
    log.w('⚠️ Ошибка восстановления бейджа: $e\n$st');
  }
}
