import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lidle/widgets/components/favorite_heart.dart';
import 'package:lidle/constants.dart';
import 'package:lidle/services/favorites_service.dart';
import 'package:lidle/blocs/wishlist/wishlist_bloc.dart';
import 'package:lidle/models/home_models.dart';
import 'package:lidle/widgets/components/header.dart';
import 'package:lidle/widgets/dialogs/phone_dialog.dart';
import 'package:lidle/core/logger.dart';
import 'package:lidle/core/config/app_config.dart';
import 'package:lidle/services/api_service.dart';
import 'package:lidle/services/token_service.dart';
import 'package:lidle/widgets/share/okno_podelitsya.dart';

// ============================================================
// "Полный экран деталей недвижимости"
// ============================================================

class PropertyDetailsScreen extends StatefulWidget {
  final String? advertisementId; // 🔗 ID объявления для загрузки

  const PropertyDetailsScreen({
    super.key, 
    this.advertisementId,
  });

  @override
  State<PropertyDetailsScreen> createState() => _PropertyDetailsScreenState();
}

class _PropertyDetailsScreenState extends State<PropertyDetailsScreen> {
  final PageController _pageController = PageController();
  int _currentPage = 0;

  final List<String> _images = [
    "assets/home_page/image2.png",
    "assets/home_page/image.png",
    "assets/home_page/apartment1.png",
    "assets/home_page/apartment1.png",
  ];

  final List<Listing> _similarListings = [
    Listing(
      id: '1',
      imagePath: "assets/property_details_screen/image2.png",
      title: "1-к. квартира, 33 м²",
      price: "44 500 000 ₽",
      location: "Москва, Истринская ул, 8к3",
      date: "09.08.2024",
      isFavorited: false,
      isBargain: true,
      sellerName: "Андрей Коломойский",
      sellerAvatar: "assets/property_details_screen/Andrey.png",
      sellerRegistrationDate: "2024г.",
    ),
    Listing(
      id: '2',
      imagePath: "assets/property_details_screen/image3.png",
      title: "2-к. квартира, 65,5 м² ",
      price: "21 000 000 ₽",
      location: "Москва, ул. Коминтерна, 4",
      date: "12.04.2024",
      isFavorited: false,
      isBargain: false,
      sellerName: "Андрей Коломойский",
      sellerAvatar: "assets/property_details_screen/Andrey.png",
      sellerRegistrationDate: "2024г.",
    ),
    Listing(
      id: '3',
      imagePath: "assets/property_details_screen/image4.png",
      title: "5-к. квартира, 111 м²",
      price: "21 000 000 ₽",
      location: "Москва, ул. Коминтерна, 4",
      date: "11.08.2024",
      isFavorited: false,
      isBargain: true,
      sellerName: "Андрей Коломойский",
      sellerAvatar: "assets/property_details_screen/Andrey.png",
      sellerRegistrationDate: "2024г.",
    ),
    Listing(
      id: '4',
      imagePath: "assets/property_details_screen/image5.png",
      title: "1-к. квартира, 30 м² ...",
      price: "21 000 000 ₽",
      location: "Москва, ул. Коминтерна, 4",
      date: "12.04.2024",
      isFavorited: false,
      isBargain: false,
      sellerName: "Андрей Коломойский",
      sellerAvatar: "assets/property_details_screen/Andrey.png",
      sellerRegistrationDate: "2024г.",
    ),
  ];

