import 'package:flutter/material.dart';
import 'package:lidle/widgets/moneta/moneta_lidle.dart';
import 'package:lidle/widgets/moneta/moneta_v_koshelek.dart';
import 'package:lidle/widgets/moneta/skazat_pro_monetu.dart';
import 'package:lidle/services/api/coins_api.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shimmer/shimmer.dart';
import 'package:lidle/constants.dart';
import 'package:lidle/services/artikul.dart';
import 'package:lidle/services/favorites_service.dart';
import 'package:lidle/widgets/components/favorite_heart.dart';
import 'package:lidle/services/token_service.dart';
import 'package:lidle/widgets/components/custom_error_snackbar.dart';
import 'package:lidle/models/home_models.dart';
import 'package:lidle/models/advert_model.dart';
import 'package:lidle/models/message_model.dart';
import 'package:lidle/services/api_service.dart';
import 'package:lidle/services/user_service.dart';
import 'package:lidle/widgets/bookings/booking_section.dart';
import 'package:lidle/widgets/cards/advert_reviews_card.dart';
import 'package:lidle/pages/full_category_screen/advert_reviews_screen.dart';
import 'package:lidle/widgets/common/share_icons_row.dart';
import 'package:lidle/widgets/common/share_action_button.dart';
import 'package:lidle/blocs/listings/listings_bloc.dart';
import 'package:lidle/blocs/listings/listings_event.dart';
import 'package:lidle/blocs/listings/listings_state.dart';
import 'package:lidle/blocs/wishlist/wishlist_bloc.dart';
import 'package:lidle/blocs/connectivity/connectivity_bloc.dart';
import 'package:lidle/blocs/connectivity/connectivity_state.dart';
import 'package:lidle/blocs/connectivity/connectivity_event.dart';
import 'package:lidle/widgets/components/header.dart';
import 'package:lidle/widgets/no_internet_screen.dart';
import 'package:lidle/widgets/dialogs/offer_price_dialog.dart';
import 'package:lidle/widgets/dialogs/response_dialog.dart';
import 'package:lidle/widgets/dialogs/report_advert_dialog.dart';
import 'package:lidle/widgets/dialogs/phone_dialog.dart';
import 'package:lidle/widgets/dialogs/review_dialog.dart';
import 'package:lidle/pages/full_category_screen/seller_profile_screen.dart';
import 'package:lidle/pages/full_category_screen/property_gallery_screen.dart';
import 'package:lidle/pages/profile_dashboard/my_listings/advert_qr_screen.dart';
import 'package:lidle/pages/messages/chat_page.dart';
import 'package:lidle/core/logger.dart';
import 'package:lidle/core/config/app_config.dart';
import 'package:lidle/widgets/common/video_review_slide.dart';
import 'package:lidle/widgets/common/advert_stats_row.dart';
import 'package:lidle/widgets/common/location_map_card.dart';
import 'package:lidle/widgets/share/okno_podelitsya.dart';

// ============================================================
// "Утилиты для форматирования"
// ============================================================
/// Форматирует цену: "1000000,00" → "1 000 000 ₽"
String _formatPriceWithRuble(String price) {
  if (price.isEmpty) return '₽';
  
  // Удаляем копейки (всё после запятой)
  final integerPart = price.contains(',') 
      ? price.split(',')[0] 
      : price.split('.')[0];
  
  // Добавляем пробелы между разрядами
  final parts = <String>[];
  for (var i = integerPart.length; i > 0; i -= 3) {
    final start = (i - 3) < 0 ? 0 : (i - 3);
    parts.insert(0, integerPart.substring(start, i));
  }
  
  final formatted = parts.join(' ');
  return '$formatted ₽';
}

/// Парсит цену из строки: "1000000,00" → 1000000.0
double _parsePriceString(String price) {
  String cleanPrice = price.replaceAll('₽', '').trim();
  cleanPrice = cleanPrice.replaceAll(',', '.');
  return double.tryParse(cleanPrice) ?? 0.0;
}

/// Извлекает значение площади из характеристик
/// Ищет ключи "площадь", "total_area", "area" и т.п.
double _getAreaFromCharacteristics(Map<String, dynamic>? characteristics) {
  if (characteristics == null || characteristics.isEmpty) {
    log.d('[📐 AREA] characteristics is null or empty, returning 0.0');
    return 0.0;
  }
  
  log.d('[📐 AREA] Searching in ${characteristics.length} characteristics...');
  
  for (final entry in characteristics.entries) {
    final charData = entry.value;
    if (charData is Map) {
      final title = (charData['title'] as String? ?? '').toLowerCase();
      
      // Ищем характеристику площади
      if (title.contains('площадь') || title.contains('area')) {
        log.d('[📐 AREA] Found area characteristic: "$title"');
        final value = charData['value'];
        
        if (value is num) {
          log.d('[📐 AREA] Value is num: $value');
          return value.toDouble();
        } else if (value is String) {
          // Парсим строку с числом (удаляем м², м и прочие единицы)
          final numericString = value.replaceAll(RegExp(r'[^\d.,]'), '').trim();
          final cleanedString = numericString.replaceAll(',', '.');
          final parsed = double.tryParse(cleanedString) ?? 0.0;
          log.d('[📐 AREA] Parsed from string "$value" → $parsed');
          return parsed;
        } else if (value is Map && value.containsKey('value')) {
          // Случай: {"value": ..., "max_value": ...}
          final innerValue = value['value'];
          if (innerValue is num) {
            log.d('[📐 AREA] Value from map is num: $innerValue');
            return innerValue.toDouble();
          }
          if (innerValue is String) {
            final numericString = innerValue.replaceAll(RegExp(r'[^\d.,]'), '').trim();
            final cleanedString = numericString.replaceAll(',', '.');
            final parsed = double.tryParse(cleanedString) ?? 0.0;
            log.d('[📐 AREA] Parsed from map string "$innerValue" → $parsed');
            return parsed;
          }
        }
      }
    }
  }
  
  log.d('[📐 AREA] No area characteristic found, returning 0.0');
  return 0.0;
}

/// Вычисляет цену за квадратный метр
/// Возвращает форматированную строку "X XXX ₽" или "-" если нет данных
String _calculatePricePerSquareMeter(String price, double area) {
  if (area <= 0) return '-';
  
  final totalPrice = _parsePriceString(price);
  if (totalPrice <= 0) return '-';
  
  final pricePerM2 = totalPrice / area;
  
  // Форматируем без дробной части
  final formatter = pricePerM2.toStringAsFixed(0);
  final parts = formatter.split('');
  final buffer = StringBuffer();
  
  int count = 0;
  for (int i = parts.length - 1; i >= 0; i--) {
    if (count > 0 && count % 3 == 0) {
      buffer.write(' ');
    }
    buffer.write(parts[i]);
    count++;
  }
  
  final formatted = buffer.toString().split('').reversed.join('');
  return '$formatted ₽';
}

/// Генерирует URL объявления для шаринга.
/// Домен берём из окружения (dev/prod), чтобы ссылка вела на тот же сервер,
/// с которого работает приложение: dev.lidle.io на dev, lidle.io на prod.
/// Пример: https://dev.lidle.io/ru/advertisements/192-prodaetsya-dom-v-primorskom-rayone
String _generateAdvertisementUrl(Listing listing) {
  final baseUrl = '${AppConfig().websiteUrl}/advertisements';
  
  // Если slug уже есть, используем его
  if (listing.slug != null && listing.slug!.isNotEmpty) {
    return '$baseUrl/${listing.id}-${listing.slug}';
  }
  
  // Иначе генерируем slug из названия
  final generatedSlug = _generateSlugFromTitle(listing.title);
  return '$baseUrl/${listing.id}-$generatedSlug';
}

/// Генерирует slug из названия
/// Пример: "Продаётся дом в Приморском районе" → "prodaetsya-dom-v-primorskom-rayone"
String _generateSlugFromTitle(String title) {
  // Карта для транслитерации кириллицы
  const translitMap = {
    'а': 'a', 'б': 'b', 'в': 'v', 'г': 'g', 'д': 'd', 'е': 'e', 'ё': 'e',
    'ж': 'zh', 'з': 'z', 'и': 'i', 'й': 'y', 'к': 'k', 'л': 'l', 'м': 'm',
    'н': 'n', 'о': 'o', 'п': 'p', 'р': 'r', 'с': 's', 'т': 't', 'у': 'u',
    'ф': 'f', 'х': 'h', 'ц': 'ts', 'ч': 'ch', 'ш': 'sh', 'щ': 'sch',
    'ъ': '', 'ы': 'y', 'ь': '', 'э': 'e', 'ю': 'yu', 'я': 'ya'
  };
  
  // Переводим в нижний регистр
  String slug = title.toLowerCase();
  
  // Транслитерируем кириллицу
  slug = slug.replaceAllMapped(RegExp('[а-яё]'), (match) {
    return translitMap[match.group(0)] ?? '';
  });
  
  // Удаляем все спецсимволы кроме букв, цифр и дефиса
  slug = slug.replaceAll(RegExp(r'[^a-z0-9\s-]'), '');
  
  // Заменяем пробелы и множественные дефисы на один дефис
  slug = slug.replaceAll(RegExp(r'\s+'), '-');
  slug = slug.replaceAll(RegExp(r'-+'), '-');
  
  // Удаляем дефис в начале и конце
  slug = slug.replaceAll(RegExp(r'^-+|-+$'), '');
  
  // Ограничиваем длину (макс 80 символов)
  if (slug.length > 80) {
    slug = slug.substring(0, 80).replaceAll(RegExp(r'-+$'), '');
  }
  
  return slug;
}

// ============================================================

class MiniPropertyDetailsScreen extends StatefulWidget {
  final Listing listing;

  const MiniPropertyDetailsScreen({super.key, required this.listing});

  @override
  State<MiniPropertyDetailsScreen> createState() =>
      _MiniPropertyDetailsScreenState();
}

class _MiniPropertyDetailsScreenState extends State<MiniPropertyDetailsScreen> {
  // Блок «Поделиться объявлением» по умолчанию свёрнут: иконки видны
  // всегда, по шеврону раскрывается текст-подсказка. Как в блоке
  // «Поделиться компанией» на экране продавца.
  bool _shareExpanded = false;

  bool _showFullDescription = false;
  bool _showAllCharacteristics = false;

  /// В избранном ли это объявление (28.10.2026, просьба Саши).
  ///
  /// Сердечко стоит в шапке карточки, рядом с «Поделиться»: человек дочитал
  /// объявление и решил сохранить его, а уходить ради этого обратно в ленту
  /// неудобно.
  bool _isFavorited = false;

