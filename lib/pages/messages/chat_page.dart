import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:lidle/constants.dart';
import 'package:lidle/blocs/connectivity/connectivity_bloc.dart';
import 'package:lidle/blocs/connectivity/connectivity_state.dart';
import 'package:lidle/blocs/connectivity/connectivity_event.dart';
import 'package:lidle/blocs/messages/messages_bloc.dart';
import 'package:lidle/blocs/messages/messages_event.dart';
import 'package:lidle/models/message_model.dart';
import 'package:lidle/models/chat_message_model.dart';
import 'package:lidle/models/chat_source.dart';
import 'package:lidle/services/chat_events.dart';
import 'package:lidle/widgets/chat/chat_source_card.dart';
import 'package:lidle/pages/products/product_details_screen.dart';
import 'package:lidle/models/home_models.dart';
import 'package:lidle/widgets/components/header.dart';
import 'package:lidle/widgets/no_internet_screen.dart';
import 'package:lidle/services/messages_local_service.dart';
import 'package:lidle/services/api_service.dart';
import 'package:lidle/pages/full_category_screen/property_details_screen.dart';
import 'package:lidle/pages/full_category_screen/mini_property_details_screen.dart';
import 'dart:async';
import 'package:lidle/core/cache/cache_keys.dart';
import 'package:lidle/core/cache/cache_service.dart';
import 'package:lidle/core/logger.dart';
import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lidle/services/api/vlozheniya_api.dart';
import 'package:lidle/widgets/chat/okno_promokoda.dart';
import 'package:lidle/widgets/chat/knopka_mikrofona.dart';
import 'package:lidle/widgets/chat/vlozhenie_v_soobshchenii.dart';

class ChatPage extends StatefulWidget {
  final Message message;
  final bool openedFromAdvertScreen;
  final Listing? initialListing; // ✅ Объявление для отправки как первое сообщение

  /// Откуда открыта переписка (09.10.2026, задача 15).
  ///
  /// Вид источника и его номер: advert, product, offer, response, booking.
  /// Уходят на сервер с каждым сообщением, и по ним собирается плашка над
  /// диалогом. Не передали, значит плашки не будет, и никакой ошибки при
  /// этом не случится, поэтому пропуск легко не заметить.
  final String? sourceType;
  final int? sourceId;

  const ChatPage({
    super.key,
    required this.message,
    this.sourceType,
    this.sourceId,
    this.openedFromAdvertScreen = false,
    this.initialListing,
  });

  static const String routeName = '/chat';

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  late TextEditingController _messageController;
  late ScrollController _scrollController;
  List<Map<String, dynamic>> _messages = [];
  bool _isLoading = true;
  Timer? _updateTimer; // 🔄 Таймер для автоматического обновления сообщений
  late int? _chatId; // 💾 ID чата (может быть получен из startChat)

  /// Подписка на сообщения, пришедшие уведомлением в открытую переписку.
  StreamSubscription<int>? _incomingSub;
  // Контакт по объявлению регистрируем один раз за сессию экрана (первое
  // отправленное сообщение). Дедуп по дню — на бэке.
  bool _contactRegistered = false;
  // Превью объявления, если доступно (показывается в верхнем блоке и в сообщении превью)
  String? _topAdvertTitle;
  String? _topAdvertImage;
  String? _topAdvertPrice;
  String? _topAdvertId;

  // 🛡️ Защита от параллельных запросов и rate limit
  bool _isLoadingMessagesBackground =
      false; // Флаг для предотвращения параллельных запросов
  int _rateLimitRetryCount = 0; // Счетчик попыток при rate limit
  Timer? _rateLimitTimer; // Таймер для восстановления после rate limit

  /// История переписки, догруженная прокруткой вверх (12.10.2026).
  ///
  /// Сервер отдаёт сообщения страницами по пятнадцать, начиная с самых
  /// новых, а приложение спрашивало только первую страницу и больше никогда
  /// ничего. Поэтому в переписке было видно последние пятнадцать сообщений,
  /// а прокрутка вверх ничего не подгружала: остальная история всё это время
  /// лежала на сервере, просто её никто не просил.
  ///
  /// Лежит ОТДЕЛЬНО от `_messages`, а не вливается в них, потому что первую
  /// страницу фоновое обновление перечитывает целиком и подменяет: история в
  /// ней не удержалась бы.
  List<Map<String, dynamic>> _history = [];

  /// Какая страница истории уже доехала. Первая это сами `_messages`.
  int _historyPage = 1;

  /// История кончилась: сервер отдал пустую страницу. Дальше не спрашиваем.
  bool _historyEnded = false;

  bool _isLoadingHistory = false;

  /// В сети ли собеседник прямо сейчас (12.10.2026).
  ///
  /// Шапка переписки писала «был(а) недавно» всегда: это был заполнитель, на
  /// сервере такого признака вовсе не было. Теперь сервер отмечает каждое
  /// обращение к API, и «в сети» означает активность за последние две
  /// минуты.
  bool _peerOnline = false;

  /// Отдельный таймер статуса. Реже ленты: статус не горит.
  Timer? _peerStatusTimer;

  /// Лента уже рисовалась хотя бы раз.
  ///
  /// По нему выбирается способ прокрутки вниз: при первом показе мгновенно,
  /// дальше плавно. Раньше прокрутка всегда была плавной, и вход в чат
  /// выглядел как рывок: сначала показывалось начало ленты, потом она сама
  /// уезжала вниз.
  bool _firstPaintDone = false;

  // 🔗 Защита от множественных нажатий на "Перейти"
  bool _isNavigatingToProperty = false;

  /// Что отправлять на сервер как привязку.
  ///
  /// Обычно это то, что передал экран, откуда открыли переписку. Но
  /// карточка объявления живёт в приложении в нескольких экранах, и не у
  /// всех можно быстро проставить передачу. Поэтому запасной путь: если
  /// номер объявления уже известен самой переписке, собираем привязку из
  /// него. Так плашка появится и с тех экранов, которых правка не
  /// коснулась.
  String? get _outgoingSourceType {
    if (widget.sourceType != null && widget.sourceId != null) {
      return widget.sourceType;
    }
    return widget.message.advertisementId != null ? 'advert' : null;
  }

  int? get _outgoingSourceId {
    if (widget.sourceType != null && widget.sourceId != null) {
      return widget.sourceId;
    }
    return int.tryParse('${widget.message.advertisementId}');
  }

  /*
   * МОЖНО ЛИ ЗДЕСЬ ПРИКЛАДЫВАТЬ ФАЙЛЫ (задача 133, пункт 4, 30.12.2026).
   *
   * Решает сервер: сейчас разрешено всем, а когда включат оплату, только
   * там, где кто-то из собеседников заплатил и у него осталось место.
   *
   * СКРЕПКА НЕ ПРЯЧЕТСЯ, А ГАСНЕТ. Решение Анны 30.12.2026. Спрятанной
   * кнопки не существует: человек решит, что вложений у нас нет вовсе, и
   * не узнает, что возможность можно подключить. Серая кнопка видна, и
   * нажатие на неё объясняет, в чём дело.
   */
  DostupKVlozheniyam _dostup = const DostupKVlozheniyam.da();

  /// Идёт отправка вложения: второй раз нажать нельзя.
  bool _otpravlyaemVlozhenie = false;

  /// Идёт запись голосового: на это время поле ввода и скрепка прячутся.
  bool _idetZapis = false;

  @override
  void initState() {
    super.initState();
    _messageController = TextEditingController();
    _scrollController = ScrollController();
    _chatId = widget.message.chatId; // Инициализируем из message

    _sprositDostupKVlozheniyam();

    // Дошли до верха переписки: догружаем, что было раньше (12.10.2026).
    _scrollController.addListener(_onScroll);

    // Сохранённую переписку показываем сразу (12.10.2026).
    //
    // Раньше каждый вход в знакомый чат начинался с пустого экрана и
    // кружка: лента ждала ответа сервера. Теперь на экране сразу стоит то,
    // что было в прошлый раз, прокрученное вниз, а свежие сообщения
    // подменяют его, когда доедут.
    final cached = _chatId == null
        ? null
        : AppCacheService().get<List<Map<String, dynamic>>>(
            CacheKeys.chatMessagesKey(_chatId!),
          );

    if (cached != null && cached.isNotEmpty) {
      _messages = List<Map<String, dynamic>>.from(cached);
      _isLoading = false;

      _scrollToBottom(animate: false);
      _firstPaintDone = true;
    }

    // Пока экран открыт, уведомления об этой переписке не показываются, а
    // приходящие сообщения перечитываются сразу, не дожидаясь таймера
    // (12.10.2026).
    ChatEvents.instance.openChatId = _chatId;
    ChatEvents.instance.openPeerId = int.tryParse('${widget.message.userId}');

    _incomingSub = ChatEvents.instance.onIncoming.listen((chatId) {
      if (!mounted || _chatId == null || chatId != _chatId) {
        return;
      }

      _loadMessagesBackground();
    });

    _initializeChat();
  }

