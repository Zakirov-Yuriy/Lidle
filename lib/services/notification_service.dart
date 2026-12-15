// ============================================================
// "Сервис: Управление lokальными пуш-уведомлениями"
// ============================================================
//
// Сервис для работы с локальными пуш-уведомлениями.
// Отправляет уведомления когда приходит новое сообщение в чат.
// Использует flutter_local_notifications для кроссплатформенности.

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:logger/logger.dart';
import 'package:permission_handler/permission_handler.dart';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'dart:io';
import 'package:lidle/services/push_router.dart';
import 'badge_service.dart';

class NotificationService {
  static final NotificationService _instance = NotificationService._internal();
  static final _logger = Logger();

  late FlutterLocalNotificationsPlugin _flutterLocalNotificationsPlugin;
  bool _isInitialized = false;

  factory NotificationService() {
    return _instance;
  }

  NotificationService._internal();

  /// Инициализация сервиса уведомлений
  /// ДОЛЖНА вызваться в main.dart до runApp()
  Future<void> initialize() async {
    if (_isInitialized) {
      _logger.i('NotificationService уже инициализирован');
      return;
    }

    _flutterLocalNotificationsPlugin = FlutterLocalNotificationsPlugin();

    // Android конфигурация
    const AndroidInitializationSettings androidInitSettings =
        AndroidInitializationSettings('@mipmap/ic_launcher');

    // iOS конфигурация
    const DarwinInitializationSettings iosInitSettings =
        DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );

    const InitializationSettings initSettings = InitializationSettings(
      android: androidInitSettings,
      iOS: iosInitSettings,
    );

    await _flutterLocalNotificationsPlugin.initialize(
      initSettings,
      onDidReceiveNotificationResponse: _onNotificationTapped,
    );

    // Запрашиваем разрешения на iOS 10+
    await _flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin>()
        ?.requestPermissions(
          alert: true,
          badge: true,
          sound: true,
        );

    // Запрашиваем разрешение POST_NOTIFICATIONS на Android 13+ (API 33+)
    await Permission.notification.request();

    // Каналы уведомлений создаём сразу, до первого уведомления.
    await _createAndroidChannels();

    // 🔔 Инициализируем BadgeService для работы с бейджами на иконке приложения
    await BadgeService().initialize();