  /// На сколько сдвинулось число в избранном, пока человек на экране
  /// (26.11.2026). Сервер своё число уже отдал, а нажатия считаем сами.
  int _favoritesDelta = 0;

  /// Сколько показать рядом с сердцем. Не уходим в минус: человек мог снять
  /// сердце, поставленное в прошлый заход, и тогда поправка окажется больше
  /// числа с сервера.
  int get _favoritesShown {
    final total = _listing.favoritesCount + _favoritesDelta;

    return total < 0 ? 0 : total;
  }

  /// Раскрыт ли блок «Дополнительно» с полями из фида (05.10.2026).
  bool _showAllFeedAttributes = false;
  final PageController _pageController = PageController();
  int _currentPage = 0;
  bool _isAdvertLoaded = false;
  bool _imagesPrecached = false;
  bool _isSimilarListingsLoading = false;
  bool _isPriceOffersLoading = false;
  List<Map<String, dynamic>> _priceOffers = [];

  Listing _listing = Listing(
    id: '',
    imagePath: '',
    title: '',
    price: '',
    location: '',
    date: '',
    isBargain: false,
  );

  List<Listing> _similarListings = [
    Listing(
      id: '1',
      imagePath: "assets/property_details_screen/image2.png",
      images: [
        "assets/property_details_screen/image2.png",
        "assets/property_details_screen/image3.png",
        "assets/property_details_screen/image4.png",
      ],
      title: "1-к. квартира, 33 м²",
      price: "44 500 000 ₽",
      location: "Москва, Истринская ул, 8к3",
      date: "09.08.2024",
      isFavorited: false,
      isBargain: true,
    ),
    Listing(
      id: '2',
      imagePath: "assets/property_details_screen/image3.png",
      images: [
        "assets/property_details_screen/image3.png",
        "assets/property_details_screen/image5.png",
      ],
      title: "2-к. квартира, 65,5 м² ",
      price: "21 000 000 ₽",
      location: "Москва, ул. Коминтерна, 4",
      date: "12.04.2024",
      isFavorited: false,
      isBargain: false,
    ),
    Listing(
      id: '3',
      imagePath: "assets/property_details_screen/image4.png",
      images: ["assets/property_details_screen/image4.png"],
      title: "5-к. квартира, 111 м²",
      price: "21 000 000 ₽",
      location: "Москва, ул. Коминтерна, 4",
      date: "11.08.2024",
      isFavorited: false,
      isBargain: true,
    ),
    Listing(
      id: '4',
      imagePath: "assets/property_details_screen/image5.png",
      images: [
        "assets/property_details_screen/image5.png",
        "assets/property_details_screen/image7.png",
      ],
      title: "1-к. квартира, 30 м² ...",
      price: "21 000 000 ₽",
      location: "Москва, ул. Коминтерна, 4",
      date: "12.04.2024",
      isFavorited: false,
      isBargain: false,
    ),
    Listing(
      id: '5',
      imagePath: "assets/property_details_screen/image4.png",
      images: [
        "assets/property_details_screen/image4.png",
        "assets/property_details_screen/image8.png",
      ],
      title: "5-к. квартира, 111 м²",
      price: "21 000 000 ₽",
      location: "Москва, ул. Коминтерна, 4",
      date: "11.08.2024",
      isFavorited: false,
      isBargain: true,
    ),
    Listing(
      id: '6',
      imagePath: "assets/property_details_screen/image5.png",
      images: ["assets/property_details_screen/image5.png"],
      title: "1-к. квартира, 30 м² ...",
      price: "21 000 000 ₽",
      location: "Москва, ул. Коминтерна, 4",
      date: "12.04.2024",
      isFavorited: false,
      isBargain: false,
    ),
  ];

