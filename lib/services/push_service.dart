// ============================================================
// "Сервис: пуш-уведомления через Firebase Cloud Messaging"
// ============================================================
//
// Зачем это нужно.
//
// Раньше уведомления держались на постоянном соединении с нашим сервером,
// которое жило внутри приложения. Пока приложение открыто или свёрнуто,
// такое соединение работает. Но как только пользователь закрывает
// приложение из списка задач, Android убивает и его, и соединение: система
// не даёт закрытому приложению держать сеть, и с каждой версией правило
// строже.
//
// Firebase Cloud Messaging решает это иначе: уведомление доставляет сервис
// Google, который на телефоне работает всегда. Он и показывает уведомление,
// и при необходимости будит приложение. Так сделаны все мессенджеры.
//
// Дополнительно это снимает риск отказа в Google Play: обоснование
// «держим соединение ради уведомлений» там считают неправильным
// использованием фоновых сервисов.

import 'dart:io';

import 'package:firebase_messaging/firebase_messaging.dart';

import 'package:lidle/core/logger.dart';
import 'package:lidle/services/api_service.dart';
import 'package:lidle/services/chat_events.dart';
import 'package:lidle/services/notification_service.dart';
import 'package:lidle/services/push_router.dart';
import 'package:lidle/services/token_service.dart';

class PushService {
  PushService._();

  static final PushService instance = PushService._();

  bool _initialized = false;
  String? _lastSentToken;

  /// Токен, полученный до входа в аккаунт. Отправлять его тогда некуда, но и
  /// терять нельзя: следующий раз Firebase выдаст тот же самый и обновления
  /// не будет, а сервер про него так и не узнает.
  String? _pendingToken;

  /// Подключить уведомления. Вызывается после успешного входа: без токена
  /// пользователя отправлять регистрацию некуда.
  Future<void> init() async {
    // iOS подключим отдельно, там нужен сертификат APNs.
    if (!Platform.isAndroid) {
      return;
    }

    try {
      final messaging = FirebaseMessaging.instance;

      // Разрешение на уведомления. На Android 13 и новее система спрашивает
      // его у пользователя; на более старых выдаётся автоматически.
      final settings = await messaging.requestPermission();
      if (settings.authorizationStatus == AuthorizationStatus.denied) {
        log.w('🔕 Пользователь запретил уведомления');
        return;
      }

      if (!_initialized) {
        // Уведомление пришло, когда приложение открыто. В этом случае
        // система его не показывает, рисуем сами.
        FirebaseMessaging.onMessage.listen(_showForegroundNotification);

        // Токен меняется при переустановке, очистке данных и иногда сам по
        // себе. Старый после этого перестаёт работать, поэтому новый сразу
        // отправляем на сервер.
        messaging.onTokenRefresh.listen(_sendTokenToBackend);

        // Нажатие на уведомление, когда приложение свёрнуто.
        FirebaseMessaging.onMessageOpenedApp.listen(_openFromMessage);

        // И то же самое, если приложение было закрыто совсем: уведомление,
        // которым его открыли, приходит отдельным способом и только один раз.
        final initial = await messaging.getInitialMessage();
        if (initial != null) {
          _openFromMessage(initial);
        }

        _initialized = true;
      }

      // Отложенный токен, полученный до входа, отправляем в первую очередь.
      final pending = _pendingToken;
      if (pending != null) {
        await _sendTokenToBackend(pending);
      }

      final token = await messaging.getToken();
      if (token != null) {
        await _sendTokenToBackend(token);
      } else {
        log.w('⚠️ Не удалось получить токен FCM');
      }
    } catch (e) {
      // Уведомления — не критичная часть: если что-то пошло не так,
      // приложение должно продолжать работать.
      log.w('⚠️ Не удалось подключить пуш-уведомления: $e');
    }
  }

  /// Отвязать устройство при выходе из аккаунта, чтобы новому владельцу
  /// телефона или следующему пользователю не приходили чужие уведомления.
  Future<void> unregister() async {
    if (!Platform.isAndroid) {
      return;
    }

    try {
      final token = _lastSentToken ?? await FirebaseMessaging.instance.getToken();
      final authToken = TokenService.currentToken;

      if (token != null && authToken != null) {
        // Токен устройства длинный и со спецсимволами, поэтому передаём его
        // телом запроса, а не в адресе.
        await ApiService.delete(
          '/me/push/device',
          token: authToken,
          body: {'token': token},
        );
      }
      await FirebaseMessaging.instance.deleteToken();
      _lastSentToken = null;
    } catch (e) {
      log.w('⚠️ Не удалось отвязать устройство от уведомлений: $e');
    }
  }

