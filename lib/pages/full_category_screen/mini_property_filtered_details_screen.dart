import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lidle/widgets/components/favorite_heart.dart';
import 'package:lidle/constants.dart';
import 'package:lidle/services/favorites_service.dart';
import 'package:lidle/blocs/wishlist/wishlist_bloc.dart';
import 'package:lidle/models/home_models.dart';
import 'package:lidle/widgets/components/header.dart';
import 'package:lidle/widgets/dialogs/report_advert_dialog.dart';
import 'package:lidle/widgets/dialogs/phone_dialog.dart';
import 'package:lidle/pages/full_category_screen/seller_profile_screen.dart';
import 'package:lidle/core/logger.dart';
import 'package:lidle/core/config/app_config.dart';
import 'package:lidle/services/api_service.dart';
import 'package:lidle/services/token_service.dart';
import 'package:lidle/widgets/share/okno_podelitsya.dart';

// ============================================================
// "Мини-экран деталей отфильтрованной недвижимости"
// ============================================================

class MiniPropertyDetailsScreen extends StatefulWidget {
  final Listing listing;

  const MiniPropertyDetailsScreen({super.key, required this.listing});

  @override
  State<MiniPropertyDetailsScreen> createState() =>
      _MiniPropertyDetailsScreenState();
}

class _MiniPropertyDetailsScreenState extends State<MiniPropertyDetailsScreen> {
  final PageController _pageController = PageController();
  int _currentPage = 0;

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
    ),
    Listing(
      id: '5',
      imagePath: "assets/property_details_screen/image4.png",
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
                              int.tryParse(widget.listing.id);
                          if (advertIdForShare != null) {
                            ApiService.shareAdvert(
                              advertIdForShare,
                              token: TokenService.currentToken,
                            );
                          }
                          // Своё окно вместо системного (задача 133,
                          // 30.12.2026): сверху переписки и знакомые, им
                          // объявление уйдёт карточкой.
                          OknoPodelitsya.pokazat(
                            context,
                            tekst: '${widget.listing.title}\n'
                                'Цена: ${widget.listing.price}\n'
                                'Адрес: ${widget.listing.location}\n\n'
                                'Присоединяйся к LIDLE!\n'
                                '${AppConfig().websiteUrl}',
                            tekstVnutr: widget.listing.title,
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
                      const SizedBox(height: 10),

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
                      _buildSellerListingsSection(),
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
              children: [
                Image.asset(widget.listing.imagePath, fit: BoxFit.cover),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: List.generate(
            1,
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
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                widget.listing.date,
                style: const TextStyle(color: Colors.white70, fontSize: 13),
              ),
              Text(
                widget.listing.id,
                style: const TextStyle(color: Colors.white70, fontSize: 13),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            widget.listing.title,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            widget.listing.price,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            "354 582 ₽ за м²",
            style: TextStyle(
              color: Colors.white70,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            "Без скидки",
            style: TextStyle(color: textMuted, fontSize: 12),
          ),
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
            widget.listing.location,
            style: const TextStyle(color: Colors.white, fontSize: 14),
          ),
          const SizedBox(height: 3),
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
    final sellerName = widget.listing.sellerName ?? "Имя не указано";
    final sellerAvatar =
        widget.listing.sellerAvatar ??
        "assets/property_details_screen/Andrey.png";
    final sellerRegDate = widget.listing.sellerRegistrationDate ?? "2024г.";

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
          _AllListingsButton(
            similarListings: _similarListings,
            sellerName: sellerName,
            sellerAvatar: sellerAvatar,
            userId: widget.listing.userId,
            sellerRegistrationDate: sellerRegDate,
            advertId: widget.listing.id,
          ),
          const SizedBox(height: 18),
        ],
      ),
    );
  }

  Widget _buildComplaintButton() {
    return GestureDetector(
      onTap: () {
        final advertId = int.tryParse(widget.listing.id);
        if (advertId == null) return;
        showDialog(
          context: context,
          builder: (BuildContext context) {
            return ReportAdvertDialog(
              advertId: advertId,
              advertTitle: widget.listing.title,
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

  Widget _buildSellerListingsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          "Другие объявления продавца",
          style: TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 16),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: 15,
            crossAxisSpacing: 8,
            childAspectRatio: 0.70,
          ),
          itemCount: _similarListings.take(4).length,
          itemBuilder: (context, index) {
            final listing = _similarListings[index];
            return GestureDetector(
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) =>
                        MiniPropertyDetailsScreen(listing: listing),
                  ),
                );
              },
              child: _SimilarOfferCard(listing: listing),
            );
          },
        ),
      ],
    );
  }

  Widget _buildBottomActionButtons() {
    return Container(
      padding: const EdgeInsets.only(left: 25, right: 25, bottom: 50),
      color: Colors.transparent,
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

  void _showShareBottomSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (BuildContext bc) {
        return Container(
          decoration: const BoxDecoration(
            color: secondaryBackground,
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20.0),
                child: Text(
                  "Поделиться",
                  style: TextStyle(
                    color: textPrimary,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16.0,
                  vertical: 8.0,
                ),
                child: GridView.count(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  crossAxisCount: 4,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  children: <Widget>[
                    _buildShareItem(
                      "Быстрая отправка",
                      Icons.send,
                      "assets/publication_success/email_10401109.png",
                    ),
                    _buildShareItem(
                      "Chats",
                      Icons.chat,
                      "assets/publication_success/icons8-чат-100.png",
                    ),
                    _buildShareItem(
                      "Telegram",
                      Icons.send,
                      "assets/publication_success/icons8-telegram-100.png",
                    ),
                    _buildShareItem(
                      "Открыть в Браузере",
                      Icons.open_in_browser,
                      "assets/publication_success/free-icon-yandex-6124986.png",
                    ),
                    _buildShareItem("Читалка", Icons.menu_book, null),
                    _buildShareItem(
                      "WhatsApp",
                      Icons.message,
                      "assets/publication_success/icons8-whatsapp-100.png",
                    ),
                    _buildShareItem(
                      "Сообщения",
                      Icons.message,
                      "assets/publication_success/icons8-чат-100.png",
                    ),
                    _buildShareItem(
                      "Gmail",
                      Icons.mail,
                      "assets/publication_success/icons8-gmail-100.png",
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 16.0),
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.grey[800],
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(50),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 15),
                  ),
                  onPressed: () => Navigator.pop(bc),
                  child: const Text("Отмена", style: TextStyle(fontSize: 18)),
                ),
              ),
              const SizedBox(height: 50),
            ],
          ),
        );
      },
    );
  }

  Widget _buildShareItem(
    String title,
    IconData defaultIcon,
    String? assetPath,
  ) {
    return GestureDetector(
      onTap: () {
        Navigator.pop(context);

        // log.d("Share $title tapped");
      },
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          if (assetPath != null)
            Image.asset(assetPath, width: 50, height: 50)
          else
            Icon(defaultIcon, size: 50, color: Colors.white),
          const SizedBox(height: 8),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(color: textPrimary, fontSize: 10),
          ),
        ],
      ),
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
        // Получаем userId из первого объявления продавца
        final String? sellerUserId = userId ?? (similarListings.isNotEmpty
            ? similarListings.first.userId
            : null);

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
              userId: sellerUserId,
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
                  ],
                ),
                const SizedBox(height: 3),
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
                  style: const TextStyle(color: Colors.white70, fontSize: 10),
                ),
                const SizedBox(height: 1),
                Text(
                  widget.listing.date,
                  style: const TextStyle(color: Colors.white70, fontSize: 9),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
