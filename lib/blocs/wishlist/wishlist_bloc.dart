// ============================================================
// "BLoC: Управление избранным (локальное + серверное)"
// ============================================================

import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:lidle/core/logger.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../hive_service.dart';
import '../../models/home_models.dart';
import '../../services/favorites_service.dart';
import '../../services/product_favorites_service.dart';
import '../../services/wishlist_service.dart';

part 'wishlist_event.dart';
part 'wishlist_state.dart';

class WishlistBloc extends Bloc<WishlistEvent, WishlistState> {
  // ── Внутренний кеш ──────────────────────────────────────────────────────

  /// ID избранных объявлений
  Set<int> _cachedWishlistIds = {};

  /// Полные данные объявлений (заполняются при загрузке с сервера).
  List<Listing> _cachedListings = [];

  /// Маппинг advertId → wishlistEntryId для DELETE запросов
  Map<int, int> _wishlistIdMapping = {};

  /// Дебоунс для LoadWishlistEvent (2 сек)
  DateTime? _lastLoadWishlistTime;
  static const Duration _loadWishlistDebounce = Duration(seconds: 2);

  // ── Конструктор ─────────────────────────────────────────────────────────

  WishlistBloc() : super(const WishlistInitial()) {
    on<LoadWishlistEvent>(_onLoadWishlist);
    on<AddToWishlistEvent>(_onAddToWishlist);
    on<RemoveFromWishlistEvent>(_onRemoveFromWishlist);
    on<SyncWishlistEvent>(_onSyncWishlist);
    on<SyncLocalWishlistOnAuthEvent>(_onSyncLocalWishlistOnAuth);
  }

  // ── Токен ────────────────────────────────────────────────────────────────

  String? _getToken() => HiveService.getUserData('token') as String?;

  // ── Обработчики событий ──────────────────────────────────────────────────

  /// Загрузка избранного.
  Future<void> _onLoadWishlist(
    LoadWishlistEvent event,
    Emitter<WishlistState> emit,
  ) async {
    // Дебоунс
    final now = DateTime.now();
    if (_lastLoadWishlistTime != null &&
        now.difference(_lastLoadWishlistTime!) < _loadWishlistDebounce) {
      return;
    }
    _lastLoadWishlistTime = now;

    emit(const WishlistLoading());

    final token = _getToken();

    if (token == null || token.isEmpty) {
      // Неавторизованный — только Hive
      final localIds = FavoritesService.getFavorites()
          .map((id) => int.tryParse(id))
          .whereType<int>()
          .toSet();
      _cachedWishlistIds = localIds;
      emit(WishlistLoaded(
        wishlistIds: localIds,
        listings: const [],
        syncedAt: DateTime.now(),
        isLocal: true,
      ));
      return;
    }

    // Авторизованный — загружаем с сервера
    try {
      final response = await WishlistService.getWishlist(token: token);
      final ids      = _parseWishlistIds(response);
      final listings = _parseWishlistListings(response);

      await _syncLocalWishlist(ids);
      _cachedWishlistIds = ids;
      _cachedListings    = listings;

      log.d('✅ WishlistBloc.LoadWishlist: ${ids.length} items');

      emit(WishlistLoaded(
        wishlistIds: ids,
        listings:    listings,
        syncedAt:    DateTime.now(),
        isLocal:     false,
      ));
    } catch (serverError) {
      // Сервер упал (500, сеть и т.д.) — используем Hive как fallback
      log.w('⚠️ WishlistBloc.LoadWishlist: server error, Hive fallback. Error: $serverError');

      final localIds = FavoritesService.getFavorites()
          .map((id) => int.tryParse(id))
          .whereType<int>()
          .toSet();

      _cachedWishlistIds = localIds;

      emit(WishlistLoaded(
        wishlistIds: localIds,
        listings:    List.from(_cachedListings),
        syncedAt:    DateTime.now(),
        isLocal:     localIds.isNotEmpty || _cachedListings.isEmpty,
      ));
    }
  }