  @override
  void initState() {
    super.initState();
    _listing = widget.listing;
    _imagesPrecached = false;

    // Состояние сердечка при открытии (28.10.2026). Сначала смотрим ответ
    // сервера, он знает про избранное этого человека на всех устройствах, и
    // только потом местное хранилище: оно работает и без входа.
    _isFavorited = widget.listing.isFavorited
        || FavoritesService.isFavorite(widget.listing.id);

    // 👁 Регистрируем ПЕРЕХОД (открытие карточки). Дедуп по дню на бэке.
    // «Просмотр» здесь НЕ шлём: просмотр = показ карточки в выдаче (главная,
    // лента категории, фильтр, поиск), он регистрируется из ListingCard при
    // показе. Открытие карточки — это переход, а не показ. Некритично: ошибки
    // глушатся внутри метода, ответ не ждём.
    final advertIdForStats = int.tryParse(_listing.id);
    if (advertIdForStats != null) {
      final statsToken = TokenService.currentToken;
      ApiService.saveAdvertClick(advertIdForStats, token: statsToken);
    }

    // 🔍 DEBUG: Логируем какие данные пришли с объявлением
    log.d('📥 MiniPropertyDetailsScreen initState:');
    log.d('  ID: ${_listing.id}');
    log.d('  Title: ${_listing.title}');
    log.d('  Images count: ${_listing.images.length}');
    log.d('  Has description: ${_listing.description?.isNotEmpty ?? false}');
    log.d('  Has characteristics: ${_listing.characteristics?.isNotEmpty ?? false}');
    log.d('  Seller name: ${_listing.sellerName ?? "EMPTY"}');
    log.d('  Seller avatar: ${_listing.sellerAvatar ?? "EMPTY"}');

    // 🔄 ВСЕГДА загружаем полное объявление если:
    // 1. Нет изображений
    // 2. Нет характеристик / описания
    // 3. Нет информации о продавце
    final needsFullLoad = _listing.images.isEmpty || 
                          (_listing.characteristics?.isEmpty ?? true) ||
                          (_listing.description?.isEmpty ?? true) ||
                          (_listing.sellerName?.isEmpty ?? true);
    
    if (needsFullLoad) {
      log.d('🔄 ТРЕБУЕТСЯ загрузка полных данных объявления');
      _isAdvertLoaded = false;
      // Добавляем задержку для стабилизации
      Future.delayed(const Duration(milliseconds: 300), () {
        if (mounted) {
          context.read<ListingsBloc>().add(LoadAdvertEvent(advertId: _listing.id));
        }
      });
    } else {
      log.d('✅ Используем уже загруженные полные данные');
      _isAdvertLoaded = true;
    }

    _pageController.addListener(() {
      if (_pageController.hasClients && _pageController.page != null) {
        int next = _pageController.page!.round();
        if (_currentPage != next) {
          setState(() {
            _currentPage = next;
          });
        }
      }
    });
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  /// Загружает похожие объявления из API (объявления из первого каталога)
  Future<void> _loadSimilarListings() async {
    if (_isSimilarListingsLoading) return;

    setState(() {
      _isSimilarListingsLoading = true;
    });

    try {
      final token = TokenService.currentToken;
      if (token == null) {
        // log.d('❌ Токен не найден для загрузки похожих объявлений');
        return;
      }

      // 📥 Загружаем объявления из каталога (первые 20)
      final response = await ApiService.getAdverts(
        catalogId: 1, // Основной каталог
        limit: 20,
        token: token,
      );

      if (mounted) {
        setState(() {
          _similarListings = response.data
              .take(12) // Берём первые 12 для отображения в сетке
              .map((advert) => advert.toListing())
              .toList();
          _isSimilarListingsLoading = false;
        });

        // log.d('✅ Загружены похожие объявления: ${_similarListings.length} шт.');
      }
    } catch (e) {
      // log.d('❌ Ошибка при загрузке похожих объявлений: $e');
      if (mounted) {
        setState(() {
          _isSimilarListingsLoading = false;
        });
      }
    }
  }

  /// 💰 Загружает предложения цены для текущего объявления
  Future<void> _loadPriceOffers() async {
    if (_isPriceOffersLoading) return;

    setState(() {
      _isPriceOffersLoading = true;
    });

    try {
      final token = TokenService.currentToken;
      if (token == null) {
        // Пользователь не авторизован - пропускаем загрузку
        return;
      }

      final advertId = int.tryParse(_listing.id);
      if (advertId == null) {
        return;
      }

      // 📥 Загружаем предложения цены из API
      // Используем slug из listing если он есть, иначе 'adverts' по умолчанию
      final advertSlug = _listing.slug?.isNotEmpty ?? false 
          ? _listing.slug! 
          : 'adverts';
      
      final offers = await ApiService.getPriceOffers(
        advertId: advertId,
        advertSlug: advertSlug,
        token: token,
      );

      if (mounted) {
        setState(() {
          _priceOffers = offers;
          _isPriceOffersLoading = false;
        });

        // log.d('✅ Загружены предложения цены: ${_priceOffers.length} шт.');
      }
    } catch (e) {
      log.d('⚠️ Ошибка при загрузке предложений цены (это нормально, если объявление не ваше): $e');
      if (mounted) {
        setState(() {
          _isPriceOffersLoading = false;
        });
      }
    }
  }

  // Precache all images to ensure smooth scrolling
  Future<void> _precacheImages() async {
    if (_imagesPrecached || !mounted) return;

    final images = _listing.images.isNotEmpty
        ? _listing.images
        : [_listing.imagePath];
    final precacheFutures = <Future<void>>[];

    for (final imageUrl in images) {
      if (imageUrl.isEmpty) continue;

      if (imageUrl.startsWith('http')) {
        // Precache network images with timeout
        precacheFutures.add(
          precacheImage(
            NetworkImage(imageUrl),
            context,
            size: const Size(400, 260),
          ).timeout(
            const Duration(seconds: 5),
            onTimeout: () {
              // log.d('Timeout loading image: $imageUrl');
            },
          ),
        );
      } else {
        // Precache asset images
        precacheFutures.add(
          precacheImage(
            AssetImage(imageUrl),
            context,
            size: const Size(400, 260),
          ).timeout(
            const Duration(seconds: 3),
            onTimeout: () {
              // log.d('Timeout loading asset image: $imageUrl');
            },
          ),
        );
      }
    }

    try {
      await Future.wait(precacheFutures, eagerError: false);
      // log.d('Successfully precached ${images.length} images');
    } catch (e) {
      // log.d('Error precaching images: $e');
    }

    if (mounted) {
      setState(() {
        _imagesPrecached = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<ConnectivityBloc, ConnectivityState>(
      listener: (context, connectivityState) {
        // Когда интернет восстановлен - перезагружаем данные объявления
        if (connectivityState is ConnectedState) {
          // Очищаем ошибку сразу
          // ⏳ Добавляем задержку для стабилизации соединения
          Future.delayed(const Duration(milliseconds: 500), () {
            if (mounted) {
              // Перезагружаем данные объявления
              // ignore: use_build_context_synchronously
              context.read<ListingsBloc>().add(LoadAdvertEvent(advertId: _listing.id));
              // Перезагружаем похожие объявления и предложения цены
              _loadSimilarListings();
              _loadPriceOffers();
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
          return BlocListener<ListingsBloc, ListingsState>(
      listener: (context, state) {
        log.d('🔔 BlocListener state in MiniPropertyDetailsScreen: ${state.runtimeType}');
        
        if (state is AdvertLoaded) {
          log.d('✅ AdvertLoaded:');
          log.d('  - ID: ${state.listing.id}');
          log.d('  - Has description: ${state.listing.description?.isNotEmpty ?? false}');
          log.d('  - Characteristics: ${state.listing.characteristics?.keys.length ?? 0} items');
          log.d('  - Seller: ${state.listing.sellerName ?? "EMPTY"}');
          
          setState(() {
            _isAdvertLoaded = true;
            if (state.listing.images.isNotEmpty) {
              // API вернул изображения - используем их
              _listing = state.listing;
              // Карточка пришла с сервера: там же лежит и признак
              // избранного, он точнее местного хранилища.
              _isFavorited = state.listing.isFavorited
                  || FavoritesService.isFavorite(state.listing.id);
              log.d('📸 Используем изображения из API: ${state.listing.images.length} шт');
            } else {
              // API вернул пустые изображения - сохраняем старые
              _listing = Listing(
                id: state.listing.id,
                slug: state.listing.slug,
                imagePath: state.listing.imagePath,
                images: _listing.images, // Сохраняем изображения
                title: state.listing.title,
                price: state.listing.price,
                location: state.listing.location,
                date: state.listing.date,
                isFavorited: state.listing.isFavorited,
                sellerName: state.listing.sellerName,
                sellerAvatar: state.listing.sellerAvatar,
                sellerRegistrationDate: state.listing.sellerRegistrationDate,
                description: state.listing.description,
                characteristics: state.listing.characteristics,
                userId: state.listing.userId,
                isBargain: state.listing.isBargain,
                categoryPath: state.listing.categoryPath,
                // Поля из фида: эта ветка собирает объявление заново ради
                // сохранения прежних снимков, и без строки ниже блок
                // «Дополнительно» исчезал бы у объявлений, пришедших из API
                // без фотографий (05.10.2026).
                feedAttributes: state.listing.feedAttributes,
                // Отклики (09.10.2026). По той же причине, что и поля
                // фида выше: эта ветка собирает объявление заново, и без
                // этих строк кнопка «Откликнуться» исчезала бы у
                // объявлений без фотографий.
                canRespond: state.listing.canRespond,
                isResponded: state.listing.isResponded,
                responsesCount: state.listing.responsesCount,
                // Показатели под фотографией (задача 94, 25.11.2026). По
                // той же причине, что фид и отклики выше: эта ветка
                // собирает объявление заново, и без этих строк значки
                // исчезали бы у объявлений без снимков.
                viewsCount: state.listing.viewsCount,
                clickCount: state.listing.clickCount,
                commentsCount: state.listing.commentsCount,
                favoritesCount: state.listing.favoritesCount,
                shareCount: state.listing.shareCount,
                // Точка на карте (задача 71, 26.11.2026). Та же причина,
                // что у показателей выше: эта ветка собирает объявление
                // заново, и без этой строки карта исчезала бы у объявлений
                // без снимков.
                point: state.listing.point,
              );
              log.d('📸 Сохранили изображения из предыдущих данных');
            }
            
            // ВАЖНО: Логируем что пришло от API
            if ((_listing.characteristics?.isEmpty ?? true) && 
                (_listing.description?.isEmpty ?? true)) {
              log.w('⚠️ ВНИМАНИЕ: API вернул объявление БЕЗ характеристик и описания!');
              log.w('   Это может быть ошибка при создании объявления.');
            }
          });
          
          _precacheImages();
          _loadSimilarListings();
          _loadPriceOffers();
        } else if (state is ListingsError) {
          log.e('❌ ОШИБКА загрузки объявления: ${state.message}');
          setState(() {
            _isAdvertLoaded = true;
          });
        }
      },
      child: Scaffold(
        backgroundColor: primaryBackground,
        body: Stack(
          children: [
            SafeArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(bottom: 00.0),
                    child: const Header(),
                  ),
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
                        const Spacer(),
                        // Сердечко с заливкой от центра (28.10.2026). Своя
                        // рамка нажатия вместо кнопки: у кнопки широкие поля
                        // по умолчанию, и иконки разъезжались.
                        FavoriteHeart(
                          // Постоянный ключ: без него перестройка экрана
                          // создаёт виджет заново, и анимация пропадает.
                          key: const ValueKey('advert-favorite-heart'),
                          isFavorited: _isFavorited,
                          onTap: _toggleFavorite,
                          outlineColor: textPrimary,
                        ),
                        IconButton(
                          icon: SvgPicture.asset(
                            'assets/home_page/share_outlined.svg',
                            width: 24,
                            height: 24,
                            colorFilter: const ColorFilter.mode(
                              textPrimary,
                              BlendMode.srcIn,
                            ),
                          ),
                          onPressed: _shareAdvert,
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.only(
                        right: 25,
                        left: 25,
                        top: 0,
                      ),
                      children: _isAdvertLoaded
                          ? [
                              // ✅ Основной контент (реальные данные)
                              _buildImageCarousel(),

                              // Показатели карточки под фотографией (задача
                              // 94, 25.11.2026): просмотры, переходы,
                              // избранное, отзывы и репосты, по середине
                              // ширины. Значки стоят всегда, число
                              // появляется рядом с тем, где событие было.
                              // Плотнее прежнего (правка заказчика
                              // 26.11.2026): между точками листалки,
                              // значками и карточкой с ценой было слишком
                              // много воздуха, экран выглядел разреженным.
                              // Значения подобраны заказчиком на живом
                              // экране 26.11.2026, не трогать без просьбы:
                              // 2 до значков, 1 после, 16 под карточкой.
                              const SizedBox(height: 2),

                              // Три значка из пяти нажимаются (правка
                              // заказчика 26.11.2026): сердце сохраняет,
                              // пузырёк ведёт на отзывы, самолётик открывает
                              // «Поделиться». Просмотры и переходы это
                              // чистая статистика, нажимать там не на что.
                              AdvertStatsRow(
                                views: _listing.viewsCount,
                                clicks: _listing.clickCount,
                                favorites: _favoritesShown,
                                comments: _listing.commentsCount,
                                shares: _listing.shareCount,
                                favorited: _isFavorited,
                                onFavorite: _toggleFavorite,
                                onComments: _openReviews,
                                onShare: _shareAdvert,
                              ),

                              const SizedBox(height: 1),
                              _buildMainInfoCard(),
                              const SizedBox(height: 16),
                              // 💰 Показываем кнопку "Предложить свою цену" 
                              // Условие: is_bargain == true ИЛИ атрибут 1048 == 1
                              if (_listing.canShowOfferButton()) ...[
                                _OfferPriceButton(
                                  advertId: _listing.id,
                                  advertSlug: _listing.slug ?? _listing.id,
                                ),
                                const SizedBox(height: 19),
                              ],
                              // Откликнуться (09.10.2026, задача 15).
                              // Показывается там, где отклики включены
                              // пометкой характеристики категории в админке:
                              // решает сервер полем can_respond.
                              if (_listing.canRespond) ...[
                                _RespondButton(
                                  advertId: int.tryParse(_listing.id) ?? 0,
                                  advertTitle: _listing.title,
                                  alreadySent: _listing.isResponded,
                                ),
                                const SizedBox(height: 19),
                              ],
                              // Запись на услугу. Блок сам решает, показываться
                              // ли: если у объявления не подключена бронь или
                              // свободного времени нет, он возвращает пустоту.
                              // Стоит высоко намеренно, это главное действие в
                              // карточке услуги.
                              BookingSection(
                                advertId: int.tryParse(_listing.id) ?? 0,
                                advertTitle: _listing.title,
                                listing: _listing,
                              ),
                              // Из какой категории эта вещь (30.09.2026).
                              // Стоит над расположением: человек сначала
                              // понимает, что это, и только потом где.
                              if ((_listing.categoryPath ?? '').trim().isNotEmpty) ...[
                                _buildCategoryCard(),
                                const SizedBox(height: 10),
                              ],
                              _buildLocationCard(),
                              const SizedBox(height: 10),
                              _buildAboutApartmentCard(),
                              const SizedBox(height: 10),
                              // Поля из фида CRM, которым у нас пока нет пары
                              // (05.10.2026). У объявлений, созданных руками,
                              // список пуст и блока не видно вовсе.
                              if (_listing.feedAttributes.isNotEmpty) ...[
                                _buildFeedAttributesCard(),
                                const SizedBox(height: 10),
                              ],
                              _buildDescriptionCard(),
                              const SizedBox(height: 24),
                              // if (_priceOffers.isNotEmpty) ...[
                              //   _buildPriceOffersCard(),
                              //   const SizedBox(height: 24),
                              // ],
                              _buildSellerCard(),
                              const SizedBox(height: 19),
                              // 🔗 Блок ссылок для шаринга объявления
                              _buildShareCard(),
                              const SizedBox(height: 19),
                              // Блок отзывов на само объявление: звёзды
                              // «Оставить отзыв» + уже оставленные отзывы.
                              // Порядок как на сайте: после «Поделиться»,
                              // перед жалобой.
                              AdvertReviewsCard(
                                advertId: int.tryParse(_listing.id) ?? 0,
                                ownerId: _listing.userId,
                                sellerName: _listing.sellerName ?? '',
                                advertTitle: _listing.title,
                              ),
                              const SizedBox(height: 19),
                              _buildComplaintButton(),
                              const SizedBox(height: 85),
                            ]
                          : [
                              // 💀 Скелетоны при загрузке
                              _buildImageCarousel(),
                              const SizedBox(height: 16),
                              _buildMainInfoCardSkeleton(),
                              const SizedBox(height: 16),
                              // Skeleton кнопки
                              Shimmer.fromColors(
                                baseColor: const Color(0xFF374B5C),
                                highlightColor: const Color(0xFF4A5C6A),
                                child: Container(
                                  height: 47,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF374B5C),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 19),
                              _buildLocationCardSkeleton(),
                              const SizedBox(height: 10),
                              _buildAboutApartmentCardSkeleton(),
                              const SizedBox(height: 10),
                              _buildDescriptionCardSkeleton(),
                              const SizedBox(height: 24),
                              _buildSellerCardSkeleton(),
                              const SizedBox(height: 19),
                              // Skeleton кнопки жалобы
                              Shimmer.fromColors(
                                baseColor: const Color(0xFF374B5C),
                                highlightColor: const Color(0xFF4A5C6A),
                                child: Container(
                                  height: 43,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF374B5C),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(color: Colors.red),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 85),
                            ],
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: _buildBottomActionButtons(),
            ),
          ],
        ),
      ),
    );
        },
      ),
    );
  }

  Widget _buildImageCarousel() {
    if (!_isAdvertLoaded) {
      return Shimmer.fromColors(
        baseColor: const Color(0xFF374B5C),
        highlightColor: const Color(0xFF4A5C6A),
        child: Container(height: 260, color: const Color(0xFF374B5C)),
      );
    }

    // Безопасный парсинг изображений: images + imagePath
    final List<String> images = _listing.images.isNotEmpty
        ? _listing.images
        : (_listing.imagePath.isNotEmpty ? [_listing.imagePath] : <String>[]);

    // Если нет изображений, показываем placeholder
    if (images.isEmpty) {
      return Container(
        height: 260,
        color: const Color(0xFF374B5C),
        child: Icon(
          Icons.image_not_supported,
          color: textMuted,
          size: 50,
        ),
      );
    }

    // Видео ВТОРЫМ слайдом (19.10.2026, задача 10).
    //
    // Первой остаётся та же фотография, что человек видел в ленте: иначе в
    // момент перехода он теряет опору, особенно на слабой сети, где вместо
    // снимка его встречала бы обложка ролика с кружком загрузки. Видео идёт
    // сразу следом, одним движением пальца, и благодаря соседней странице
    // плеер успевает подгрузиться, пока человек смотрит первый снимок.
    //
    // Последним ролик ставить нельзя: до конца галереи долистывает
    // меньшинство, и видео увидели бы единицы.
    final video = _listing.video;
    final hasVideo = video != null;
    final total = images.length + (hasVideo ? 1 : 0);

    // Место видео: второе, а если фотографий нет вовсе, то единственное.
    final videoIndex = images.isEmpty ? 0 : 1;

    return Column(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(5),
          child: Container(
            height: 260,
            color: const Color(0xFF374B5C),
            child: PageView.builder(
              controller: _pageController,
              onPageChanged: (index) {
                setState(() {
                  _currentPage = index;
                });
              },
              itemCount: total,

              // Соседняя страница строится заранее (19.10.2026): плеер
              // начинает грузиться, пока человек смотрит первый снимок.
              allowImplicitScrolling: true,
              itemBuilder: (context, index) {
                if (hasVideo && index == videoIndex) {
                  return VideoReviewSlide(
                    video: video,
                    fallbackImage: images.isEmpty ? null : images.first,
                    // Играть начинаем, когда слайд открыт, а не когда он
                    // построен в запас.
                    active: _currentPage == index,
                  );
                }

                final imageIndex = hasVideo && index > videoIndex
                    ? index - 1
                    : index;

                return GestureDetector(
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => PropertyGalleryScreen(
                          images: images,
                          // В полноэкранной галерее видео нет, поэтому
                          // отсчёт свой: иначе первая фотография открывалась
                          // бы второй.
                          initialIndex: imageIndex,
                          listingId: widget.listing.id,
                        ),
                      ),
                    );
                  },
                  child: _buildImageWidget(images[imageIndex]),
                );
              },
            ),
          ),
        ),
        // Точки стоят вплотную к снимку (просьба заказчика 26.11.2026):
        // было десять точек воздуха, потом пять, теперь два. Меньше уже
        // нельзя, кружки начнут касаться края фотографии.
        const SizedBox(height: 2),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: List.generate(
            total,
            (index) => _buildPageIndicator(index == _currentPage),
          ),
        ),
      ],
    );
  }