  @override
  void initState() {
    super.initState();
    
    // 🔗 Загружаем данные объявления если указан advertisementId
    if (widget.advertisementId != null) {
      log.d('📥 Загружаем объявление #${widget.advertisementId}');
      // TODO: Здесь можно добавить загрузку данных с API
      // _loadAdvertisement(widget.advertisementId!);

      // 👁 Переход (открытие карточки): этот экран открывается из чата по
      // advertisementId. «Просмотр» здесь не шлём (показ = выдача в лентах).
      // Дедуп по дню на бэке. Некритично: ошибки глушатся внутри метода.
      final advertIdForStats = int.tryParse(widget.advertisementId!);
      if (advertIdForStats != null) {
        ApiService.saveAdvertClick(advertIdForStats, token: TokenService.currentToken);
      }
    }
    
    _pageController.addListener(() {
      // До того как список получит размеры, `page` равен null (30.09.2026).
      // Слушатель зовут из раскладки, и падение здесь обрывало её каждый
      // кадр: экран замирал, и Android предлагал закрыть приложение.
      if (!_pageController.hasClients || _pageController.page == null) return;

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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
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
                        onPressed: () {
                          // 📤 Регистрируем «поделились» для статистики
                          // (дедуп по дню на бэке). Ошибки глушим, ответ не ждём.
                          final advertIdForShare =
                              int.tryParse(widget.advertisementId ?? '');
                          if (advertIdForShare != null) {
                            ApiService.shareAdvert(
                              advertIdForShare,
                              token: TokenService.currentToken,
                            );
                          }
                          /*
                           * СВОЁ ОКНО ВМЕСТО СИСТЕМНОГО (задача 133,
                           * 30.12.2026). Сверху переписки и знакомые из
                           * книги: им карточка уйдёт карточкой, а не
                           * ссылкой. Ниже внешние приложения, как было.
                           */
                          OknoPodelitsya.pokazat(
                            context,
                            tekst: 'Присоединяйся к LIDLE!\n\n'
                                'Удобный маркетплейс для покупки и продажи '
                                'автомобилей, недвижимости и товаров.\n\n'
                                '${AppConfig().websiteUrl}',
                            tekstVnutr: 'Объявление на ЛИДЛЕ',
                            ssylka: AppConfig().websiteUrl,
                            vidKartochki: advertIdForShare == null ? null : 'advert',
                            kartochkaId: advertIdForShare,
                          );
                        },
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
                      const SizedBox(height: 19),
                      _buildLocationCard(),
                      const SizedBox(height: 10),
                      _buildAboutApartmentCard(),
                      const SizedBox(height: 10),
                      _buildDescriptionCard(),
                      const SizedBox(height: 24),
                      _buildSellerCard(),
                      const SizedBox(height: 19),
                      _buildComplaintButton(),
                      const SizedBox(height: 29),
                      _buildSimilarOffersSection(),
                      const SizedBox(height: 55),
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
    );
  }

  Widget _buildImageCarousel() {
    return Column(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(5),
          child: Container(
            height: 260,
            color: Colors.grey[300],
            child: PageView(
              controller: _pageController,
              children: _images
                  .map((image) => Image.asset(image, fit: BoxFit.cover))
                  .toList(),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: List.generate(
            _images.length,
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
        color: isActive ? Colors.blue : primaryBackground.withOpacity(0.5),
        border: Border.all(color: Colors.grey, width: 1.0),
      ),
    );
  }

  Widget _buildMainInfoCard() {
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: const [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                "29.08.2024",
                style: TextStyle(color: Colors.white70, fontSize: 13),
              ),
              Text(
                "№343 232 345",
                style: TextStyle(color: Colors.white70, fontSize: 13),
              ),
            ],
          ),
          SizedBox(height: 10),
          Text(
            "3-к. квартира, 125,5 м², 5/17 эт.",
            style: TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
          ),
          SizedBox(height: 8),
          Text(
            "44 500 000 ₽",
            style: TextStyle(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.bold,
            ),
          ),
          SizedBox(height: 4),
          Text(
            "354 582 ₽ за м²",
            style: TextStyle(
              color: Colors.white70,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
          SizedBox(height: 4),
          Text("Без скидки", style: TextStyle(color: textMuted, fontSize: 12)),
        ],
      ),
    );
  }