  /// Добавление в избранное.
  ///
  /// Откатываем Hive ТОЛЬКО если POST на сервер упал.
  /// Не делаем лишний GET после POST — это устраняет ложный rollback.
  Future<void> _onAddToWishlist(
    AddToWishlistEvent event,
    Emitter<WishlistState> emit,
  ) async {
    try {
      // 1. Оптимистичное обновление Hive + кеш
      FavoritesService.toggleFavorite(event.listingId.toString());
      _cachedWishlistIds.add(event.listingId);
      emit(WishlistItemAdded(listingId: event.listingId));

      final token = _getToken();

      if (token == null || token.isEmpty) {
        // Не авторизован — только локально
        emit(WishlistLoaded(
          wishlistIds: Set.from(_cachedWishlistIds),
          listings:    List.from(_cachedListings),
          syncedAt:    DateTime.now(),
          isLocal:     true,
        ));
        return;
      }

      // 2. POST на сервер
      try {
        final response = await WishlistService.addToWishlist(
          advertId: event.listingId,
          token:    token,
        );

        if (response['success'] != true) {
          final msg = (response['message'] ?? '').toString().toLowerCase();
          // Если сервер говорит "уже в списке" — это не ошибка с нашей стороны.
          // Элемент реально есть на сервере, rollback делать не нужно.
          final alreadyExists = msg.contains('уже') ||
              msg.contains('already') ||
              msg.contains('duplicate');

          if (alreadyExists) {
            log.d('ℹ️ WishlistBloc.Add: already on server for ${event.listingId}, keeping Hive');
            emit(WishlistLoaded(
              wishlistIds: Set.from(_cachedWishlistIds),
              listings:    List.from(_cachedListings),
              syncedAt:    DateTime.now(),
              isLocal:     _cachedListings.isEmpty,
            ));
            return;
          }

          throw Exception(response['message'] ?? 'Ошибка при добавлении в избранное');
        }

        log.d('✅ WishlistBloc.Add: OK for advert ${event.listingId}');

        emit(WishlistLoaded(
          wishlistIds: Set.from(_cachedWishlistIds),
          listings:    List.from(_cachedListings),
          syncedAt:    DateTime.now(),
          // См. комментарий в _onRemoveFromWishlist: режим по факту наличия
          // серверных листингов, иначе экран «Избранное» уходит в пустую
          // серверную ветку.
          isLocal:     _cachedListings.isEmpty,
        ));
      } catch (serverError) {
        // POST упал — откатываем Hive и кеш ID
        log.e('❌ WishlistBloc.Add: server error for ${event.listingId}: $serverError');
        FavoritesService.toggleFavorite(event.listingId.toString());
        _cachedWishlistIds.remove(event.listingId);
        _emitError(
          emit,
          serverError is Exception ? serverError : Exception(serverError.toString()),
        );
      }
    } catch (e) {
      _emitError(emit, e is Exception ? e : Exception(e.toString()));
    }
  }

