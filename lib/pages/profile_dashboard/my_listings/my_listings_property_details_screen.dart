import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shimmer/shimmer.dart';
import 'package:lidle/widgets/components/favorite_heart.dart';
import 'package:lidle/constants.dart';
import 'package:lidle/models/bookings/booking_settings.dart';
import 'package:lidle/pages/bookings/booking_settings_screen.dart';
import 'package:lidle/services/bookings_service.dart';
import 'package:lidle/hive_service.dart';
import 'package:lidle/models/home_models.dart';
import 'package:lidle/widgets/common/video_review_slide.dart';
import 'package:lidle/widgets/components/header.dart';
import 'package:lidle/blocs/listings/listings_bloc.dart';
import 'package:lidle/blocs/listings/listings_event.dart';
import 'package:lidle/blocs/listings/listings_state.dart';
import 'package:lidle/blocs/wishlist/wishlist_bloc.dart';
import 'package:lidle/services/favorites_service.dart';
import 'package:lidle/pages/full_category_screen/seller_profile_screen.dart';
import 'package:lidle/core/logger.dart';
import 'package:lidle/core/config/app_config.dart';
import 'package:lidle/widgets/share/okno_podelitsya.dart';

// ============================================================
// "Полный экран деталей недвижимости для моих объявлений"
// ============================================================

