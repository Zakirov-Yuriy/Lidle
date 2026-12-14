import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lidle/constants.dart';
import 'package:lidle/widgets/components/header.dart';
import 'package:lidle/widgets/no_internet_screen.dart';
import 'package:lidle/models/catalog_model.dart';
import 'package:lidle/services/products_service.dart';
import 'package:lidle/services/api_service.dart';
import 'package:lidle/blocs/connectivity/connectivity_bloc.dart';
import 'package:lidle/blocs/connectivity/connectivity_state.dart';
import 'package:lidle/blocs/connectivity/connectivity_event.dart';
import 'real_estate_subcategories_screen.dart';
import 'universal_category_screen.dart';
import 'package:lidle/pages/profile_menu/crm_feed/crm_feed_catalog_dialog.dart';
import 'package:lidle/pages/profile_menu/crm_feed/crm_feed_screen.dart';
import 'package:lidle/core/logger.dart';

/// ============================================================
/// Виджет: Экран выбора категории объявления
/// ============================================================
///
/// Этот экран позволяет пользователю выбрать категорию для создания объявления.
/// Загружает список каталогов из API и отображает их в виде списка.
///
/// API документация:
/// - GET /v1/content/catalogs: Получить все каталоги
///   - Headers: Accept-Language, Accept, X-App-Client
///   - Response: {"data": [{"id": int, "name": string, "thumbnail": string, "slug": string, "type": {"id": int, "type": string, "path": string}, "order": int}, ...]}
///   - Пример: [{"id": 1, "name": "Недвижимость", ...}, {"id": 8, "name": "Работа", ...}]
///
/// Использует ApiService.getCatalogs() для загрузки данных.
/// При выборе "Недвижимость" переходит к RealEstateSubcategoriesScreen (специализированный экран).
/// Для всех остальных каталогов используется UniversalCategoryScreen (универсальный, автоматический).
class CategorySelectionScreen extends StatefulWidget {
  static const String routeName = '/category-selection';

  const CategorySelectionScreen({super.key});

  @override
  State<CategorySelectionScreen> createState() =>
      _CategorySelectionScreenState();
}

/// ============================================================
/// Класс состояния: Управление состоянием экрана выбора категории
/// ============================================================
///
/// Управляет загрузкой каталогов из API, обработкой ошибок и отображением UI.
/// Использует состояние для загрузки (_isLoading), ошибки (_error) и списка каталогов (_catalogs).
class _CategorySelectionScreenState extends State<CategorySelectionScreen> {
  List<Catalog> _catalogs = [];
  bool _isLoading = true;
  String? _error;

  /// Каталоги ТОВАРОВ.
  ///
  /// Один и тот же каталог может лежать сразу в двух списках, в объявлениях и
  /// в товарах (решение заказчика от 09.09.2026), поэтому по названию или по
  /// типу отличить его нельзя. Спрашиваем витрину товаров, какие каталоги её,
  /// и по этому списку решаем, какую форму открыть: подачу объявления или
  /// заведение товара.
  Set<int> _productCatalogIds = {};

  @override
  void initState() {
    super.initState();
    _loadCatalogs();
    _loadProductCatalogs();
  }

  Future<void> _loadProductCatalogs() async {
    final catalogs = await ProductsService.catalogs();

    if (!mounted) return;

    // Пустой ответ это не ошибка: товарных каталогов может не быть вовсе.
    // Тогда всё ведёт себя как раньше, и подача объявлений не ломается.
    setState(() {
      _productCatalogIds = catalogs.map((c) => c.id).toSet();
    });
  }