  /// Удаление из избранного.
  ///
  /// При ошибке сервера НЕ откатываем — следующий LoadWishlist синхронизирует.
  Future<void> _onRemoveFromWishlist(
    RemoveFromWishlistEvent event,
    Emitter<WishlistState> emit,
  ) async {
    try {
      final token = _getToken();

      // 1. Оптимистичное обновление Hive + кеш
      if (FavoritesService.isFavorite(event.listingId.toString())) {
        FavoritesService.toggleFavorite(event.listingId.toString());
      }
      _cachedWishlistIds.remove(event.listingId);
      _cachedListings.removeWhere((l) => l.id == event.listingId.toString());
      emit(WishlistItemRemoved(listingId: event.listingId));

      if (token == null || token.isEmpty) {
        emit(WishlistLoaded(
          wishlistIds: Set.from(_cachedWishlistIds),
          listings:    List.from(_cachedListings),
          syncedAt:    DateTime.now(),
          isLocal:     true,
        ));
        return;
      }

      // 2. DELETE на сервер.
      // Приоритет id записи избранного (wishlist_id):
      //   1) из события (пришёл прямо в объявлении как wishlist_id),
      //   2) из внутренней карты (после загрузки вишлиста),
      //   3) фолбэк на id объявления (крайний случай).
      if (event.wishlistId != null) {
        _wishlistIdMapping[event.listingId] = event.wishlistId!;
      }
      final wishlistEntryId =
          event.wishlistId ?? _wishlistIdMapping[event.listingId];
      final deleteId = wishlistEntryId ?? event.listingId;

      try {
        final response = await WishlistService.removeFromWishlist(
          advertId: deleteId,
          token:    token,
        );

        if (response['success'] != true) {
          log.w('⚠️ WishlistBloc.Remove: server returned false for ${event.listingId}');
        } else {
          _wishlistIdMapping.remove(event.listingId);
          log.d('✅ WishlistBloc.Remove: OK for advert ${event.listingId}');
        }
      } catch (serverError) {
        // Ошибка сервера — не откатываем, LoadWishlist синхронизирует
        log.w('⚠️ WishlistBloc.Remove: server error for ${event.listingId}: $serverError');
      }

      emit(WishlistLoaded(
        wishlistIds: Set.from(_cachedWishlistIds),
        listings:    List.from(_cachedListings),
        syncedAt:    DateTime.now(),
        // Режим по факту: если серверных листингов нет (вишлист грузился в
        // локальном режиме — напр. /me/wishlist упал), остаёмся в локальной
        // ветке, иначе экран уйдёт в серверную ветку с пустым списком и
        // «Избранное» покажет пусто (пропадут все карточки).
        isLocal:     _cachedListings.isEmpty,
      ));
    } catch (e) {
      _emitError(emit, e is Exception ? e : Exception(e.toString()));
    }
  }

  /// Ручная синхронизация.
  Future<void> _onSyncWishlist(
    SyncWishlistEvent event,
    Emitter<WishlistState> emit,
  ) async {
    try {
      final token = _getToken();
      if (token == null) {
        emit(const WishlistError(message: 'Требуется авторизация', code: 'auth'));
        return;
      }

      if (event.fullSync) {
        emit(const WishlistLoading());
        final response = await WishlistService.getWishlist(token: token);
        final ids      = _parseWishlistIds(response);
        final listings = _parseWishlistListings(response);

        await _syncLocalWishlist(ids);
        _cachedWishlistIds = ids;
        _cachedListings    = listings;

        emit(WishlistSynced(wishlistIds: ids));
      } else {
        emit(WishlistSynced(wishlistIds: _cachedWishlistIds));
      }
    } on Exception catch (e) {
      _emitError(emit, e);
    }
  }

  /// Синхронизация при авторизации.
  Future<void> _onSyncLocalWishlistOnAuth(
    SyncLocalWishlistOnAuthEvent event,
    Emitter<WishlistState> emit,
  ) async {
    try {
      final token = _getToken();
      if (token == null) return;

      final response  = await WishlistService.getWishlist(token: token);
      final serverIds = _parseWishlistIds(response);
      final listings  = _parseWishlistListings(response);

      await _syncLocalWishlist(serverIds);
      _cachedWishlistIds = serverIds;
      _cachedListings    = listings;

      log.d('✅ WishlistBloc.SyncOnAuth: ${serverIds.length} items');

      emit(WishlistLoaded(
        wishlistIds: serverIds,
        listings:    listings,
        syncedAt:    DateTime.now(),
        isLocal:     false,
      ));
    } catch (e) {
      // Сервер упал (например 500 из-за удалённых объявлений в wishlist).
      // НЕ трогаем Hive — используем его как источник истины.
      log.w('⚠️ WishlistBloc.SyncOnAuth: server error, falling back to Hive. Error: $e');

      final localIds = FavoritesService.getFavorites()
          .map((id) => int.tryParse(id))
          .whereType<int>()
          .toSet();

      _cachedWishlistIds = localIds;
      // _cachedListings остаётся пустым — экран покажет fallback через ListingsBloc

      emit(WishlistLoaded(
        wishlistIds: localIds,
        listings:    const [],
        syncedAt:    DateTime.now(),
        isLocal:     true, // помечаем как локальное чтобы FavoritesScreen использовал ListingsBloc fallback
      ));
    }
  }