  Widget _buildLocationCard() {
    return _card(
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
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
          SizedBox(height: 8),
          Text(
            "Москва, Истринская ул, 8к3",
            style: TextStyle(color: Colors.white, fontSize: 14),
          ),
          SizedBox(height: 3),
        ],
      ),
    );
  }

  Widget _buildAboutApartmentCard() {
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: const [
          Padding(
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
          SizedBox(height: 8),
          _InfoRow(title: "Количество комнат: ", value: "3"),
          _InfoRow(title: "Общая площадь: ", value: "125.5 м²"),
          _InfoRow(title: "Площадь кухни: ", value: "14.5 м²"),
          _InfoRow(title: "Жилая площадь: ", value: "64.5 м²"),
          _InfoRow(title: "Этаж: ", value: "5 из 17"),
          _InfoRow(title: "Балкон / лоджия: ", value: "балкон, лоджия"),
          _InfoRow(title: "Дополнительно: ", value: "гардеробная"),
          _InfoRow(title: "Тип комнат: ", value: "изолированные"),
          SizedBox(height: 8),
          Row(
            children: [
              Text(
                "Все характеристики",
                style: TextStyle(color: Colors.blue, fontSize: 14),
              ),
              //  SizedBox(width: 4),
              Icon(
                Icons.keyboard_arrow_down_sharp,
                color: Colors.blue,
                // size: 18,
              ),
            ],
          ),

          SizedBox(height: 2),
        ],
      ),
    );
  }

  Widget _buildDescriptionCard() {
    return _card(
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(height: 6),
          Text(
            "Описание",
            style: TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
          ),
          SizedBox(height: 8),
          Text(
            "Объявление от coбcтвeнника! Предлагaю сoбствeнную пpоcтopную ceмeйную квapтиpу нa тихой улице в престижнoм pайоне Mосквы.Глaвнoe дocтoинcтвo квартиры - cочeтание проcторa и уюта. В квaртире нeт золoтыx унитазов, джакузи c пилонoм ...",
            style: TextStyle(color: Colors.white, fontSize: 14),
            maxLines: 6,
            overflow: TextOverflow.ellipsis,
          ),
          SizedBox(height: 8),
          Row(
            children: [
              Text(
                "Все описание",
                style: TextStyle(color: Colors.blue, fontSize: 14),
              ),
              //  SizedBox(width: 4),
              Icon(
                Icons.keyboard_arrow_down_sharp,
                color: Colors.blue,
                // size: 18,
              ),
            ],
          ),
          SizedBox(height: 2),
        ],
      ),
    );
  }

  Widget _buildSellerCard() {
    // Используем данные из первого объявления похожих
    final firstListing = _similarListings.isNotEmpty
        ? _similarListings[0]
        : null;
    final sellerName = firstListing?.sellerName ?? "Имя не указано";
    final sellerAvatar =
        firstListing?.sellerAvatar ??
        "assets/property_details_screen/Andrey.png";
    final sellerRegDate = firstListing?.sellerRegistrationDate ?? "2024г.";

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
                    SizedBox(height: 4),
                    Text(
                      "На LIDLE с $sellerRegDate",
                      style: TextStyle(color: Colors.white70, fontSize: 13),
                    ),
                    Row(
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
          const _AllListingsButton(),
          const SizedBox(height: 18),
        ],
      ),
    );
  }

  Widget _buildComplaintButton() {
    return Container(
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
    );
  }

  Widget _buildSimilarOffersSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          "Похожие предложения",
          style: TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 12),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            crossAxisSpacing: 9,
            mainAxisSpacing: 9,
            mainAxisExtent: 263,
          ),
          itemCount: _similarListings.length,
          itemBuilder: (context, i) {
            return _SimilarOfferCard(listing: _similarListings[i]);
          },
        ),
      ],
    );
  }

  Widget _buildBottomActionButtons() {
    return Container(
      padding: const EdgeInsets.only(left: 25, right: 25, bottom: 50),
      color: Colors.transparent, // теперь будет работать
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              onTap: () {
                showDialog(
                  context: context,
                  builder: (BuildContext context) {
                    return const PhoneDialog(
                      phoneNumbers: ["+7 949 456 56 67", "+7 949 433 33 98"],
                    );
                  },
                );
              },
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
        children: [
          Text(
            title,
            style: const TextStyle(color: Colors.white70, fontSize: 14),
          ),
          Text(
            value,
            style: const TextStyle(color: Colors.white, fontSize: 14),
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
  const _AllListingsButton();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 47,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: activeIconColor),
      ),
      child: const Center(
        child: Text(
          "Все объявления",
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
                  widget.listing.price,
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
