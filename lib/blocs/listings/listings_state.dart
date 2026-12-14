import '../../models/home_models.dart';
import 'package:lidle/services/companies_search_service.dart';

/// Состояния для управления данными объявлений.
/// Определяют различные состояния, в которых может находиться процесс загрузки объявлений.
abstract class ListingsState {}

/// Начальное состояние объявлений.
/// Используется при инициализации Bloc.
class ListingsInitial extends ListingsState {}

/// Состояние загрузки объявлений.
/// Показывает, что выполняется асинхронная операция загрузки данных.
class ListingsLoading extends ListingsState {}

/// Состояние успешной загрузки объявлений.
/// Содержит список объявлений и категорий.
class ListingsLoaded extends ListingsState {
  final List<Listing> listings;
  final List<Category> categories;
  final List<Listing> filteredListings;

  /// Текущая номер страницы (начинается с 1)
  final int currentPage;

  /// Общее количество страниц доступных на сервере
  final int totalPages;

  /// Количество объявлений на одной странице
  final int itemsPerPage;

  /// Есть ли ещё что подгружать на главной.
  ///
  /// Нужно, чтобы список перестал дёргать сервер, когда добирать больше
  /// нечего: раньше признака не было, и лента, упёршись в потолок, каждые три
  /// секунды перезапрашивала одну и ту же страницу.
  final bool hasMore;

  /// Город, по которому лента получила приоритет, словами (задача 70).
  ///
  /// `null` — приоритета нет: город в профиле не указан или человек не вошёл.
  /// Экран показывает его подписью и даёт сбросить: город берётся из профиля,
  /// а человек про это давно забыл, и «почему у меня всё из Мариуполя»
  /// иначе не объяснить.
  final String? feedCityName;

  /// Человек нажал «Сбросить» и смотрит объявления всех городов (24.09.2026).
  /// Экран показывает это подписью и даёт вернуть свой город обратно.
  final bool feedAllCities;

  ListingsLoaded({
    required this.listings,
    required this.categories,
    List<Listing>? filteredListings,
    this.currentPage = 1,
    this.totalPages = 1,
    this.itemsPerPage = 10,
    this.hasMore = true,
    this.feedCityName,
    this.feedAllCities = false,
  }) : filteredListings = filteredListings ?? listings;
}

/// Состояние ошибки загрузки объявлений.
/// Содержит сообщение об ошибке.
class ListingsError extends ListingsState {
  final String message;

  ListingsError({required this.message});
}

/// Состояние поиска объявлений.
/// Содержит результаты поиска и категории для отображения.
class ListingsSearchResults extends ListingsState {
  final List<Listing> searchResults;
  final String query;
  final List<Category> categories; // 🔥 Добавлены категории для отображения

  /// Найденные компании и магазины (задача 28, 24.09.2026). Показываются
  /// карточками над объявлениями, нажатие ведёт на витрину продавца.
  final List<CompanySearchItem> companies;

  /// Какая страница выдачи уже загружена (11.11.2026).
  final int currentPage;

  /// Есть ли что догружать дальше.
  ///
  /// Раньше поиск брал ровно первую страницу и на этом останавливался:
  /// человек искал «квартира», получал полсотни штук и упирался в конец,
  /// хотя на сайте по тому же слову выдача полная.
  final bool hasMore;

  /// Идёт ли догрузка прямо сейчас: по ней показываем кружок внизу списка.
  final bool isLoadingMore;

  /// Сколько всего нашлось по запросу, по словам сервера.
  final int total;

  /*
   * СКОЛЬКО ИМЕННО ЧЕГО НАШЛОСЬ (14.12.2026).
   *
   * Экран показывает человеку строку «Найдено столько-то объявлений и
   * столько-то товаров», и для неё одного общего числа мало.
   *
   * Зачем строка вообще. Анна 14.12.2026: выдача вроде большая, но
   * понять, всё ли показано, нельзя никак. Теперь число видно сразу, и
   * сверить его с тем, что долистывается, может кто угодно, без похода
   * на сервер.
   */
  final int totalAdverts;
  final int totalProducts;

  /*
   * ГОРОД ЖИВЁТ И ВО ВРЕМЯ ПОИСКА (задача 105, 08.12.2026).
   *
   * Подпись «Сначала показываем ваш город» со «Сбросить» пропадала, как
   * только человек что-то искал: она рисуется по состоянию ленты, а
   * поиск это другое состояние, и города в нём не было вовсе. Человек
   * при этом терял возможность расширить поиск на всю страну, хотя
   * именно при поиске это нужнее всего.
   */
  final String? feedCityName;
  final bool feedAllCities;

  ListingsSearchResults({
    required this.searchResults,
    required this.query,
    this.categories = const [],
    this.companies = const [],
    this.currentPage = 1,
    this.hasMore = false,
    this.isLoadingMore = false,
    this.total = 0,
    this.totalAdverts = 0,
    this.totalProducts = 0,
    this.feedCityName,
    this.feedAllCities = false,
  });

  ListingsSearchResults copyWith({
    List<Listing>? searchResults,
    int? currentPage,
    bool? hasMore,
    bool? isLoadingMore,
    int? total,
    int? totalAdverts,
    int? totalProducts,
  }) {
    return ListingsSearchResults(
      searchResults: searchResults ?? this.searchResults,
      query: query,
      categories: categories,
      companies: companies,
      currentPage: currentPage ?? this.currentPage,
      hasMore: hasMore ?? this.hasMore,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      total: total ?? this.total,
      totalAdverts: totalAdverts ?? this.totalAdverts,
      totalProducts: totalProducts ?? this.totalProducts,
      feedCityName: feedCityName,
      feedAllCities: feedAllCities,
    );
  }
}

/// Состояние фильтрации объявлений по категории.
/// Содержит отфильтрованные объявления.
class ListingsFiltered extends ListingsState {
  final List<Listing> filteredListings;
  final String categoryId;

  ListingsFiltered({required this.filteredListings, required this.categoryId});
}

/// Состояние успешной загрузки одного объявления.
/// Содержит полные данные объявления.
class AdvertLoaded extends ListingsState {
  final Listing listing;

  AdvertLoaded({required this.listing});
}