  // ── Парсинг ответа ────────────────────────────────────────────────────────

  Set<int> _parseWishlistIds(Map<String, dynamic> response) {
    final ids = <int>{};
    _wishlistIdMapping.clear();

    final data = response['data'];
    if (data is! List) return ids;

    for (final item in data) {
      if (item is! Map<String, dynamic>) continue;
      final wishable        = item['wishable'];
      final wishlistEntryId = item['id'];
      if (wishable is! Map<String, dynamic>) continue;

      // Товары в этот набор не кладём (15.09.2026). Здесь собираются номера
      // ОБЪЯВЛЕНИЙ, и по ним потом зажигаются сердечки на их карточках.
      // Номер товара 20 и номер объявления 20 существуют оба, поэтому товар,
      // попавший сюда, зажёг бы сердечко на чужом объявлении. Избранное
      // товаров живёт отдельно, в `ProductFavoritesService`.
      if ('${wishable['kind'] ?? ''}' == 'product') continue;

      // Номер объявления сервер отдаёт числом, но принимаем и строку:
      // так разбор не сломается, если формат ответа однажды изменится.
      final rawId = wishable['id'];
      int? advertId;
      if (rawId is int) {
        advertId = rawId;
      } else if (rawId is num) {
        advertId = rawId.toInt();
      } else if (rawId is String) {
        advertId = int.tryParse(rawId);
      }
      if (advertId == null) continue;

      ids.add(advertId);
      if (wishlistEntryId is int) {
        _wishlistIdMapping[advertId] = wishlistEntryId;
      }
    }

    return ids;
  }

  List<Listing> _parseWishlistListings(Map<String, dynamic> response) {
    final listings = <Listing>[];
    final data     = response['data'];
    if (data is! List) return listings;

    for (final item in data) {
      if (item is! Map<String, dynamic>) continue;
      final wishable = item['wishable'];
      if (wishable is! Map<String, dynamic>) continue;

      final id = _asString(wishable['id']);
      if (id == null || id.isEmpty) continue;

      // Товар или объявление (15.09.2026). Признак приходит с сервера: до
      // него всё избранное рисовалось карточкой объявления, и у товара
      // показывались адрес с датой подачи вместо оценки и корзины, а
      // сердечко снималось по номеру, который у товара означает другую вещь.
      final isProduct = '${wishable['kind'] ?? ''}' == 'product';

      final productId = isProduct
          ? (wishable['id'] is int
              ? wishable['id'] as int
              : int.tryParse('${wishable['id']}'))
          : null;

      final wishlistId = wishable['wishlist_id'] is int
          ? wishable['wishlist_id'] as int
          : int.tryParse('${wishable['wishlist_id'] ?? ''}');

      // Сердечко товара живёт в своём состоянии: номера товаров и объявлений
      // совпадают, и общий список зажигал бы его не на той карточке.
      if (productId != null) {
        ProductFavoritesService.remember(productId, true, wishlistId);
      }

      listings.add(Listing(
        // Номер составной, как в ленте главной: номера товаров и объявлений
        // совпадают, и без приставки товар считался бы уже показанным
        // объявлением.
        id:        isProduct ? 'product:$id' : id,
        productId: productId,
        isProduct: isProduct,
        slug:      _asString(wishable['slug']),
        imagePath: _asString(wishable['thumbnail'])  ?? '',
        images:    const [],
        title:     _asString(wishable['name'])       ?? '',
        price:     _asString(wishable['price'])      ?? '',
        location:  _asString(wishable['address'])    ?? '',

        // У товара своя дата появления на витрине, у объявления — дата
        // подачи. Поле `date` приходит только у товара.
        date: _asString(wishable['date']) ??
            _asString(wishable['created_at']) ??
            '',

        isFavorited: true,
        wishlistId:  wishlistId,

        canOrder: wishable['can_order'] == true,
        inStock:  wishable['in_stock'] != false,

        rating: wishable['rating'] == null
            ? null
            : double.tryParse('${wishable['rating']}'),
        reviewsCount: wishable['reviews_count'] is int
            ? wishable['reviews_count'] as int
            : int.tryParse('${wishable['reviews_count'] ?? 0}') ?? 0,

        // Показатели под карточкой (21.12.2026). Ряд значков рисовался и
        // раньше, но пустым: числа тут не разбирались вовсе, а сервер их и
        // не присылал. Теперь присылает, имена те же, что в ленте.
        viewsCount: _chislo(wishable['views_count']),
        clickCount: _chislo(wishable['click_count']),
        commentsCount: _chislo(wishable['comments_count']),
        favoritesCount: _chislo(wishable['favorites_count']),
        shareCount: _chislo(wishable['share_count']),
      ));
    }

    return listings;
  }

