import 'package:flutter/material.dart';
import 'package:lidle/services/api/coins_api.dart';
import 'package:lidle/widgets/moneta/moneta_v_koshelek.dart';
import 'package:lidle/widgets/moneta/skazat_pro_monetu.dart';
import 'package:lidle/widgets/moneta/moneta_lidle.dart';
import 'package:lidle/widgets/components/favorite_heart.dart';
import 'package:lidle/constants.dart';
import 'package:lidle/services/artikul.dart';
import 'package:lidle/core/config/app_config.dart';
import 'package:lidle/widgets/common/share_icons_row.dart';
import 'package:lidle/widgets/dialogs/product_review_dialog.dart';
import 'package:lidle/widgets/dialogs/response_dialog.dart';
import 'package:lidle/models/map_point.dart';
import 'package:lidle/models/products/product_item.dart';
import 'package:lidle/widgets/common/location_map_card.dart';
import 'package:lidle/pages/full_category_screen/seller_profile_screen.dart';
import 'package:lidle/pages/products/cart_screen.dart';
import 'package:lidle/pages/products/product_reviews_screen.dart';
import 'package:lidle/services/api_service.dart';
import 'package:lidle/widgets/share/okno_podelitsya.dart';
import 'package:lidle/services/cart_service.dart';
import 'package:lidle/widgets/dialogs/cart_folder_dialogs.dart';
import 'package:lidle/services/product_favorites_service.dart';
import 'package:lidle/services/products_service.dart';
import 'package:lidle/services/token_service.dart';
import 'package:lidle/models/message_model.dart';
import 'package:lidle/pages/messages/chat_page.dart';
import 'package:lidle/widgets/components/custom_error_snackbar.dart';
import 'package:lidle/widgets/components/header.dart';
import 'package:lidle/widgets/common/share_action_button.dart';
import 'package:lidle/widgets/dialogs/phone_dialog.dart';
import 'package:lidle/widgets/dialogs/report_product_dialog.dart';
import 'package:lidle/widgets/common/video_review_slide.dart';
import 'package:lidle/widgets/common/advert_stats_row.dart';

/// Карточка товара.
class ProductDetailsScreen extends StatefulWidget {
  const ProductDetailsScreen({
    super.key,
    required this.productId,
    this.fromOrder = false,
    this.izSkanera = false,
  });

  final int productId;

  /*
   * КАРТОЧКА ОТКРЫТА ИЗ СКАНЕРА ПОКУПОК (правка Анны 31.12.2026).
   *
   * Человек обходит магазин с камерой, и карточка открылась только затем,
   * чтобы он выбрал размер. Положив товар, он должен вернуться к сканеру
   * и продолжить обход, а не остаться здесь и искать кнопку назад.
   *
   * Обычное открытие карточки этим не затронуто: там человек пришёл
   * читать про товар, и выкидывать его после добавления было бы грубо.
   */
  final bool izSkanera;

  /// Карточка открыта из заказа (17.09.2026).
  ///
  /// Тогда экран собирается иначе: сверху дата и артикул, характеристики и
  /// описание свёрнуты, ниже магазин с подпиской, жалоба и похожие
  /// предложения, а внизу «В избранное» рядом с корзиной.
  ///
  /// Каталожный вид этим флагом НЕ меняется. Так решил заказчик: из каталога
  /// человек выбирает товар и ему нужны размеры, остаток и корзина, а из
  /// своего заказа он приходит посмотреть, что именно он купил, и у кого.
  final bool fromOrder;

  @override
  State<ProductDetailsScreen> createState() => _ProductDetailsScreenState();
}

class _ProductDetailsScreenState extends State<ProductDetailsScreen> {
  final PageController _pageController = PageController();

  ProductItem? _product;

  /*
   * КАКОЙ ТОВАР СЕЙЧАС ОТКРЫТ (15.12.2026).
   *
   * Начинаем с того, с которым экран открыли, но лента кластера переключает
   * карточку на соседний товар прямо здесь, не открывая новый экран. Поэтому
   * номер живёт в состоянии, а не берётся из widget.
   */
  late int _otkrytyiId = widget.productId;

  /// Идёт переключение на соседний товар кластера. Экран при этом не
  /// гасим, признак нужен только чтобы не ловить двойные нажатия.
  bool _peregruzhaem = false;
  bool _isLoading = true;
  bool _isAdding = false;

  /// Откликнулся ли человек прямо сейчас, в этом открытии карточки
  /// (09.10.2026). Нужен, чтобы кнопка погасла сразу, без перезагрузки.
  bool _responded = false;

  int _quantity = 1;
  int _currentImage = 0;

  /// Подсвеченная оценка, пока открыт диалог отзыва (15.09.2026). Ровно как
  /// на карточке объявления: звезда остаётся закрашенной, чтобы человек видел,
  /// что именно он нажал.
  int _selectedStars = 0;

  /// Раскрыт ли текст-подсказка в блоке «Поделиться». Свёрнут по умолчанию:
  /// иконки и кнопка видны всегда, а объяснение нужно один раз.
  bool _shareExpanded = false;

  /// Выбранный вариант: цвет плюс размер (14.09.2026).
  ///
  /// Пусто, пока человек не выбрал, и у товаров без вариантов всегда. Именно
  /// его номер уходит в корзину: остаток и цена лежат на варианте, а не на
  /// модели.
  int? _variantId;

  /// Похожие предложения и их загрузка. Нужны только в виде «из заказа»,
  /// поэтому и грузятся только там: лишний запрос в каталоге не нужен.
  List<ProductItem> _similar = const [];
  bool _similarLoading = false;

  /// Раскрыты ли характеристики и описание целиком. Свёрнуты по умолчанию:
  /// у товара бывает два десятка характеристик, и до магазина с ними
  /// пришлось бы листать полэкрана.
  bool _attributesExpanded = false;
  bool _descriptionExpanded = false;

  /// Идёт подписка или отписка от продавца.
  bool _subscribing = false;

  /// Точка с обновлённой подпиской. Пусто, пока человек не нажимал
  /// «Подписаться»: тогда показываем то, что пришло с сервера.
  ShopBrief? _shopOverride;

  /// Точка товара с учётом только что изменённой подписки.
  ShopBrief? _shopOf(ProductItem? product) => _shopOverride ?? product?.shop;

  /// Сколько характеристик видно в свёрнутом виде.
  static const int _shortAttributes = 5;

  /// Сколько строк описания видно в свёрнутом виде.
  static const int _shortDescriptionLines = 6;