  /// Отправить токен устройства на бэкенд.
  Future<void> _sendTokenToBackend(String token) async {
    if (token == _lastSentToken) {
      return;
    }

    final authToken = TokenService.currentToken;
    if (authToken == null) {
      // Запоминаем: отправим, как только человек войдёт.
      _pendingToken = token;
      log.d('🔒 Токен FCM получен, но пользователь не авторизован — отложим');
      return;
    }

    try {
      await ApiService.post(
        '/me/push/device',
        {'token': token, 'platform': 'android'},
        token: authToken,
      );
      _lastSentToken = token;
      _pendingToken = null;
      log.i('✅ Устройство подключено к пуш-уведомлениям');
    } catch (e) {
      log.w('⚠️ Не удалось отправить токен устройства: $e');
    }
  }

  /// Куда вести человека, нажавшего на уведомление.
  ///
  /// Весь разбор живёт в `PushRouter`: он один на все три состояния
  /// приложения и на оба источника нажатия, системное уведомление и
  /// нарисованное самим приложением. Раньше разбор был здесь, понимал только
  /// брони и заказы, а сообщения не вели никуда.
  void _openFromMessage(RemoteMessage message) {
    PushRouter.handle(Map<String, dynamic>.from(message.data));
  }

  /// Показать уведомление, пришедшее при открытом приложении.
  Future<void> _showForegroundNotification(RemoteMessage message) async {
    final notification = message.notification;
    if (notification == null) {
      return;
    }

    final data = message.data;
    final chatId = int.tryParse('${data['chat_id'] ?? ''}');

    if (chatId != null) {
      // Открытую переписку обновляем сразу (12.10.2026). Раньше экран ждал
      // своего таймера, и человек видел уведомление о сообщении, которого в
      // ленте ещё нет. Выглядело как поломка чата.
      ChatEvents.instance.notifyIncoming(chatId);

      // Если человек смотрит ровно на этот чат, уведомление не показываем:
      // сообщение он и так сейчас увидит, а подсказка поверх собственного
      // разговора только мешает. Так ведут себя все мессенджеры.
      if (ChatEvents.instance.isOpen(chatId)) {
        return;
      }
    }

    // Сообщение в чате показываем отдельным видом уведомления: у него есть
    // имя отправителя и переход в нужный чат по нажатию.
    if (chatId != null) {
      await NotificationService().showChatMessageNotification(
        senderName: notification.title ?? 'Новое сообщение',
        messageText: notification.body ?? '',
        chatId: chatId,
        senderImage: data['sender_avatar'] as String?,
      );
      return;
    }

    // Отклик и предложение цены от того, с кем человек прямо сейчас
    // разговаривает, не показываем (12.10.2026). Оба заводят сообщение в
    // переписке, и человек увидит его в ленте через секунду. Подсказка
    // поверх собственного разговора только мешает.
    final type = '${data['type'] ?? ''}';

    if (type == 'response' || type == 'price_offer') {
      final fromUserId = int.tryParse('${data['from_user_id'] ?? ''}');

      if (ChatEvents.instance.isTalkingTo(fromUserId)) {
        return;
      }
    }

    /*
     * КАНАЛ БЕРЁМ ИЗ САМОГО УВЕДОМЛЕНИЯ (задача 107, 15.12.2026).
     *
     * Так было: `isOrder ? 'orders_channel' : 'general_channel'`. То есть
     * при открытом приложении громким считался только заказ, а канал,
     * которым уведомление пометил сервер, не читался вовсе.
     *
     * Ломалось это так. Пока приложение закрыто или свёрнуто, уведомление
     * показывает система и берёт канал с сервера: отклик звучит. Человек
     * открывает приложение, и тот же отклик приходит уже беззвучно, потому
     * что рисует его этот код. Одно и то же событие ведёт себя по-разному в
     * зависимости от того, смотрит человек на экран или нет, причём тихо
     * оно именно тогда, когда человек за телефоном.
     *
     * Теперь канал решает сервер, а приложение его исполняет. Запасной
     * разбор по виду события оставлен на случай старого сервера, который
     * канал ещё не присылает.
     */
    const Set<String> izvestnyeKanaly = {
      'chat_messages_channel',
      'orders_channel',
      'deals_channel',
      'general_channel',
    };

    final izPusha = '${notification.android?.channelId ?? ''}';
    final izData = '${data['channel'] ?? ''}';

    String kanal;

    if (izvestnyeKanaly.contains(izPusha)) {
      kanal = izPusha;
    } else if (izvestnyeKanaly.contains(izData)) {
      kanal = izData;
    } else if (type == 'order' || type == 'booking') {
      kanal = 'orders_channel';
    } else if (type == 'response' || type == 'price_offer') {
      kanal = 'deals_channel';
    } else {
      kanal = 'general_channel';
    }

    await NotificationService().showNotification(
      title: notification.title ?? 'ЛИДЛЕ',
      body: notification.body ?? '',
      id: message.hashCode,
      // Подпись уведомления это привязка: вид события и номер. По ней
      // `PushRouter` откроет тот же экран, что и при нажатии на системное
      // уведомление. Раньше сюда клали адрес, и нажатие не делало ничего.
      payload: PushRouter.encode(Map<String, dynamic>.from(data)),
      channelId: kanal,
    );
  }
}