  /// Привести значение к числу (21.12.2026).
  ///
  /// Показатели приходят числами, но старый сервер их не присылает вовсе, а
  /// иногда присылает строкой. Пусто и мусор считаем нулём: ряд значков
  /// рассчитан на нули и просто не пишет число рядом со значком.
  static int _chislo(dynamic znachenie) {
    if (znachenie is int) return znachenie;

    if (znachenie is num) return znachenie.toInt();

    return int.tryParse('${znachenie ?? ''}') ?? 0;
  }

  /// Привести значение из ответа сервера к строке.
  ///
  /// Зачем это нужно.
  ///
  /// Раньше поля читались жёстким приведением `as String?`. Цена приходит
  /// с сервера ЧИСЛОМ: в модели объявления стоит приведение
  /// `'price' => 'integer'`, и в JSON она уходит как 2500000, без кавычек.
  /// На первом же объявлении разбор падал с
  /// «type 'int' is not a subtype of type 'String?' in type cast»,
  /// срабатывал перехват ошибки, и избранное молча откатывалось на
  /// локальную копию. Со стороны это выглядело так, будто избранное просто
  /// не синхронизируется между устройствами.
  ///
  /// Здесь мы не гадаем, каким типом придёт поле, а приводим к строке всё,
  /// что к ней приводится. Числа, строки и логические значения проходят,
  /// вложенные объекты и списки отбрасываются: в строковое поле карточки
  /// им попадать нечего.
  static String? _asString(dynamic value) {
    if (value == null) return null;
    if (value is String) return value;
    if (value is num || value is bool) return value.toString();
    return null;
  }

  // ── Синхронизация Hive ────────────────────────────────────────────────────

  Future<void> _syncLocalWishlist(Set<int> serverIds) async {
    final localIds = FavoritesService.getFavorites()
        .map((id) => int.tryParse(id))
        .whereType<int>()
        .toSet();

    for (final id in serverIds) {
      if (!localIds.contains(id)) FavoritesService.toggleFavorite(id.toString());
    }
    for (final id in localIds) {
      if (!serverIds.contains(id)) FavoritesService.toggleFavorite(id.toString());
    }
  }

  // ── Эмит ошибки ──────────────────────────────────────────────────────────

  void _emitError(Emitter<WishlistState> emit, Exception e) {
    final message = e.toString();
    String code = 'unknown';

    if (message.contains('Требуется авторизация')) code = 'auth';
    else if (message.contains('429') || message.contains('rate')) code = 'rate_limit';
    else if (message.contains('network') || message.contains('Network')) code = 'network';
    else if (message.contains('timeout') || message.contains('Timeout')) code = 'timeout';
    else if (message.contains('404')) code = 'not_found';
    else if (message.contains('500')) code = 'server_error';

    emit(WishlistError(message: message, code: code));
  }
}