/// Форматирует цену: "1000000,00" → "1 000 000 ₽"
String formatPriceWithRuble(String price) {
  // Удаляем символ рубля, если он уже есть
  String cleanPrice = price.replaceAll('₽', '').trim();
  
  // Заменяем запятую на точку для парсинга
  cleanPrice = cleanPrice.replaceAll(',', '.');
  
  // Парсим число
  final number = double.tryParse(cleanPrice) ?? 0.0;
  
  // Форматируем с пробелами между разрядами
  final formatter = number.toStringAsFixed(0);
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
  
  // Переворачиваем строку обратно
  final formatted = buffer.toString().split('').reversed.join('');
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
double _getAreaFromCharacteristics(Map<String, dynamic> characteristics) {
  for (final entry in characteristics.entries) {
    final charData = entry.value;
    if (charData is Map) {
      final title = (charData['title'] as String? ?? '').toLowerCase();
      
      // Ищем характеристику площади
      if (title.contains('площадь') || title.contains('area')) {
        final value = charData['value'];
        
        if (value is num) {
          return value.toDouble();
        } else if (value is String) {
          // Парсим строку с числом (удаляем м², м и прочие единицы)
          final numericString = value.replaceAll(RegExp(r'[^\d.,]'), '').trim();
          final cleanedString = numericString.replaceAll(',', '.');
          return double.tryParse(cleanedString) ?? 0.0;
        } else if (value is Map && value.containsKey('value')) {
          // Случай: {"value": ..., "max_value": ...}
          final innerValue = value['value'];
          if (innerValue is num) return innerValue.toDouble();
          if (innerValue is String) {
            final numericString = innerValue.replaceAll(RegExp(r'[^\d.,]'), '').trim();
            final cleanedString = numericString.replaceAll(',', '.');
            return double.tryParse(cleanedString) ?? 0.0;
          }
        }
      }
    }
  }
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

class MyListingsPropertyDetailsScreen extends StatefulWidget {
  final Listing listing;

  const MyListingsPropertyDetailsScreen({super.key, required this.listing});

  @override
  State<MyListingsPropertyDetailsScreen> createState() =>
      _MyListingsPropertyDetailsScreenState();
}

class _MyListingsPropertyDetailsScreenState
    extends State<MyListingsPropertyDetailsScreen> {
  final PageController _pageController = PageController();
  int _currentPage = 0;
  bool _showFullDescription = false;
  bool _showAllCharacteristics = false;

  /// Раскрыт ли блок «Дополнительно» с полями из фида (05.10.2026).
  bool _showAllFeedAttributes = false;
  bool _isAdvertLoaded = false;
  bool _imagesPrecached = false;

  late Listing _listing;

  /// Номер объявления числом.
  ///
  /// В модели он строкой, а серверу для карточки нужен номер. Пусто, если
  /// разобрать не вышло: тогда уйдёт обычное сообщение со ссылкой.
  int? _idObyavleniya() => int.tryParse(_listing.id);

  /// Настройка записи у этого объявления.
  ///
  /// `null`, пока не спросили сервер. Именно `null`, а не `false`: пока ответа
  /// нет, мы не знаем, есть бронь или нет, и рисовать кнопку «на всякий
  /// случай» нельзя — она мигнёт и пропадёт.
  bool? _hasBookingSettings;

  @override
  void initState() {
    super.initState();
    _listing = widget.listing;
    _loadBookingState();
    // log.d();

    // DEBUG логирование
    // log.d('[DEBUG] initState - проверка полноты данных:');
    // log.d();
    // log.d();
    // log.d();

    // Проверяем, есть ли полные данные (описание, характеристики, информация о продавце)
    final hasCompleteData =
        (_listing.description != null && _listing.description!.isNotEmpty) &&
        (_listing.characteristics.isNotEmpty) &&
        (_listing.sellerName != null && _listing.sellerName!.isNotEmpty);

    // log.d('[DEBUG] hasCompleteData: $hasCompleteData');
    if (!hasCompleteData) {
      // log.d();
      context.read<ListingsBloc>().add(LoadAdvertEvent(advertId: _listing.id));
    } else {
      // log.d();
      _isAdvertLoaded = true;
    }

    _pageController.addListener(() {
      int next = _pageController.page!.round();
      if (_currentPage != next) {
        setState(() {
          _currentPage = next;
        });
      }
    });
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  /// Precache all images to ensure smooth scrolling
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

  /// Спрашиваем сервер, показывать ли настройку записи.
  ///
  /// Раньше кнопка рисовалась безусловно: когда её делали, бронь включалась
  /// именно с неё, и прятать было не от чего. Теперь бронирование задаёт
  /// категория, а владелец включает его при создании объявления, поэтому у
  /// большинства объявлений настраивать нечего и кнопка там лишняя.
  ///
  /// Два условия, оба обязательны: категория разрешает (атрибут в админке) и
  /// владелец включил. Об отказе молчим: не показать кнопку это не ошибка, а
  /// обычный случай, и ругаться на человека незачем.
  Future<void> _loadBookingState() async {
    final advertId = int.tryParse(_listing.id);

    if (advertId == null) {
      return;
    }

    try {
      final BookingSettings settings = await BookingsService.settings(advertId);

      if (!mounted) return;

      setState(() => _hasBookingSettings = settings.hasOwnerSettings);
    } catch (e) {
      if (!mounted) return;

      setState(() => _hasBookingSettings = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<ListingsBloc, ListingsState>(
      listener: (context, state) {
        // log.d('BlocListener in MyListingsPropertyDetailsScreen: $state');
        if (state is AdvertLoaded) {
          // log.d();
          setState(() {
            _isAdvertLoaded = true;
            // Всегда обновляем все данные: описание, характеристики, информацию о продавце
            if (state.listing.images.isNotEmpty) {
              // API вернул изображения, используем их
              _listing = state.listing;
            } else {
              // API вернул пустые изображения, сохраняем исходные, но обновляем остальные данные
              _listing = Listing(
                id: state.listing.id,
                imagePath: state.listing.imagePath,
                images: _listing.images.isNotEmpty
                    ? _listing.images
                    : state.listing.images,
                title: state.listing.title,
                price: state.listing.price,
                location: state.listing.location,
                date: state.listing.date,
                isFavorited: state.listing.isFavorited,
                sellerName: state.listing.sellerName ?? _listing.sellerName,
                sellerAvatar:
                    state.listing.sellerAvatar ?? _listing.sellerAvatar,
                sellerRegistrationDate:
                    state.listing.sellerRegistrationDate ??
                    _listing.sellerRegistrationDate,
                description: state.listing.description ?? _listing.description,
                characteristics: state.listing.characteristics.isNotEmpty
                    ? state.listing.characteristics
                    : _listing.characteristics,
                userId: state.listing.userId ?? _listing.userId,
                // Поля из фида: эта ветка пересобирает объявление ради
                // сохранения прежних снимков, и без строки ниже блок
                // «Дополнительно» исчезал бы (05.10.2026).
                feedAttributes: state.listing.feedAttributes.isNotEmpty
                    ? state.listing.feedAttributes
                    : _listing.feedAttributes,
                // Видеообзор (20.10.2026). Эта ветка пересобирает объявление
                // руками, и всё, что здесь не перечислено, становится
                // пустым: так на экране своего объявления пропадало видео.
                video: state.listing.video ?? _listing.video,
                hasVideo: state.listing.hasVideo || _listing.hasVideo,
              );
            }
            // log.d('✅ _listing updated:');
            // log.d('  - Title: ${_listing.title}');
            // log.d();
            // log.d('  - Seller: ${_listing.sellerName}');
            // log.d();
          });
          // Precache images after loading the advert
          _precacheImages();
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
                    padding: const EdgeInsets.only(bottom: 20.0),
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
                        GestureDetector(
                          // Своё окно вместо системного (задача 133,
                          // 30.12.2026): сверху переписки и знакомые.
                          onTap: () => OknoPodelitsya.pokazat(
                            context,
                            tekst: '${_listing.title}\n'
                                'Цена: ${_listing.price}\n'
                                'Адрес: ${_listing.location}\n\n'
                                'Присоединяйся к LIDLE!\n'
                                '${AppConfig().websiteUrl}',
                            tekstVnutr: _listing.title,
                            ssylka: AppConfig().websiteUrl,
                            vidKartochki: _idObyavleniya() == null ? null : 'advert',
                            kartochkaId: _idObyavleniya(),
                          ),
                          child: SvgPicture.asset(
                            'assets/home_page/share_outlined.svg',
                            colorFilter: const ColorFilter.mode(
                              textPrimary,
                              BlendMode.srcIn,
                            ),
                            width: 24,
                            height: 24,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.only(
                        right: 25,
                        left: 25,
                        top: 20,
                      ),
                      children: [
                        _buildImageCarousel(),
                        const SizedBox(height: 16),
                        _buildMainInfoCard(),
                        const SizedBox(height: 16),
                        const _OfferPriceButton(),
                        const SizedBox(height: 12),
                        // Настройка записи. Стоит у владельца, а не в общей
                        // карточке: включать бронь может только он.
                        //
                        // Показываем, только когда бронь у объявления
                        // действительно есть: категория её разрешает и
                        // владелец включил её при создании. Пока ответ
                        // сервера не пришёл, не рисуем ничего.
                        if (_hasBookingSettings == true) ...[
                          _buildBookingSettingsButton(),
                          const SizedBox(height: 19),
                        ],
                        _buildLocationCard(),
                        const SizedBox(height: 10),
                        _buildAboutApartmentCard(),
                        const SizedBox(height: 10),
                        // Поля из фида CRM (05.10.2026). Продавец, который
                        // подключил фид, смотрит именно свои объявления и
                        // должен видеть, что из его данных до нас доехало.
                        if (_listing.feedAttributes.isNotEmpty) ...[
                          _buildFeedAttributesCard(),
                          const SizedBox(height: 10),
                        ],
                        _buildDescriptionCard(),
                        const SizedBox(height: 24),
                        _buildSellerCard(),
                        const SizedBox(height: 19),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Кнопка настройки записи.
  ///
  /// До появления этого экрана бронь включалась только консольной командой,
  /// то есть владелец без разработчика принимать записи не мог.
  Widget _buildBookingSettingsButton() {
    return SizedBox(
      width: double.infinity,
      height: 47,
      child: OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          side: const BorderSide(color: activeIconColor),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
        onPressed: () {
          final advertId = int.tryParse(_listing.id);
          if (advertId == null) return;

          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => BookingSettingsScreen(
                advertId: advertId,
                advertTitle: _listing.title,
              ),
            ),
          );
        },
        icon: const Icon(Icons.event_available, color: activeIconColor, size: 20),
        label: const Text(
          'Настройка записи',
          style: TextStyle(
            color: activeIconColor,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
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

    // log.d('Listing ${_listing.id} has ${_listing.images.length} images');
    final images = _listing.images.isNotEmpty
        ? _listing.images
        : [_listing.imagePath];

    // Видеообзор и здесь (20.10.2026, задача 10). Свой экран объявления
    // живёт отдельно от покупательского, и видео, добавленное туда, сюда не
    // попадало: продавец открывал своё же объявление и ролика не видел.
    final video = _listing.video;
    final hasVideo = video != null;
    final total = images.length + (hasVideo ? 1 : 0);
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
              // Соседняя страница строится заранее: плеер успевает
              // подгрузиться, пока человек смотрит первый снимок.
              allowImplicitScrolling: true,
              itemCount: total,
              itemBuilder: (context, position) {
                if (hasVideo && position == videoIndex) {
                  return VideoReviewSlide(
                    video: video,
                    fallbackImage: images.isEmpty ? null : images.first,
                    active: _currentPage == position,
                  );
                }

                final index = hasVideo && position > videoIndex
                    ? position - 1
                    : position;

                return images[index].startsWith('http')
                    ? Image.network(
                        images[index],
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
                      )
                    : Image.asset(
                        images[index],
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
              },
            ),
          ),
        ),
        const SizedBox(height: 10),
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

  Widget _buildPageIndicator(bool isActive) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      margin: const EdgeInsets.symmetric(horizontal: 5.0),
      height: 11.0,
      width: 11.0,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: isActive
            ? Colors.blue
            : primaryBackground.withValues(alpha: 0.5),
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
              Text(
                '№ ${_listing.id}',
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
            formatPriceWithRuble(_listing.price),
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

  Widget _buildLocationCard() {
    // Формируем полный адрес из всех доступных компонентов в соответствии с API
    String fullAddress = '';
    
    // DEBUG: Логируем компоненты адреса
    log.d('[📍 ADDRESS COMPONENTS]');
    log.d('  mainRegion: ${_listing.mainRegion}');
    log.d('  subRegion: ${_listing.subRegion}');
    log.d('  district: ${_listing.district}');
    log.d('  city: ${_listing.city}');
    log.d('  street: ${_listing.street}');
    log.d('  buildingNumber: ${_listing.buildingNumber}');
    log.d('  location (fallback): ${_listing.location}');
    
    // Собираем адрес в порядке: mainRegion (область) → subRegion (район) → district (район города) → city (город) → street (улица) → buildingNumber (номер дома)
    if (_listing.mainRegion != null && _listing.mainRegion!.isNotEmpty) {
      fullAddress += _listing.mainRegion!;
    }
    if (_listing.subRegion != null && _listing.subRegion!.isNotEmpty) {
      if (fullAddress.isNotEmpty) fullAddress += ', ';
      fullAddress += _listing.subRegion!;
    }
    if (_listing.district != null && _listing.district!.isNotEmpty) {
      if (fullAddress.isNotEmpty) fullAddress += ', ';
      fullAddress += _listing.district!;
    }
    if (_listing.city != null && _listing.city!.isNotEmpty) {
      if (fullAddress.isNotEmpty) fullAddress += ', ';
      fullAddress += _listing.city!;
    }
    if (_listing.street != null && _listing.street!.isNotEmpty) {
      if (fullAddress.isNotEmpty) fullAddress += ', ';
      fullAddress += _listing.street!;
    }
    if (_listing.buildingNumber != null && _listing.buildingNumber!.isNotEmpty) {
      if (fullAddress.isNotEmpty) fullAddress += ', ';
      fullAddress += _listing.buildingNumber!;
    }
    
    log.d('[✅ ASSEMBLED ADDRESS]: $fullAddress');

    // Приоритет — готовой строке адреса от сервера (location = поле address
    // из API, "город, улица, дом"). Именно её показывает веб-сайт, поэтому она
    // всегда корректна. Пересобранный из распарсенных кусков fullAddress
    // используем только как запасной вариант, если сервер адрес не прислал:
    // раньше здесь наоборот предпочитался fullAddress, из-за чего терялся номер
    // дома и улицы с «нестандартным» типом (пер., б-р, наб. и т.п.).
    final serverAddress = _listing.location.trim();
    final hasServerAddress =
        serverAddress.isNotEmpty && serverAddress != 'Unknown Location';
    final displayAddress = hasServerAddress
        ? serverAddress
        : (fullAddress.isNotEmpty ? fullAddress : serverAddress);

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
            displayAddress,
            style: const TextStyle(color: Colors.white, fontSize: 14),
          ),
          const SizedBox(height: 3),
        ],
      ),
    );
  }

  /// Блок «Дополнительно»: характеристики из фида CRM (05.10.2026).
  ///
  /// То же, что в публичной карточке объявления. Здесь он нужен не меньше:
  /// продавец заполнил у себя двадцать полей и хочет убедиться, что они до нас
  /// доехали, а не пропали по дороге.
  ///
  /// По этим полям не работают фильтры, поэтому блок отдельный, а не
  /// вперемешку с обычными характеристиками.
  Widget _buildFeedAttributesCard() {
    final rows = _listing.feedAttributes;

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

  Widget _buildAboutApartmentCard() {
    final Map<String, dynamic> chars = _listing.characteristics;
    // DEBUG: Выводим характеристики в консоль для отладки
    // log.d('[DEBUG] Характеристики в карточке:');
    // log.d('  - Всего характеристик: ${chars.length}');
    // log.d('  - Keys: ${chars.keys.toList()}');
    // chars.forEach((k, v) => log.d('  $k: $v (type: ${v.runtimeType})'));

    // Формируем список виджетов для отображения характеристик
    final List<Widget> charWidgets = [];
    chars.forEach((key, charData) {
      if (charData is Map) {
        final title = charData['title'] as String? ?? 'Характеристика';
        final value = charData['value'];
        final maxValue = charData['max_value'];

        String displayValue = '-';
        if (value is Map && value.containsKey('value')) {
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

    // Количество строк, показываемых в свёрнутом состоянии
    const int _collapsedCount = 8;
    final bool hasMore = charWidgets.length > _collapsedCount;
    final visibleWidgets = _showAllCharacteristics
        ? charWidgets
        : charWidgets.take(_collapsedCount).toList();

    // log.d();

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

  Widget _buildDescriptionCard() {
    final String? descriptionText = _listing.description;

    // DEBUG логирование
    // log.d('[DEBUG] _buildDescriptionCard called:');
    // log.d();
    // log.d('  - isEmpty: ${descriptionText?.isEmpty ?? true}');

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
          const SizedBox(height: 6),
          const Text(
            "Описание",
            style: TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.w600,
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
              const SizedBox(height: 8),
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

  Widget _buildSellerCard() {
    final sellerName = _listing.sellerName ?? "Имя не указано";
    final sellerAvatar =
        _listing.sellerAvatar ?? "assets/property_details_screen/Andrey.png";
    final sellerRegDate = _listing.sellerRegistrationDate ?? "2024г.";

    // DEBUG логирование
    // log.d('[DEBUG] _buildSellerCard called:');
    // log.d('  - sellerName (from listing): ${_listing.sellerName ?? "null"}');
    // log.d();
    // log.d();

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
              sellerAvatar.startsWith('http')
                  ? CircleAvatar(
                      radius: 35.5,
                      backgroundImage: NetworkImage(sellerAvatar),
                      onBackgroundImageError: (exception, stackTrace) {
                        // Fallback to asset image on error
                      },
                    )
                  : CircleAvatar(
                      radius: 35.5,
                      backgroundImage: AssetImage(sellerAvatar),
                    ),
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
                    const SizedBox(height: 4),
                    Text(
                      "На LIDLE с $sellerRegDate",
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 13,
                      ),
                    ),
                    const Row(
                      children: [
                        Text(
                          "Оценка:   ⭐ ",
                          style: TextStyle(color: Colors.white70, fontSize: 13),
                        ),
                        Text(
                          "4",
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
            sellerName: sellerName,
            sellerAvatar: sellerAvatar,
            userId: _listing.userId,
            sellerRegistrationDate: sellerRegDate,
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
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(color: Colors.white70, fontSize: 14),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(color: Colors.white, fontSize: 14),
              softWrap: true,
            ),
          ),
        ],
      ),
    );
  }
}

class _OfferPriceButton extends StatelessWidget {
  const _OfferPriceButton();

  @override
  Widget build(BuildContext context) {
    return Container(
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
    );
  }
}

class _AllListingsButton extends StatelessWidget {
  final String sellerName;
  final String sellerAvatar;
  final String? userId;
  final String? sellerRegistrationDate;

  const _AllListingsButton({
    required this.sellerName,
    required this.sellerAvatar,
    this.userId,
    this.sellerRegistrationDate,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        // Создаем ImageProvider в зависимости от типа URL
        ImageProvider avatarProvider;
        if (sellerAvatar.startsWith('http')) {
          avatarProvider = NetworkImage(sellerAvatar);
        } else {
          avatarProvider = AssetImage(sellerAvatar);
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
            "Все обьявления продавца",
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

    _isFavorited = HiveService.isFavorite(widget.listing.id);
  }

  void _toggleFavorite() {
    setState(() {
      _isFavorited = FavoritesService.toggleFavorite(widget.listing.id);
    });
    
    // Синхронизируем с сервером через WishlistBloc
    final listingId = int.tryParse(widget.listing.id);
    if (listingId != null && mounted) {
      if (_isFavorited) {
        log.d('💗 _SimilarOfferCard: Отправляем AddToWishlistEvent для advert_id=$listingId');
        context.read<WishlistBloc>().add(
          AddToWishlistEvent(listingId: listingId),
        );
      } else {
        log.d('💔 _SimilarOfferCard: Отправляем RemoveFromWishlistEvent для advert_id=$listingId');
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
            child: Image.asset(
              widget.listing.imagePath,
              height: 159,
              fit: BoxFit.cover,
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
                    // Сердечко общим виджетом, как в ленте и в карточке
                    // объявления (28.10.2026): заливка от центра и один вид
                    // по всему приложению. Раньше здесь лежали две разные
                    // картинки, и подмена одной на другую читалась как
                    // мигание.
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
                  formatPriceWithRuble(widget.listing.price),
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