  /// Загружает список каталогов из API.
  ///
  /// Выполняет GET /v1/content/catalogs (публичный эндпоинт, токен не требуется).
  /// В случае успеха обновляет _catalogs, в случае ошибки - _error.
  /// Использует ApiService.getCatalogs() для вызова API.
  Future<void> _loadCatalogs() async {
    try {
      setState(() {
        _isLoading = true;
        _error = null;
      });

      final catalogsResponse = await ApiService.getCatalogs();

      // log.d('═══════════════════════════════════════════════════════');
      // log.d('📦 CATALOGS LOADED');
      // log.d('Total catalogs: ${catalogsResponse.data.length}');
      // log.d('═══════════════════════════════════════════════════════');
      catalogsResponse.data.asMap().forEach((index, catalog) {
        // log.d('[$index] Catalog ID: ${catalog.id}');
        // log.d('    Name: ${catalog.name}');
        // log.d('    Slug: ${catalog.slug}');
        // log.d('    Thumbnail: ${catalog.thumbnail}');
        // log.d('    Type.id: ${catalog.type.id}');
        // log.d('    Type.type: ${catalog.type.type ?? 'null'}');
        // log.d('    Type.path: ${catalog.type.path ?? 'null'}');
        // log.d('    Type.slug: ${catalog.type.slug ?? 'null'}');
        // log.d('    Order: ${catalog.order}');
        // log.d('---');
      });
      // log.d('═══════════════════════════════════════════════════════');

      setState(() {
        _catalogs = catalogsResponse.data;
        _isLoading = false;
      });
    } catch (e) {
      // log.d('❌ ERROR LOADING CATALOGS: $e');
      setState(() {
        _error = e.toString();
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<ConnectivityBloc, ConnectivityState>(
      listener: (context, connectivityState) {
        // Når internet kommer tilbake, lastne katalogene på nytt
        if (connectivityState is ConnectedState) {
          Future.delayed(const Duration(milliseconds: 500), () {
            if (mounted) {
              _loadCatalogs();
            }
          });
        }
      },
      child: BlocBuilder<ConnectivityBloc, ConnectivityState>(
        builder: (context, connectivityState) {
          // Hvis brukeren er offline, vis no internet skjermen
          if (connectivityState is DisconnectedState) {
            return NoInternetScreen(
              onRetry: () {
                context.read<ConnectivityBloc>().add(
                  const CheckConnectivityEvent(),
                );
              },
            );
          }
          // Ellers vis normal Scaffold
          return Scaffold(
            backgroundColor: const Color(0xFF1D2835),
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(
                    bottom: 10,
                    right: 23,
                    top: 20,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [const Header()],
                  ),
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
                              width: 0,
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
                const Padding(
                  padding: EdgeInsets.only(left: 25, right: 25, top: 7),
                  child: Text(
                    'Выберите категорию, чтобы создать объявление',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ),

                Expanded(
                  child: _isLoading
                      ? const Center(
                          child: CircularProgressIndicator(
                            color: activeIconColor,
                          ),
                        )
                      : _error != null
                      ? Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(
                                Icons.error_outline,
                                color: Colors.red,
                                size: 48,
                              ),
                              const SizedBox(height: 16),
                              Text(
                                'Ошибка загрузки: $_error',
                                style: const TextStyle(color: Colors.white),
                                textAlign: TextAlign.center,
                              ),
                              // const SizedBox(height: 16),
                              ElevatedButton(
                                onPressed: _loadCatalogs,
                                child: const Text('Повторить'),
                              ),
                            ],
                          ),
                        )
                      : Padding(
                          padding: const EdgeInsets.only(
                            left: 25,
                            right: 25,
                            bottom: 0,
                            top: 0,
                          ),
                          child: SingleChildScrollView(
                            child: Column(
                            children: [
                                GridView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            padding: EdgeInsets.zero,
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 3,
                                  mainAxisSpacing: 8,
                                  crossAxisSpacing: 8,
                                  childAspectRatio: 120 / 83,
                                ),
                            itemCount: _catalogs.length % 3 == 0
                                ? _catalogs.length
                                : _catalogs.length + 1,
                            itemBuilder: (context, index) {
                        // Последний элемент сетки — блок автовыгрузки через CRM
                        // (только когда категорий НЕ кратно 3; иначе кнопка
                        // рисуется отдельно на всю ширину под сеткой).
                        if (index == _catalogs.length) {
                          return _buildCrmButton();
                        }

                        final catalog = _catalogs[index];
                              // log.d();

                              return GestureDetector(
                                onTap: () {
                                  // log.d('👆 Tapped on catalog: ${catalog.name}');
                                  if (catalog.name == 'Недвижимость') {
                                    // Специализированный экран для Недвижимости
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (context) =>
                                            const RealEstateSubcategoriesScreen(),
                                      ),
                                    );
                                  } else {
                                    // Универсальный экран для всех остальных каталогов
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (context) =>
                                            UniversalCategoryScreen(
                                              catalogId: catalog.id,
                                              catalogName: catalog.name,

                                              // Товарный каталог ведёт к
                                              // форме товара, обычный — к
                                              // подаче объявления.
                                              isProduct: _productCatalogIds
                                                  .contains(catalog.id),
                                            ),
                                      ),
                                    );
                                  }
                                },
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(5),
                                  child: Stack(
                                      // Картинка во всю ячейку (22.09.2026). Ячейка сетки чуть
                                      // больше 120×83, и картинка фиксированного размера не
                                      // доходила до правого и нижнего края: закруглялся только
                                      // верхний левый угол.
                                      fit: StackFit.expand,
                                    children: [
                                      catalog.thumbnail != null &&
                                              catalog.thumbnail!.isNotEmpty &&
                                              catalog.thumbnail!.startsWith(
                                                'http',
                                              )
                                          ? Image.network(
                                              catalog.thumbnail!,
                                              height: 83,
                                              width: 120,
                                              fit: BoxFit.cover,
                                              loadingBuilder:
                                                  (
                                                    context,
                                                    child,
                                                    loadingProgress,
                                                  ) {
                                                    if (loadingProgress ==
                                                        null) {
                                                      return child;
                                                    }
                                                    return Container(
                                                      height: 83,
                                                      width: 120,
                                                      color: Colors.grey[700],
                                                      child: const Center(
                                                        child: SizedBox(
                                                          width: 24,
                                                          height: 24,
                                                          child: CircularProgressIndicator(
                                                            valueColor:
                                                                AlwaysStoppedAnimation(
                                                                  Colors.white,
                                                                ),
                                                            strokeWidth: 2,
                                                          ),
                                                        ),
                                                      ),
                                                    );
                                                  },
                                              errorBuilder:
                                                  (context, error, stackTrace) {
                                                    // log.d();
                                                    return Container(
                                                      height: 83,
                                                      width: 120,
                                                      color: const Color(
                                                        0xFF2A3A4F,
                                                      ),
                                                      child: Center(
                                                        child: Column(
                                                          mainAxisAlignment:
                                                              MainAxisAlignment
                                                                  .center,
                                                          children: [
                                                            const Icon(
                                                              Icons
                                                                  .image_not_supported,
                                                              color: Colors
                                                                  .white70,
                                                              size: 24,
                                                            ),
                                                            const SizedBox(
                                                              height: 4,
                                                            ),
                                                            Text(
                                                              catalog.name,
                                                              textAlign:
                                                                  TextAlign
                                                                      .center,
                                                              style:
                                                                  const TextStyle(
                                                                    color: Colors
                                                                        .white70,
                                                                    fontSize:
                                                                        10,
                                                                  ),
                                                            ),
                                                          ],
                                                        ),
                                                      ),
                                                    );
                                                  },
                                            )
                                          : Container(
                                              height: 83,
                                              width: 120,
                                              color: const Color(0xFF2A3A4F),
                                              child: Center(
                                                child: Column(
                                                  mainAxisAlignment:
                                                      MainAxisAlignment.center,
                                                  children: [
                                                    const Icon(
                                                      Icons.category,
                                                      color: Colors.white70,
                                                      size: 24,
                                                    ),
                                                    const SizedBox(height: 4),
                                                    Text(
                                                      catalog.name,
                                                      textAlign:
                                                          TextAlign.center,
                                                      maxLines: 2,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: const TextStyle(
                                                        color: Colors.white70,
                                                        fontSize: 10,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                              // Если число категорий кратно 3, кнопка CRM
                              // выносится из сетки и занимает всю ширину.
                              if (_catalogs.length % 3 == 0)
                                Padding(
                                  padding: const EdgeInsets.only(top: 8, bottom: 55),
                                  child: SizedBox(
                                    width: double.infinity,
                                    height: 50,
                                    child: _buildCrmButton(fontSize: 15),
                                  ),
                                ),
                            ],
                          ),
                          ),
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// Переход к автовыгрузке: сначала спрашиваем раздел (07.10.2026).
  ///
  /// Раньше кнопка вела прямо на экран фида, и тот сразу считал все
  /// незавершённые объявления скопом. Человек, пришедший за транспортом,
  /// упирался в неразобранную недвижимость и не понимал, при чём она тут.
  ///
  /// Отказ от выбора (закрыл окно) ничего не делает: это осознанное
  /// действие, а не ошибка, и уводить его куда-то не нужно.
  Future<void> _openCrmFeed() async {
    final catalog = await CrmFeedCatalogDialog.show(context);

    if (catalog == null || !mounted) return;

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CrmFeedScreen(
          catalogId: catalog.id,
          catalogName: catalog.name,
        ),
      ),
    );
  }

  /// Кнопка "Автовыгрузка CRM, 1С, XML, Excel, MCP" (название задано
  /// заказчиком, задача 117, 14.12.2026).
  /// Внешний вид одинаковый; ширину задаёт родитель
  /// (в сетке — как ячейка, вне сетки — на всю ширину).
  Widget _buildCrmButton({double fontSize = 12}) {
    return GestureDetector(
      onTap: _openCrmFeed,
      child: Container(
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: activeIconColor,
            width: 1.5,
          ),
        ),
        child: Text(
          'Автовыгрузка CRM, 1С, XML, Excel, MCP',
          textAlign: TextAlign.center,
          // Надпись длинная, а в сетке кнопка размером с ячейку: без
          // ограничения строк она вылезает за край (задача 117).
          maxLines: 4,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: fontSize,
            fontWeight: FontWeight.w500,
            color: activeIconColor,
          ),
        ),
      ),
    );
  }
}