import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:lidle/widgets/components/favorite_heart.dart';
import 'package:lidle/constants.dart';
import 'package:lidle/hive_service.dart';
import 'package:lidle/core/config/app_config.dart';
import 'package:lidle/services/api_service.dart';
import 'package:lidle/services/token_service.dart';
import 'package:lidle/widgets/share/okno_podelitsya.dart';

class PropertyGalleryScreen extends StatefulWidget {
  final List<String> images;
  final int initialIndex;
  final String? listingId;

  const PropertyGalleryScreen({
    super.key,
    required this.images,
    this.initialIndex = 0,
    this.listingId,
  });

  @override
  State<PropertyGalleryScreen> createState() => _PropertyGalleryScreenState();
}

class _PropertyGalleryScreenState extends State<PropertyGalleryScreen> {
    bool _isFavorite = false;

    void _toggleFavorite() {
      setState(() {
        _isFavorite = !_isFavorite;
      });
      if (widget.listingId != null) {
        HiveService.toggleFavorite(widget.listingId!);
      }
    }
  late final PageController _controller;
  late int _currentIndex;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    _controller = PageController(initialPage: _currentIndex);
    // Инициализируем состояние избранного на основе HiveService
    if (widget.listingId != null) {
      _isFavorite = HiveService.getFavorites().contains(widget.listingId);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF243241),
      body: SafeArea(
        child: Column(
          children: [
            // ───── Back ─────
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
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
                ],
              ),
            ),

            // ───── Main image ─────
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: PageView.builder(
                  controller: _controller,
                  onPageChanged: (index) {
                    setState(() => _currentIndex = index);
                  },
                  itemCount: widget.images.length,
                  itemBuilder: (_, index) {
                    return ClipRRect(
                      borderRadius: BorderRadius.circular(5),
                      child: widget.images[index].startsWith('http')
                          ? Image.network(
                              widget.images[index],
                              fit: BoxFit.contain,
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
                              widget.images[index],
                              fit: BoxFit.contain,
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
                            ),
                    );
                  },
                ),
              ),
            ),

            // ───── Counter + Actions ─────
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              child: Row(
                children: [
                  Text(
                    '${_currentIndex + 1}/${widget.images.length}',
                    style: const TextStyle(color: Colors.white, fontSize: 12),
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
                          int.tryParse(widget.listingId ?? '');
                      if (advertIdForShare != null) {
                        ApiService.shareAdvert(
                          advertIdForShare,
                          token: TokenService.currentToken,
                        );
                      }
                      // Своё окно вместо системного (задача 133,
                      // 30.12.2026): из галереи объявление уходит карточкой.
                      OknoPodelitsya.pokazat(
                        context,
                        tekst: 'Фото объявления\n'
                            'Присоединяйся к LIDLE!\n'
                            '${AppConfig().websiteUrl}',
                        tekstVnutr: 'Объявление на ЛИДЛЕ',
                        ssylka: AppConfig().websiteUrl,
                        vidKartochki: advertIdForShare == null ? null : 'advert',
                        kartochkaId: advertIdForShare,
                      );
                    },
                  ),
                  FavoriteHeart(
                    key: const ValueKey('gallery-favorite-heart'),
                    isFavorited: _isFavorite,
                    onTap: _toggleFavorite,
                    outlineColor: textPrimary,
                    padding: EdgeInsets.zero,
                  ),
                ],
              ),
            ),

            // ───── Thumbnails ─────
            Center(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: List.generate(widget.images.length, (index) {
                    final isActive = index == _currentIndex;

                    return Padding(
                      padding: EdgeInsets.only(
                        right: index == widget.images.length - 1 ? 0 : 8,
                      ),
                      child: GestureDetector(
                        onTap: () {
                          _controller.animateToPage(
                            index,
                            duration: const Duration(milliseconds: 300),
                            curve: Curves.easeOut,
                          );
                        },
                        child: Container(
                          width: 64,
                          height: 57,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: isActive
                                  ? const Color(0xFF00B7FF)
                                  : Colors.transparent,
                              width: 2,
                            ),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(5),
                            child: widget.images[index].startsWith('http')
                                ? Image.network(
                                    widget.images[index],
                                    fit: BoxFit.cover,
                                    errorBuilder: (context, error, stackTrace) {
                                      return Container(
                                        color: const Color(0xFF374B5C),
                                        child: Icon(
                                          Icons.image,
                                          color: textMuted,
                                          size: 20,
                                        ),
                                      );
                                    },
                                  )
                                : Image.asset(
                                    widget.images[index],
                                    fit: BoxFit.cover,
                                    errorBuilder: (context, error, stackTrace) {
                                      return Container(
                                        color: const Color(0xFF374B5C),
                                        child: Icon(
                                          Icons.image,
                                          color: textMuted,
                                          size: 20,
                                        ),
                                      );
                                    },
                                  ),
                          ),
                        ),
                      ),
                    );
                  }),
                ),
              ),
            ),

            const SizedBox(height: 28),
          ],
        ),
      ),
    );
  }
}