    _isInitialized = true;
    _logger.i('✅ NotificationService инициализирован');
  }

  /// Создать каналы уведомлений Android заранее, при запуске приложения.
  ///
  /// Зачем это нужно.
  ///
  /// Начиная с Android 8 каждое уведомление обязано принадлежать каналу,
  /// и канал должен существовать на телефоне ДО показа уведомления.
  /// Раньше каналы у нас появлялись сами собой в момент, когда приложение
  /// впервые показывало уведомление своими силами. Для локальных уведомлений
  /// этого хватало, но пуш от Firebase приходит, когда приложение закрыто:
  /// показывает его система, а не наш код, и создавать канал в этот момент
  /// уже некому. Канала нет — уведомление молча отбрасывается, при этом
  /// сервер получает от Google ответ «принято». Именно на этом мы потеряли
  /// время 29.08.2026: сервер отчитывался об успехе, а на телефоне не
  /// появлялось ничего.
  ///
  /// Важно: у существующего канала система не даёт менять важность и звук,
  /// это решение пользователя. Название и описание обновляются — их можно
  /// править спокойно.
  Future<void> _createAndroidChannels() async {
    final android = _flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();

    if (android == null) {
      return;
    }

    try {
      // Сообщения в чатах. Важность максимальная: такое уведомление
      // всплывает поверх экрана и звучит, как в мессенджерах.
      const AndroidNotificationChannel chatChannel = AndroidNotificationChannel(
        'chat_messages_channel',
        'Сообщения в чатах',
        description: 'Уведомления о новых сообщениях в чатах',
        importance: Importance.max,
        playSound: true,
        enableVibration: true,
      );

      // Всё остальное: статус объявлений, новости сервиса. Обычная
      // важность, без всплытия поверх экрана.
      const AndroidNotificationChannel generalChannel =
          AndroidNotificationChannel(
        'general_channel',
        'Общие уведомления',
        description: 'Статус объявлений и другие оповещения сервиса',
        importance: Importance.defaultImportance,
      );

      // Заказы. Отдельно от общего канала намеренно: у общего обычная
      // важность, и уведомление тихо ложится в шторку, не всплывая и не
      // звуча. Для заказа это неверно: продавца ждёт покупатель, а
      // покупателя ждёт собранный заказ. Важность как у сообщений в чате.
      const AndroidNotificationChannel ordersChannel =
          AndroidNotificationChannel(
        'orders_channel',
        'Заказы',
        description: 'Новые заказы, готовность к выдаче и отмены',
        importance: Importance.max,
        playSound: true,
        enableVibration: true,
      );

      // Отклики и предложения цены (задача 107, 15.12.2026). Раньше шли
      // общим каналом и ложились в шторку беззвучно: человек предложил свою
      // цену и ждёт ответа, а продавец узнавал об этом через час.
      //
      // Отдельным каналом, а не вместе с заказами, намеренно: в настройках
      // уведомлений телефона это отдельный переключатель, и отклики можно
      // выключить, не трогая заказы.
      const AndroidNotificationChannel dealsChannel =
          AndroidNotificationChannel(
        'deals_channel',
        'Отклики и предложения',
        description: 'Отклики на объявления и предложения цены',
        importance: Importance.max,
        playSound: true,
        enableVibration: true,
      );

      await android.createNotificationChannel(chatChannel);
      await android.createNotificationChannel(generalChannel);
      await android.createNotificationChannel(ordersChannel);
      await android.createNotificationChannel(dealsChannel);

      _logger.i('✅ Каналы уведомлений созданы');
    } catch (e) {
      // Без каналов приложение продолжает работать, просто уведомления
      // могут не показаться. Ронять запуск из-за этого нельзя.
      _logger.w('⚠️ Не удалось создать каналы уведомлений: $e');
    }
  }

  /// Отправить уведомление о новом сообщении в чате
  ///
  /// Параметры:
  /// - [senderName] - имя отправителя сообщения
  /// - [messageText] - текст сообщения
  /// - [chatId] - ID чата для навигации при клике
  /// - [senderImage] - опциональный URL аватара отправителя
  Future<void> showChatMessageNotification({
    required String senderName,
    required String messageText,
    required int chatId,
    String? senderImage,
  }) async {
    _logger.i('📬 showChatMessageNotification вызван:');
    _logger.i('  - senderName: $senderName');
    _logger.i('  - messageText: $messageText');
    _logger.i('  - chatId: $chatId');
    _logger.i('  - senderImage: ${senderImage != null ? "$senderImage" : "null"}');
    
    if (!_isInitialized) {
      _logger.w('⚠️ NotificationService не инициализирован');
      return;
    }

    try {
      // Обрезаем длинный текст сообщения
      final displayText = messageText.length > 100 
          ? '${messageText.substring(0, 100)}...' 
          : messageText;

      // Создаём улучшенный стиль Big Text для Android 5+
      // Это позволяет показать больше информации в раскрытом виде
      final BigTextStyleInformation bigTextStyle = BigTextStyleInformation(
        displayText,
        contentTitle: senderName,
      );

      // Android уведомление с красивым стилем
      // Загружаем и кешируем аватар отправителя если доступен
      String? largeIconPath;
      _logger.d('🔍 Проверка avatara: senderImage=$senderImage, isEmpty=${senderImage?.isEmpty}, isNotNull=${senderImage != null}');
      
      if (senderImage != null && senderImage.isNotEmpty) {
        _logger.i('📥 Загрузка аватара: $senderImage');
        try {
          largeIconPath = await _downloadAndCacheImage(senderImage);
          if (largeIconPath != null) {
            _logger.i('✅ Аватар успешно загружен и применен');
            _logger.d('   Путь: $largeIconPath');
          } else {
            _logger.w('⚠️ _downloadAndCacheImage вернул null');
          }
        } catch (e) {
          _logger.e('❌ Ошибка загрузки аватара: $e');
          // Продолжаем без аватара если ошибка
        }
      } else {
        _logger.d('ℹ️ Аватар не предоставлен (null или пусто)');
      }
      
      final AndroidNotificationDetails androidDetails =
          AndroidNotificationDetails(
        'chat_messages_channel',
        'Chat Messages',
        channelDescription: 'Уведомления о новых сообщениях в чатах',
        importance: Importance.max,
        priority: Priority.high,
        playSound: true,
        enableVibration: true,
        vibrationPattern: Int64List.fromList([0, 250, 250, 250]),
        styleInformation: bigTextStyle,
        // 🎨 Используем аватар отправителя слева от уведомления
        largeIcon: largeIconPath != null ? FilePathAndroidBitmap(largeIconPath) : null,
        // Log: аватар применен? largeIconPath=$largeIconPath
        // Форматирование как в чате-мессенджере
        showWhen: true,
        ticker: 'Новое сообщение',
      );

      // iOS уведомление с красивым оформлением
      const DarwinNotificationDetails iosDetails =
          DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
        sound: 'default',
        threadIdentifier: 'chat',
      );

      final NotificationDetails platformDetails = NotificationDetails(
        android: androidDetails,
        iOS: iosDetails,
      );

      // Форматируем заголовок с именем и статусом "Сейчас"
      final title = '$senderName • Сейчас';

      await _flutterLocalNotificationsPlugin.show(
        chatId,
        title,
        displayText,
        platformDetails,
        payload: 'chat_$chatId',
      );

      // 🔔 Обновляем бейдж на иконке приложения с количеством новых сообщений
      await BadgeService().incrementBadge();

      _logger.i(
        '📬 Отправлено красивое уведомление от $senderName (чат #$chatId)',
      );
    } catch (e) {
      _logger.e('❌ Ошибка отправки уведомления: $e');
    }
  }

  /// Отправить уведомление общего типа
  Future<void> showNotification({
    required String title,
    required String body,
    required int id,
    String? payload,

    /// Канал уведомления. По умолчанию общий, тихий: статусы объявлений и
    /// новости сервиса всплывать поверх экрана не должны. Заказы передают
    /// сюда свой канал, у него важность как у чата.
    String channelId = 'general_channel',
  }) async {
    if (!_isInitialized) {
      _logger.w('⚠️ NotificationService не инициализирован');
      return;
    }

    try {
      // Громкие каналы перечислены поимённо (15.12.2026). Раньше тут стояло
      // «всё, что не общий канал, громкое», и название канала подписывалось
      // как «Заказы» независимо от того, какой канал на самом деле.
      // Название видно в настройках уведомлений телефона, и отклик,
      // подписанный заказом, сбивает с толку.
      //
      // Важность и звук у уже созданного канала система менять не даёт, это
      // решение человека. Здесь мы лишь не противоречим каналу: указать
      // обычную важность для громкого канала значит получить тихое
      // уведомление.
      const Map<String, String> nazvaniyaKanalov = {
        'chat_messages_channel': 'Сообщения в чатах',
        'orders_channel': 'Заказы',
        'deals_channel': 'Отклики и предложения',
        'general_channel': 'Общие уведомления',
      };

      final bool isLoud = channelId != 'general_channel';

      final AndroidNotificationDetails androidDetails =
          AndroidNotificationDetails(
        channelId,
        nazvaniyaKanalov[channelId] ?? 'Общие уведомления',
        importance: isLoud ? Importance.max : Importance.defaultImportance,
        priority: isLoud ? Priority.high : Priority.defaultPriority,
      );

      final NotificationDetails platformDetails = NotificationDetails(
        android: androidDetails,
      );

      await _flutterLocalNotificationsPlugin.show(
        id,
        title,
        body,
        platformDetails,
        payload: payload,
      );

      _logger.i('📬 Отправлено общее уведомление: $title');
    } catch (e) {
      _logger.e('❌ Ошибка отправки уведомления: $e');
    }
  }

  /// Закрыть уведомление по ID
  Future<void> cancelNotification(int id) async {
    try {
      await _flutterLocalNotificationsPlugin.cancel(id);
      _logger.i('✅ Уведомление #$id отменено');
    } catch (e) {
      _logger.e('❌ Ошибка при отмене уведомления: $e');
    }
  }

  /// Закрыть все уведомления
  Future<void> cancelAllNotifications() async {
    try {
      await _flutterLocalNotificationsPlugin.cancelAll();
      _logger.i('✅ Все уведомления отменены');
    } catch (e) {
      _logger.e('❌ Ошибка при отмене всех уведомлений: $e');
    }
  }

  /// Callback при клике на уведомление
  void _onNotificationTapped(NotificationResponse response) {
    _logger.i('👆 Пользователь нажал на уведомление: ${response.payload}');

    // Переход делает `PushRouter`: он понимает и старую подпись `chat_42`,
    // и новую, где привязка едет целиком. Раньше здесь стояло TODO, и
    // нажатие на уведомление при открытом приложении не вело никуда.
    PushRouter.handlePayload(response.payload);
  }

  /// Загружает изображение с URL и кеширует в временную папку
  /// 
  /// Параметры:
  /// - [imageUrl] - URL изображения (аватара отправителя)
  /// 
  /// Возвращает: путь к сохраненному файлу или null если ошибка
  Future<String?> _downloadAndCacheImage(String imageUrl) async {
    _logger.d('🔌 _downloadAndCacheImage начало: imageUrl=$imageUrl');
    try {
      if (imageUrl.isEmpty || !imageUrl.startsWith('http')) {
        _logger.e('❌ ПРОБЛЕМА: Неправильный URL аватара: $imageUrl');
        return null;
      }
      
      // Скачиваем изображение с таймаутом 5 секунд
      _logger.d('📡 Скачивание из интернета: $imageUrl');
      final response = await http.get(Uri.parse(imageUrl)).timeout(
        const Duration(seconds: 5),
        onTimeout: () => throw Exception('Timeout при загрузке изображения'),
      );
      _logger.d('📡 Получен ответ: statusCode=${response.statusCode}, bytes=${response.bodyBytes.length}');
      
      if (response.statusCode != 200) {
        _logger.e('❌ ПРОБЛЕМА: HTTP ${response.statusCode}: ${response.reasonPhrase}');
        throw Exception('HTTP ${response.statusCode}: ${response.reasonPhrase}');
      }
      
      // Получаем папку для кеша приложения
      _logger.d('💾 Получаем temp directory...');
      final tempDir = await getTemporaryDirectory();
      _logger.d('💾 Temp directory: ${tempDir.path}');
      
      // Генерируем уникальное имя файла на основе URL
      final fileName = 'avatar_${imageUrl.hashCode.abs()}.jpg';
      final filePath = '${tempDir.path}/$fileName';
      _logger.d('💾 Путь файла: $filePath');
      
      // Сохраняем файл на диск
      _logger.d('💾 Сохранение ${response.bodyBytes.length} bytes на диск...');
      final file = File(filePath);
      await file.writeAsBytes(response.bodyBytes);
      _logger.d('💾 Файл успешно сохранен: ${file.existsSync()}');
      
      _logger.i('✅ _downloadAndCacheImage успешно завершена');
      _logger.d('💾 Аватар сохранен: $filePath (${response.bodyBytes.length} bytes)');
      return filePath;
      
    } catch (e, stackTrace) {
      _logger.e('❌ ПРОБЛЕМА в _downloadAndCacheImage: $e');
      _logger.e('📍 StackTrace: $stackTrace');
      return null;  // Возвращаем null вместо выброса исключения
    }
  }

}