  @override
  void dispose() {
    _messageController.dispose();
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _updateTimer?.cancel(); // 🔴 Отменяем таймер при закрытии экрана
    _rateLimitTimer?.cancel(); // 🔴 Отменяем таймер rate limit
    _peerStatusTimer?.cancel();

    _incomingSub?.cancel();

    // Экран закрыт: уведомления об этой переписке снова нужны.
    if (ChatEvents.instance.openChatId == _chatId) {
      ChatEvents.instance.openChatId = null;
    }

    final peerId = int.tryParse('${widget.message.userId}');

    if (peerId != null && ChatEvents.instance.openPeerId == peerId) {
      ChatEvents.instance.openPeerId = null;
    }

    super.dispose();
  }

  /// 💬 Прокрутить вниз к последнему сообщению
  ///
  /// При ПЕРВОМ показе ленты прокручиваем мгновенно: человек должен сразу
  /// увидеть последние сообщения, а не смотреть, как лента уезжает вниз
  /// сама (12.10.2026).
  void _scrollToBottom({bool animate = true}) {
    if (!animate) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scrollController.hasClients) return;

        _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
      });

      return;
    }

    Future.delayed(const Duration(milliseconds: 100), () {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  /// Сохранить последнюю страницу переписки.
  ///
  /// Только серверную ленту: свои неотправленные сообщения в кеш не кладём,
  /// иначе при следующем входе они повисли бы с одной галочкой навсегда.
  void _cacheMessages(List<Map<String, dynamic>> list) {
    if (_chatId == null || list.isEmpty) return;

    AppCacheService().set<List<Map<String, dynamic>>>(
      CacheKeys.chatMessagesKey(_chatId!),
      list,
      ttl: const Duration(minutes: 30),
    );
  }

  /// Человек подобрался к началу переписки: пора догрузить, что было раньше.
  void _onScroll() {
    if (!_scrollController.hasClients) return;

    // Двести точек запаса, чтобы история успела приехать до того, как
    // человек упрётся в пустоту.
    if (_scrollController.position.pixels <= 200) {
      _loadOlderMessages();
    }
  }

  /// Добрать историю, если прокручивать нечего.
  ///
  /// Первая страница может целиком влезть на экран: короткие сообщения,
  /// большой телефон. Тогда прокрутки нет, слушатель не сработает никогда, и
  /// до истории человек не доберётся. В этом случае зовём её сами.
  void _fillScreenIfNeeded() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      if (_scrollController.position.maxScrollExtent > 0) return;

      _loadOlderMessages();
    });
  }

  /// Догрузить страницу истории переписки (12.10.2026).
  Future<void> _loadOlderMessages() async {
    if (_isLoadingHistory || _historyEnded || _isLoading || _chatId == null) {
      return;
    }

    _isLoadingHistory = true;

    if (mounted) setState(() {});

    try {
      final page = _historyPage + 1;
      final older = await ApiService.getChatMessages(_chatId!, page: page);

      if (!mounted) return;

      if (older.isEmpty) {
        // Страниц больше нет: начало переписки найдено.
        _historyEnded = true;
        return;
      }

      _historyPage = page;

      // Что уже на экране. Пока человек читал, в переписку могли написать,
      // страницы сдвинулись, и те же сообщения приезжают второй раз.
      final known = <int>{
        for (final m in _history) m['id'] as int? ?? 0,
        for (final m in _messages) m['id'] as int? ?? 0,
      };

      final fresh = older
          .where((m) => !known.contains(m['id'] as int? ?? 0))
          .toList();

      // Страница целиком из уже показанных сообщений: это не конец истории,
      // а именно сдвиг. Следующую возьмём при следующей прокрутке.
      if (fresh.isEmpty) return;

      // Сколько прокрутки оставалось ниже текущего места. Вставка сверху
      // сдвигает содержимое, и без поправки экран прыгнет к новым
      // сообщениям, то есть ровно туда, откуда человек уходил.
      final tail = _scrollController.hasClients
          ? _scrollController.position.maxScrollExtent -
              _scrollController.position.pixels
          : null;

      setState(() {
        _history = [..._history, ...fresh]
          ..sort((a, b) =>
              (a['id'] as int? ?? 0).compareTo(b['id'] as int? ?? 0));
      });

      if (tail != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !_scrollController.hasClients) return;

          _scrollController.jumpTo(
            _scrollController.position.maxScrollExtent - tail,
          );
        });
      }

      _fillScreenIfNeeded();
    } catch (e) {
      log.d('⚠️ Не удалось догрузить историю переписки: $e');
    } finally {
      _isLoadingHistory = false;

      if (mounted) setState(() {});
    }
  }

  /// Переложить в историю то, что выпало из первой страницы (12.10.2026).
  ///
  /// Сервер отдаёт пятнадцать САМЫХ НОВЫХ сообщений. Написали три новых, и
  /// три самых старых с первой страницы в ней больше не приедут. Если просто
  /// подменить ленту свежей страницей, эти три пропадут из середины
  /// переписки у человека на глазах.
  void _keepFallenOut(List<Map<String, dynamic>> fresh) {
    if (_messages.isEmpty || fresh.isEmpty) return;

    final freshIds = <int>{for (final m in fresh) m['id'] as int? ?? 0};

    var lowest = 0;

    for (final m in fresh) {
      final id = m['id'] as int? ?? 0;
      if (id > 0 && (lowest == 0 || id < lowest)) lowest = id;
    }

    if (lowest == 0) return;

    // Отрицательные номера это свои неотправленные сообщения, их в историю
    // не кладём: они живут только до ответа сервера.
    final fallen = _messages.where((m) {
      final id = m['id'] as int? ?? 0;
      return id > 0 && id < lowest && !freshIds.contains(id);
    }).toList();

    if (fallen.isEmpty) return;

    final knownInHistory = <int>{
      for (final m in _history) m['id'] as int? ?? 0,
    };

    _history = [
      ..._history,
      ...fallen.where((m) => !knownInHistory.contains(m['id'] as int? ?? 0)),
    ]..sort(
        (a, b) => (a['id'] as int? ?? 0).compareTo(b['id'] as int? ?? 0),
      );
  }

  /// 💬 Инициализировать чат: сохранить, загрузить сообщения и запустить обновление
  Future<void> _initializeChat() async {
    // 🔄 Если chatId не передан, пытаемся найти существующий чат по userId
    if (_chatId == null && widget.message.userId != null) {
      try {
        log.d(
          '🔍 Ищем существующий чат для пользователя #${widget.message.userId}...',
        );
        final chats = await ApiService.getChats();
        final userId = int.tryParse(widget.message.userId!);

        // 🔍 Ищем чат с этим пользователем
        for (final chat in chats) {
          final userData = chat['user'] as Map<String, dynamic>?;
          if (userData != null && userData['id'] == userId) {
            _chatId = chat['id'] as int?;
            ChatEvents.instance.openChatId = _chatId;
            log.d('✅ Найден существующий чат с ID #$_chatId');
            break;
          }
        }
      } catch (e) {
        log.d('⚠️ Ошибка при поиске существующего чата: $e');
      }
    }

    await _saveChat();
    
    // 📦 ШАГ 1: Загружаем данные объявления ПЕРЕД загрузкой сообщений (если есть ID)
    await _preloadAdvertData();
    
    await _loadMessages();
    // 🔄 Запускаем таймер для автоматического обновления сообщений
    _startAutoUpdate();

    // Статус собеседника: сразу и дальше раз в минуту (12.10.2026).
    _loadPeerStatus();

    _peerStatusTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      _loadPeerStatus();
    });
  }

  /// Узнать, в сети ли собеседник.
  ///
  /// Отдельным запросом, а не вместе с сообщениями: лента ходит на сервер
  /// каждые десять секунд, и таскать с ней ещё и карточку чата значит
  /// упереться в ограничение на число запросов ради надписи в шапке.
  Future<void> _loadPeerStatus() async {
    if (_chatId == null) return;

    try {
      final chat = await ApiService.getChat(_chatId!);

      if (!mounted || chat == null) return;

      final user = chat['user'];

      if (user is! Map) return;

      final online = user['is_online'] == true;

      if (online == _peerOnline) return;

      setState(() {
        _peerOnline = online;
      });
    } catch (e) {
      log.d('⚠️ Не удалось узнать статус собеседника: $e');
    }
  }

  /// 📦 Предварительная загрузка данных объявления (перед загрузкой сообщений)
  Future<void> _preloadAdvertData() async {
    try {
      // 🔍 Проверяем есть ли ID объявления в widget.message
      final advertId = widget.message.advertisementId;
      
      if (advertId == null || advertId.isEmpty) {
        log.d('⚠️ _preloadAdvertData: widget.message.advertisementId пусто');
        return;
      }

      final adId = int.tryParse(advertId);
      if (adId == null) {
        log.d('⚠️ _preloadAdvertData: Не удалось распарсить ID: $advertId');
        return;
      }

      log.d('📦 _preloadAdvertData: Загружаем объявление #$adId...');
      final advert = await ApiService.getAdvert(adId);

      if (advert != null && mounted) {
        log.d('✅ _preloadAdvertData: Объявление #$adId загружено: ${advert.name}');
        
        final image = advert.images.isNotEmpty
            ? advert.images.first
            : advert.thumbnail;

        setState(() {
          _topAdvertTitle = advert.name;
          _topAdvertPrice = advert.price;
          _topAdvertImage = image;
          _topAdvertId = advert.id.toString();
        });
        log.d('✅ _preloadAdvertData: Данные объявления обновлены в UI');
      } else {
        log.d('⚠️ _preloadAdvertData: Объявление #$adId вернуло null');
      }
    } catch (e) {
      log.d('⚠️ _preloadAdvertData: Ошибка: $e');
    }
  }

  /// Если чат связан с объявлением, но в списке сообщений нет данных об объявлении,
  /// пытаемся загрузить объявление из API и вставить превью в начало ленты.
  Future<void> _ensureAdvertPreviewPresent() async {
    // Удалена логика динамического добавления превью
  }

  /// 🔄 Запустить периодическое обновление сообщений
  void _startAutoUpdate() {
    // Десять секунд, а не пятнадцать (12.10.2026). Чаще не делаем
    // намеренно: по всем чатам одновременно ходит ещё и опрос из
    // `MessagePollingService`, и вдвоём они легко упираются в ограничение
    // сервера на число запросов. Поймав отказ, экран замолкает на полминуты
    // и дальше дольше, а это ровно та беда, которую мы чиним.
    //
    // Основной способ обновления теперь другой: сообщение приходит через
    // `ChatEvents` сразу, и от уведомления, и от опроса. Таймер остался
    // подстраховкой.
    _updateTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (mounted && _chatId != null) {
        // Загружаем новые сообщения без показа лоадера
        _loadMessagesBackground();
      }
    });
    log.d('✅ Таймер обновления сообщений запущен (интервал 10 сек)');
  }

  /// 💬 Загрузить сообщения в фоне (без показа лоадера)
  /// 🛡️ С защитой от параллельных запросов и rate limiting
  Future<void> _loadMessagesBackground() async {
    // 🛡️ Пропускаем если уже загружаются сообщения
    if (_isLoadingMessagesBackground) {
      log.d('⏭️  Пропускаем загрузку (уже идет загрузка сообщений)');
      return;
    }

    try {
      if (_chatId == null) return;

      _isLoadingMessagesBackground = true;
      final messages = await ApiService.getChatMessages(_chatId!);

      if (mounted) {
        // Сортируем по ID в возрастающем порядке
        messages.sort((a, b) {
          final idA = a['id'] as int? ?? 0;
          final idB = b['id'] as int? ?? 0;
          return idA.compareTo(idB);
        });

        // Сравниваем не по КОЛИЧЕСТВУ, а по последнему номеру и по отметке
        // прочтения (12.10.2026).
        //
        // Счёт сообщений обманывает дважды. Первое: пока своё сообщение
        // висит в ленте неотправленным, количество уже выросло, и настоящий
        // ответ сервера лента отвергала как «ничего нового». Второе:
        // прочтение собеседником количество не меняет вовсе, поэтому
        // галочки никогда не синели, пока не придёт следующее сообщение.
        int lastIdOf(List<Map<String, dynamic>> list) {
          var id = 0;

          for (final m in list) {
            final value = m['id'] as int? ?? 0;
            if (value > id) id = value;
          }

          return id;
        }

        String readStampOf(List<Map<String, dynamic>> list) {
          final parts = <String>[];

          for (final m in list) {
            final readAt = m['read_at'];
            if (readAt != null) parts.add('${m['id']}:$readAt');
          }

          return parts.join(',');
        }

        final hasNewMessage = lastIdOf(messages) > lastIdOf(_messages);
        final readChanged =
            readStampOf(messages) != readStampOf(_messages);

        if (hasNewMessage || readChanged) {
          log.d('📨 Лента обновилась: новых ${hasNewMessage ? "да" : "нет"}, '
              'прочтение ${readChanged ? "изменилось" : "то же"}');

          setState(() {
            // Сначала спасаем выпавшее с первой страницы, потом подменяем.
            _keepFallenOut(messages);
            _messages = messages;
          });

          _cacheMessages(messages);

          // Прокручиваем только к НОВОМУ сообщению. Из-за посиневшей галочки
          // дёргать ленту вниз нельзя: человек мог читать старое.
          if (hasNewMessage) {
            _scrollToBottom();
          }
        }

        // 🛡️ Сброс счетчика попыток при успехе
        _rateLimitRetryCount = 0;
      }
    } catch (e) {
      // 🛡️ Обработка Rate Limit (429 Too Many Requests)
      if (e.toString().contains('429') ||
          e.toString().contains('RateLimitException')) {
        _rateLimitRetryCount++;
        // Экспоненциальная задержка: 30сек, 60сек, 120сек...
        final delaySeconds = 30 * (1 << (_rateLimitRetryCount - 1));
        log.d(
          '⏸️  Rate limit! Попытка $_rateLimitRetryCount. Ждем ${delaySeconds}сек перед повторной попыткой...',
        );

        // Отменяем текущий таймер
        _updateTimer?.cancel();

        // Запускаем новый таймер через задержку
        _rateLimitTimer = Timer(Duration(seconds: delaySeconds), () {
          if (mounted) {
            log.d('🔄 Восстанавливаем периодическое обновление сообщений');
            _startAutoUpdate();
          }
        });
      } else {
        log.d('⚠️  Ошибка фонового обновления: $e');
        _rateLimitRetryCount = 0;
      }
    } finally {
      _isLoadingMessagesBackground = false;
    }
  }

  /// Переход по кнопке «Перейти» в плашке.
  void _openSource(ChatSource source) {
    final targetId = source.targetId;

    if (targetId == null) return;

    if (source.leadsToProduct) {
      _openProductById(targetId);
      return;
    }

    _openAdvertById(
      '$targetId',
      title: source.title,
      price: source.price,
      image: source.image,
    );
  }

  /// Открыть объявление по номеру.
  ///
  /// Ведём на MiniPropertyDetailsScreen, тот же экран, что открывается из
  /// ленты. Прежний код вёл на PropertyDetailsScreen, и приложение на этом
  /// падало: тот экран остался от макета, загрузка объявления в нём
  /// закомментирована, а данные прописаны жёстко (09.10.2026).
  ///
  /// Экран докачивает объявление сам, если в переданном мало полей, поэтому
  /// хватает номера, заголовка, цены и картинки из плашки.
  void _openAdvertById(
    String? id, {
    String? title,
    String? price,
    String? image,
  }) {
    final advertId = (id ?? '').trim();

    if (_isNavigatingToProperty || advertId.isEmpty) return;

    // Переписка открыта с того же экрана, куда ведёт плашка: возвращаемся
    // назад, а не кладём сверху ещё одну копию того же экрана.
    if (widget.openedFromAdvertScreen && Navigator.canPop(context)) {
      Navigator.pop(context);
      return;
    }

    _isNavigatingToProperty = true;

    final picture = image ?? _topAdvertImage ?? widget.message.advertImage;

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => MiniPropertyDetailsScreen(
          listing: Listing(
            id: advertId,
            imagePath: picture ?? '',
            images: picture == null ? const [] : [picture],
            title: title ?? _topAdvertTitle ?? widget.message.advertTitle ?? '',
            price: price ?? _topAdvertPrice ?? widget.message.advertPrice ?? '',
            location: '',
            date: '',
          ),
        ),
      ),
    ).then((_) {
      if (mounted) setState(() => _isNavigatingToProperty = false);
    });
  }

  /// Открыть товар по номеру.
  void _openProductById(int productId) {
    if (_isNavigatingToProperty) return;

    _isNavigatingToProperty = true;

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => ProductDetailsScreen(productId: productId),
      ),
    ).then((_) {
      if (mounted) setState(() => _isNavigatingToProperty = false);
    });
  }

  /// 💬 Загрузить сообщения из API
  Future<void> _loadMessages() async {
    try {
      if (_chatId == null) {
        log.d('⚠️ Chat ID not available, cannot load messages');
        setState(() {
          _isLoading = false;
        });
        return;
      }

      log.d('📥 Загружаем сообщения чата #$_chatId...');
      final messages = await ApiService.getChatMessages(_chatId!);

      if (mounted) {
        // 🔄 Сортируем сообщения: старые вверху, новые внизу
        messages.sort((a, b) {
          final idA = a['id'] as int? ?? 0;
          final idB = b['id'] as int? ?? 0;
          return idA.compareTo(idB);
        });

        // ✅ Просто сохраняем сообщения как есть (без добавления превью)
        // Превью объявления будет добавлено при рендере если это необходимо
        setState(() {
          // Сначала спасаем выпавшее с первой страницы, потом подменяем:
          // иначе отправка своего сообщения стирала бы догруженную историю.
          _keepFallenOut(messages);
          _messages = messages;
          _isLoading = false;
        });

        _cacheMessages(messages);

        // После загрузки сообщений — попробуем найти связанное объявление
        // (только если данные еще не загружены)
        try {
          // 🔍 Если данные уже загружены в _preloadAdvertData, пропускаем
          if (_topAdvertId != null) {
            log.d('✅ Данные объявления уже загружены, пропускаем перезагрузку');
          } else {
            log.d('🔍 Данные объявления не загружены, пытаемся загрузить из сообщений...');
            
            String? foundAdId;
            
            // 🔍 Ищем ID объявления в сообщениях API
            for (final m in messages) {
              if (m == null) continue;
              
              // Проверяем различные возможные ключи в порядке приоритета
              final possibleKeys = [
                'advertisement_id',
                'advertisementId',
                'advert_id',
                'advertId',
                'ad_id',
                'listing_id'
              ];
              
              for (final key in possibleKeys) {
                if (m.containsKey(key) && m[key] != null) {
                  foundAdId = m[key].toString();
                  log.d('✅ Найден ID объявления в сообщениях API: $foundAdId (ключ: $key)');
                  break;
                }
              }
              
              if (foundAdId != null) break;
            }

            // Если нашли id объявления — подгрузим данные объявления
            if (foundAdId != null && foundAdId.isNotEmpty) {
              final adId = int.tryParse(foundAdId);
              if (adId != null) {
                log.d('📥 Загружаем данные объявления #$adId...');
                final advert = await ApiService.getAdvert(adId);
                
                if (advert != null) {
                  log.d('✅ Объявление #$adId загружено: ${advert.name}');
                  
                  final image = advert.images.isNotEmpty
                      ? advert.images.first
                      : advert.thumbnail;
                      
                  if (mounted) {
                    setState(() {
                      _topAdvertTitle = advert.name;
                      _topAdvertPrice = advert.price;
                      _topAdvertImage = image;
                      _topAdvertId = advert.id.toString();
                    });
                    log.d('✅ Данные объявления обновлены в UI');
                  }
                }
              }
            }
          }
        } catch (e) {
          log.d(
            '⚠️ Ошибка при подгрузке превью объявления: $e',
          );
        }

        // ✅ Отмечаем все входящие сообщения как прочитанные
        _markIncomingMessagesAsRead(messages);

        // Прокручиваем вниз к последнему сообщению. Первый показ мгновенно,
        // дальше плавно.
        _scrollToBottom(animate: _firstPaintDone);
        _firstPaintDone = true;

        _fillScreenIfNeeded();
      }
    } catch (e) {
      log.d('❌ Ошибка загрузки сообщений: $e');
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  /// ✅ Отметить все входящие сообщения как прочитанные
  Future<void> _markIncomingMessagesAsRead(
    List<Map<String, dynamic>> messages,
  ) async {
    try {
      if (_chatId == null) return;

      // Последнее ЧУЖОЕ сообщение в ленте (09.10.2026).
      //
      // Раньше отбирались сообщения с пустым полем «прочитано», и в этом
      // была ошибка: поле отвечает не на тот вопрос. Сервер кладёт в него
      // признак того, что сообщение прочитал СОБЕСЕДНИК, а приложение
      // понимало его как «я уже прочитал». Поэтому отмечать было «нечего»,
      // запрос не уходил вовсе, и счётчик непрочитанного горел вечно.
      //
      // Теперь отмечаем ПОСЛЕДНЕЕ входящее, и этого достаточно: сервер
      // считает непрочитанными всё, что новее отметки. Повторная отметка
      // безопасна, с 09.10.2026 сервер её принимает и заодно пересчитывает
      // счётчик.
      final incoming = messages
          .where((msg) => !(msg['is_me'] as bool? ?? false))
          .toList();

      if (incoming.isEmpty) {
        log.d('✅ Входящих сообщений нет, отмечать нечего');
        return;
      }

      final lastIncomingId = incoming.last['id'] as int?;

      if (lastIncomingId == null) {
        log.d('⚠️ У последнего входящего сообщения нет номера');
        return;
      }

      log.d('📨 Отмечаем прочитанным последнее входящее #$lastIncomingId...');

      await ApiService.markMessageAsRead(_chatId!, lastIncomingId);

      log.d('✅ Входящие отмечены как прочитанные');
      
      // 🔴 Обновляем unreadCount в MessagesBloc чтобы бейдж исчез
      if (mounted && context.mounted) {
        context.read<MessagesBloc>().add(
          UpdateMessageUnreadCount(
            senderName: widget.message.senderName,
            unreadCount: 0,
          ),
        );
        log.d('🔴 Отправлено событие UpdateMessageUnreadCount в MessagesBloc');
      }
    } catch (e) {
      log.d('⚠️ Ошибка при отметке сообщений как прочитанных: $e');
      // Не критично если это не сработает
    }
  }

  /// 💬 Сохранить чат в локальное хранилище
  Future<void> _saveChat() async {
    final messageMap = {
      'senderName': widget.message.senderName,
      'senderAvatar': widget.message.senderAvatar,
      'lastMessageTime': 'сейчас',
      'unreadCount': 0,
      'isInternal': widget.message.isInternal,
      'isCompany': widget.message.isCompany,
      'userId': widget.message.userId,
      'chatId': _chatId,
      'lastMessage': widget.message.lastMessage,
      'advertTitle': widget.message.advertTitle,
      'advertImage': widget.message.advertImage,
      'advertPrice': widget.message.advertPrice,
      'advertisementId': widget.message.advertisementId,
    };

    // Загружаем текущие сообщения
    final currentMessages = MessagesLocalService.getCurrentMessages();

    // Проверяем, есть ли уже такой чат
    final existingIndex = currentMessages.indexWhere(
      (msg) =>
          msg['senderName'] == widget.message.senderName &&
          msg['userId'] == widget.message.userId,
    );

    if (existingIndex >= 0) {
      // Обновляем существующий чат
      currentMessages[existingIndex] = messageMap;
    } else {
      // Добавляем новый чат
      currentMessages.insert(0, messageMap);
    }

    // Сохраняем в локальное хранилище
    await MessagesLocalService.saveCurrentMessages(currentMessages);
  }

  /// 💬 Отправить сообщение через API
  /// Достать вложения из сообщения.
  ///
  /// Сообщения в ленте лежат словарями как пришли с сервера, поэтому
  /// разбираем поле при показе, а не при загрузке.
  List<VlozhenieChata> _vlozheniyaIz(Map<String, dynamic> msg) {
    final syroe = msg['attachments'];

    if (syroe is! List || syroe.isEmpty) return const [];

    return syroe
        .whereType<Map>()
        .map((m) => VlozhenieChata.izOtveta(Map<String, dynamic>.from(m)))
        .where((v) => v.url.isNotEmpty)
        .toList();
  }

  /// Спросить сервер, можно ли здесь прикладывать файлы.
  Future<void> _sprositDostupKVlozheniyam() async {
    final chatId = _chatId;

    if (chatId == null || chatId <= 0) return;

    final dostup = await VlozheniyaApi.dostup(chatId);

    if (!mounted) return;

    setState(() => _dostup = dostup);
  }

  /// Нажали на серую скрепку: объясняем, почему нельзя, и предлагаем код.
  ///
  /// ОКНО, А НЕ ВСПЛЫВАЮЩАЯ СТРОКА (решение Анны 30.12.2026). Строка
  /// исчезает через три секунды и ничего не предлагает сделать. Человек
  /// нажал на скрепку, потому что хочет отправить фотографию сейчас: окно
  /// даёт ему способ это получить, не уходя из разговора.
  Future<void> _pochemuNelzya() async {
    final vklyuchili = await OknoPromokoda.pokazat(context, _dostup);

    if (!vklyuchili || !mounted) return;

    // Код приняли: спрашиваем доступ заново, скрепка оживёт.
    await _sprositDostupKVlozheniyam();

    if (!mounted || !_dostup.mozhno) return;

    /*
     * И СРАЗУ ОТКРЫВАЕМ ВЫБОР. Человек шёл отправлять фотографию, а не
     * вводить коды: заставлять его нажимать на скрепку второй раз значит
     * делать вид, что мы не поняли, зачем всё это было.
     */
    await _vybratVlozhenie();
  }

  /// Что приложить: фотографию, файл или голосовое.
  Future<void> _vybratVlozhenie() async {
    if (_otpravlyaemVlozhenie) return;

    final vybor = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: formBackground,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (_) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            ListTile(
              leading: const Icon(Icons.photo_outlined, color: Colors.white70),
              title: const Text('Фотография', style: TextStyle(color: Colors.white)),
              onTap: () => Navigator.of(context).pop('image'),
            ),
            ListTile(
              leading: const Icon(Icons.insert_drive_file_outlined, color: Colors.white70),
              title: const Text('Файл', style: TextStyle(color: Colors.white)),
              onTap: () => Navigator.of(context).pop('file'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );

    if (vybor == null || !mounted) return;

    /*
     * ГОЛОСОВОГО ЗДЕСЬ БОЛЬШЕ НЕТ (решение Анны 30.12.2026): оно переехало
     * на отдельную кнопку справа от поля ввода. Два пути к одному и тому
     * же заставляют выбирать там, где выбора быть не должно.
     */
    if (vybor == 'image') {
      await _prilozhitFoto();
    } else {
      await _prilozhitFayl();
    }
  }

  /// Выбрать фотографии из галереи.
  ///
  /// НЕСКОЛЬКО РАЗОМ: про товар обычно показывают его с разных сторон, и
  /// заставлять выбирать по одной значит заставлять повторять одно и то
  /// же действие пять раз.
  Future<void> _prilozhitFoto() async {
    try {
      final snimki = await ImagePicker().pickMultiImage(
        // Ужимаем на телефоне: снимок с современной камеры весит больше
        // десяти мегабайт, и сервер его просто не примет.
        maxWidth: 2000,
        imageQuality: 85,
      );

      if (snimki.isEmpty) return;

      await _otpravitVlozheniya(
        vid: 'image',
        puti: snimki.take(10).map((x) => x.path).toList(),
      );
    } catch (e) {
      log.e('Вложения: не выбрали фото, $e');
    }
  }

  /// Выбрать файл.
  Future<void> _prilozhitFayl() async {
    try {
      final itog = await FilePicker.platform.pickFiles(allowMultiple: true);

      if (itog == null) return;

      final puti = itog.files
          .map((f) => f.path)
          .whereType<String>()
          .take(10)
          .toList();

      if (puti.isEmpty) return;

      await _otpravitVlozheniya(vid: 'file', puti: puti);
    } catch (e) {
      log.e('Вложения: не выбрали файл, $e');
    }
  }

  /// Отправить выбранное на сервер и показать в переписке.
  Future<void> _otpravitVlozheniya({
    required String vid,
    required List<String> puti,
    int? sekund,
  }) async {
    final chatId = _chatId;

    if (chatId == null || chatId <= 0 || puti.isEmpty) return;

    setState(() => _otpravlyaemVlozhenie = true);

    try {
      /*
       * ПОДПИСЬ БЕРЁМ ИЗ ПОЛЯ ВВОДА, если человек успел что-то написать.
       * Он набрал «вот эта расцветка», потом нажал скрепку: терять
       * набранное нельзя.
       */
      final podpis = _messageController.text.trim();

      await VlozheniyaApi.otpravit(
        chatId: chatId,
        vid: vid,
        puti: puti,
        podpis: podpis.isEmpty ? null : podpis,
        sekund: sekund,
      );

      if (!mounted) return;

      _messageController.clear();

      // Перечитываем переписку: сообщение с вложением придёт с сервера
      // уже собранным, с адресами файлов.
      await _loadMessages();

      // И заново спрашиваем доступ: этой отправкой место могло кончиться.
      await _sprositDostupKVlozheniyam();
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_oshibkaVlozheniya(e))),
      );
    } finally {
      if (mounted) setState(() => _otpravlyaemVlozhenie = false);
    }
  }

  /// Человеческое объяснение, почему не отправилось.
  ///
  /// СООБЩЕНИЕ СЕРВЕРА ПОКАЗЫВАЕМ КАК ЕСТЬ, когда оно про размер или
  /// место: там названы точные цифры, а своими словами мы их не знаем.
  /// Всё остальное прячем за общей фразой: человеку незачем видеть
  /// внутренности.
  String _oshibkaVlozheniya(Object e) {
    final tekst = e.toString().replaceAll('Exception: ', '');

    const pro = ['10 МБ', '25 МБ', 'не помещается', 'не помещаются', 'свободно'];

    if (pro.any(tekst.contains)) {
      return tekst;
    }

    return 'Не удалось отправить. Проверьте связь и попробуйте ещё раз.';
  }

  Future<void> _sendMessage() async {
    if (_messageController.text.isEmpty) return;

    final messageText = _messageController.text;
    _messageController.clear();

    // Своё сообщение показываем сразу, не дожидаясь сервера (12.10.2026).
    // Пока ответ не пришёл, у него одна галочка: «отправляется». Без этого
    // между нажатием и ответом сервера лента стояла пустой, и человек жал
    // отправку второй раз.
    final pendingId = -DateTime.now().millisecondsSinceEpoch;

    setState(() {
      _messages = [
        ..._messages,
        {
          'id': pendingId,
          'is_me': true,
          'message': messageText,
          'created_at': _nowStamp(),
          'is_pending': true,
        },
      ];
    });

    _scrollToBottom();

    try {
      int? chatId = _chatId;

      // 🔄 Если это новый чат (нет chatId), создаём его через startChat()
      if (chatId == null) {
        if (widget.message.userId == null) {
          throw Exception('Информация о продавце недоступна');
        }

        log.d(
          '💬 Начинаем новый чат с пользователем #${widget.message.userId}...',
        );
        chatId = await ApiService.startChat(
          int.parse(widget.message.userId!),
          messageText,
          // Откуда написано (09.10.2026, задача 15).
          sourceType: _outgoingSourceType,
          sourceId: _outgoingSourceId,
        );

        // 🔄 Если чат не создан (возможно уже существует), ищем его в списке
        if (chatId == null) {
          log.d('⚠️ chatId null, пытаемся найти существующий чат...');
          final chats = await ApiService.getChats();
          final userId = int.tryParse(widget.message.userId!);

          // 🔍 Ищем чат с этим пользователем
          for (final chat in chats) {
            final userData = chat['user'] as Map<String, dynamic>?;
            if (userData != null && userData['id'] == userId) {
              chatId = chat['id'] as int?;
              log.d('✅ Найден существующий чат с ID #$chatId');
              break;
            }
          }
        }

        if (chatId == null) {
          throw Exception('Не удалось создать или найти чат');
        }

        log.d('✅ Будет использован чат с ID #$chatId');
        // 💾 Сохраняем полученный chatId в состояние
        setState(() {
          _chatId = chatId;
        });
      } else {
        // ✅ Обычная отправка сообщения в существующий чат
        log.d('📤 Отправляем сообщение в чат #$chatId...');

        await ApiService.sendMessage(
          chatId,
          messageText,
          sourceType: _outgoingSourceType,
          sourceId: _outgoingSourceId,
        );
      }

      // 📇 Регистрируем контакт по объявлению (первое сообщение по объявлению).
      // Один раз за сессию экрана; на бэке дополнительно дедуп по дню.
      if (!_contactRegistered) {
        final advIdStr = widget.message.advertisementId;
        final advId = advIdStr != null ? int.tryParse(advIdStr) : null;
        if (advId != null) {
          _contactRegistered = true;
          ApiService.saveAdvertContact(advId, source: 'message');
        }
      }

      // Перезагружаем сообщения чтобы показать новое
      await _loadMessages();
      // Прокручиваем вниз к новому сообщению
      _scrollToBottom();
    } catch (e) {
      log.d('❌ Ошибка отправки сообщения: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Ошибка отправки: $e'),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    }
  }

  /// Текущее время в том же виде, в каком его отдаёт сервер: «12.10.2026
  /// 14:05:09». Нужен оптимистичному сообщению, иначе разделитель даты и
  /// время под пузырём посчитались бы неправильно.
  String _nowStamp() {
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');

    return '${two(now.day)}.${two(now.month)}.${now.year} '
        '${two(now.hour)}:${two(now.minute)}:${two(now.second)}';
  }

  /// 📅 Вытянуть дату из created_at в формате "yyyy-MM-dd"
  String _extractDate(String? createdAt) {
    if (createdAt == null || createdAt.isEmpty) {
      return DateTime.now().toString().split(
        ' ',
      )[0]; // Возвращаем сегодня если нет даты
    }

    try {
      // Ожидаем формат "15.03.2026 18:32:17" или "2026-03-15T18:32:17"
      DateTime dateTime;

      if (createdAt.contains('.')) {
        // Формат "15.03.2026 18:32:17"
        final parts = createdAt.split(' ');
        if (parts.isNotEmpty) {
          final dateParts = parts[0].split('.');
          if (dateParts.length == 3) {
            dateTime = DateTime(
              int.parse(dateParts[2]), // год
              int.parse(dateParts[1]), // месяц
              int.parse(dateParts[0]), // день
            );
          } else {
            dateTime = DateTime.now();
          }
        } else {
          dateTime = DateTime.now();
        }
      } else if (createdAt.contains('-') && createdAt.contains('T')) {
        // Формат ISO "2026-03-15T18:32:17"
        dateTime = DateTime.parse(createdAt);
      } else {
        dateTime = DateTime.now();
      }

      // Возвращаем дату в формате "yyyy-MM-dd"
      return dateTime.toString().split(' ')[0];
    } catch (e) {
      log.d('⚠️ Ошибка парсирования даты: $e');
      return DateTime.now().toString().split(' ')[0];
    }
  }

  /// 📅 Получить лейбл даты (Сегодня, Вчера, или дата)
  String _getDateLabel(String? createdAt) {
    if (createdAt == null || createdAt.isEmpty) {
      return 'Сегодня';
    }

    try {
      // Парсируем дату из создания сообщения
      DateTime messageDate;

      if (createdAt.contains('.')) {
        // Формат "15.03.2026 18:32:17"
        final parts = createdAt.split(' ');
        if (parts.isNotEmpty) {
          final dateParts = parts[0].split('.');
          if (dateParts.length == 3) {
            messageDate = DateTime(
              int.parse(dateParts[2]), // год
              int.parse(dateParts[1]), // месяц
              int.parse(dateParts[0]), // день
            );
          } else {
            return 'Сегодня';
          }
        } else {
          return 'Сегодня';
        }
      } else if (createdAt.contains('-') && createdAt.contains('T')) {
        // Формат ISO "2026-03-15T18:32:17"
        messageDate = DateTime.parse(createdAt);
      } else {
        return 'Сегодня';
      }

      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final yesterday = today.subtract(const Duration(days: 1));
      final messageDateNormalized = DateTime(
        messageDate.year,
        messageDate.month,
        messageDate.day,
      );

      // Сравниваем даты
      if (messageDateNormalized == today) {
        return 'Сегодня';
      } else if (messageDateNormalized == yesterday) {
        return 'Вчера';
      } else {
        // Форматируем дату в "d MMMM" (например "15 марта")
        // Используем русский формат
        final dayMonth = messageDate.day;
        final monthName = _getMonthName(messageDate.month);
        return '$dayMonth $monthName';
      }
    } catch (e) {
      log.d('⚠️ Ошибка форматирования даты: $e');
      return 'Сегодня';
    }
  }

  /// 📅 Получить название месяца на русском
  String _getMonthName(int month) {
    const monthNames = [
      'января',
      'февраля',
      'марта',
      'апреля',
      'мая',
      'июня',
      'июля',
      'августа',
      'сентября',
      'октября',
      'ноября',
      'декабря',
    ];

    if (month >= 1 && month <= 12) {
      return monthNames[month - 1];
    }
    return 'неизвестный месяц';
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<ConnectivityBloc, ConnectivityState>(
      listener: (context, connectivityState) {
        if (connectivityState is ConnectedState) {
          Future.delayed(const Duration(milliseconds: 500), () {
            if (mounted) {
              _loadMessages();
            }
          });
        }
      },
      child: BlocBuilder<ConnectivityBloc, ConnectivityState>(
        builder: (context, connectivityState) {
          if (connectivityState is DisconnectedState) {
            return NoInternetScreen(onRetry: () {
              context.read<ConnectivityBloc>().add(const CheckConnectivityEvent());
            });
          }

          return Scaffold(
      backgroundColor: primaryBackground,
      body: SafeArea(
        child: Column(
          children: [
            // Logo Header
            const Header(),

            const SizedBox(height: 20),

            // User chat header
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 25),
              child: Row(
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
                ],
              ),
            ),

            const SizedBox(height: 20),

            Row(
              children: [
                Padding(
                  padding: const EdgeInsets.only(left: 25, right: 7),
                  child: CircleAvatar(
                    radius: 28,
                    backgroundColor: Colors.white10,
                    backgroundImage: widget.message.senderAvatar != null
                        ? (widget.message.senderAvatar!.startsWith('http')
                              ? NetworkImage(widget.message.senderAvatar!)
                              : AssetImage(widget.message.senderAvatar!))
                        : null,
                    child: widget.message.senderAvatar == null
                        ? const Icon(
                            Icons.person,
                            color: Colors.white54,
                            size: 28,
                          )
                        : null,
                  ),
                ),

                // const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.message.senderName,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      // Статус собеседника (12.10.2026). «Был(а) недавно»
                      // раньше стояло всегда: это был заполнитель.
                      Text(
                        _peerOnline ? 'онлайн' : 'был(а) недавно',
                        style: TextStyle(
                          color: _peerOnline
                              ? const Color(0xFF4CD964)
                              : Colors.white70,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () {},
                  icon: const Icon(Icons.more_vert, color: Colors.white),
                  padding: EdgeInsets.zero,
                ),
              ],
            ),
            const SizedBox(height: 13),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 25),
              child: const Divider(color: Color(0xFF474747), height: 0),
            ),

            // Плашки «откуда написал» здесь больше нет (12.10.2026).
            //
            // Она показывала ПОСЛЕДНИЙ источник и перерисовывалась, как
            // только человек писал с другого объявления. Из-за этого по
            // переписке нельзя было понять, к чему относится тот или иной
            // вопрос: текст один, а плашка сверху уже про другой товар.
            //
            // Теперь карточка источника встаёт прямо в ленту, внутрь того
            // сообщения, с которого начался разговор о нём, и остаётся там
            // навсегда. Разговоры о разных объявлениях видно глазами.

            // const SizedBox(height: 10),

            // Chat messages area
            Expanded(
              child: _isLoading
                  ? const Center(
                      child: CircularProgressIndicator(
                        color: Color(0xFF00B7FF),
                      ),
                    )
                  : Builder(
                      builder: (context) {
                        // Лента это догруженная история плюс первая страница
                        // (12.10.2026). Повторы по номеру отбрасываем: после
                        // сдвига страниц одно и то же сообщение может
                        // оказаться в обоих списках.
                        final List<Map<String, dynamic>> messagesToDisplay = [];
                        final shown = <int>{};

                        for (final m in [..._history, ..._messages]) {
                          final id = m['id'] as int? ?? 0;

                          if (id > 0 && !shown.add(id)) continue;

                          messagesToDisplay.add(m);
                        }

                        // Объявление, с которого открыли переписку, пока
                        // человек ещё ничего не написал.
                        //
                        // Как только первое сообщение уйдёт, его же
                        // объявление приедет с сервера привязкой и встанет
                        // карточкой внутри пузыря. Показывать его тогда ещё
                        // и сверху значит показать одно и то же дважды,
                        // поэтому предпросмотр ставим, только если ни у
                        // одного сообщения привязки нет (12.10.2026).
                        final hasSourceInMessages = messagesToDisplay.any(
                          (m) => ChatSource.fromJson(m['source']) != null,
                        );

                        if (widget.openedFromAdvertScreen &&
                            widget.initialListing != null &&
                            !hasSourceInMessages &&
                            !messagesToDisplay.any((m) => m['is_advert_preview'] == true)) {
                          
                          final advertMessage = {
                            'id': -1,
                            'is_me': false,
                            'is_advert_preview': true,
                            'created_at': DateTime.now().toString(),
                            'message': '',
                            'advert': widget.initialListing, // ✅ Объект Listing
                          };
                          // Вставляем объявление в начало как первое сообщение
                          messagesToDisplay.insert(0, advertMessage);
                        }

                        // Галочки прочтения (12.10.2026).
                        //
                        // Сервер помечает `read_at` только у ОДНОГО
                        // сообщения: того, на котором собеседник остановился
                        // последний раз. Все мои сообщения до него тоже
                        // прочитаны, просто пометки у них нет. Поэтому ищем
                        // самый большой номер своего прочитанного сообщения,
                        // и всё, что не новее, считаем прочитанным.
                        int lastReadMine = 0;

                        for (final m in messagesToDisplay) {
                          final mine = m['is_me'] as bool? ?? false;
                          final readAt = m['read_at'];
                          final id = m['id'] as int? ?? 0;

                          if (mine && readAt != null && id > lastReadMine) {
                            lastReadMine = id;
                          }
                        }

                        if (messagesToDisplay.isEmpty) {
                          return Center(
                            child: Text(
                              'Нет сообщений',
                              style: TextStyle(
                                color: Colors.white.withOpacity(0.5),
                                fontSize: 16,
                              ),
                            ),
                          );
                        }

                        return Stack(
                          children: [
                            ListView.builder(
                          controller: _scrollController,
                          padding: const EdgeInsets.symmetric(horizontal: 25),
                          itemCount: messagesToDisplay.length,
                          itemBuilder: (context, index) {
                            final msg = messagesToDisplay[index];

                            // Карточку источника рисуем только у сообщения, с
                            // которого начался разговор о нём (12.10.2026).
                            //
                            // Привязку сервер кладёт в КАЖДОЕ сообщение, пока
                            // экран открыт с объявления, поэтому карточка у
                            // каждого означала бы десять одинаковых карточек
                            // подряд. Сравниваем с предыдущим сообщением: та
                            // же привязка, значит разговор продолжается.
                            final source = ChatSource.fromJson(msg['source']);
                            final prevSource = index > 0
                                ? ChatSource.fromJson(
                                    messagesToDisplay[index - 1]['source'],
                                  )
                                : null;

                            // Сравниваем по виду и номеру САМОГО источника:
                            // `targetId` у предложения цены и отклика может
                            // совпадать (одно объявление, два разных
                            // обращения), а `id` уникален всегда.
                            final startsNewSource = source != null &&
                                (prevSource == null ||
                                    prevSource.type != source.type ||
                                    prevSource.id != source.id);

                            // 📅 Проверяем показывать ли разделитель даты
                            bool showDateSeparator = true;
                            if (index > 0) {
                              final prevMsg = messagesToDisplay[index - 1];
                              final prevDate = _extractDate(
                                prevMsg['created_at'] as String?,
                              );
                              final currentDate = _extractDate(
                                msg['created_at'] as String?,
                              );
                              showDateSeparator = prevDate != currentDate;
                            }

                            return Column(
                              children: [
                                // 📅 Разделитель даты
                                if (showDateSeparator) ...[
                                  const SizedBox(height: 10),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 0,
                                    ),
                                    child: Text(
                                      _getDateLabel(
                                        msg['created_at'] as String?,
                                      ),
                                      style: TextStyle(
                                        color: Colors.white.withOpacity(0.5),
                                        fontSize: 14,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                ],

                                // 💬 Если это превью объявления — показываем специальную карточку
                                if (msg['is_advert_preview'] == true) ...[
                                  const SizedBox(height: 8),
                                  _buildAdvertMessageCard(
                                    listing: msg['advert'] as Listing?,
                                    advertTitle: msg['advertTitle'] as String?,
                                    advertPrice: msg['advertPrice'] as String?,
                                    advertImage: msg['advertImage'] as String?,
                                    advertisementId: msg['advertisementId'] as String?,
                                  ),
                                  const SizedBox(height: 8),
                                ] else ...[
                                  // Обычное сообщение
                                  _buildMessageBubble(
                                    msg['message'] as String,
                                    isMe: msg['is_me'] as bool? ?? false,
                                    createdAt: msg['created_at'] as String?,
                                    source: startsNewSource ? source : null,
                                    isPending: msg['is_pending'] == true,
                                    isRead: lastReadMine > 0 &&
                                        (msg['id'] as int? ?? 0) > 0 &&
                                        (msg['id'] as int? ?? 0) <=
                                            lastReadMine,
                                    vlozheniya: _vlozheniyaIz(msg),
                                  ),
                                ]
                              ],
                            );
                          },
                            ),

                            // Подгрузка истории: кружок у верхнего края, чтобы
                            // человек видел, что старые сообщения едут.
                            if (_isLoadingHistory)
                              const Positioned(
                                top: 8,
                                left: 0,
                                right: 0,
                                child: Center(
                                  child: SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Color(0xFF00B7FF),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
            ),

            // Message input
            /*
             * НАДПИСЬ ПРО КОНЧИВШЕЕСЯ МЕСТО (решение Анны 30.12.2026).
             *
             * Только про место, не про неоплаченный доступ: место кончилось
             * внезапно, посреди разговора, и человек должен понять это
             * сразу. А про оплату он узнает, когда нажмёт на скрепку: вечно
             * висящая надпись про платную возможность это реклама в
             * переписке.
             */
            if (_dostup.prichina == 'net_mesta')
              Padding(
                padding: const EdgeInsets.only(right: 16, left: 16, bottom: 8),
                child: Row(
                  children: [
                    const Icon(
                      Icons.info_outline,
                      size: 14,
                      color: Colors.white38,
                    ),
                    const SizedBox(width: 6),
                    const Expanded(
                      child: Text(
                        'Место для файлов закончилось. Текстом писать можно.',
                        style: TextStyle(color: Colors.white38, fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
            /*
             * СТРОКА ВВОДА ПО-ТЕЛЕГРАМНОМУ (решение Анны 30.12.2026).
             *
             * Скрепка слева кругом, поле посередине со скруглёнными углами,
             * микрофон справа. Раньше скрепка и отправка лежали ВНУТРИ
             * поля, а голосовое пряталось в меню скрепки: до самого частого
             * действия было два нажатия вместо нуля.
             *
             * МИКРОФОН МЕНЯЕТСЯ НА ОТПРАВКУ, как только в поле появился
             * текст. Две кнопки рядом заставляли бы выбирать, а выбор тут
             * очевиден: набрал буквы, значит отправляешь буквы.
             */
            Padding(
              // Прижато к низу по просьбе Анны 30.12.2026: было 16, стало 6.
              // Ниже некуда, дальше начинается системная панель телефона.
              padding: const EdgeInsets.only(right: 12, left: 12, bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  // Скрепка. Во время записи прячем: место занято отсчётом.
                  if (!_idetZapis)
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _dostup.mozhno ? _vybratVlozhenie : _pochemuNelzya,
                      child: Container(
                        width: 44,
                        height: 44,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: formBackground,
                          border: Border.all(color: Colors.white24, width: 1.5),
                        ),
                        // Наклон как в Телеграме: вертикальная скрепка
                        // выглядит чужеродно, настоящая так не лежит.
                        child: Transform.rotate(
                          angle: -0.6,
                          child: Icon(
                            Icons.attach_file,
                            size: 22,
                            // Серая, когда вложения не подключены: видно,
                            // что кнопка есть, и что сейчас не работает.
                            color: _dostup.mozhno
                                ? Colors.white70
                                : Colors.white24,
                          ),
                        ),
                      ),
                    ),

                  if (!_idetZapis) const SizedBox(width: 4),

                  // Поле ввода. Во время записи его не видно: говорить и
                  // печатать одновременно всё равно нельзя.
                  if (!_idetZapis)
                    Expanded(
                      child: Container(
                        decoration: BoxDecoration(
                          color: formBackground,
                          borderRadius: BorderRadius.circular(22),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _messageController,
                                // Разрешаем многострочный ввод: Enter
                                // добавляет новую строку.
                                keyboardType: TextInputType.multiline,
                                textInputAction: TextInputAction.newline,
                                minLines: 1,
                                maxLines: 6,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 16,
                                ),
                                decoration: const InputDecoration(
                                  hintText: 'Сообщение',
                                  hintStyle: TextStyle(
                                    color: Colors.white38,
                                    fontSize: 16,
                                  ),
                                  border: InputBorder.none,
                                  isDense: true,
                                  contentPadding: EdgeInsets.zero,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            /*
                             * СИНИЙ ТРЕУГОЛЬНИК ВНУТРИ ПОЛЯ (правка Анны
                             * 30.12.2026). Он здесь был всегда, и люди к
                             * нему привыкли: выносить отправку наружу
                             * значит ломать привычку без нужды.
                             */
                            Padding(
                              padding: const EdgeInsets.only(bottom: 2),
                              child: SizedBox(
                                width: 24,
                                height: 24,
                                child: GestureDetector(
                                  onTap: _sendMessage,
                                  child: SvgPicture.asset(
                                    'assets/chat_page/send-03.svg',
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                  const SizedBox(width: 6),

                  /*
                   * СПРАВА ВСЕГДА МИКРОФОН. Отправка живёт внутри поля, и
                   * подменять микрофон стрелкой больше незачем: получилось
                   * бы две стрелки рядом.
                   *
                   * ВО ВРЕМЯ ЗАПИСИ ЗАНИМАЕТ ВСЮ СТРОКУ: поле ввода на это
                   * время спрятано, и отсчёт с подсказкой встают на его
                   * место, как в Телеграме.
                   */
                  /*
                   * ОДНА И ТА ЖЕ `Flexible`, МЕНЯЕТСЯ ТОЛЬКО `flex`.
                   *
                   * Было: при записи кнопка оборачивалась в `Expanded`, а в
                   * покое стояла голой. Для Flutter это два разных места в
                   * дереве, поэтому он уничтожал кнопку вместе с её
                   * состоянием и создавал заново. Запись обрывалась на
                   * старте, на экране появлялся свежий микрофон по центру,
                   * и его приходилось зажимать второй раз. Анимация при
                   * этом падала с руганью на обращение после dispose.
                   *
                   * Теперь обёртка всегда одна, и состояние кнопки живёт.
                   * `flex: 0` отдаёт ей ровно столько, сколько занимает
                   * значок, `flex: 1` на время записи всю оставшуюся
                   * ширину.
                   */
                  Flexible(
                    flex: _idetZapis ? 1 : 0,
                    fit: FlexFit.loose,
                    child: KnopkaMikrofona(
                      naZapis: (zapis) => _otpravitVlozheniya(
                        vid: 'voice',
                        puti: [zapis.put],
                        sekund: zapis.sekund,
                      ),
                      naSostoyanie: (idet) =>
                          setState(() => _idetZapis = idet),
                      // Голосовое это такое же вложение: правило доступа у
                      // него общее со скрепкой.
                      mozhno: _dostup.mozhno,
                      naZapret: _pochemuNelzya,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    },
  ),
  );
}

  /// Пузырь сообщения.
  ///
  /// [source] не пусто у сообщения, с которого начался разговор о конкретном
  /// объявлении, товаре, брони, отклике или предложении цены (12.10.2026).
  /// Тогда карточка источника рисуется прямо внутри пузыря, над текстом, и
  /// остаётся в ленте навсегда.
  Widget _buildMessageBubble(
    String text, {
    required bool isMe,
    String? createdAt,
    ChatSource? source,
    bool isPending = false,
    bool isRead = false,
    List<VlozhenieChata> vlozheniya = const [],
  }) {
    // Парсим время из createdAt если оно есть
    String timeDisplay = '20:21';
    if (createdAt != null && createdAt.isNotEmpty) {
      try {
        // Ожидаем формат "15.03.2026 18:32:17"
        final parts = createdAt.split(' ');
        if (parts.length >= 2) {
          final timeParts = parts[1].split(':');
          if (timeParts.length >= 2) {
            timeDisplay = '${timeParts[0]}:${timeParts[1]}';
          }
        }
      } catch (e) {
        log.d('❌ Error parsing time: $e');
      }
    }

    // Цвет сообщения зависит от того кто его отправил
    final bubbleColor = isMe
        ? activeIconColor // Синий для моих сообщений
        : formBackground; // Темный для чужих

    final textColor = Colors.white;

    return Column(
      crossAxisAlignment: isMe
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        Align(
          alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 8),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            constraints: BoxConstraints(
              // С карточкой пузырь шире: картинка и заголовок в семидесяти
              // процентах ширины экрана не помещаются.
              maxWidth: MediaQuery.of(context).size.width *
                  (source != null ? 0.82 : 0.7),
            ),
            decoration: BoxDecoration(
              color: bubbleColor,
              borderRadius: BorderRadius.circular(10),
            ),
            // Пузырь по длине текста, а не во всю разрешённую ширину
            // (12.10.2026).
            //
            // Виновата была строка времени: `Align` внутри колонки занимает
            // всю доступную ширину, и короткое «ок» растягивало пузырь до
            // предела, оставляя справа пустоту. `IntrinsicWidth` заставляет
            // колонку взять ширину самого широкого ребёнка, то есть ширину
            // текста, а ограничение сверху по-прежнему держит `maxWidth`.
            child: IntrinsicWidth(
              child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (source != null) ...[
                  ChatSourceCard(
                    source: source,
                    onOpen: () => _openSource(source),
                    inBubble: true,
                  ),
                  const SizedBox(height: 8),
                ],
                /*
                 * ВЛОЖЕНИЯ НАД ТЕКСТОМ (задача 133, пункт 4, 30.12.2026).
                 *
                 * Так же, как карточка источника: сначала показываем, о чём
                 * речь, потом слова. Подпись к фотографии читается после
                 * самой фотографии, а не до неё.
                 */
                if (vlozheniya.isNotEmpty) ...[
                  VlozheniyaSoobshcheniya(vlozheniya: vlozheniya),
                  if (text.trim().isNotEmpty) const SizedBox(height: 6),
                ],
                // Текст во всю ширину, время и галочки СТРОКОЙ НИЖЕ
                // (12.10.2026).
                //
                // Раньше время лежало поверх текста в правом нижнем углу, а
                // тексту справа оставляли пустое место. Из-за этого строки
                // рвались в неожиданных местах, вплоть до переноса посреди
                // слова, а у коротких сообщений время всё равно налезало на
                // хвост фразы.
                // У сообщения с одним вложением текста может не быть
                // вовсе: пустая строка оставила бы в пузыре просвет.
                if (text.trim().isNotEmpty)
                  Text(
                    text,
                    style: TextStyle(color: textColor, fontSize: 15),
                    softWrap: true,
                  ),
                const SizedBox(height: 2),
                // Время прижимаем вправо, а текст выше остаётся слева:
                // выравнивать по правому краю ещё и фразу нельзя, читается
                // плохо.
                Align(
                  alignment: Alignment.centerRight,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        timeDisplay,
                        style: TextStyle(
                          color: textColor.withOpacity(0.7),
                          fontSize: 11,
                        ),
                      ),
                      // Галочки только у своих сообщений: чужие читает
                      // собеседник, и его отметки здесь ни при чём.
                      if (isMe) ...[
                        const SizedBox(width: 4),
                        _tick(isPending: isPending, isRead: isRead),
                      ],
                    ],
                  ),
                ),
              ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Галочки доставки и прочтения, как в привычных мессенджерах
  /// (12.10.2026).
  ///
  ///   одна серая    сообщение ещё уходит на сервер
  ///   две серые     сервер его принял
  ///   две синие     собеседник открыл переписку и дочитал до него
  ///
  /// Честно про «две серые»: это «сервер принял», а не «доставлено на
  /// телефон собеседника». Доставку до устройства мы не знаем, её не
  /// сообщает ни Firebase, ни наш сервер, и выдавать одно за другое нельзя.
  Widget _tick({required bool isPending, required bool isRead}) {
    if (isPending) {
      return Icon(
        Icons.check,
        size: 13,
        color: Colors.white.withOpacity(0.55),
      );
    }

    return Icon(
      Icons.done_all,
      size: 13,
      color: isRead ? const Color(0xFF7FE0FF) : Colors.white.withOpacity(0.55),
    );
  }

  /// 🎖️ Карточка с объявлением как сообщение (для отправки объявления как первого сообщения)
  Widget _buildAdvertMessageCard({
    Listing? listing,
    String? advertTitle,
    String? advertPrice,
    String? advertImage,
    String? advertisementId,
  }) {
    // Если передано объявление как объект, используем его, иначе используем переданные параметры
    final title = listing?.title ?? advertTitle ?? 'Объявление';
    final price = listing?.price ?? advertPrice ?? 'Цена не указана';
    final image = listing?.images.isNotEmpty == true
        ? listing!.images.first
        : (listing?.imagePath ?? advertImage);
    final adId = listing?.id ?? advertisementId;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GestureDetector(
          onTap: () {
            if (adId == null) return;

            // Тот же путь, что и у плашки в шапке. Прежний запасной вариант
            // вёл на PropertyDetailsScreen, экран-макет, и приложение
            // закрывалось (09.10.2026).
            if (listing != null) {
              if (_isNavigatingToProperty) return;
              _isNavigatingToProperty = true;
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => MiniPropertyDetailsScreen(listing: listing),
                ),
              ).then((_) {
                if (mounted) {
                  setState(() {
                    _isNavigatingToProperty = false;
                  });
                }
              });
              return;
            }

            _openAdvertById(adId, title: title, price: price, image: image);
          },
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 4),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: formBackground,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.white12, width: 1),
            ),
            child: Row(
              children: [
                // 📸 Изображение
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: image != null
                      ? (image.startsWith('http')
                          ? Image.network(
                              image,
                              height: 70,
                              width: 70,
                              fit: BoxFit.cover,
                              errorBuilder: (context, error, stackTrace) {
                                return Container(
                                  color: const Color(0xFF374B5C),
                                  height: 70,
                                  width: 70,
                                  child: const Icon(
                                    Icons.image,
                                    color: Colors.white54,
                                    size: 30,
                                  ),
                                );
                              },
                            )
                          : Image.asset(
                              image,
                              height: 70,
                              width: 70,
                              fit: BoxFit.cover,
                              errorBuilder: (context, error, stackTrace) {
                                return Container(
                                  color: const Color(0xFF374B5C),
                                  height: 70,
                                  width: 70,
                                  child: const Icon(
                                    Icons.image,
                                    color: Colors.white54,
                                    size: 30,
                                  ),
                                );
                              },
                            ))
                      : Container(
                          height: 70,
                          width: 70,
                          color: const Color(0xFF374B5C),
                          child: const Icon(
                            Icons.image,
                            color: Colors.white54,
                            size: 30,
                          ),
                        ),
                ),
                const SizedBox(width: 12),

                // 📝 Информация об объявлении
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '$price ₽',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: const [
                          Text(
                            'Подробнее',
                            style: TextStyle(
                              color: activeIconColor,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          SizedBox(width: 4),
                          Icon(
                            Icons.arrow_forward_ios,
                            color: activeIconColor,
                            size: 11,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