  /// Вспомогательный метод для безопасного отображения изображения
  /// Поддерживает network images, assets и валидирует пустые пути
  Widget _buildImageWidget(String imagePath) {
    if (imagePath.isEmpty) {
      return Container(
        color: const Color(0xFF374B5C),
        child: Icon(
          Icons.image_not_supported,
          color: textMuted,
          size: 50,
        ),
      );
    }

    if (imagePath.startsWith('http')) {
      return Image.network(
        imagePath,
        fit: BoxFit.cover,
        loadingBuilder: (context, child, loadingProgress) {
          if (loadingProgress == null) return child;
          return Container(
            color: const Color(0xFF374B5C),
            child: const Center(
              child: SizedBox(
                width: 30,
                height: 30,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation<Color>(
                    Colors.white70,
                  ),
                ),
              ),
            ),
          );
        },
        errorBuilder: (context, error, stackTrace) {
          return Container(
            color: const Color(0xFF374B5C),
            child: Icon(
              Icons.image,
              color: textMuted,
              size: 50,
            ),
          );
        },
      );
    } else {
      return Image.asset(
        imagePath,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) {
          return Container(
            color: const Color(0xFF374B5C),
            child: Icon(
              Icons.image,
              color: textMuted,
              size: 50,
            ),
          );
        },
      );
    }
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
        width: 71,
        height: 71,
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
          width: 71,
          height: 71,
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
        width: 71,
        height: 71,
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
      width: 71,
      height: 71,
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

  Widget _buildPageIndicator(bool isActive) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      margin: const EdgeInsets.symmetric(horizontal: 5.0),
      height: 11.0,
      width: 11.0,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: isActive ? Colors.blue : primaryBackground.withOpacity(0.5),
        border: Border.all(color: Colors.grey, width: 1.0),
      ),
    );
  }

  Widget _buildMainInfoCard() {
    // Вычисляем площадь один раз для проверки
    final area = _getAreaFromCharacteristics(_listing.characteristics);
    
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                _listing.date,
                style: const TextStyle(color: Colors.white70, fontSize: 13),
              ),
              // Артикул вместо номера (задача 126, 18.12.2026): по нему
              // карточку находят в поиске приложения, сайта и у Алисы.
              Text(
                'Артикул: ${Artikul.obyavleniya(_listing.id)}',
                style: const TextStyle(color: Colors.white70, fontSize: 13),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            _listing.title,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _formatPriceWithRuble(_listing.price),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.bold,
            ),
          ),
          // Показываем цену за м² ТОЛЬКО если площадь найдена в характеристиках
          if (area > 0) ...[
            const SizedBox(height: 4),
            Text(
              "${_calculatePricePerSquareMeter(_listing.price, area)} за м²",
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
          // const SizedBox(height: 4),
          // const Text(
          //   "Без скидки",
          //   style: TextStyle(color: textMuted, fontSize: 12),
          // ),
        ],
      ),
    );
  }

  /// Категория объявления одной строкой. Пока не пришла (или её нет) —
  /// блок не показывается: пустая карточка с заголовком хуже её отсутствия.
  Widget _buildCategoryCard() {
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 6.0),
            child: Text(
              "Категория",
              style: TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _listing.categoryPath ?? '',
            style: const TextStyle(color: Colors.white, fontSize: 14, height: 1.35),
          ),
          const SizedBox(height: 3),
        ],
      ),
    );
  }

  Widget _buildLocationCard() {
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 6.0),
            child: Text(
              "Расположение",
              style: TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _listing.location,
            style: const TextStyle(color: Colors.white, fontSize: 14),
          ),
          // Карта с точкой объявления (задача 71, 26.11.2026). Встраиваем в
          // готовую карточку «Расположение», а не отдельным блоком: адрес и
          // место на карте это одно и то же, и разносить их по разным
          // карточкам значит заставлять человека листать туда-сюда.
          //
          // Своего заголовка у карты тут нет, он уже сверху. Если координат
          // у объявления нет или карты выключены, виджет возвращает пустоту
          // и карточка остаётся прежней.
          if (_listing.point != null) ...[
            const SizedBox(height: 12),
            LocationMapCard(
              point: _listing.point,
              address: _listing.location,
              showTitle: false,
              // Адрес стоит строкой выше, в этой же карточке. Под картой
              // он не нужен, но на полный экран уходит: там его нет.
              showAddress: false,
              // Нажатие открывает общую карту выдачи (задача 103). Если
              // объявление от компании, на ней будет только она.
              kartaVydachi: true,
              ownerId: int.tryParse(_listing.userId ?? ''),
              /*
               * Номер объявления для суточного запаса карт (задача 135,
               * 28.12.2026). Когда запас подходит к концу, карта остаётся
               * только у оплаченных публикаций, и сервер должен знать, о
               * каком объявлении речь.
               */
              advertId: int.tryParse(_listing.id),
            ),
          ],
          const SizedBox(height: 3),
        ],
      ),
    );
  }

  /// Разбирает «2026-09-05 14:00» на день и время, либо возвращает null,
  /// если значение датой не является.
  ///
  /// Вид проверяем строго по «ГГГГ-ММ-ДД»: без этого числовой атрибут вроде
  /// 20260905 тоже разобрался бы как дата и превратился в «5 сентября».
  Map<String, String>? _splitDateStamp(dynamic raw) {
    final text = (raw ?? '').toString().trim();
    if (text.isEmpty) return null;

    final parts = text.split(' ');
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(parts.first)) return null;

    final date = DateTime.tryParse(parts.first);
    if (date == null) return null;

    const months = [
      'января', 'февраля', 'марта', 'апреля', 'мая', 'июня',
      'июля', 'августа', 'сентября', 'октября', 'ноября', 'декабря',
    ];

    return {
      'day': '${date.day} ${months[date.month - 1]}',
      'time': parts.length > 1 ? parts[1] : '',
    };
  }

  /// День со временем. Полночь не печатаем: у посуточной аренды час заезда
  /// важен, а «00:00» — это просто отсутствие времени, и в карточке оно
  /// выглядит как ошибка.
  String _joinDateStamp(Map<String, String> stamp) {
    final time = stamp['time'] ?? '';

    return (time.isEmpty || time == '00:00')
        ? stamp['day']!
        : '${stamp['day']}, $time';
  }

  /// Строка интервала для календарных атрибутов, либо null, если значение
  /// календарём не является — тогда его рисует прежняя ветка.
  ///
  /// Два вида интервала дают две разные записи. Полный календарь (стиль J)
  /// про разные дни: «5 сентября, 14:00 — 12 сентября, 11:00». Компактный
  /// (стиль K) про часы внутри одного дня: «3 сентября, 14:00 — 14:30» —
  /// повторять число во второй раз незачем.
  String? _formatDateRange(dynamic value, dynamic valueTo) {
    final from = _splitDateStamp(value);
    if (from == null) return null;

    final to = _splitDateStamp(valueTo);
    if (to == null) return _joinDateStamp(from);

    if (from['day'] == to['day']) {
      final timeFrom = from['time'] ?? '';
      final timeTo = to['time'] ?? '';

      if (timeFrom == timeTo) return _joinDateStamp(from);
      if (timeFrom.isEmpty || timeFrom == '00:00') return _joinDateStamp(to);
      if (timeTo.isEmpty || timeTo == '00:00') return _joinDateStamp(from);

      return '${from['day']}, $timeFrom — $timeTo';
    }

    return '${_joinDateStamp(from)} — ${_joinDateStamp(to)}';
  }

  Widget _buildAboutApartmentCard() {
    // Безопасно получаем характеристики
    final Map<String, dynamic> chars = _listing.characteristics ?? {};
    
    // DEBUG: Выводим характеристики в консоль для отладки
    // log.d('[DEBUG] Характеристики в карточке:');
    // chars.forEach((k, v) => log.d('  $k: $v'));

    // Формируем список виджетов для отображения характеристик
    final List<Widget> charWidgets = [];
    
    // Проверяем что chars не пусто
    if (chars.isNotEmpty) {
      chars.forEach((key, charData) {
        if (charData is Map) {
          final title = charData['title'] as String? ?? 'Характеристика';
          final value = charData['value'];
          final maxValue = charData['max_value'];
          final valueTo = charData['value_to'];

          String displayValue = '-';
          // Календарь (стили J и K). С сервера приходят строки вида
          // «2026-09-05 14:00»: в value начало, в value_to конец. Показываем
          // их по-человечески, а не машинным форматом.
          final calendarText = _formatDateRange(value, valueTo);
          if (calendarText != null) {
            displayValue = calendarText;
          } else if (value is Map && value.containsKey('value')) {
            // Случай: {"value": ..., "max_value": ...}
            displayValue = value['value'].toString();
            if (value.containsKey('max_value')) {
              displayValue += ' — ' + value['max_value'].toString();
            }
          } else if (maxValue != null) {
            // Диапазон: value и max_value на разных уровнях
            displayValue = value.toString() + ' — ' + maxValue.toString();
          } else if (value is bool) {
            displayValue = value ? 'Да' : 'Нет';
          } else if (value is num) {
            displayValue = value.toString();
          } else if (value is String) {
            displayValue = value;
          } else if (value is List) {
            // Если value это список
            displayValue = value.join(', ');
          }
          charWidgets.add(_InfoRow(title: '$title: ', value: displayValue));
        }
      });
    }

    // Количество строк, показываемых в свёрнутом состоянии
    const int _collapsedCount = 8;
    final bool hasMore = charWidgets.length > _collapsedCount;
    final visibleWidgets = _showAllCharacteristics
        ? charWidgets
        : charWidgets.take(_collapsedCount).toList();

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 6.0),
            child: Text(
              "Об объявлении",
              style: TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 8),
          if (charWidgets.isEmpty)
            const Text(
              "Нет данных о характеристиках",
              style: TextStyle(
                color: Colors.white70,
                fontSize: 14,
                fontStyle: FontStyle.italic,
              ),
            )
          else ...[
            ...visibleWidgets,
            if (hasMore) ...[
              const SizedBox(height: 6),
              GestureDetector(
                onTap: () {
                  setState(() {
                    _showAllCharacteristics = !_showAllCharacteristics;
                  });
                },
                child: Row(
                  children: [
                    Text(
                      _showAllCharacteristics
                          ? "Свернуть характеристики"
                          : "Все характеристики",
                      style: const TextStyle(color: Colors.blue, fontSize: 14),
                    ),
                    Icon(
                      _showAllCharacteristics
                          ? Icons.keyboard_arrow_up_sharp
                          : Icons.keyboard_arrow_down_sharp,
                      color: Colors.blue,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 2),
            ],
          ],
        ],
      ),
    );
  }

  /// Блок «Дополнительно»: характеристики из фида CRM (05.10.2026).
  ///
  /// Продавец, который подключил фид, заполнил у себя до двадцати полей, а
  /// настоящими характеристиками у нас стало несколько: для остального
  /// соответствия пока нет. Раньше это терялось на входе, и человек видел
  /// полупустую карточку вместо заполненной.
  ///
  /// Отдельным блоком, а не вперемешку с обычными характеристиками, потому что
  /// по этим полям не работают фильтры. Смешать их значит обещать человеку то,
  /// чего карточка не умеет.
  ///
  /// Значения приходят готовыми к показу, поэтому здесь нет ни перевода, ни
  /// разбора: сервер уже превратил `0` в «Нет», а `yard` во «Во двор».
  Widget _buildFeedAttributesCard() {
    final rows = _listing.feedAttributes;

    // Свёрнутое состояние: столько же строк, сколько у блока выше, чтобы два
    // блока подряд не выглядели по-разному.
    const int collapsedCount = 8;
    final bool hasMore = rows.length > collapsedCount;
    final visible = _showAllFeedAttributes
        ? rows
        : rows.take(collapsedCount).toList();

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 6.0),
            child: Text(
              "Дополнительно",
              style: TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 8),
          ...visible.map(
            (row) => _InfoRow(title: '${row.title}: ', value: row.value),
          ),
          if (hasMore) ...[
            const SizedBox(height: 6),
            GestureDetector(
              onTap: () {
                setState(() {
                  _showAllFeedAttributes = !_showAllFeedAttributes;
                });
              },
              child: Row(
                children: [
                  Text(
                    _showAllFeedAttributes ? "Свернуть" : "Показать всё",
                    style: const TextStyle(color: Colors.blue, fontSize: 14),
                  ),
                  Icon(
                    _showAllFeedAttributes
                        ? Icons.keyboard_arrow_up_sharp
                        : Icons.keyboard_arrow_down_sharp,
                    color: Colors.blue,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 2),
          ],
        ],
      ),
    );
  }

  Widget _buildDescriptionCard() {
    final String? descriptionText = _listing.description;

    // Проверяем, нужно ли показывать кнопку раскрытия
    // Показываем кнопку только если текст достаточно длинный (больше 200 символов)
    final bool hasLongDescription =
        descriptionText != null &&
        descriptionText.isNotEmpty &&
        descriptionText.length > 200;

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 6.0),
            child: Text(
              "Описание",
              style: TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 8),
          if (descriptionText == null || descriptionText.isEmpty)
            const Text(
              "Описание отсутствует",
              style: TextStyle(
                color: Colors.white70,
                fontSize: 14,
                fontStyle: FontStyle.italic,
              ),
            )
          else ...[
            // Используем AnimatedCrossFade для плавного раскрытия/сворачивания
            AnimatedCrossFade(
              firstChild: Text(
                descriptionText,
                style: const TextStyle(color: Colors.white, fontSize: 14),
                maxLines: 6,
                overflow: TextOverflow.ellipsis,
              ),
              secondChild: Text(
                descriptionText,
                style: const TextStyle(color: Colors.white, fontSize: 14),
              ),
              crossFadeState: _showFullDescription
                  ? CrossFadeState.showSecond
                  : CrossFadeState.showFirst,
              duration: const Duration(milliseconds: 200),
            ),
            if (hasLongDescription) ...[
              const SizedBox(height: 6),
              GestureDetector(
                onTap: () {
                  setState(() {
                    _showFullDescription = !_showFullDescription;
                  });
                },
                child: Row(
                  children: [
                    Text(
                      _showFullDescription
                          ? "Свернуть описание"
                          : "Все описание",
                      style: const TextStyle(color: Colors.blue, fontSize: 14),
                    ),
                    Icon(
                      _showFullDescription
                          ? Icons.keyboard_arrow_up_sharp
                          : Icons.keyboard_arrow_down_sharp,
                      color: Colors.blue,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 2),
            ],
          ],
        ],
      ),
    );
  }

  /// 💰 Карточка с предложениями цены от других пользователей
  Widget _buildPriceOffersCard() {
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 6.0),
            child: Text(
              "Предложения цены",
              style: TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (_priceOffers.isEmpty)
            const Text(
              "Нет предложений цены",
              style: TextStyle(
                color: Colors.white70,
                fontSize: 14,
                fontStyle: FontStyle.italic,
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _priceOffers.length,
              separatorBuilder: (context, index) =>
                  const Divider(color: Colors.white24, height: 16),
              itemBuilder: (context, index) {
                final offer = _priceOffers[index];
                final user = offer['user'] as Map<String, dynamic>? ?? {};
                final userName =
                    user['name'] as String? ?? 'Неизвестный пользователь';
                final userAvatar = user['avatar'] as String?;
                final price = offer['price'] as String? ?? '-';
                final message = offer['message'] as String? ?? '';
                final createdAt = offer['created_at'] as String? ?? '';

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        // Аватар пользователя
                        if (userAvatar != null && userAvatar.isNotEmpty)
                          CircleAvatar(
                            radius: 20,
                            backgroundImage: userAvatar.startsWith('http')
                                ? NetworkImage(userAvatar)
                                : AssetImage(userAvatar) as ImageProvider,
                          )
                        else
                          const CircleAvatar(
                            radius: 20,
                            backgroundColor: Colors.grey,
                            child: Icon(Icons.person, color: Colors.white),
                          ),
                        const SizedBox(width: 12),
                        // Информация о пользователе и цене
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                userName,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                createdAt,
                                style: const TextStyle(
                                  color: Colors.white54,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        // Цена предложения
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              '₽ $price',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            const Text(
                              'Предложение',
                              style: TextStyle(
                                color: Colors.white54,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    // Сообщение пользователя
                    if (message.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.05),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          message,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 13,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _buildSellerCard() {
    // Показываем ПОЛНОЕ имя продавца целиком (для компаний это «ООО Авангард»,
    // а не только первое слово). Раньше бралось только первое слово, из-за чего
    // название компании обрезалось.
    final rawSellerName = _listing.sellerName?.trim() ?? '';
    final sellerName = rawSellerName.isNotEmpty ? rawSellerName : "Имя не указано";
    
    final sellerAvatar =
        _listing.sellerAvatar ?? "assets/property_details_screen/Andrey.png";
    final sellerRegDate = _listing.sellerRegistrationDate ?? "2024г.";

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(height: 6),
          Text(
            "Продавец",
            style: TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
          ),
          SizedBox(height: 15),
          Row(
            children: [
              _buildSellerAvatar(sellerAvatar),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      sellerName,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: 'На LIDLE ',
                            style: const TextStyle(color: Colors.white70, fontSize: 13),
                          ),
                          TextSpan(
                            text: 'LIDLE',
                            style: const TextStyle(color: activeIconColor, fontSize: 10),
                          ),
                          TextSpan(
                            text: ' с $sellerRegDate',
                            style: const TextStyle(color: Colors.white70, fontSize: 13),
                          ),
                        ],
                      ),
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                    ),
                    Row(
                      children: [
                        Text(
                          "Оценка:   ⭐ ",
                          style: TextStyle(color: Colors.white70, fontSize: 13),
                        ),
                        Text(
                          "5",
                          style: TextStyle(color: Colors.white, fontSize: 13),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 27),
          _AllListingsButton(
            similarListings: _similarListings,
            sellerName: sellerName,
            sellerAvatar: sellerAvatar,
            userId: _listing.userId,
            sellerRegistrationDate: sellerRegDate,
            advertId: _listing.id,
          ),
          const SizedBox(height: 18),
        ],
      ),
    );
  }

  /// 🔗 Поделиться объявлением (та же логика, что у иконки шаринга сверху).
  /// Добавить объявление в избранное или убрать оттуда (28.10.2026).
  ///
  /// Сердечко закрашивается СРАЗУ, ответ сервера догоняет: иначе нажатие
  /// выглядит как «не сработало». Если запрос не прошёл, возвращаем вид
  /// обратно, чтобы человек не думал, будто сохранил.
  /// Отзывы на это объявление (правка 26.11.2026).
  ///
  /// Тот же экран, что открывается из блока отзывов внизу карточки: два
  /// разных списка одних и тех же отзывов сбивали бы с толку.
  void _openReviews() {
    final advertId = int.tryParse(_listing.id);

    if (advertId == null) return;

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AdvertReviewsScreen(
          advertId: advertId,
          advertTitle: _listing.title,
          ownerId: _listing.userId,
        ),
      ),
    );
  }

  void _toggleFavorite() {
    final id = _listing.id.isNotEmpty ? _listing.id : widget.listing.id;
    final listingId = int.tryParse(id);

    if (listingId == null) {
      return;
    }

    final token = TokenService.currentToken;

    if (token == null || token.isEmpty) {
      SnackBarHelper.showAuthRequired(
        context,
        'Войдите в свой профиль, чтобы добавлять объявления в избранное',
      );

      return;
    }

    final wasFavorited = _isFavorited;

    /*
     * СТАВИМ ТО, ЧЕГО ХОЧЕТ ЧЕЛОВЕК, А НЕ ПЕРЕКЛЮЧАЕМ (23.12.2026).
     *
     * Было: спрашивали список в телефоне переключить признак и верили его
     * ответу. А сердце на этом экране закрашивается ещё и по признаку с
     * сервера, и эти двое расходятся: объявление в избранном на сервере, а
     * в телефоне про него не знают, потому что сохранено оно было с другого
     * устройства или список чистился.
     *
     * Тогда нажатие «снять» видело пустой список, ДОБАВЛЯЛО объявление и
     * отвечало «теперь в избранном». Сердце оставалось красным, и число
     * рядом не менялось: выглядело как мёртвая кнопка. Поймала Анна.
     *
     * Теперь решает экран: было закрашено, значит снимаем, и ставим это
     * значение в список прямо.
     */
    final stanet = !wasFavorited;

    FavoritesService.setFavorite(id, stanet);

    setState(() {
      _isFavorited = stanet;

      // Число рядом с сердцем в ряду значков двигаем сразу (правка
      // 26.11.2026). Сервер посчитает своё при следующем открытии, а
      // человек должен увидеть ответ на своё нажатие немедленно.
      _favoritesDelta += stanet ? 1 : -1;
    });

    if (_isFavorited) {
      context.read<WishlistBloc>().add(AddToWishlistEvent(listingId: listingId));
    } else {
      context.read<WishlistBloc>().add(
            RemoveFromWishlistEvent(
              listingId: listingId,
              wishlistId: _listing.wishlistId ?? widget.listing.wishlistId,
            ),
          );
    }

  }

  Future<void> _shareAdvert() async {
    // 📤 Регистрируем «поделились» для статистики (дедуп по дню на бэке).
    // Некритично: ошибки глушим внутри shareAdvert, ответ не ждём.
    final advertIdForShare = int.tryParse(_listing.id);

    if (advertIdForShare != null) {
      ApiService.shareAdvert(
        advertIdForShare,
        token: TokenService.currentToken,
      );
    }

    /*
     * МОНЕТА ЗА РЕПОСТ (задача 132, 24.12.2026).
     *
     * Сервер отдаёт метку для ссылки и говорит, начислена ли монета.
     * Ответа ждём: метка нужна в самом тексте сообщения, по ней считаются
     * переходы, а переход это вторая монета.
     *
     * Запрос не прошёл, значит делимся обычной ссылкой. Человек уже нажал
     * «Поделиться», и отменять его действие из-за монеты неправильно.
     */
    final itog = advertIdForShare == null
        ? null
        : await CoinsApi.podelilsya('advert', advertIdForShare);

    final ssylka = _sMetkoy(
      _generateAdvertisementUrl(widget.listing),
      itog?.kod,
    );

    final textToShare =
        '${widget.listing.title}\n'
        'Цена: ${_formatPriceWithRuble(widget.listing.price)}\n'
        'Адрес: ${widget.listing.location}\n\n'
        'Присоединяйся к LIDLE!\n'
        '$ssylka';

    if (!mounted) return;

    /*
     * СВОЁ ОКНО ВМЕСТО СИСТЕМНОГО (задача 133, 29.12.2026).
     *
     * Сверху те, кому можно отправить прямо в Лидле: переписки и знакомые
     * из телефонной книги. Под чертой внешние приложения, как было.
     */
    await OknoPodelitsya.pokazat(
      context,
      tekst: textToShare,
      // Внутрь Лидле только название: карточку собеседник и так увидит
      // целиком, с фотографией и ценой.
      tekstVnutr: widget.listing.title,
      ssylka: ssylka,
      vidKartochki: 'advert',
      kartochkaId: advertIdForShare ?? 0,
    );

    if (!mounted) return;

    // Монету показываем ПОСЛЕ окна отправки: иначе она окажется за чужим
    // окном, и человек её не увидит.
    if (itog != null && itog.nachisleno > 0) {
      pokazatMonetuVKoshelek(context, skolko: itog.nachisleno);
    } else {
      // Монеты не было: объясняем, если человеку есть что знать.
      skazatProMonetu(context, itog);
    }
  }

  /// Добавить метку к ссылке. Пусто означает, что сервер не ответил, и
  /// тогда ссылка остаётся обычной.
  String _sMetkoy(String ssylka, String? metka) {
    if (metka == null || metka.isEmpty) return ssylka;

    final razdelitel = ssylka.contains('?') ? '&' : '?';

    return '$ssylka${razdelitel}l=$metka';
  }

  /// 🔗 Блок «Поделиться объявлением».
  /// Повторяет блок «Поделиться компанией» с экрана продавца: заголовок с
  /// шевроном, всегда видимый ряд иконок, кнопка и текст-подсказка,
  /// который появляется только в раскрытом виде.
  Widget _buildShareCard() {
    return Container(
      width: double.infinity,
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
              padding: const EdgeInsets.fromLTRB(18, 16, 14, 16),
              child: Row(
                children: [
                  const Text(
                    'Поделиться объявлением',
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
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
            child: ShareIconsRow(
              url: _generateAdvertisementUrl(widget.listing),
              text: widget.listing.title,
              // Нажатие на значок соцсети тоже репост (задача 94,
              // 25.11.2026): раньше считалась только большая кнопка.
              onShared: () {
                final id = int.tryParse(_listing.id);

                if (id != null) {
                  ApiService.shareAdvert(id, token: TokenService.currentToken);
                }
              },
            ),
          ),
          // Кнопка — открывает экран с QR-кодом объявления.
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
            child: SizedBox(
              width: double.infinity,
              height: 47,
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
                      builder: (context) => AdvertQrScreen(
                        advertId: int.tryParse(_listing.id) ?? 0,
                        advertTitle: _listing.title.isNotEmpty
                            ? _listing.title
                            : 'Объявление',
                        advertPrice: _listing.price,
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
                  'Поделиться ссылкой',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
          // Текст-подсказка — только когда блок раскрыт, под кнопкой.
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

  Widget _buildComplaintButton() {
    return GestureDetector(
      onTap: () {
        // Проверяем авторизацию перед открытием диалога жалобы
        final token = TokenService.currentToken;
        if (token == null || token.isEmpty) {
          SnackBarHelper.showAuthRequired(
            context,
            'Чтобы пожаловаться на объявление, войдите в свой профиль или создайте новый',
            avatarUrl: _listing.sellerAvatar, // 👤 Передаем аватар продавца
          );
          return;
        }
        
        showDialog(
          context: context,
          builder: (BuildContext context) {
            return ReportAdvertDialog(
              advertId: int.parse(_listing.id),
              advertTitle: _listing.title,
            );
          },
        );
      },
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          border: Border.all(color: Colors.red),
          borderRadius: BorderRadius.circular(10),
        ),
        child: const Center(
          child: Text(
            "Пожаловаться на объявление",
            style: TextStyle(color: Colors.red, fontSize: 16),
          ),
        ),
      ),
    );
  }

  Widget _buildBottomActionButtons() {
    return Container(
      padding: const EdgeInsets.only(left: 25, right: 25, bottom: 50),
      color: Colors.transparent,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          /*
           * МОНЕТА ЛИДЛЕ (задача 132, 24.12.2026).
           *
           * Стоит ровно над кнопкой «Поделиться» и крутится сама. Нажатий
           * не ловит: это пока украшение, которое притягивает взгляд к
           * кнопке. Смысл появится, когда к делению ссылками привяжут
           * начисление.
           *
           * Ширина отступа справа подобрана так, чтобы монета села по
           * середине квадратной кнопки: сама кнопка 43 точки.
           */
          const Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: EdgeInsets.only(right: 2, bottom: 4),
              child: MonetaLidle(razmer: 38),
            ),
          ),
          Row(
            children: [
          Expanded(
            child: GestureDetector(
              onTap: _loadAndShowPhoneDialog,
              child: Container(
                height: 43,
                decoration: BoxDecoration(
                  color: Color(0xFF19D849),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Center(
                  child: Text(
                    "Позвонить",
                    style: TextStyle(color: Colors.white, fontSize: 16),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: GestureDetector(
              onTap: _openChatWithSeller,
              child: Container(
                height: 43,
                decoration: BoxDecoration(
                  color: Colors.blue,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Center(
                  child: Text(
                    "Написать",
                    style: TextStyle(color: Colors.white, fontSize: 16),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          // Поделиться объявлением (16.10.2026). Та же работа, что у значка
          // в шапке: собирает ссылку, считает «поделились» и открывает
          // обычное окно телефона, где человек сам выбирает, куда отправить.
          //
          // Внизу она нужна потому, что значок в шапке уезжает вверх при
          // прокрутке, а этот ряд закреплён и виден всегда.
          ShareActionButton(onTap: _shareAdvert),
            ],
          ),
        ],
      ),
    );
  }

  /// 📞 Загрузить номера телефонов владельца объявления и показать диалог
  Future<void> _loadAndShowPhoneDialog() async {
    // Вход для просмотра телефона НЕ требуется.
    //
    // Раньше здесь стояла проверка авторизации, и гостю вместо номера
    // показывалось предложение завести профиль. Это отсекало самых
    // мотивированных посетителей: человек нашёл объявление и готов
    // позвонить прямо сейчас, а мы вместо номера просим регистрацию.
    // Контакты продавца и так открыты на сайте, эндпоинт /v1/users/{id}
    // на сервере доступен без токена.
    //
    // Токен всё же читаем: он нужен ниже для отзыва о продавце. У гостя он
    // равен null, и это нормально — статистика звонков пишется и без него.
    final token = TokenService.currentToken;

    // Проверяем, есть ли userId (sellerId)
    final userId = _listing.userId;
    if (userId == null || userId.isEmpty) {
      // Если нет userId, показываем заглушку с сообщением об ошибке
      if (!mounted) return;
      SnackBarHelper.showWarning(context, 'Информация о продавце недоступна');
      return;
    }

    // Показываем индикатор загрузки
    if (!mounted) return;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) => Dialog(
        backgroundColor: primaryBackground,
        insetPadding: const EdgeInsets.symmetric(horizontal: 40),
        child: Container(
          decoration: BoxDecoration(
            color: primaryBackground,
            borderRadius: BorderRadius.circular(5),
          ),
          padding: const EdgeInsets.all(25.0),
          child: const Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(height: 20),
              CircularProgressIndicator(color: Color(0xFF19D849)),
              SizedBox(height: 20),
              Text(
                'Загрузка номеров...',
                style: TextStyle(color: Colors.white, fontSize: 16),
              ),
              SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );

    try {
      // Получаем телефоны из API
      log.d('📞 Loading phones for seller ID: $userId');
      
      // Безопасный парсинг userId
      final userIdInt = int.tryParse(userId);
      if (userIdInt == null) {
        if (!mounted) return;
        SnackBarHelper.showError(context, 'Некорректный ID продавца');
        Navigator.of(context).pop();
        return;
      }
      
      final phoneNumbers = await ApiService.getUserPhones(
        userId: userIdInt,
      );

      // Закрываем диалог загрузки
      if (mounted) {
        Navigator.of(context).pop();
      }

      // Если телефонов нет
      if (phoneNumbers.isEmpty) {
        if (!mounted) return;
        SnackBarHelper.showInfo(context, 'Номера телефонов не найдены');
        return;
      }

      // Показываем диалог с телефонами.
      // Звонок регистрируем не здесь, а в момент нажатия на конкретный номер
      // внутри PhoneDialog (передаём id объявления и токен).
      if (!mounted) return;
      var callInitiated = false;
      await showDialog(
        context: context,
        builder: (BuildContext context) {
          return PhoneDialog(
            phoneNumbers: phoneNumbers,
            advertId: int.tryParse(_listing.id),
            authToken: token,
            onCallInitiated: () => callInitiated = true,
          );
        },
      );

      // После закрытия диалога телефонов, если пользователь реально позвонил —
      // предлагаем оставить отзыв (как на сайте).
      // Гостю отзыв не предлагаем: сервер примет его только от вошедшего
      // пользователя, и диалог закончился бы ошибкой.
      if (callInitiated && mounted && token != null && token.isNotEmpty) {
        // На СВОЁ объявление отзыв оставить нельзя — бэк отклонит с 422,
        // поэтому не открываем диалог вовсе, а сразу говорим почему
        // (так же ведёт себя сайт).
        final me = UserService.getLocal('userId')?.toString().trim();
        final owner = _listing.userId?.trim();
        final isOwnAdvert = me != null &&
            me.isNotEmpty &&
            owner != null &&
            owner.isNotEmpty &&
            me == owner;

        if (isOwnAdvert) {
          SnackBarHelper.showWarning(
            context,
            'Нельзя оставить отзыв на своё объявление',
          );
          return;
        }

        final advertIdForReview = int.tryParse(_listing.id);
        if (advertIdForReview != null) {
          final sellerName = _listing.sellerName?.trim() ?? '';
          await showReviewDialog(
            context: context,
            advertId: advertIdForReview,
            title: sellerName.isNotEmpty ? sellerName : 'продавца',
            token: token,
          );
        }
      }
    } catch (e) {
      log.d('❌ Error loading phone numbers: $e');

      // Закрываем диалог загрузки
      if (mounted) {
        Navigator.of(context).pop();
      }

      // Показываем ошибку
      if (!mounted) return;
      SnackBarHelper.showError(context, 'Ошибка загрузки номеров: $e');
    }
  }

  /// 💬 Открыть чат с продавцом объявления
  Future<void> _openChatWithSeller() async {
    // Проверяем авторизацию перед открытием чата
    final token = TokenService.currentToken;
    if (token == null || token.isEmpty) {
      if (!mounted) return;
      SnackBarHelper.showAuthRequired(
        context,
        'Чтобы связаться с этим продавцом, войдите в свой профиль или создайте новый',
        avatarUrl: _listing.sellerAvatar, // 👤 Передаем аватар продавца
      );
      return;
    }
    
    // Проверяем, есть ли информация о продавце
    final sellerName = _listing.sellerName;
    final userId = _listing.userId;
    if (sellerName == null || sellerName.isEmpty || userId == null || userId.isEmpty) {
      if (!mounted) return;
      SnackBarHelper.showWarning(context, 'Информация о продавце недоступна');
      return;
    }

    if (!mounted) return;
    
    // Создаем объект Message с информацией о продавце
    final message = Message(
      senderName: sellerName,
      senderAvatar: _listing.sellerAvatar,
      lastMessageTime: 'сейчас',
      unreadCount: 0,
      isInternal: true,
      isCompany: false,
      userId: userId,
      advertTitle: _listing.title,
      // Используем первую картинку из списка изображений, если она доступна
      advertImage: _listing.images.isNotEmpty ? _listing.images.first : _listing.imagePath,
      advertPrice: _listing.price,
      advertisementId: _listing.id,
    );

    // Переходим на экран чата с флагом что открыт с экрана объявления
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => ChatPage(
          message: message,
          openedFromAdvertScreen: true,
          initialListing: _listing, // ✅ Передаем объявление для отправки как сообщение
          // Откуда написано (09.10.2026, задача 15).
          sourceType: 'advert',
          sourceId: int.tryParse('${_listing.id}'),
        ),
      ),
    );
  }

  /// 💀 Skeleton loaders для компонентов экрана во время загрузки
  Widget _buildMainInfoCardSkeleton() {
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Дата и номер
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Shimmer.fromColors(
                baseColor: const Color(0xFF374B5C),
                highlightColor: const Color(0xFF4A5C6A),
                child: Container(
                  height: 13,
                  width: 80,
                  decoration: BoxDecoration(
                    color: const Color(0xFF374B5C),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
              Shimmer.fromColors(
                baseColor: const Color(0xFF374B5C),
                highlightColor: const Color(0xFF4A5C6A),
                child: Container(
                  height: 13,
                  width: 60,
                  decoration: BoxDecoration(
                    color: const Color(0xFF374B5C),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // Заголовок
          Shimmer.fromColors(
            baseColor: const Color(0xFF374B5C),
            highlightColor: const Color(0xFF4A5C6A),
            child: Container(
              height: 18,
              decoration: BoxDecoration(
                color: const Color(0xFF374B5C),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
          const SizedBox(height: 8),
          // Цена
          Shimmer.fromColors(
            baseColor: const Color(0xFF374B5C),
            highlightColor: const Color(0xFF4A5C6A),
            child: Container(
              height: 22,
              width: 150,
              decoration: BoxDecoration(
                color: const Color(0xFF374B5C),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
          const SizedBox(height: 8),
          // Цена за м²
          Shimmer.fromColors(
            baseColor: const Color(0xFF374B5C),
            highlightColor: const Color(0xFF4A5C6A),
            child: Container(
              height: 13,
              width: 120,
              decoration: BoxDecoration(
                color: const Color(0xFF374B5C),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
          const SizedBox(height: 8),
          // Без скидки
          Shimmer.fromColors(
            baseColor: const Color(0xFF374B5C),
            highlightColor: const Color(0xFF4A5C6A),
            child: Container(
              height: 12,
              width: 80,
              decoration: BoxDecoration(
                color: const Color(0xFF374B5C),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLocationCardSkeleton() {
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 6.0),
            child: Text(
              "Расположение",
              style: TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Shimmer.fromColors(
            baseColor: const Color(0xFF374B5C),
            highlightColor: const Color(0xFF4A5C6A),
            child: Container(
              height: 14,
              decoration: BoxDecoration(
                color: const Color(0xFF374B5C),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Shimmer.fromColors(
            baseColor: const Color(0xFF374B5C),
            highlightColor: const Color(0xFF4A5C6A),
            child: Container(
              height: 14,
              width: 200,
              decoration: BoxDecoration(
                color: const Color(0xFF374B5C),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
          const SizedBox(height: 3),
        ],
      ),
    );
  }

  Widget _buildAboutApartmentCardSkeleton() {
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 6.0),
            child: Text(
              "О квартире",
              style: TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 8),
          // Несколько строк-скелетонов для характеристик
          ...List.generate(
            5,
            (index) => Padding(
              padding: const EdgeInsets.only(bottom: 8.0),
              child: Shimmer.fromColors(
                baseColor: const Color(0xFF374B5C),
                highlightColor: const Color(0xFF4A5C6A),
                child: Container(
                  height: 14,
                  decoration: BoxDecoration(
                    color: const Color(0xFF374B5C),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDescriptionCardSkeleton() {
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 6.0),
            child: Text(
              "Описание",
              style: TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 8),
          // Несколько строк текста
          ...List.generate(
            4,
            (index) => Padding(
              padding: const EdgeInsets.only(bottom: 6.0),
              child: Shimmer.fromColors(
                baseColor: const Color(0xFF374B5C),
                highlightColor: const Color(0xFF4A5C6A),
                child: Container(
                  height: 14,
                  decoration: BoxDecoration(
                    color: const Color(0xFF374B5C),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSellerCardSkeleton() {
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 6),
          const Text(
            "Продавец",
            style: TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 15),
          Row(
            children: [
              Shimmer.fromColors(
                baseColor: const Color(0xFF374B5C),
                highlightColor: const Color(0xFF4A5C6A),
                child: Container(
                  width: 71,
                  height: 71,
                  decoration: BoxDecoration(
                    color: const Color(0xFF374B5C),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Shimmer.fromColors(
                      baseColor: const Color(0xFF374B5C),
                      highlightColor: const Color(0xFF4A5C6A),
                      child: Container(
                        height: 16,
                        width: 150,
                        decoration: BoxDecoration(
                          color: const Color(0xFF374B5C),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Shimmer.fromColors(
                      baseColor: const Color(0xFF374B5C),
                      highlightColor: const Color(0xFF4A5C6A),
                      child: Container(
                        height: 13,
                        width: 120,
                        decoration: BoxDecoration(
                          color: const Color(0xFF374B5C),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Shimmer.fromColors(
                      baseColor: const Color(0xFF374B5C),
                      highlightColor: const Color(0xFF4A5C6A),
                      child: Container(
                        height: 13,
                        width: 100,
                        decoration: BoxDecoration(
                          color: const Color(0xFF374B5C),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 27),
          Shimmer.fromColors(
            baseColor: const Color(0xFF374B5C),
            highlightColor: const Color(0xFF4A5C6A),
            child: Container(
              height: 47,
              decoration: BoxDecoration(
                color: const Color(0xFF374B5C),
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
          const SizedBox(height: 18),
        ],
      ),
    );
  }

  static Widget _card({required Widget child}) {
    return Container(
      padding: const EdgeInsets.only(left: 9, right: 9, top: 8, bottom: 14),
      decoration: BoxDecoration(
        color: formBackground,
        borderRadius: BorderRadius.circular(5),
      ),
      child: child,
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String title;
  final String value;

  const _InfoRow({required this.title, required this.value});

  @override
  Widget build(BuildContext context) {
    // Allow both title and value to wrap instead of truncating with an ellipsis.
    // - Title: up to 2 lines (prevents single-line truncation for long labels).
    // - Value: expands and wraps as needed.
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Title — разрешаем перенос строк (убираем усечение)
          Flexible(
            fit: FlexFit.loose,
            child: Text(
              title,
              style: const TextStyle(color: Colors.white70, fontSize: 14),
              softWrap: true,
              maxLines: 2,
              overflow: TextOverflow.visible,
            ),
          ),
          const SizedBox(width: 6),
          // Значение — занимает остаток строки и переносится по словам
          Expanded(
            child: Text(
              value,
              style: const TextStyle(color: Colors.white, fontSize: 13),
              softWrap: true,
              overflow: TextOverflow.visible,
            ),
          ),
        ],
      ),
    );
  }
}

class _OfferPriceButton extends StatelessWidget {
  final String advertId;
  final String advertSlug;

  const _OfferPriceButton({required this.advertId, required this.advertSlug});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        showDialog(
          context: context,
          builder: (BuildContext context) {
            return OfferPriceDialog(
              advertId: int.parse(advertId),
              advertSlug: advertSlug,
            );
          },
        );
      },
      child: Container(
        height: 47,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: activeIconColor),
        ),
        child: const Center(
          child: Text(
            "Предложить свою цену",
            style: TextStyle(
              color: activeIconColor,
              fontSize: 14,
              fontWeight: FontWeight.w400,
            ),
          ),
        ),
      ),
    );
  }
}

/// Кнопка «Откликнуться» (09.10.2026, задача 15).
///
/// Своё состояние держит сама: после отправки гаснет, не перезагружая всю
/// карточку. Второй отклик на то же объявление сервер не примет, и показывать
/// живую кнопку после отправки значило бы обещать то, чего не будет.
class _RespondButton extends StatefulWidget {
  final int advertId;
  final String advertTitle;
  final bool alreadySent;

  const _RespondButton({
    required this.advertId,
    required this.advertTitle,
    this.alreadySent = false,
  });

  @override
  State<_RespondButton> createState() => _RespondButtonState();
}

class _RespondButtonState extends State<_RespondButton> {
  late bool _sent = widget.alreadySent;

  Future<void> _open() async {
    final sent = await showDialog<bool>(
      context: context,
      builder: (_) => ResponseDialog(
        advertId: widget.advertId,
        advertTitle: widget.advertTitle,
      ),
    );

    if (sent == true && mounted) {
      setState(() => _sent = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_sent) {
      return Container(
        height: 47,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.white24),
        ),
        child: const Center(
          child: Text(
            'Вы уже откликнулись',
            style: TextStyle(
              color: Colors.white54,
              fontSize: 14,
              fontWeight: FontWeight.w400,
            ),
          ),
        ),
      );
    }

    return GestureDetector(
      onTap: _open,
      child: Container(
        height: 47,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: activeIconColor),
        ),
        child: const Center(
          child: Text(
            'Откликнуться',
            style: TextStyle(
              color: activeIconColor,
              fontSize: 14,
              fontWeight: FontWeight.w400,
            ),
          ),
        ),
      ),
    );
  }
}

class _AllListingsButton extends StatelessWidget {
  final List<Listing> similarListings;
  final String sellerName;
  final String sellerAvatar;
  final String? userId;
  final String? sellerRegistrationDate;
  // Id объявления, с которого открыли магазин (для контакта по ссылке менеджера).
  final String? advertId;

  const _AllListingsButton({
    required this.similarListings,
    required this.sellerName,
    required this.sellerAvatar,
    this.userId,
    this.sellerRegistrationDate,
    this.advertId,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        // Пустой URL аватарки больше НЕ блокирует переход на страницу
        // продавца. Раньше здесь стоял ранний `return`, из-за чего продавцов
        // без аватарки нельзя было открыть («не могу зайти на продавца»).
        // Экран продавца сам показывает заглушку, если аватарки нет.
        ImageProvider avatarProvider;
        if (sellerAvatar.startsWith('http')) {
          avatarProvider = NetworkImage(sellerAvatar);
        } else if (sellerAvatar.isNotEmpty) {
          avatarProvider = AssetImage(sellerAvatar);
        } else {
          avatarProvider =
              const AssetImage('assets/profile_dashboard/default-photo.svg');
        }

        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => SellerProfileScreen(
              sellerName: sellerName,
              sellerAvatar: avatarProvider,
              // Передаём оригинальный строковый URL аватарки
              sellerAvatarUrl: sellerAvatar,
              userId: userId,
              sellerRegistrationDate: sellerRegistrationDate,
              advertId: advertId,
            ),
          ),
        );
      },
      child: Container(
        height: 47,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: activeIconColor),
        ),
        child: const Center(
          child: Text(
            "Все объявления продавца",
            style: TextStyle(
              color: activeIconColor,
              fontSize: 14,
              fontWeight: FontWeight.w400,
            ),
          ),
        ),
      ),
    );
  }
}

class _SimilarOfferCard extends StatefulWidget {
  final Listing listing;

  const _SimilarOfferCard({required this.listing});

  @override
  State<_SimilarOfferCard> createState() => _SimilarOfferCardState();
}

class _SimilarOfferCardState extends State<_SimilarOfferCard> {
  bool _isFavorited = false;

  @override
  void initState() {
    super.initState();

    _isFavorited = FavoritesService.isFavorite(widget.listing.id);
  }

  void _toggleFavorite() {
    setState(() {
      _isFavorited = FavoritesService.toggleFavorite(widget.listing.id);
    });
    
    // Синхронизируем с сервером через WishlistBloc
    final listingId = int.tryParse(widget.listing.id);
    if (listingId != null && mounted) {
      if (_isFavorited) {
        context.read<WishlistBloc>().add(
          AddToWishlistEvent(listingId: listingId),
        );
      } else {
        context.read<WishlistBloc>().add(
          RemoveFromWishlistEvent(
            listingId: listingId,
            wishlistId: widget.listing.wishlistId,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 180,
      decoration: const BoxDecoration(color: primaryBackground),
      child: Column(
        children: [
          ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(5)),
            child: widget.listing.imagePath.startsWith('http')
                ? Image.network(
                    widget.listing.imagePath,
                    height: 159,
                    fit: BoxFit.cover,
                    errorBuilder: (context, error, stackTrace) {
                      return Container(
                        color: const Color(0xFF374B5C),
                        child: Icon(Icons.image, color: textMuted, size: 40),
                      );
                    },
                  )
                : Image.asset(
                    widget.listing.imagePath,
                    height: 159,
                    fit: BoxFit.cover,
                    errorBuilder: (context, error, stackTrace) {
                      return Container(
                        color: const Color(0xFF374B5C),
                        child: Icon(Icons.image, color: textMuted, size: 40),
                      );
                    },
                  ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 14.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      widget.listing.title,
                      style: const TextStyle(color: Colors.white, fontSize: 14),
                    ),
                    const Spacer(),
                    // Сердечко общим виджетом (28.10.2026): тот же вид и та
                    // же заливка, что в шапке этой же карточки.
                    FavoriteHeart(
                      key: const ValueKey('similar-advert-favorite-heart'),
                      isFavorited: _isFavorited,
                      onTap: _toggleFavorite,
                      outlineColor: Colors.white70,
                      size: 20,
                      padding: EdgeInsets.zero,
                    ),
                    const SizedBox(width: 5),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  _formatPriceWithRuble(widget.listing.price),
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  widget.listing.location,
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
                const SizedBox(height: 2),
                Text(
                  widget.listing.date,
                  style: const TextStyle(color: Colors.white70, fontSize: 11),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}