  @override
  void initState() {
    super.initState();
    _load();

    // Переход по товару, то есть открытие карточки (задача 94, 25.11.2026).
    // Дедуп по дню на сервере, ответа не ждём: это фоновая статистика.
    //
    // ПОКАЗ ЗДЕСЬ НЕ ШЛЁМ: показ это карточка в ленте, его отправляет
    // ListingCard. Открытие карточки это переход, а не показ, и путать их
    // значит считать одно событие дважды.
    if (widget.productId > 0) {
      ApiService.saveProductClick(
        widget.productId,
        token: TokenService.currentToken,
      );
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  /// На сколько сдвинулось число в избранном, пока человек на экране
  /// (26.11.2026). Сервер своё число уже отдал, нажатия считаем сами.
  int _favoritesDelta = 0;

  /// Сохранить или убрать из избранного по нажатию на значок.
  Future<void> _toggleFavoriteFromStats(ProductItem product) async {
    final wasFavorite = ProductFavoritesService.isFavorite(product.id);

    final error = await ProductFavoritesService.toggle(product.id);

    if (!mounted) return;

    if (error != null) {
      SnackBarHelper.showError(context, error);

      return;
    }

    setState(() => _favoritesDelta += wasFavorite ? -1 : 1);
  }

  /// Отзывы на этот товар: тот же экран, что открывается из блока отзывов
  /// ниже по карточке.
  void _openReviews(ProductItem product) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ProductReviewsScreen(
          productId: product.id,
          productName: product.name,
          rating: product.rating,
          reviewsCount: product.reviewsCount,
        ),
      ),
    );
  }

  Future<void> _load() async {
    final product = await ProductsService.details(_otkrytyiId);

    if (!mounted) return;

    setState(() {
      _product = product;
      _isLoading = false;

      // Сразу выбираем первый доступный вариант: карточка с ценой «от» и
      // погашенной кнопкой выглядит сломанной, а человек в девяти случаях из
      // десяти берёт то, что есть.
      final variants = product?.variants ?? const [];

      if (variants.isNotEmpty) {
        final first = variants.firstWhere(
          (variant) => variant.isAvailable && variant.inStock,
          orElse: () => variants.first,
        );

        _variantId = first.id;
      }
    });

    if (widget.fromOrder && product != null) _loadSimilar();
  }

  /// Похожие предложения. Подбирает сервер: тот же раздел, любые продавцы,
  /// сортировка по близости цены.
  Future<void> _loadSimilar() async {
    setState(() => _similarLoading = true);

    final items = await ProductsService.similar(_otkrytyiId);

    if (!mounted) return;

    setState(() {
      _similar = items;
      _similarLoading = false;
    });
  }

  /// Выбранный вариант, если он есть.
  ProductVariant? get _variant {
    final variants = _product?.variants ?? const <ProductVariant>[];

    for (final variant in variants) {
      if (variant.id == _variantId) return variant;
    }

    return null;
  }

  /// Что кладём в корзину и по чему считаем остаток.
  ///
  /// У товара с вариантами это ВАРИАНТ, у обычного — сам товар. Одно место на
  /// весь экран: цена, остаток, счётчик и кнопка должны говорить об одном и
  /// том же.
  int get _orderId => _variant?.id ?? _product?.id ?? 0;

  int get _availableStock => _variant?.stockQuantity ?? _product?.stockQuantity ?? 0;

  bool get _canBuy {
    final product = _product;

    if (product == null) return false;

    if (product.hasVariants) {
      final variant = _variant;

      return variant != null && variant.isAvailable && variant.inStock;
    }

    return product.inStock;
  }

  /// Выбрать цвет, сохранив размер, если такой есть.
  ///
  /// Человек смотрит красную 46-го, переключает на зелёный и ждёт зелёную
  /// 46-го, а не «первую попавшуюся зелёную».
  void _pickColor(int? colorId) {
    final variants = _product?.variants ?? const <ProductVariant>[];
    final currentSize = _variant?.dimensionId;

    final sameSize = variants.where(
      (variant) => variant.colorId == colorId && variant.dimensionId == currentSize,
    );

    final fallback = variants.where((variant) => variant.colorId == colorId);

    final picked = sameSize.isNotEmpty
        ? sameSize.first
        : (fallback.isNotEmpty ? fallback.first : null);

    if (picked == null) return;

    setState(() {
      _variantId = picked.id;
      _quantity = 1;
    });
  }

  /// Выбрать размер в пределах выбранного цвета.
  void _pickSize(int? dimensionId) {
    final variants = _product?.variants ?? const <ProductVariant>[];
    final currentColor = _variant?.colorId;

    final exact = variants.where(
      (variant) =>
          variant.dimensionId == dimensionId && variant.colorId == currentColor,
    );

    final any = variants.where((variant) => variant.dimensionId == dimensionId);

    final picked = exact.isNotEmpty
        ? exact.first
        : (any.isNotEmpty ? any.first : null);

    if (picked == null) return;

    setState(() {
      _variantId = picked.id;
      _quantity = 1;
    });
  }

  Future<void> _addToCart() async {
    final product = _product;
    if (product == null || _isAdding) return;

    setState(() => _isAdding = true);

    // В корзину уходит номер ВАРИАНТА, если он выбран: остаток и цена лежат
    // на нём, и заказ модели означал бы заказ неизвестно чего.
    final result = await addToCartWithFolder(
      context,
      _orderId,
      quantity: _quantity,
    );

    if (!mounted) return;

    setState(() => _isAdding = false);

    // Человек закрыл окно выбора папки: ничего не произошло, и сообщать
    // ему не о чем.
    if (result == null) return;

    if (!result.isOk) {
      SnackBarHelper.showError(context, result.error!);
      return;
    }

    SnackBarHelper.showSuccess(context, 'Товар в корзине');

    // Пришли из сканера: возвращаем человека к камере, он собирает корзину
    // дальше.
    if (widget.izSkanera && mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: primaryBackground,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Header(),
            _buildTopBar(),
            Expanded(
              child: _isLoading
                  ? const Center(
                      child: CircularProgressIndicator(color: activeIconColor),
                    )
                  : _product == null
                      ? const Center(
                          child: Text(
                            'Товар не найден',
                            style: TextStyle(color: textMuted, fontSize: 15),
                          ),
                        )
                      : _buildBody(_product!),
            ),
          ],
        ),
      ),
      // Внизу два ряда: связь с продавцом и корзина. Ряд связи сверху,
      // потому что кнопка покупки должна оставаться последней и самой
      // близкой к пальцу (правка 20.11.2026).
      bottomNavigationBar: _product == null
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildContactRow(_product!),
                _buildBottomBar(_product!),
              ],
            ),
    );
  }

  Widget _buildTopBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(25, 8, 25, 4),
      child: Row(
        children: [
          GestureDetector(
            onTap: () => Navigator.pop(context),
            child: const Row(
              children: [
                Icon(Icons.arrow_back_ios, color: activeIconColor, size: 16),
                SizedBox(width: 4),
                Text(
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
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const CartScreen()),
            ),
            child: const Icon(Icons.shopping_cart_outlined,
                color: Colors.white, size: 26),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(ProductItem product) {
    // Картинки ВЫБРАННОГО варианта, если продавец их загрузил: красная куртка
    // должна выглядеть красной. Нет своих — показываем картинки модели.
    final variant = _variant;

    final variantImages = variant == null
        ? const <String>[]
        : (variant.images.isNotEmpty
            ? variant.images
            : (variant.image != null ? [variant.image!] : const <String>[]));

    final images = variantImages.isNotEmpty
        ? variantImages
        : (product.images.isNotEmpty
            ? product.images
            : (product.image != null ? [product.image!] : <String>[]));

    if (widget.fromOrder) return _buildOrderBody(product, images);

    return ListView(
      padding: const EdgeInsets.fromLTRB(25, 8, 25, 24),
      children: [
        if (images.isNotEmpty) _buildGallery(images),

        // Показатели под фотографией (задача 94, 25.11.2026): тот же ряд,
        // что у объявления, по середине ширины. Значки стоят всегда, число
        // появляется рядом с тем, где событие было.
        // Плотнее прежнего (правка заказчика 26.11.2026), ещё плотнее
        // 15.12.2026: карточка была слишком разреженной сверху.
        const SizedBox(height: 2),

        // Три значка из пяти нажимаются (правка заказчика 26.11.2026), как
        // и на карточке объявления: сердце сохраняет, пузырёк ведёт на
        // отзывы, самолётик открывает «Поделиться».
        //
        // Сердце слушает общее хранилище избранного, а не своё состояние:
        // тот же товар виден и в ленте, и в похожих предложениях, и
        // собственная память карточки разошлась бы с правдой.
        ValueListenableBuilder<Map<int, int?>>(
          valueListenable: ProductFavoritesService.items,
          builder: (context, _, __) {
            final isFavorite = ProductFavoritesService.isFavorite(product.id);

            // Не уходим в минус: человек мог снять сердце, поставленное в
            // прошлый заход, и тогда наша поправка окажется больше числа
            // с сервера.
            final favorites = product.favoritesCount + _favoritesDelta;

            return AdvertStatsRow(
              views: product.viewsCount,
              clicks: product.clickCount,
              // Своё нажатие показываем сразу: сервер пересчитает при
              // следующем открытии карточки.
              favorites: favorites < 0 ? 0 : favorites,
              comments: product.commentsCount,
              shares: product.shareCount,
              favorited: isFavorite,
              onFavorite: () => _toggleFavoriteFromStats(product),
              onComments: () => _openReviews(product),
              onShare: () => _shareProduct(product),
            );
          },
        ),

        // Лента кластера: другие товары той же группы продавца
        // (15.12.2026). Подробности в _lentaKlastera.
        _lentaKlastera(product),

        const SizedBox(height: 4),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Text(
                // Цена ВЫБРАННОГО варианта: у 46-го и 54-го она бывает
                // разной, и показывать цену модели значит соврать о том,
                // сколько человек заплатит.
                _variant?.priceLabel ?? product.priceLabel,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            // Артикул справа от цены (задача 126, 18.12.2026, просьба
            // Анны). Это НАШ артикул, по нему товар находится в поиске.
            // Артикул продавца, если он есть, стоит ниже, в описании.
            Padding(
              padding: const EdgeInsets.only(left: 8, bottom: 4),
              child: Text(
                'Артикул: ${Artikul.tovara(product.id)}',
                style: const TextStyle(color: textSecondary, fontSize: 13),
              ),
            ),
          ],
        ),

        // Отступы ниже поджаты по просьбе заказчика (15.12.2026): карточка
        // была слишком разреженной, цена, название, цвет и размер стояли
        // далеко друг от друга.
        const SizedBox(height: 1),
        Text(
          product.name,
          style: const TextStyle(color: Colors.white, fontSize: 17),
        ),

        if (product.hasVariants) ...[
          const SizedBox(height: 4),
          _buildVariants(product),
        ],

        const SizedBox(height: 12),
        _buildStock(product),
        // Откликнуться (09.10.2026, задача 15). Показывается там, где
        // отклики включены пометкой характеристики категории: решает
        // сервер полем can_respond. У обычных товаров его нет.
        if (product.canRespond) ...[
          const SizedBox(height: 12),
          _buildRespondButton(product),
        ],
        // Из какой категории товар (30.09.2026).
        if ((product.categoryPath ?? '').trim().isNotEmpty) ...[
          const SizedBox(height: 12),
          _categoryCard(product.categoryPath!),
        ],
        if (product.shop != null) ...[
          const SizedBox(height: 12),
          _buildShop(product.shop!, product.point),
        ],
        if (product.cookingTimeMinutes != null) ...[
          const SizedBox(height: 12),
          _card(
            child: Row(
              children: [
                const Icon(Icons.schedule, color: textSecondary, size: 18),
                const SizedBox(width: 8),
                Text(
                  'Готовят примерно ${product.cookingTimeMinutes} мин',
                  style: const TextStyle(color: Colors.white, fontSize: 15),
                ),
              ],
            ),
          ),
        ],
        if (product.attributes.isNotEmpty) ...[
          const SizedBox(height: 12),
          _buildAttributes(product),
        ],
        if (product.description != null && product.description!.isNotEmpty) ...[
          const SizedBox(height: 12),
          _card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Описание',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                // Описание белым, как в объявлениях (03.11.2026). Было серым,
                // и один и тот же текст в объявлении читался, а в товаре
                // выглядел выцветшим. Межстрочный такой же, как в виде из
                // заказа: описания из прайсов бывают по двадцать строк.
                Text(
                  product.description!,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
        ],

        // Кнопка на страницу продавца (15.09.2026). Сразу после описания:
        // человек уже понял, что это за вещь, и следующий его вопрос —
        // «а что ещё есть у этого продавца».
        //
        // Ведёт на ту же страницу, что кнопка с карточки объявления, и там
        // теперь лежат и объявления, и товары.
        if (product.shop?.userId != null) ...[
          const SizedBox(height: 12),
          _buildSellerButton(product.shop!),
        ],

        // Поделиться товаром (15.09.2026). Порядок как на карточке
        // объявления: после продавца, перед отзывами.
        const SizedBox(height: 12),
        _buildShareCard(product),

        // Отзывы покупателей (15.09.2026). Последним блоком: человек читает
        // их, когда уже посмотрел цену, размеры и описание.
        const SizedBox(height: 12),
        _buildReviews(product),

        // Почему этот товар не купить: раздел без оплаты или собственный
        // товар. В самом конце, после отзывов, и прокручивается вместе со
        // всем остальным (правка 20.11.2026).
        if (!product.canOrder)
          _buildOfflineNotice(product)
        else if (product.isOwn)
          _buildOwnNotice(),
      ],
    );
  }

  /// Отзывы о товаре: оценка, звёзды и список.
  ///
  /// Оценка и число отзывов приходят с сервера посчитанными по одному
  /// правилу для витрины и карточки: опубликованные, четыре звезды и выше.
  /// Считать их здесь значило бы однажды показать в карточке одно число, а на
  /// главной другое.
  ///
  /// Отзыв оставляется ЗВЁЗДАМИ (15.09.2026), как на карточке объявления: пять
  /// звёзд, нажатие на любую открывает диалог с этой оценкой. Так было:
  /// кнопка «Оставить отзыв» показывалась только тому, кому она разрешена, а
  /// остальные видели блок, который выглядел как сломанный — заголовок,
  /// пустая звезда и строка мелким шрифтом.
  ///
  /// Звёзды видны и нажимаются у ВСЕХ, включая тех, кому отзыв не положен:
  /// правило «отзыв оставляет только тот, кто купил» никуда не делось, но
  /// объяснять его надо в ответ на действие, а не заранее и мелко. Отказ
  /// приходит словами с сервера, своих не выдумываем.
  Widget _buildReviews(ProductItem product) {
    final reviews = product.reviews;
    final mine = product.myReview;

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Заголовок ОДИН (15.09.2026, просьба заказчика). Раньше их было
          // два подряд: «Отзывы» со сводкой оценки и под ним «Оставить отзыв».
          // Слово «отзыв» дважды в одном блоке читается как недоделка, а
          // оценка товара и так стоит на его карточке в ленте и на экране
          // всех отзывов.
          Text(
            mine == null ? 'Оставить отзыв' : 'Изменить отзыв',
            style: const TextStyle(
              color: textPrimary,
              fontSize: 17,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),

          // Звёзды тем же размером и цветом, что на карточке объявления:
          // человек уже пользовался ими там, и вторые, устроенные по-своему,
          // заставили бы его разбираться заново.
          //
          // Подсвечены по своему прежнему отзыву, если он есть: человек
          // должен видеть, что именно он тогда поставил.
          Row(
            children: List.generate(
              5,
              (index) => GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _onReviewStarTap(product, index + 1),
                child: Icon(
                  Icons.star,
                  color: index < (_selectedStars == 0
                          ? (mine?.rating ?? 0)
                          : _selectedStars)
                      ? Colors.amber
                      : Colors.grey,
                  size: 32,
                ),
              ),
            ),
          ),

          // Синяя ссылка «Все отзывы», как у объявления: в карточке лежат
          // последние десять, остальные на своём экране. Показываем всегда,
          // даже когда отзывов нет: там же объяснено, откуда они берутся, и
          // человеку не надо гадать, почему пусто.
          const SizedBox(height: 2),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _openAllReviews(product),
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 4),
              child: Text(
                'Все отзывы',
                style: TextStyle(
                  color: activeIconColor,
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),

          for (final review in reviews) ...[
            const SizedBox(height: 12),
            _reviewTile(review),
          ],
        ],
      ),
    );
  }

  /// Экран со всеми отзывами товара.
  ///
  /// Оценку и число отзывов передаём готовыми: их посчитал сервер по всем
  /// отзывам сразу, а считать среднее по первой странице значит показать на
  /// двух экранах разные числа для одного товара.
  Future<void> _openAllReviews(ProductItem product) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ProductReviewsScreen(
          productId: product.id,
          productName: product.name,
          rating: product.rating,
          reviewsCount: product.reviewsCount,
        ),
      ),
    );
  }

  /// Нажатие по звезде.
  ///
  /// Отказ объясняем ЗДЕСЬ и словами сервера: правило «отзыв оставляет только
  /// тот, кто купил» живёт на сервере, и переписывать его текст в приложении
  /// значит однажды сказать человеку не то, за что его на самом деле не
  /// пустили.
  Future<void> _onReviewStarTap(ProductItem product, int rating) async {
    if (!product.canReview) {
      SnackBarHelper.showWarning(
        context,
        product.reviewNotAllowed ??
            'Отзыв можно оставить после того, как заберёте заказ с этим товаром',
      );

      return;
    }

    setState(() => _selectedStars = rating);

    await _openReviewDialog(product, rating: rating);

    if (!mounted) return;

    // Своя подсветка нужна только пока открыт диалог: после сохранения
    // карточка перечитана, и звёзды загорятся по настоящему отзыву.
    setState(() => _selectedStars = 0);
  }

  Widget _reviewTile(ProductReview review) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            for (var i = 1; i <= 5; i++)
              Icon(
                i <= review.rating ? Icons.star : Icons.star_border,
                color: const Color(0xFFF5B301),
                size: 15,
              ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                review.author.isEmpty ? 'Покупатель' : review.author,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 13),
              ),
            ),
            Text(
              review.shortDate,
              style: const TextStyle(color: textMuted, fontSize: 12),
            ),
          ],
        ),
        if (review.comment.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            review.comment,
            style: const TextStyle(color: textSecondary, fontSize: 13),
          ),
        ],
      ],
    );
  }

  Future<void> _openReviewDialog(ProductItem product, {int rating = 0}) async {
    final saved = await showProductReviewDialog(
      context: context,
      productId: product.id,
      title: product.name,
      existing: product.myReview,
      initialRating: rating,
    );

    // Перечитываем карточку целиком: после отзыва меняется не только список,
    // но и оценка, и подпись кнопки.
    if (saved == true && mounted) await _load();
  }

  /// Характеристики товара.
  ///
  /// Название слева, значение справа: так их читают глазами, сравнивая два
  /// товара. Набор полей задаётся в админке на раздел, поэтому рисуем то,
  /// что пришло, и ничего не подписываем от себя.
  /// «Этот товар покупают на месте».
  ///
  /// Текст берём с сервера: одна и та же фраза нужна сайту, приложению и
  /// админке, и написанная в трёх местах она разойдётся. Свой запасной
  /// вариант оставлен на случай старого сервера, который поле не присылает.
  /// Подпись вместо кнопки у собственного товара.
  /// Подпись у собственного товара.
  ///
  /// ЖИВЁТ В СПИСКЕ, А НЕ ВНИЗУ ЭКРАНА (правка 20.11.2026). Закреплённой она
  /// занимала место на каждом экране прокрутки, а сказать это достаточно
  /// один раз, в конце карточки. Внизу закреплены только кнопки связи с
  /// продавцом: они нужны в любой момент.
  Widget _buildOwnNotice() {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: formBackground,
          borderRadius: BorderRadius.circular(10),
        ),
        child: const Row(
          children: [
            Icon(Icons.storefront_outlined, color: textSecondary, size: 20),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Это ваш товар. Покупать в собственной точке нельзя.',
                style: TextStyle(color: Colors.white, fontSize: 14),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Объяснение, почему товар не заказывают через приложение.
  ///
  /// ЖИВЁТ В СПИСКЕ, А НЕ ВНИЗУ ЭКРАНА (правка 20.11.2026): текст длинный, и
  /// закреплённым он съедал нижнюю треть экрана на всём протяжении
  /// карточки.
  Widget _buildOfflineNotice(ProductItem product) {
    final shopName = product.shop?.name;

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: formBackground,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.storefront_outlined,
                    color: textSecondary, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    product.orderNotice ??
                        'Этот товар не заказывают через сайт или приложение: '
                            'оплата и получение на месте, у продавца.',
                    style: const TextStyle(color: Colors.white, fontSize: 14),
                  ),
                ),
              ],
            ),
            if (shopName != null && shopName.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'Точка: $shopName',
                style: const TextStyle(color: textSecondary, fontSize: 13),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildAttributes(ProductItem product) {
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Характеристики',
            style: TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          ...product.attributes.map(_attributeLine),
        ],
      ),
    );
  }

  /// Строка характеристики: «Название: значение».
  ///
  /// БЫЛО ДВЕ КОЛОНКИ, НАЗВАНИЕ СЛЕВА И ЗНАЧЕНИЕ ПО ПРАВОМУ КРАЮ (03.11.2026).
  /// На коротких значениях между ними зияла пустота в половину экрана, а на
  /// длинных, вроде семи типов конструкции через запятую, правый столбец
  /// ломался на четыре строки и выглядел оторванным от названия. В
  /// объявлениях такой же блок всегда был одной строкой с двоеточием, и
  /// два экрана выглядели из разных приложений.
  ///
  /// Теперь это один абзац: название серым, значение белым, перенос по всей
  /// ширине карточки.
  Widget _attributeLine(ProductAttribute attribute) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '${attribute.title}: ',
              style: const TextStyle(color: textSecondary, fontSize: 14),
            ),
            TextSpan(
              text: '${attribute.value}',
              style: const TextStyle(color: Colors.white, fontSize: 14),
            ),
          ],
        ),
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════════
  //  Вид «из заказа» (17.09.2026)
  // ══════════════════════════════════════════════════════════════════
  //
  // Тот же товар и тот же экран, но собранный под другой вопрос. В каталоге
  // человек выбирает и ему нужны размеры, остаток и корзина. Из своего заказа
  // он приходит посмотреть, ЧТО он купил и У КОГО, поэтому наверху дата и
  // артикул, а ниже продавец, жалоба и похожие предложения.

  Widget _buildOrderBody(ProductItem product, List<String> images) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        if (images.isNotEmpty) _buildGallery(images),
        const SizedBox(height: 12),
        _orderHeadCard(product),
        // Из какой категории товар (30.09.2026).
        if ((product.categoryPath ?? '').trim().isNotEmpty) ...[
          const SizedBox(height: 12),
          _categoryCard(product.categoryPath!),
        ],
        if (images.length > 1) ...[
          const SizedBox(height: 12),
          _thumbsRow(images),
        ],
        if (product.attributes.isNotEmpty) ...[
          const SizedBox(height: 12),
          _orderAttributes(product),
        ],
        if ((product.description ?? '').trim().isNotEmpty) ...[
          const SizedBox(height: 12),
          _orderDescription(product),
        ],
        if (_shopOf(product) != null) ...[
          const SizedBox(height: 12),
          _orderShopCard(_shopOf(product)!),
        ],
        const SizedBox(height: 12),
        _complaintCard(product),
        const SizedBox(height: 16),
        _similarBlock(),
      ],
    );
  }

  /// Категория товара одной строкой.
  Widget _categoryCard(String path) {
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Категория',
            style: TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            path,
            style: const TextStyle(color: Colors.white, fontSize: 14, height: 1.35),
          ),
        ],
      ),
    );
  }

  /// Дата, артикул, название, цена и оценка звёздами.
  Widget _orderHeadCard(ProductItem product) {
    final date = product.date.trim();
    final sku = (product.sku ?? '').trim();

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          /*
           * АРТИКУЛ (задача 126, 18.12.2026).
           *
           * Их тут два, и путать их нельзя. Наш, вида Т1330, по нему товар
           * находится в любом нашем поиске. И артикул продавца, тот, что
           * магазин ведёт у себя: по нему тоже ищем, но он есть не у всех.
           */
          Row(
            children: [
              Expanded(
                child: Text(
                  date,
                  style: const TextStyle(color: textSecondary, fontSize: 13),
                ),
              ),
              Text(
                'Артикул: ${Artikul.tovara(product.id)}',
                style: const TextStyle(color: textSecondary, fontSize: 13),
              ),
            ],
          ),
          if (sku.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                'Артикул продавца: $sku',
                style: const TextStyle(color: textMuted, fontSize: 12),
              ),
            ),
          const SizedBox(height: 8),
          Text(
            product.name,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 17,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            // Цена ВЫБРАННОГО варианта, как и в каталоге: у 46-го и 54-го она
            // бывает разной.
            _variant?.priceLabel ?? product.priceLabel,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            'Оценка',
            style: TextStyle(color: textSecondary, fontSize: 13),
          ),
          const SizedBox(height: 4),
          _stars(product.rating, size: 24),
        ],
      ),
    );
  }

  /// Звёзды по оценке. Пустая оценка это не ноль, а «ещё никто не оценил»,
  /// поэтому звёзды тогда серые, а не закрашенные наполовину.
  Widget _stars(double? rating, {double size = 16}) {
    final value = rating ?? 0;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(5, (index) {
        final filled = value >= index + 0.5;

        return Padding(
          padding: const EdgeInsets.only(right: 3),
          child: Icon(
            filled ? Icons.star : Icons.star_border,
            color: filled ? const Color(0xFFFFB800) : textMuted,
            size: size,
          ),
        );
      }),
    );
  }

  /// Ряд миниатюр под галереей. Нажатие листает саму галерею, а не открывает
  /// картинку отдельно: человек ждёт, что большая картинка сменится.
  Widget _thumbsRow(List<String> images) {
    return _card(
      child: SizedBox(
        height: 74,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: images.length,
          separatorBuilder: (_, __) => const SizedBox(width: 10),
          itemBuilder: (_, index) {
            final isCurrent = index == _currentImage;

            return GestureDetector(
              onTap: () {
                _pageController.animateToPage(
                  index,
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOut,
                );
              },
              child: Container(
                width: 74,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: isCurrent ? activeIconColor : Colors.transparent,
                    width: 1.6,
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(7),
                  child: Image.network(
                    images[index],
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Container(
                      color: primaryBackground,
                      child: const Icon(
                        Icons.image_not_supported_outlined,
                        color: textMuted,
                        size: 20,
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  /// Характеристики, свёрнутые до пяти строк.
  Widget _orderAttributes(ProductItem product) {
    final all = product.attributes;
    final visible = _attributesExpanded || all.length <= _shortAttributes
        ? all
        : all.take(_shortAttributes).toList();

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Характеристики',
            style: TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          ...visible.map(_attributeLine),
          if (all.length > _shortAttributes)
            _expandLink(
              _attributesExpanded ? 'Свернуть' : 'Все характеристики',
              _attributesExpanded,
              () => setState(() => _attributesExpanded = !_attributesExpanded),
            ),
        ],
      ),
    );
  }

  /// Описание, свёрнутое до нескольких строк.
  Widget _orderDescription(ProductItem product) {
    final text = product.description!.trim();

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Описание',
            style: TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            text,
            maxLines: _descriptionExpanded ? null : _shortDescriptionLines,
            overflow: _descriptionExpanded
                ? TextOverflow.visible
                : TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              height: 1.45,
            ),
          ),
          _expandLink(
            _descriptionExpanded ? 'Свернуть' : 'Все описание',
            _descriptionExpanded,
            () => setState(() => _descriptionExpanded = !_descriptionExpanded),
          ),
        ],
      ),
    );
  }

  Widget _expandLink(String title, bool expanded, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              style: const TextStyle(color: activeIconColor, fontSize: 14),
            ),
            const SizedBox(width: 4),
            Icon(
              expanded ? Icons.expand_less : Icons.expand_more,
              color: activeIconColor,
              size: 18,
            ),
          ],
        ),
      ),
    );
  }

  /// Магазин: логотип, название, год, оценка, подписка и две кнопки.
  Widget _orderShopCard(ShopBrief shop) {
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Магазин',
            style: TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _shopLogo(shop),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      shop.name,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if ((shop.since ?? '').isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          'На Лидле с ${shop.since}г',
                          style: const TextStyle(
                            color: textSecondary,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Row(
                        children: [
                          const Text(
                            'Оценка: ',
                            style: TextStyle(
                              color: textSecondary,
                              fontSize: 13,
                            ),
                          ),
                          const Icon(
                            Icons.star,
                            color: Color(0xFFFFB800),
                            size: 14,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            // Пусто, а не ноль: «нет оценок» и «оценка ноль»
                            // это разные вещи, и продавцу без отзывов нельзя
                            // рисовать худшую оценку.
                            shop.rating == null
                                ? 'нет оценок'
                                : shop.rating!.toStringAsFixed(1),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              _subscribeButton(shop),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => _writeSeller(shop),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    side: const BorderSide(color: Colors.white54),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: const Text(
                    'Написать продавцу',
                    style: TextStyle(color: Colors.white, fontSize: 14),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton(
                  onPressed: () => _openSeller(shop),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    side: const BorderSide(color: activeIconColor),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Все товары',
                        style: TextStyle(color: activeIconColor, fontSize: 14),
                      ),
                      SizedBox(width: 4),
                      Icon(
                        Icons.arrow_forward_ios,
                        color: activeIconColor,
                        size: 12,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _shopLogo(ShopBrief shop) {
    final image = (shop.image ?? '').trim();

    return ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: SizedBox(
        width: 56,
        height: 56,
        child: image.isEmpty
            ? _shopLogoFallback(shop)
            : Image.network(
                image,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => _shopLogoFallback(shop),
              ),
      ),
    );
  }

  /// Заглушка логотипа: первая буква названия. Чужую картинку сюда ставить
  /// нельзя, а пустой серый круг ничего не говорит.
  Widget _shopLogoFallback(ShopBrief shop) {
    final name = shop.name.trim();
    final letter = name.isEmpty ? '?' : name.substring(0, 1).toUpperCase();

    return Container(
      color: primaryBackground,
      alignment: Alignment.center,
      child: Text(
        letter,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 22,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _subscribeButton(ShopBrief shop) {
    if (shop.userId == null) return const SizedBox.shrink();

    if (_subscribing) {
      return const Padding(
        padding: EdgeInsets.only(left: 8, top: 4),
        child: SizedBox(
          width: 16,
          height: 16,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }

    return GestureDetector(
      onTap: () => _toggleSubscription(shop),
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.only(left: 8, top: 2),
        child: Text(
          shop.isWishlisted ? 'Вы подписаны' : 'Подписаться',
          style: TextStyle(
            color: shop.isWishlisted ? textSecondary : activeIconColor,
            fontSize: 14,
          ),
        ),
      ),
    );
  }

  /// Подписка на продавца.
  ///
  /// Отдельной ручки подписки в проекте нет: подписка это запись избранного с
  /// типом «пользователь», ровно та же, что на странице продавца. Поэтому и
  /// здесь те же два запроса, а не свой способ.
  Future<void> _toggleSubscription(ShopBrief shop) async {
    final token = TokenService.currentToken;

    if (token == null || token.isEmpty) {
      SnackBarHelper.showWarning(
        context,
        'Войдите в профиль, чтобы подписаться на магазин',
      );

      return;
    }

    setState(() => _subscribing = true);

    try {
      if (shop.isWishlisted && shop.wishlistId != null) {
        await ApiService.delete('/me/wishlist/destroy/${shop.wishlistId}');

        _applySubscription(isWishlisted: false, wishlistId: null);
      } else {
        final response = await ApiService.post(
          '/me/wishlist/add',
          {'user_id': shop.userId},
        );

        final id = response['wishlist_id'] ??
            (response['data'] is Map ? response['data']['wishlist_id'] : null);

        _applySubscription(
          isWishlisted: true,
          wishlistId: id is int ? id : int.tryParse('$id'),
        );
      }
    } catch (e) {
      if (mounted) {
        SnackBarHelper.showError(context, 'Не получилось. Попробуйте ещё раз');
      }
    } finally {
      if (mounted) setState(() => _subscribing = false);
    }
  }

  void _applySubscription({required bool isWishlisted, int? wishlistId}) {
    final shop = _shopOf(_product);

    if (shop == null || !mounted) return;

    // Меняем только точку, а не весь товар: подписка не меняет ни цены, ни
    // остатка, и пересобирать ради неё модель из тридцати полей незачем.
    setState(() {
      _shopOverride = shop.copyWithSubscription(
        isWishlisted: isWishlisted,
        wishlistId: wishlistId,
      );
    });
  }

  /// Чат с продавцом. Переписка остаётся одна, но сообщение помечается
  /// товаром (09.10.2026, задача 15): продавец должен видеть, с какой
  /// карточки к нему пришли, иначе первый его ответ это вопрос «о чём
  /// речь». Отдельную ветку под товар по-прежнему не заводим.
  void _writeSeller(ShopBrief shop) {
    final token = TokenService.currentToken;

    if (token == null || token.isEmpty) {
      SnackBarHelper.showWarning(
        context,
        'Войдите в профиль, чтобы написать продавцу',
      );

      return;
    }

    if (shop.userId == null) {
      SnackBarHelper.showWarning(context, 'Продавец недоступен');

      return;
    }

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ChatPage(
          message: Message(
            senderName: shop.name,
            senderAvatar: shop.image,
            lastMessageTime: 'сейчас',
            unreadCount: 0,
            isInternal: true,
            isCompany: false,
            userId: '${shop.userId}',
          ),
          sourceType: 'product',
          sourceId: _otkrytyiId,
        ),
      ),
    );
  }

  /// Телефоны продавца (правка 20.11.2026).
  ///
  /// ВХОД НЕ ТРЕБУЕТСЯ, как и на карточке объявления: человек нашёл товар и
  /// готов позвонить сейчас, а просьба завести профиль ровно в этот момент
  /// отсекает самых решительных. Контакты продавца и так открыты на сайте.
  Future<void> _callSeller(ShopBrief shop) async {
    final userId = shop.userId;

    if (userId == null) {
      SnackBarHelper.showWarning(context, 'Информация о продавце недоступна');

      return;
    }

    final phones = await ApiService.getUserPhones(userId: userId);

    if (!mounted) return;

    if (phones.isEmpty) {
      SnackBarHelper.showInfo(context, 'Номера телефонов не найдены');

      return;
    }

    await showDialog(
      context: context,
      builder: (_) => PhoneDialog(
        phoneNumbers: phones,
        // Номер товара, чтобы звонок засчитался (задача 94, 25.11.2026).
        // Раньше окно открывалось без него, и нажатие «Позвонить» на
        // товаре не считалось нигде.
        productId: _otkrytyiId,
        authToken: TokenService.currentToken,
      ),
    );
  }

  /// Поделиться товаром из нижнего ряда.
  ///
  /// Тот же текст и та же ссылка, что в карточке «Поделиться товаром»: два
  /// разных текста об одном товаре сбивали бы с толку того, кому его
  /// переслали.
  Future<void> _shareProduct(ProductItem product) async {
    // Засчитываем репост (задача 94, 25.11.2026). Тот же счётчик, что у
    // кнопки в карточке «Поделиться товаром»: это одно и то же действие,
    // просто из двух мест.
    ApiService.shareProduct(product.id, token: TokenService.currentToken);

    /*
     * МОНЕТА ЗА РЕПОСТ (задача 132, 24.12.2026).
     *
     * Сервер отдаёт метку для ссылки и говорит, начислил ли монету. Метку
     * подставляем в ссылку: по ней считаются переходы, а переход это
     * вторая монета.
     *
     * Ответа ЖДЁМ, потому что метка нужна в самом тексте сообщения. Если
     * запрос не прошёл, делимся обычной ссылкой: человек уже нажал
     * «Поделиться», и отменять его действие из-за монеты неправильно.
     */
    final itog = await CoinsApi.podelilsya('product', product.id);

    final ssylka = _sSsylkoyMetka(_productUrl(product), itog?.kod);

    final tekst = '${product.name}\n'
        'Цена: ${product.priceLabel}\n\n'
        'Присоединяйся к LIDLE!\n'
        '$ssylka';

    if (!mounted) return;

    /*
     * СВОЁ ОКНО ВМЕСТО СИСТЕМНОГО (задача 133, 29.12.2026).
     *
     * Сверху те, кому можно отправить прямо в Лидле: переписки и знакомые
     * из телефонной книги. У них карточка придёт не ссылкой, а карточкой с
     * фотографией и ценой. Под чертой внешние приложения, как было.
     */
    await OknoPodelitsya.pokazat(
      context,
      tekst: tekst,
      // Внутрь Лидле только название: карточку собеседник и так увидит
      // целиком, с фотографией и ценой.
      tekstVnutr: product.name,
      ssylka: ssylka,
      vidKartochki: 'product',
      kartochkaId: product.id,
    );

    if (!mounted) return;

    // Монета показывается ПОСЛЕ окна отправки: иначе человек увидит её
    // за чужим окном и не поймёт, что произошло.
    if (itog != null && itog.nachisleno > 0) {
      pokazatMonetuVKoshelek(context, skolko: itog.nachisleno);
    } else {
      // Монеты не было: объясняем, если человеку есть что знать.
      skazatProMonetu(context, itog);
    }
  }

  /// Добавить метку к ссылке.
  ///
  /// Метка короткая и номера человека не содержит: ссылка уходит в чужие
  /// руки. Пустая метка означает, что сервер не ответил, и тогда ссылка
  /// остаётся обычной.
  String _sSsylkoyMetka(String ssylka, String? metka) {
    if (metka == null || metka.isEmpty) return ssylka;

    final razdelitel = ssylka.contains('?') ? '&' : '?';

    return '$ssylka${razdelitel}l=$metka';
  }

  /// Закреплённый ряд связи с продавцом (правка 20.11.2026).
  ///
  /// ЗАЧЕМ ОН НА ТОВАРЕ. У объявления такой ряд есть давно, и человек к нему
  /// привык: у товара вопросы к продавцу те же, про размер, состояние и
  /// сроки, а спросить было негде, кроме как уйти на страницу продавца.
  ///
  /// РЯД ЗАКРЕПЛЁН ВНИЗУ, а не стоит в списке: значок в шапке уезжает при
  /// прокрутке, и к середине длинной карточки связаться с продавцом уже
  /// нечем.
  Widget _buildContactRow(ProductItem product) {
    final shop = product.shop;

    if (shop?.userId == null) return const SizedBox.shrink();

    /*
     * ОТСТУП СНИЗУ КАК НА КАРТОЧКЕ ОБЪЯВЛЕНИЯ, пятьдесят точек (правка
     * 20.11.2026). Там этот ряд закреплён именно так, и человек привык к
     * его месту на экране; прижатый к самому краю он выглядел чужим.
     *
     * Когда под рядом идёт кнопка корзины, отступ маленький: большой
     * оставил бы дыру между двумя рядами, а нижний край держит уже сама
     * кнопка, у неё свой отступ и своя безопасная зона.
     *
     * ВАЖНО, ЧТО СЧИТАЕТСЯ ЗДЕСЬ (правка 30.11.2026). Раньше условие было
     * «товар можно заказать», и этого хватало: ряд корзины рисовался
     * всегда. Теперь корзина живёт в блоке «В наличии», а нижний ряд
     * остался только в виде «из заказа», и ряд связи на обычном экране
     * товара оказался прижат к самому краю. Поэтому условие совпадает с
     * тем, при котором нижний ряд рисуется на самом деле.
     */
    final estKorzina = widget.fromOrder && product.canOrder && !product.isOwn;

    return Padding(
      padding: EdgeInsets.fromLTRB(25, 0, 25, estKorzina ? 8 : 50),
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
              onTap: () => _callSeller(shop!),
              child: Container(
                height: 43,
                decoration: BoxDecoration(
                  color: const Color(0xFF19D849),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Center(
                  child: Text(
                    'Позвонить',
                    style: TextStyle(color: Colors.white, fontSize: 16),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: GestureDetector(
              onTap: () => _writeSeller(shop!),
              child: Container(
                height: 43,
                decoration: BoxDecoration(
                  color: Colors.blue,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Center(
                  child: Text(
                    'Написать',
                    style: TextStyle(color: Colors.white, fontSize: 16),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          ShareActionButton(onTap: () => _shareProduct(product)),
            ],
          ),
        ],
      ),
    );
  }

  void _openSeller(ShopBrief shop) {
    if (shop.userId == null) {
      SnackBarHelper.showWarning(context, 'Продавец недоступен');

      return;
    }

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SellerProfileScreen(
          sellerName: shop.name,
          sellerAvatar:
              const AssetImage('assets/profile_dashboard/default-photo.svg'),
          sellerAvatarUrl: shop.image,
          userId: '${shop.userId}',
        ),
      ),
    );
  }

  Widget _complaintCard(ProductItem product) {
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Оставить жалобу на товар',
            style: TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          // «правил» выделено синим, как в макете. Пока это только выделение:
          // экрана с правилами в приложении нет, и вести с него некуда.
          // Когда правила появятся, здесь добавится переход, и текст менять не
          // придётся.
          const Text.rich(
            TextSpan(
              style: TextStyle(
                color: textSecondary,
                fontSize: 14,
                height: 1.35,
              ),
              children: [
                TextSpan(
                  text: 'Вы можете оставить жалобу на товар в случае '
                      'нарушения ',
                ),
                TextSpan(
                  text: 'правил',
                  style: TextStyle(color: activeIconColor),
                ),
                TextSpan(text: '.'),
              ],
            ),
          ),
          const SizedBox(height: 10),
          GestureDetector(
            onTap: () => showDialog<bool>(
              context: context,
              builder: (_) => ReportProductDialog(productId: product.id),
            ),
            behavior: HitTestBehavior.opaque,
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Пожаловаться',
                  style: TextStyle(color: Color(0xFFE05B5B), fontSize: 15),
                ),
                SizedBox(width: 4),
                Icon(
                  Icons.arrow_forward_ios,
                  color: Color(0xFFE05B5B),
                  size: 12,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Похожие предложения.
  ///
  /// Пустой блок не рисуем вовсе: заголовок над пустым местом выглядит как
  /// не загрузившийся экран.
  Widget _similarBlock() {
    if (_similarLoading && _similar.isEmpty) {
      return const SizedBox(
        height: 60,
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }

    if (_similar.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Похожие предложения',
          style: TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 10),
        // Сеткой по два в ряд, а не каруселью (правка заказчика 17.09.2026):
        // в карусели видно две карточки и надо догадаться, что её листают, а
        // сеткой человек листает экран, как везде.
        //
        // Своей прокрутки у сетки нет: она часть общего списка экрана, и
        // вложенная прокрутка внутри прокрутки означала бы две полосы,
        // которые перехватывают палец друг у друга.
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.zero,
          itemCount: _similar.length,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            crossAxisSpacing: 12,
            mainAxisSpacing: 14,
            childAspectRatio: 0.62,
          ),
          itemBuilder: (_, index) => _similarCard(_similar[index]),
        ),
      ],
    );
  }

  Widget _similarCard(ProductItem item) {
    final image = item.image ?? (item.images.isEmpty ? null : item.images.first);

    return GestureDetector(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          // Открываем в ТОМ ЖЕ виде: человек листает похожие одно за другим, и
          // менять вид на полпути значит менять правила игры на ходу.
          builder: (_) => ProductDetailsScreen(
            productId: item.id,
            fromOrder: true,
          ),
        ),
      ),
      // Размеры задаёт сетка. Картинка занимает ВСЁ оставшееся место, а
      // подписи стоят снизу: у товара с длинным названием иначе поехала бы
      // разметка, а так сжимается картинка.
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: image == null
                        ? Container(
                            color: secondaryBackground,
                            child: const Icon(
                              Icons.image_not_supported_outlined,
                              color: textMuted,
                              size: 28,
                            ),
                          )
                        : Image.network(
                            image,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Container(
                              color: secondaryBackground,
                              child: const Icon(
                                Icons.image_not_supported_outlined,
                                color: textMuted,
                                size: 28,
                              ),
                            ),
                          ),
                  ),
                ),
                Positioned(
                  right: 6,
                  top: 6,
                  child: _SimilarFavorite(productId: item.id),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(
            item.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontSize: 14),
          ),
          if ((item.shop?.name ?? '').isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                item.shop!.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: textSecondary, fontSize: 13),
              ),
            ),
          const SizedBox(height: 4),
          Text(
            item.priceLabel,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGallery(List<String> images) {
    // Видео ВТОРЫМ слайдом (19.10.2026, задача 10).
    //
    // Первой остаётся та же фотография, что человек видел в ленте, а ролик
    // идёт сразу следом: соседняя страница строится заранее, поэтому плеер
    // успевает подгрузиться, пока человек смотрит первый снимок. Последним
    // ставить нельзя: до конца галереи долистывает меньшинство.
    final video = _product?.video;
    final hasVideo = video != null;

    // Всего слайдов: фотографии плюс видео, если оно есть.
    final total = images.length + (hasVideo ? 1 : 0);

    // Место видео: второе, а без фотографий единственное.
    final videoIndex = images.isEmpty ? 0 : 1;

    return Column(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: SizedBox(
            height: 280,
            child: PageView.builder(
              controller: _pageController,
              onPageChanged: (index) => setState(() => _currentImage = index),
              itemCount: total,

              // Соседняя страница строится заранее (19.10.2026): плеер
              // начинает грузиться, пока человек смотрит первый снимок.
              allowImplicitScrolling: true,
              itemBuilder: (context, index) {
                if (hasVideo && index == videoIndex) {
                  return VideoReviewSlide(
                    video: video,
                    // Чем закрыть место, пока плеер грузится, и что показать
                    // там, где встроить нельзя.
                    fallbackImage: images.isEmpty ? null : images.first,
                    // Играть начинаем, когда слайд открыт, а не когда он
                    // построен в запас.
                    active: _currentImage == index,
                  );
                }

                final image = images[
                  hasVideo && index > videoIndex ? index - 1 : index
                ];

                return Image.network(
                  image,
                  fit: BoxFit.cover,
                  errorBuilder: (context, error, stack) => Container(
                    color: secondaryBackground,
                    alignment: Alignment.center,
                    child: const Icon(Icons.image_not_supported_outlined,
                        color: textMuted, size: 40),
                  ),
                );
              },
            ),
          ),
        ),
        if (total > 1) ...[
          // Точки ближе к снимку (просьба заказчика 26.11.2026): было
          // восемь точек воздуха, стало четыре. Так же сделано на карточке
          // объявления.
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(
              total,
              (index) => Container(
                width: 8,
                height: 8,
                margin: const EdgeInsets.symmetric(horizontal: 3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: index == _currentImage ? activeIconColor : textMuted,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildStock(ProductItem product) {
    // Остаток берём у выбранного варианта: у красной 46-го он свой, и остаток
    // модели здесь ничего не значит.
    if (!_canBuy) {
      return _card(
        child: Text(
          product.hasVariants && _variant != null
              ? 'Этого варианта сейчас нет'
              : 'Нет в наличии',
          style: const TextStyle(color: textMuted, fontSize: 15),
        ),
      );
    }

    /*
     * КЛАДЁМ В КОРЗИНУ ПРЯМО ОТСЮДА (правка заказчика 30.11.2026).
     *
     * Раньше тут был только счётчик «сколько положить», а сама кнопка
     * стояла широкой полосой внизу экрана. Заказчик попросил полосу убрать,
     * и место для тележки нашлось ровно здесь: человек в этом блоке и так
     * выбирает количество, класть в корзину логично тут же, не переводя
     * взгляд вниз.
     *
     * СЧЁТЧИК ТЕПЕРЬ ОДИН НА ЭКРАН. Пока товара в корзине нет, он
     * показывает «сколько положу». Как только товар там оказался, тот же
     * счётчик меняет количество УЖЕ В КОРЗИНЕ, а строка слева говорит об
     * этом словами. Двух счётчиков, отвечающих за одно число, на экране
     * больше нет, и вопроса «какой из них настоящий» не возникает.
     */
    // У блока остатка поля меньше, чем у остальных карточек (15.12.2026):
    // он состоял почти целиком из воздуха вокруг строки и счётчика.
    return _card(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: ValueListenableBuilder<Map<int, int>>(
        valueListenable: CartService.quantities,
        builder: (context, quantities, _) {
          final inCart = quantities[_orderId] ?? 0;

          return Row(
            children: [
              // Именно Expanded, а не Flexible со `Spacer`: текст забирает
              // всё свободное место, и счётчик с тележкой всегда стоят у
              // правого края блока, при любой длине строки слева.
              Expanded(
                child: Text(
                  // Точное количество прячем, если товар приехал из учётной
                  // системы компании (задача 54, 04.11.2026): склад она
                  // светить не хочет. Заказать больше, чем есть, всё равно
                  // не выйдет, счётчик упирается в настоящий остаток, а
                  // сервер проверяет его ещё раз при оформлении.
                  inCart > 0
                      ? 'В корзине: $inCart шт.'
                      : (product.hideStock
                          ? 'В наличии'
                          : 'В наличии: $_availableStock шт.'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: inCart > 0 ? inCartGreen : Colors.white,
                    fontSize: 15,
                  ),
                ),
              ),
              if (inCart == 0) _stepper(product) else _cartStepper(inCart),
              const SizedBox(width: 10),
              _cartButton(inCart),
            ],
          );
        },
      ),
    );
  }

  /// Счётчик количества, уже лежащего в корзине.
  ///
  /// Меняет его СРАЗУ на сервере, а не «сколько положу при нажатии»: товар
  /// там уже есть, и второе число рядом с первым человек читать не обязан.
  Widget _cartStepper(int inCart) {
    return Row(
      children: [
        _stepButton(Icons.remove, !_isAdding, () => _setCartQuantity(inCart - 1)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Text(
            '$inCart',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        _stepButton(
          Icons.add,
          !_isAdding && inCart < _availableStock,
          () => _setCartQuantity(inCart + 1),
        ),
      ],
    );
  }

  /// Синяя тележка рядом со счётчиком: та же, что на карточке в ленте.
  ///
  /// ЗЕЛЕНЕЕТ, КОГДА ТОВАР УЖЕ В КОРЗИНЕ, и тогда ведёт в корзину, а не
  /// кладёт второй раз: так устроены маркетплейсы, к которым покупатель
  /// привык. Цвет здесь несёт смысл, а не украшает, он отличает «положить»
  /// от «уже лежит».
  Widget _cartButton(int inCart) {
    final inCartNow = inCart > 0;

    return GestureDetector(
      onTap: _isAdding ? null : (inCartNow ? _openCart : _addToCart),
      child: Container(
        // Высоту блока остатка задаёт именно эта кнопка, поэтому её
        // уменьшили вместе с полями карточки (15.12.2026).
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: inCartNow ? inCartGreen : activeIconColor,
          borderRadius: BorderRadius.circular(8),
        ),
        child: const Icon(
          Icons.shopping_cart_outlined,
          color: Colors.white,
          size: 20,
        ),
      ),
    );
  }

  /// Выбор цвета и размера.
  ///
  /// Цвета квадратиками, размеры кнопками — так их показывают везде, где
  /// человек уже покупал одежду, и объяснять ничего не приходится.
  ///
  /// Показываем ВСЕ цвета и размеры модели, а не только те, что есть в
  /// наличии: покупатель должен видеть, что 46-й бывает, просто кончился.
  /// Недоступное гасим и перечёркиваем.
  /*
   * ЛЕНТА КЛАСТЕРА (15.12.2026, просьба заказчика).
   *
   * Кластер это группа позиций продавца, «Куртки зима». Если в ней есть
   * другие товары, под строкой со счётчиками идёт ряд их фотографий, и
   * нажатие переключает карточку на выбранный товар, не открывая новый
   * экран.
   *
   * Ленты НЕТ вовсе, когда товар один или кластера у него нет: пустой ряд
   * занимал бы место ни за чем. Поэтому проверяем длину, а не только
   * пустоту.
   *
   * Подписей под фотографиями нет сознательно, так просил заказчик. Текущий
   * товар обведён рамкой, иначе человек теряет, где он сейчас.
   */
  Widget _lentaKlastera(ProductItem product) {
    final tovary = product.clusterProducts;

    if (tovary.length < 2) return const SizedBox.shrink();

    /*
     * ДО ПЯТИ ШТУК СТОЯТ В РЯД, ДАЛЬШЕ КАРУСЕЛЬ (15.12.2026).
     *
     * Пока товаров немного, ряд раздвигается на всю ширину: крайние по
     * краям экрана, остальные поровну между ними. Прижатые влево квадратики
     * на широком экране выглядели брошенными.
     *
     * Шесть и больше в строку не влезают, и тогда это обычная прокрутка:
     * человек листает, как на витрине.
     */
    final vRyad = tovary.length <= 5;

    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: SizedBox(
        height: 64,
        child: vRyad
            ? Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: tovary.map(_plitkaKlastera).toList(),
              )
            : ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: tovary.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (context, index) =>
                    _plitkaKlastera(tovary[index]),
              ),
      ),
    );
  }

  /// Одна плитка ленты: фотография товара, у открытого рамка.
  Widget _plitkaKlastera(ClusterProduct tovar) {
    final tekushchiy = tovar.id == _otkrytyiId;

    return GestureDetector(
      onTap: tekushchiy || _peregruzhaem
          ? null
          : () => _otkrytTovarKlastera(tovar.id),
      child: Container(
        width: 64,
        height: 64,
        decoration: BoxDecoration(
          color: const Color(0xFF243241),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: tekushchiy ? activeIconColor : Colors.white12,
            width: tekushchiy ? 2 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: tovar.image == null
            ? const Icon(Icons.image_outlined, color: Colors.white24, size: 22)
            : Image.network(
                tovar.image!,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const Icon(
                  Icons.image_outlined,
                  color: Colors.white24,
                  size: 22,
                ),
              ),
      ),
    );
  }

  /// Переключить карточку на другой товар кластера.
  ///
  /// Экран не открываем заново: человек остаётся на той же странице, просто
  /// её содержимое перечитывается по выбранному товару. Поэтому сбрасываем
  /// и выбранный вариант, и поправку избранного: они были про прошлый товар.
  Future<void> _otkrytTovarKlastera(int id) async {
    /*
     * ПЕРЕКЛЮЧАЕМ БЕЗ МИГАНИЯ (15.12.2026, просьба заказчика).
     *
     * Так было: карточка обнулялась и показывала крутилку на весь экран,
     * то есть человек на секунду терял всё, что видел. Теперь прежний товар
     * остаётся на экране, пока грузится новый, и в нужный момент данные
     * просто подменяются. Рамка в ленте переезжает сразу, чтобы нажатие
     * чувствовалось.
     */
    setState(() {
      _otkrytyiId = id;
      _peregruzhaem = true;
    });

    final product = await ProductsService.details(id);

    if (!mounted) return;

    // Человек успел нажать на соседний товар: этот ответ уже не нужен,
    // иначе на экране окажется не то, что он выбрал последним.
    if (_otkrytyiId != id) return;

    setState(() {
      _peregruzhaem = false;
      _favoritesDelta = 0;
      _responded = false;

      if (product == null) return;

      _product = product;
      _variantId = null;

      // Как и при обычном открытии: сразу выбираем первый доступный
      // вариант, иначе цена показывается «от», а кнопка гаснет.
      final variants = product.variants;

      if (variants.isNotEmpty) {
        final first = variants.firstWhere(
          (variant) => variant.isAvailable && variant.inStock,
          orElse: () => variants.first,
        );

        _variantId = first.id;
      }
    });

    // Переход по товару считается так же, как при обычном открытии карточки.
    ApiService.saveProductClick(id, token: TokenService.currentToken);
  }

  Widget _buildVariants(ProductItem product) {
    final colors = <int, ProductVariant>{};
    final sizes = <int, ProductVariant>{};

    for (final variant in product.variants) {
      final colorId = variant.colorId;
      final sizeId = variant.dimensionId;

      if (colorId != null) colors.putIfAbsent(colorId, () => variant);
      if (sizeId != null) sizes.putIfAbsent(sizeId, () => variant);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Цвет у товара ОДИН: зелёная куртка это другой товар, а не другой
        // вариант этого (решение заказчика 14.09.2026). Поэтому при одном
        // цвете рисуем строку словом, а не квадратик, который некуда
        // переключать. Несколько цветов остались возможны у товаров, заведённых
        // до этого решения, и для них выбор работает по-прежнему.
        if (colors.length == 1) ...[
          Row(
            children: [
              const Text(
                'Цвет: ',
                style: TextStyle(color: textSecondary, fontSize: 14),
              ),
              if (_hex(colors.values.first.colorCode) != null) ...[
                Container(
                  width: 18,
                  height: 18,
                  decoration: BoxDecoration(
                    color: _hex(colors.values.first.colorCode),
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(color: Colors.white24),
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Text(
                colors.values.first.colorName ?? '',
                style: const TextStyle(color: Colors.white, fontSize: 14),
              ),
            ],
          ),
        ] else if (colors.length > 1) ...[
          Text(
            _variant?.colorName == null
                ? 'Цвет'
                : 'Цвет: ${_variant!.colorName}',
            style: const TextStyle(color: textSecondary, fontSize: 14),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: colors.entries
                .map((entry) => _colorChip(entry.key, entry.value))
                .toList(),
          ),
        ],

        if (sizes.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            _variant?.dimensionName == null
                ? 'Размер'
                : 'Размер: ${_variant!.dimensionName}',
            style: const TextStyle(color: textSecondary, fontSize: 14),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: sizes.entries
                .map((entry) => _sizeChip(product, entry.key, entry.value))
                .toList(),
          ),
        ],
      ],
    );
  }

  Widget _colorChip(int colorId, ProductVariant sample) {
    final selected = _variant?.colorId == colorId;
    final color = _hex(sample.colorCode);

    // Есть ли у этого цвета хоть один вариант в наличии. Если нет — цвет
    // гасим: нажать можно, но человек сразу видит, что брать нечего.
    final available = (_product?.variants ?? const <ProductVariant>[]).any(
      (variant) =>
          variant.colorId == colorId && variant.isAvailable && variant.inStock,
    );

    return GestureDetector(
      onTap: () => _pickColor(colorId),
      child: Opacity(
        opacity: available ? 1 : 0.4,
        child: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: color ?? secondaryBackground,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? activeIconColor : Colors.white24,
              width: selected ? 3 : 1,
            ),
          ),
          child: color == null
              ? const Icon(Icons.palette_outlined, color: textMuted, size: 18)
              : null,
        ),
      ),
    );
  }

  Widget _sizeChip(ProductItem product, int sizeId, ProductVariant sample) {
    final selected = _variant?.dimensionId == sizeId;
    final currentColor = _variant?.colorId;

    // Доступен ли этот размер В ВЫБРАННОМ ЦВЕТЕ. Именно так человек и
    // рассуждает: «зелёная есть, а зелёной 46-го нет».
    final available = product.variants.any(
      (variant) =>
          variant.dimensionId == sizeId &&
          (currentColor == null || variant.colorId == currentColor) &&
          variant.isAvailable &&
          variant.inStock,
    );

    return GestureDetector(
      onTap: () => _pickSize(sizeId),
      child: Container(
        // Уже и ниже прежнего (15.12.2026): размеры занимали полэкрана и
        // не помещались в одну строку.
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? activeIconColor : formBackground,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? activeIconColor : Colors.white24,
          ),
        ),
        child: Text(
          sample.dimensionName ?? '—',
          style: TextStyle(
            color: selected
                ? Colors.white
                : (available ? Colors.white : textMuted),
            fontSize: 14,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,

            // Перечёркнутый размер это «бывает, но сейчас нет». Спрятать его
            // значит заставить человека гадать, шьют ли такой вообще.
            decoration: available ? null : TextDecoration.lineThrough,
            decorationColor: textMuted,
          ),
        ),
      ),
    );
  }

  /// «#43A047» в цвет.
  Color? _hex(String? code) {
    final hex = (code ?? '').replaceFirst('#', '').trim();

    if (hex.length != 6) return null;

    final value = int.tryParse(hex, radix: 16);

    return value == null ? null : Color(0xFF000000 | value);
  }

  /// Счётчик ограничен остатком: предлагать взять больше, чем есть, значит
  /// обещать то, чего мы не выполним, а отказ придёт только при оформлении.
  Widget _stepper(ProductItem product) {
    return Row(
      children: [
        _stepButton(Icons.remove, _quantity > 1, () {
          setState(() => _quantity--);
        }),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Text(
            '$_quantity',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        _stepButton(Icons.add, _quantity < _availableStock, () {
          setState(() => _quantity++);
        }),
      ],
    );
  }

  Widget _stepButton(IconData icon, bool enabled, VoidCallback onTap) {
    return GestureDetector(
      onTap: enabled ? onTap : null,
      child: Container(
        width: 28,
        height: 28,
        decoration: BoxDecoration(
          color: secondaryBackground,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Icon(icon, color: enabled ? Colors.white : textMuted, size: 18),
      ),
    );
  }

  /// Ссылка на товар на сайте.
  ///
  /// Вид тот же, что у объявления (`/advertisements/{id}-{слаг}`), только
  /// раздел свой. ВНИМАНИЕ: адрес страницы товара на сайте нигде не записан,
  /// он выведен по образцу объявления — если сайт откроет товары по другому
  /// пути, править надо ЗДЕСЬ, одно место на весь экран.
  ///
  /// Слаг приходит с сервера. Нет слага — обходимся номером: ссылка с одним
  /// номером рабочая, просто некрасивая.
  String _productUrl(ProductItem product) {
    final base = '${AppConfig().websiteUrl}/products';
    final slug = product.slug ?? '';

    return slug.isEmpty ? '$base/${product.id}' : '$base/${product.id}-$slug';
  }

  /// «Поделиться товаром» (15.09.2026).
  ///
  /// Тот же блок, что на карточке объявления: заголовок с шевроном, ряд
  /// иконок соцсетей и кнопка системного окна «Поделиться». Иконки видны
  /// всегда, свёрнут только поясняющий текст.
  ///
  /// Кнопки с QR-кодом здесь нет: экран с кодом написан под объявление и
  /// принимает его номер. Товарам такой же нужен отдельно, и делать вид, что
  /// он уже есть, значит показать кнопку, которая откроет чужую страницу.
  Widget _buildShareCard(ProductItem product) {
    // Нужна ряду значков соцсетей ниже.
    final url = _productUrl(product);

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: formBackground,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => setState(() => _shareExpanded = !_shareExpanded),
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
              child: Row(
                children: [
                  const Text(
                    'Поделиться товаром',
                    style: TextStyle(
                      color: textPrimary,
                      fontSize: 16,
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
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
            child: ShareIconsRow(
              url: url,
              text: product.name,
              // Нажатие на значок соцсети тоже репост (задача 94,
              // 25.11.2026).
              onShared: () => ApiService.shareProduct(
                product.id,
                token: TokenService.currentToken,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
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
                /*
                 * ТОТ ЖЕ МЕТОД, ЧТО У ЗНАЧКА В ШАПКЕ (задача 133,
                 * 30.12.2026).
                 *
                 * Раньше кнопка открывала системное окно, а значок своё:
                 * одно действие вело себя двумя разными способами, в
                 * зависимости от того, куда человек нажал. Счётчик репоста
                 * и монета за него тоже внутри метода, поэтому здесь их
                 * больше нет: иначе засчитывалось бы дважды.
                 */
                onPressed: () => _shareProduct(product),
                icon: const Icon(Icons.share, color: Colors.white, size: 18),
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
          if (_shareExpanded)
            const Padding(
              padding: EdgeInsets.fromLTRB(14, 0, 14, 14),
              child: Text(
                'Отправьте ссылку друзьям или в соцсети удобным для вас способом',
                style: TextStyle(
                  color: textSecondary,
                  fontSize: 14,
                  height: 1.35,
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// «Все объявления и товары продавца» (15.09.2026).
  ///
  /// Вид и поведение те же, что у такой же кнопки на карточке объявления:
  /// человек уже видел её там, и вторая, устроенная по-своему, заставила бы
  /// его разбираться заново.
  ///
  /// Имя продавца берём у точки, а не у профиля: профиль приедет на самой
  /// странице продавца, а пока её ещё нет, название точки — самое честное,
  /// что мы можем написать. Аватарку не передаём вовсе: карточка товара её не
  /// знает, а страница продавца сама показывает заглушку и грузит настоящую.
  Widget _buildSellerButton(ShopBrief shop) {
    return GestureDetector(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => SellerProfileScreen(
            sellerName: shop.name,
            sellerAvatar:
                const AssetImage('assets/profile_dashboard/default-photo.svg'),
            userId: '${shop.userId}',
          ),
        ),
      ),
      child: Container(
        height: 47,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: activeIconColor),
        ),
        child: const Center(
          child: Text(
            'Все объявления и товары продавца',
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

  Widget _buildShop(ShopBrief shop, MapPoint? point) {
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Где забрать',
            style: TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            shop.name,
            style: const TextStyle(color: Colors.white, fontSize: 15),
          ),
          if (shop.address != null && shop.address!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              shop.address!,
              style: const TextStyle(color: textSecondary, fontSize: 14),
            ),
          ],
          /*
           * КАРТА ТУТ ЖЕ, ПОД АДРЕСОМ (задача 71, 27.11.2026).
           *
           * У товара своего адреса нет: он лежит в точке продаж, и человек
           * поедет именно туда. Поэтому карта встраивается в блок «Где
           * забрать», а не отдельной карточкой: адрес и место на карте это
           * один и тот же ответ на один и тот же вопрос.
           *
           * Если у магазина координат ещё нет, виджет возвращает пустоту и
           * блок остаётся прежним.
           */
          if (point != null) ...[
            const SizedBox(height: 10),
            LocationMapCard(
              point: point,
              address: shop.address ?? '',
              showTitle: false,
              // Адрес стоит строкой выше, в этой же карточке.
              showAddress: false,
              // Нажатие открывает карту этой компании (задача 103).
              kartaVydachi: true,
              ownerId: shop.userId,
            ),
          ],
          const SizedBox(height: 6),
          const Text(
            'Доставки нет: заказ забирают в точке по коду получения.',
            style: TextStyle(color: textMuted, fontSize: 13),
          ),
        ],
      ),
    );
  }

  /// Кнопка «Откликнуться» (09.10.2026, задача 15).
  ///
  /// Своё состояние держим в поле экрана: после отправки кнопка гаснет, и
  /// перезагружать ради этого всю карточку незачем. Второй отклик на тот же
  /// товар сервер не примет.
  Widget _buildRespondButton(ProductItem product) {
    final sent = _responded || product.isResponded;

    if (sent) {
      return Container(
        height: 47,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.white24),
        ),
        child: const Center(
          child: Text(
            'Вы уже откликнулись',
            style: TextStyle(color: Colors.white54, fontSize: 14),
          ),
        ),
      );
    }

    return GestureDetector(
      onTap: () async {
        final ok = await showDialog<bool>(
          context: context,
          builder: (_) => ResponseDialog(
            advertId: product.id,
            advertTitle: product.name,
            targetType: 'product',
          ),
        );

        if (ok == true && mounted) {
          setState(() => _responded = true);
        }
      },
      child: Container(
        height: 47,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: activeIconColor),
        ),
        child: const Center(
          child: Text(
            'Откликнуться',
            style: TextStyle(color: activeIconColor, fontSize: 14),
          ),
        ),
      ),
    );
  }

  Widget _buildBottomBar(ProductItem product) {
    // Раздел без атрибута оплаты не заказывается вовсе, и свой товар не
    // покупают. Кнопку не рисуем: нажать её всё равно нельзя, сервер
    // откажет при оформлении, и человек решит, что сломалось приложение.
    //
    // Объяснение при этом стоит не здесь, а в конце карточки, рядом с
    // отзывами: закреплённым оно занимало нижнюю треть экрана на всём
    // протяжении прокрутки (правка 20.11.2026).
    if (!product.canOrder || product.isOwn) {
      return const SizedBox.shrink();
    }

    /*
     * ШИРОКОЙ КНОПКИ «В КОРЗИНУ» ВНИЗУ БОЛЬШЕ НЕТ (правка заказчика
     * 30.11.2026).
     *
     * Она занимала целую полосу под рядом связи и выглядела несуразно:
     * две полосы кнопок подряд на каждом экране товара. Положить в корзину
     * теперь можно синей тележкой в блоке «В наличии», там же, где человек
     * выбирает количество.
     *
     * В виде «из заказа» нижний ряд остаётся: там рядом с корзиной стоит
     * «В избранное», человек смотрит на уже купленную вещь, и этот ряд
     * решает другую задачу.
     */
    if (!widget.fromOrder) {
      return const SizedBox.shrink();
    }

    final canBuy = _canBuy;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(25, 8, 25, 12),

        // Количество берём из ОБЩЕГО состояния корзины, а не из своего поля:
        // товар могли положить или убрать на другом экране, и собственная
        // память карточки разошлась бы с правдой.
        child: ValueListenableBuilder<Map<int, int>>(
          valueListenable: CartService.quantities,
          builder: (context, quantities, _) {
            final inCart = canBuy ? (quantities[_orderId] ?? 0) : 0;

            final cart = inCart == 0
                ? _buildAddButton(product, canBuy)
                : _buildInCartRow(inCart);

            // Из заказа рядом с корзиной стоит «В избранное»: человек смотрит
            // на уже купленную вещь, и чаще хочет отложить её на потом, чем
            // купить второй раз прямо сейчас.
            if (!widget.fromOrder) {
              return SizedBox(height: 50, child: cart);
            }

            return SizedBox(
              height: 50,
              child: Row(
                children: [
                  Expanded(child: _favoriteButton(product)),
                  const SizedBox(width: 10),
                  Expanded(child: cart),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  /// «В избранное» рядом с корзиной, в виде «из заказа».
  ///
  /// Состояние берём из общей памяти избранного, а не из своего поля: тот же
  /// товар виден и в ленте, и в похожих предложениях, и собственная память
  /// карточки разошлась бы с правдой.
  Widget _favoriteButton(ProductItem product) {
    return ValueListenableBuilder<Map<int, int?>>(
      valueListenable: ProductFavoritesService.items,
      builder: (context, _, __) {
        final isFavorite = ProductFavoritesService.isFavorite(product.id);

        return OutlinedButton(
          onPressed: () async {
            final error = await ProductFavoritesService.toggle(product.id);

            if (error != null && mounted) {
              SnackBarHelper.showError(context, error);
            }
          },
          style: OutlinedButton.styleFrom(
            side: const BorderSide(color: Colors.white54),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // Нажатие ловит сама кнопка: сердечко тут только показывает
              // и проигрывает заливку, когда состояние меняется.
              FavoriteHeart(
                key: const ValueKey('product-details-favorite-heart'),
                isFavorited: isFavorite,
                outlineColor: Colors.white,
                fillColor: const Color(0xFFE05B5B),
                size: 18,
                padding: EdgeInsets.zero,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  isFavorite ? 'В избранном' : 'В избранное',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// Кнопка «В корзину», пока товара в корзине нет.
  Widget _buildAddButton(ProductItem product, bool canBuy) {
    return ElevatedButton(
      style: ElevatedButton.styleFrom(
        backgroundColor: canBuy ? activeIconColor : secondaryBackground,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
        ),
      ),
      onPressed: canBuy && !_isAdding ? _addToCart : null,
      child: Text(
        // «В корзину», а не «Добавить в корзину» (15.09.2026, просьба
        // заказчика): короче и совпадает с надписью на карточке в ленте.
        canBuy
            ? 'В корзину'
            : (product.hasVariants ? 'Этого варианта нет' : 'Нет в наличии'),
        style: TextStyle(
          color: canBuy ? Colors.white : textMuted,
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  /// Товар уже в корзине: зелёная кнопка и счётчик справа (15.09.2026).
  ///
  /// Зелёный цвет здесь несёт смысл, а не украшает: он отличает «уже лежит» от
  /// «положить», и человек видит состояние, не читая надпись. Второе нажатие
  /// по зелёной кнопке ведёт В КОРЗИНУ, а не кладёт второй раз — так устроены
  /// маркетплейсы, к которым покупатель привык.
  Widget _buildInCartRow(int inCart) {
    // Кнопка и счётчик ровно пополам (15.09.2026, просьба заказчика). Оба
    // `Expanded`, а не кнопка на весь остаток и счётчик по содержимому: при
    // втором варианте ширина счётчика прыгала от числа — «1» и «10» дают
    // разную ширину, — и кнопка каждый раз меняла размер.
    return Row(
      children: [
        Expanded(
          child: SizedBox(
            height: 50,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: inCartGreen,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: _isAdding ? null : _openCart,
              child: const Text(
                'В корзине',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(child: _buildCartStepper(inCart)),
      ],
    );
  }

  /// Минус, количество, плюс — правее зелёной кнопки.
  ///
  /// Меняет количество СРАЗУ в корзине, а не «сколько положу, когда нажму»:
  /// товар уже лежит там, и второе число рядом с первым человек читать не
  /// обязан.
  Widget _buildCartStepper(int inCart) {
    return Container(
      height: 50,
      decoration: BoxDecoration(
        color: secondaryBackground,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          _cartStep(Icons.remove, () => _setCartQuantity(inCart - 1)),
          Expanded(
            child: Center(
              child: Text(
                '$inCart',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          _cartStep(
            Icons.add,
            // Больше остатка набрать не даём: отказ придёт только при
            // оформлении, а погасший плюс говорит о том же сразу.
            inCart < _availableStock
                ? () => _setCartQuantity(inCart + 1)
                : null,
          ),
        ],
      ),
    );
  }

  Widget _cartStep(IconData icon, VoidCallback? onTap) {
    final disabled = onTap == null || _isAdding;

    return GestureDetector(
      onTap: disabled ? null : onTap,
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        width: 42,
        height: 50,
        // Минус и плюс синим, число белым (15.09.2026, просьба заказчика).
        // Цвет тот же, что у всех остальных действий в приложении: так видно,
        // что нажимается именно знак, а число рядом просто показание.
        child: Icon(
          icon,
          size: 20,
          color: disabled ? textMuted : activeIconColor,
        ),
      ),
    );
  }

  /// Изменить количество уже лежащего в корзине товара.
  ///
  /// Ноль удаляет позицию: минус до единицы и упор в неё заставляют искать
  /// отдельную кнопку удаления, которой на этом экране нет.
  Future<void> _setCartQuantity(int quantity) async {
    if (_isAdding) return;

    setState(() => _isAdding = true);

    final result = quantity <= 0
        ? await CartService.remove(_orderId)
        : await CartService.setQuantity(_orderId, quantity);

    if (!mounted) return;

    setState(() => _isAdding = false);

    if (!result.isOk) SnackBarHelper.showError(context, result.error!);
  }

  /// Открыть корзину, отметив в ней ЭТОТ товар.
  ///
  /// Отметка обязательна (15.09.2026): человек пришёл в корзину из карточки
  /// конкретной вещи, и заставлять его искать её галочку среди прочих значит
  /// потерять покупку на ровном месте.
  Future<void> _openCart() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CartScreen(preselectedProductIds: {_orderId}),
      ),
    );

    if (!mounted) return;

    // Возвращаемся — перечитываем корзину: в ней могли поменять количество
    // или оформить заказ, и кнопка внизу обязана это показать.
    await CartService.sync();
  }

  Widget _card({required Widget child, EdgeInsetsGeometry? padding}) {
    return Container(
      padding: padding ?? const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: formBackground,
        borderRadius: BorderRadius.circular(8),
      ),
      child: child,
    );
  }
}

/// Сердечко на карточке похожего предложения.
///
/// Своим виджетом, а не полем экрана: состояние избранного общее на всё
/// приложение, и перерисовывать ради одного сердечка весь экран незачем.
class _SimilarFavorite extends StatelessWidget {
  final int productId;

  const _SimilarFavorite({required this.productId});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Map<int, int?>>(
      valueListenable: ProductFavoritesService.items,
      builder: (context, _, __) {
        final isFavorite = ProductFavoritesService.isFavorite(productId);

        return GestureDetector(
          onTap: () async {
            final error = await ProductFavoritesService.toggle(productId);

            if (error != null && context.mounted) {
              SnackBarHelper.showError(context, error);
            }
          },
          behavior: HitTestBehavior.opaque,
          child: Container(
            padding: const EdgeInsets.all(5),
            decoration: const BoxDecoration(
              color: Color(0xCC1E2831),
              shape: BoxShape.circle,
            ),
            // Нажатие ловит кружок целиком: он больше самой иконки, и
            // попадать по нему пальцем удобнее.
            child: FavoriteHeart(
              key: const ValueKey('product-photo-favorite-heart'),
              isFavorited: isFavorite,
              outlineColor: Colors.white,
              fillColor: const Color(0xFFE05B5B),
              size: 18,
              padding: EdgeInsets.zero,
            ),
          ),
        );
      },
    );
  }
}
