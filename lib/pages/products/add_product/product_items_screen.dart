// ============================================================
// Экран «Добавить товар»: группы и позиции внутри них.
// ============================================================
//
// Второй экран макета от 09.09.2026. Сверху лента групп с обложками
// («Куртки зима», «Куртки осень-весна») и плитка «плюс» для новой группы,
// ниже содержимое выбранной группы: позиции и плитка «Добавить позицию».
//
// Файл назывался `product_groups_screen.dart`, и это вводило в заблуждение:
// экран называется «Добавить товар» и заводит товары, а группы здесь лишь
// папки. Переименован 10.09.2026.
//
// Группа это папка при заведении. Покупателю групп не показывают: на витрине
// он видит каждую позицию отдельной карточкой с кнопкой «в корзину».
//
// Экран доставки (`product_delivery_screen.dart`) устроен так же и намеренно:
// человек, заведя товар, узнаёт тот же экран и не учится заново.

import 'package:flutter/material.dart';
import 'package:lidle/constants.dart';
import 'package:lidle/core/logger.dart';
import 'package:lidle/models/products/product_publication.dart';
import 'package:lidle/pages/products/add_product/group_dialog.dart';
import 'package:lidle/pages/products/add_product/photo_source_sheet.dart';
import 'package:lidle/pages/products/add_product/product_position_screen.dart';
import 'package:lidle/pages/products/add_product/product_review_screen.dart';
import 'package:lidle/pages/products/add_product/tile_grid.dart';
import 'package:lidle/services/api/products_cabinet_api.dart';
import 'package:lidle/utils/color_names.dart';
import 'package:lidle/widgets/components/header.dart';
import 'package:lidle/widgets/scanner/skaner_koda.dart';

class ProductItemsScreen extends StatefulWidget {
  const ProductItemsScreen({super.key, required this.publication});

  final ProductPublication publication;

  @override
  State<ProductItemsScreen> createState() => _ProductItemsScreenState();
}

class _ProductItemsScreenState extends State<ProductItemsScreen> {
  late ProductPublication _publication = widget.publication;

  /// Какая группа раскрыта. Номер, а не объект: после обновления с сервера
  /// объекты новые, а выбор человека должен остаться прежним.
  int? _openGroupId;

  /*
   * ВЫБРАН ПУНКТ «БЕЗ КЛАСТЕРА» (15.12.2026).
   *
   * Отдельный признак, а не просто пустой `_openGroupId`: пустым он бывает
   * и когда группы ещё не загрузились, и тогда экран раскрывает первую. А
   * здесь человек выбрал это сам, и перебивать его выбор нельзя.
   */
  bool _bezKlastera = false;

  bool _isLoading = true;

  final TextEditingController _groupName = TextEditingController();

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _groupName.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    try {
      final fresh = await ProductsCabinetApi.publication(_publication.id);

      if (!mounted) return;

      setState(() {
        _publication = fresh;
        _isLoading = false;

        // Если раскрытая группа исчезла, раскрываем первую: пустой экран без
        // объяснения выглядит поломкой.
        final ids = fresh.groups.map((g) => g.id).toSet();

        if (!_bezKlastera && (_openGroupId == null || !ids.contains(_openGroupId))) {
          _openGroupId = fresh.groups.isEmpty ? null : fresh.groups.first.id;
        }

        _groupName.text = _openGroup?.name ?? '';
      });
    } catch (e) {
      log.e('Не удалось загрузить публикацию: $e');

      if (mounted) setState(() => _isLoading = false);
    }
  }

  ProductGroup? get _openGroup {
    // Человек выбрал «Без кластера»: группы нет, и позиция ляжет прямо в
    // витрину.
    if (_bezKlastera) return null;

    for (final group in _publication.groups) {
      if (group.id == _openGroupId) return group;
    }

    return null;
  }

  /// Завести группу: название и обложка одним диалогом.
  Future<void> _createGroup() async {
    final form = await showGroupDialog(context);

    if (form == null) return;

    try {
      final group = await ProductsCabinetApi.createGroup(
        publicationId: _publication.id,
        name: form.name,
      );

      // Обложку грузим вторым запросом: у новой группы её некуда было
      // грузить, пока группы не было.
      if (form.photoPath != null) {
        await ProductsCabinetApi.uploadGroupImage(group.id, form.photoPath!);
      }

      if (!mounted) return;

      setState(() => _openGroupId = group.id);

      await _reload();
    } catch (e) {
      log.e('Группа не завелась: $e');
      _say('Не получилось добавить группу.');
    }
  }

  /// Правка группы: тот же диалог, что и заведение, с заполненными полями.
  ///
  /// Сюда ведут и строка названия, и значок фотоаппарата на обложке: название
  /// и картинка меняются в одном месте, а не двумя разными жестами.
  Future<void> _editGroup(ProductGroup group) async {
    final form = await showGroupDialog(
      context,
      title: 'Изменить группу',
      initialName: group.name,
      imageUrl: group.image,
    );

    if (form == null) return;

    try {
      if (form.name != group.name) {
        await ProductsCabinetApi.renameGroup(group.id, form.name);
      }

      if (form.photoPath != null) {
        await ProductsCabinetApi.uploadGroupImage(group.id, form.photoPath!);
      }

      await _reload();
    } catch (e) {
      log.e('Группа не сохранилась: $e');
      _say('Не получилось сохранить группу.');
    }
  }

  Future<void> _deleteGroup(ProductGroup group) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: secondaryBackground,
        title: const Text('Удалить группу?',
            style: TextStyle(color: textPrimary, fontSize: 17)),

        // Прямо говорим, что будет с товарами: человек боится потерять
        // заведённое, и это законный страх.
        content: Text(
          group.productsCount == 0
              ? 'Группа пустая, удаляем.'
              : 'Позиции останутся в публикации, исчезнет только папка.',
          style: const TextStyle(color: textSecondary, fontSize: 14),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Отмена', style: TextStyle(color: textSecondary)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Удалить', style: TextStyle(color: activeIconColor)),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    try {
      await ProductsCabinetApi.deleteGroup(group.id);

      if (mounted) setState(() => _openGroupId = null);

      await _reload();
    } catch (e) {
      log.e('Группа не удалилась: $e');
      _say('Не получилось удалить группу.');
    }
  }

  /// Фотографии уже заведённой позиции.
  ///
  /// Сервер заменяет набор картинок целиком, а прежние имена файлов в
  /// приложение не приезжают — только готовые ссылки. Поэтому у позиции с
  /// фотографией сначала спрашиваем: то, что там лежит, заменится.
  Future<void> _setPositionImages(ProductPosition position) async {
    if (position.image != null) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          backgroundColor: secondaryBackground,
          title: const Text('Заменить фотографии?',
              style: TextStyle(color: textPrimary, fontSize: 17)),
          content: const Text(
            'Новые фотографии встанут вместо тех, что уже загружены.',
            style: TextStyle(color: textSecondary, fontSize: 14),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Отмена',
                  style: TextStyle(color: textSecondary)),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Заменить',
                  style: TextStyle(color: activeIconColor)),
            ),
          ],
        ),
      );

      if (confirmed != true || !mounted) return;
    }

    final picked = await pickProductPhotos(context, multiple: true);

    if (picked.isEmpty || !mounted) return;

    _say('Загружаем фотографии…');

    try {
      await ProductsCabinetApi.uploadPositionImages(position.id, picked);

      await _reload();
    } catch (e) {
      log.e('Фотографии позиции не загрузились: $e');
      _say('Фотографии не загрузились. Проверьте связь и попробуйте ещё раз.');
    }
  }

  /*
   * НАЙТИ СВОЙ ТОВАР ПО КОДУ (задача 38, 23.12.2026).
   *
   * Сканируем камерой и ищем среди позиций этой публикации: и по штрих-коду
   * с упаковки, и по внутреннему номеру магазина. Поиск по памяти, а не
   * запросом: позиции уже загружены, и ответ человек получает мгновенно.
   *
   * ВЕСОВЫЕ ТОВАРЫ СЮДА НЕ ПОПАДУТ, и это ожидаемо: у них магазин печатает
   * свой код на каждой упаковке, с зашитым весом, поэтому совпадения не
   * будет никогда. Что с ними делать, спрашиваем у Александра, см. план
   * задачи.
   */
  Future<void> _naytiPoKodu() async {
    final kod = await otskanirovatKod(context);

    if (kod == null || kod.isEmpty || !mounted) return;

    final vse = <ProductPosition>[
      ..._publication.ungrouped,
      for (final group in _publication.groups) ...group.products,
    ];

    ProductPosition? nayden;

    for (final poziciya in vse) {
      if (poziciya.barcode == kod || poziciya.shopCode == kod) {
        nayden = poziciya;
        break;
      }
    }

    if (nayden != null) {
      await _editPosition(nayden);

      return;
    }

    if (!mounted) return;

    /*
     * В ЭТОЙ ВИТРИНЕ НЕТ: СПРАШИВАЕМ СЕРВЕР (задача 38, 23.12.2026).
     *
     * У продавца бывает несколько точек продаж и несколько витрин. Товар с
     * этим кодом может лежать в соседней, и сказать «такого нет», не
     * спросив, значит соврать: человек заведёт второй такой же.
     */
    final chuzhoy = await ProductsCabinetApi.naytiPoKodu(kod);

    if (!mounted) return;

    if (chuzhoy != null) {
      await _otkrytChuzhuyuVitrinu(kod, chuzhoy);

      return;
    }

    final zavesti = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: secondaryBackground,
        title: const Text('Такого товара нет',
            style: TextStyle(color: textPrimary, fontSize: 18)),
        content: Text(
          'Код $kod ни у одного товара этой витрины не стоит. Завести новый '
          'товар с этим кодом?',
          style: const TextStyle(color: textSecondary, fontSize: 15),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Отмена',
                style: TextStyle(color: textMuted, fontSize: 15)),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Завести',
                style: TextStyle(color: activeIconColor, fontSize: 15)),
          ),
        ],
      ),
    );

    if (zavesti != true || !mounted) return;

    await _addPosition(shtrihKod: kod);
  }

  /*
   * ТОВАР НАШЁЛСЯ В ДРУГОЙ ВИТРИНЕ (задача 38, 23.12.2026).
   *
   * Говорим, где он лежит, и предлагаем туда перейти. Сами не прыгаем:
   * человек сканировал, стоя в этой витрине, и молча увести его в другую
   * значит запутать.
   */
  /// Где лежит найденный товар, человеческими словами.
  ///
  /// У товара, заведённого загрузкой таблицей или обменом с 1С, витрины нет
  /// вовсе: он лежит в общем списке товаров продавца. Говорить про «другую
  /// витрину» в этом случае значит отправить человека искать то, чего нет.
  String _gdeTovar(String kod, String nazvanie, bool estVitrina) {
    final chey = nazvanie.isEmpty
        ? 'у вашего товара'
        : 'у вашего товара «$nazvanie»';

    if (estVitrina) {
      return 'Код $kod стоит $chey в другой витрине.';
    }

    return 'Код $kod стоит $chey. Этот товар заведён не через витрину,'
        ' а загрузкой, поэтому открыть его здесь нельзя:'
        ' он лежит в общем списке ваших товаров.';
  }

  Future<void> _otkrytChuzhuyuVitrinu(
    String kod,
    Map<String, dynamic> tovar,
  ) async {
    final nazvanie = '${tovar['name'] ?? ''}'.trim();
    final publikaciya = tovar['publication_id'];

    final pereyti = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: secondaryBackground,
        title: Text(
          publikaciya is int ? 'Товар в другой витрине' : 'Товар найден',
          style: const TextStyle(color: textPrimary, fontSize: 18),
        ),
        content: Text(
          _gdeTovar(kod, nazvanie, publikaciya is int),
          style: const TextStyle(color: textSecondary, fontSize: 15),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Закрыть',
                style: TextStyle(color: textMuted, fontSize: 15)),
          ),
          if (publikaciya is int)
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Открыть',
                  style: TextStyle(color: activeIconColor, fontSize: 15)),
            ),
        ],
      ),
    );

    if (pereyti != true || publikaciya is! int || !mounted) return;

    try {
      final vitrina = await ProductsCabinetApi.publication(publikaciya);

      if (!mounted) return;

      await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => ProductItemsScreen(publication: vitrina),
        ),
      );
    } catch (e) {
      log.w('Не вышло открыть чужую витрину по коду: $e');

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Не получилось открыть ту витрину')),
      );
    }
  }

  /// Правка позиции: тот же экран, что и заведение, но с заполненной формой.
  Future<void> _editPosition(ProductPosition position) async {
    // Группы может не быть вовсе: позиция лежит в витрине без кластера
    // (15.12.2026). Раньше тут стоял выход, и такую позицию нельзя было
    // даже открыть на правку.
    final group = _openGroup;

    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => ProductPositionScreen(
          publication: _publication,
          group: group,
          nextPosition: position.position ?? 1,
          existing: position,
        ),
      ),
    );

    if (saved == true) await _reload();
  }

  /// [shtrihKod] приходит из поиска сканером: код уже известен, и человеку
  /// незачем вводить его второй раз (задача 38, 23.12.2026).
  Future<void> _addPosition({String? shtrihKod}) async {
    /*
     * ГРУППА НЕОБЯЗАТЕЛЬНА (15.12.2026, решение заказчика).
     *
     * Так было: без группы экран отказывался заводить позицию и просил
     * сначала создать кластер. Но кластер нужен не всем: человек, продающий
     * одни серьги, заводит товар и на этом заканчивает. Появится второй и
     * третий — разложит их по кластерам на экране кластеров.
     *
     * Группы нет — позиция ложится прямо в витрину, и сервер её принимает:
     * `group_id` у него необязательный.
     */
    final group = _openGroup;

    final nomer = group == null
        ? _publication.ungrouped.length + 1
        : group.productsCount + 1;

    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => ProductPositionScreen(
          publication: _publication,
          group: group,
          nextPosition: nomer,
          shtrihKod: shtrihKod,
        ),
      ),
    );

    if (saved != true) return;

    await _reload();

    if (!mounted) return;

    // Заведённая позиция НЕ опубликована, и человек должен увидеть это сразу,
    // а не обнаружить через неделю, что товара нет в продаже. Поэтому сразу
    // после «Сохранить» показываем сводку с кнопкой «Опубликовать» —
    // требование заказчика от 14.09.2026.
    //
    // Правка позиции сюда не ведёт: там человек занят одной карточкой и
    // возвращается к списку, а не заканчивает работу.
    await _openReview();
  }

  /// «Сохранить»: к сводке публикации.
  ///
  /// Сохранять здесь нечего — группы и позиции уходят на сервер сразу, как их
  /// завели. Кнопка означает «я закончил с группами», и дальше человек видит
  /// всё заведённое одним списком и оттуда публикует.
  Future<void> _openReview() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ProductReviewScreen(publication: _publication),
      ),
    );

    // Со сводки можно было менять группы и позиции.
    await _reload();
  }

  void _say(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: secondaryBackground),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: primaryBackground,
      body: SafeArea(
        child: _isLoading
            ? const Center(child: CircularProgressIndicator(color: activeIconColor))
            : _buildBody(),
      ),
    );
  }

  Widget _buildBody() {
    final group = _openGroup;

    return Column(
      children: [
        const Header(),
        const SizedBox(height: 12),

        Padding(
          padding: const EdgeInsets.symmetric(horizontal: defaultPadding),
          child: Row(
            children: [
              GestureDetector(
                onTap: () => Navigator.pop(context),
                // Нажатие на всю строку, а не только на стрелку: попасть пальцем
                // в иконку шириной 16 точек трудно, а заголовок рядом читается
                // как часть той же кнопки «назад».
                behavior: HitTestBehavior.opaque,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.arrow_back_ios,
                      color: textPrimary, size: 18),
                    const SizedBox(width: 8),
                    const Text(
                      'Добавить товар',
                      style: TextStyle(
                        color: textPrimary,
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              GestureDetector(
                onTap: () => Navigator.pop(context),
                child: const Text('Отмена',
                    style: TextStyle(color: activeIconColor, fontSize: 16)),
              ),
            ],
          ),
        ),

        Expanded(
          child: ListView(
            // Отступ сверху поджат (15.12.2026): между шапкой и подсказками
            // было слишком много воздуха.
            padding: const EdgeInsets.fromLTRB(
              defaultPadding,
              6,
              defaultPadding,
              24,
            ),
            children: [
              _hintLink('Как это работает?'),
              _hintLink('Что такое группы?'),

              // Пока есть что публиковать, говорим об этом прямо здесь.
              //
              // Экран открывается и из предпросмотра со сводки, и человек
              // видит свои товары ровно так, как их увидит покупатель. Без
              // этой полосы он решает, что товар уже продаётся, закрывает
              // приложение и ждёт заказов, которых не будет.
              //
              // Условие не `isPublished`, а `hasUnpublished`: витрина может
              // быть опубликована на прошлой неделе, а добавленная сегодня
              // позиция всё ещё ждать кнопки. Поймали 14.09.2026.
              if (_publication.hasUnpublished) _draftNotice(),

              const SizedBox(height: 3),
              const Text('Категория',
                  style: TextStyle(color: textPrimary, fontSize: 15)),
              const SizedBox(height: 8),

              // Раздел, выбранный на прошлом экране. Человек проваливается
              // сюда через несколько экранов подряд и к моменту заведения
              // групп уже не помнит, куда именно кладёт товар.
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: formBackground,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _publication.categoryName.isEmpty
                          ? 'Раздел не указан'
                          : _publication.categoryName,
                      style: TextStyle(
                        color: _publication.categoryName.isEmpty
                            ? textMuted
                            : textPrimary,
                        fontSize: 15,
                      ),
                    ),
                    if (_publication.categoryPath.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        _publication.categoryPath,
                        style: const TextStyle(color: textMuted, fontSize: 12),
                      ),
                    ],
                  ],
                ),
              ),

              const SizedBox(height: 8),
              const Text('Название группы',
                  style: TextStyle(color: textPrimary, fontSize: 15)),
              const SizedBox(height: 8),
              GestureDetector(
                onTap: group == null ? null : () => _editGroup(group),
                child: Container(
                  height: 48,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: BoxDecoration(
                    color: formBackground,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          group?.name ?? 'Группы пока нет',
                          style: TextStyle(
                            color: group == null ? textMuted : textPrimary,
                            fontSize: 15,
                          ),
                        ),
                      ),

                      // Карандаш, а не молчаливое нажатие по строке: иначе про
                      // переименование группы никто не догадается.
                      if (group != null)
                        const Icon(Icons.edit_outlined,
                            color: activeIconColor, size: 18),
                    ],
                  ),
                ),
              ),

              /*
               * ОТСКАНИРОВАЛ И НАШЁЛ (задача 38, 23.12.2026).
               *
               * Продавец держит упаковку в руках: он наводит камеру и сразу
               * попадает в нужную карточку, не вспоминая, как он её назвал и
               * в каком кластере она лежит.
               *
               * Ищем по витрине этой публикации, по штрих-коду и по
               * внутреннему номеру магазина. Не нашли — предлагаем завести
               * новую позицию с уже вписанным кодом: это второй сценарий,
               * про который говорил Александр.
               */
              const SizedBox(height: 16),
              GestureDetector(
                onTap: _naytiPoKodu,
                child: Container(
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: formBackground,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.qr_code_scanner,
                          color: activeIconColor, size: 20),
                      SizedBox(width: 8),
                      Text(
                        'Найти по штрих-коду',
                        style: TextStyle(
                          color: activeIconColor,
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 16),
              _groupsStrip(),

              const SizedBox(height: 7),
              Text(
                group == null
                    ? (_publication.groups.isEmpty
                        ? 'Товары витрины'
                        : 'Товары без кластера')
                    : 'Содержимое группы: ${group.name}',
                style: const TextStyle(
                  color: textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 12),
              _positionsGrid(group),
            ],
          ),
        ),

        Padding(
          padding: const EdgeInsets.fromLTRB(
            defaultPadding,
            0,
            defaultPadding,
            16,
          ),
          child: GestureDetector(
            onTap: _openReview,
            child: Container(
              height: 52,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: activeIconColor,
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Text(
                'Сохранить',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _hintLink(String text) => Padding(
        // Строки подсказок стоят вплотную (15.12.2026): это две соседние
        // ссылки, а не два блока.
        padding: const EdgeInsets.only(bottom: 3),
        child: Text(
          text,
          style: const TextStyle(color: activeIconColor, fontSize: 14),
        ),
      );

  /// Полоса «ещё не опубликовано».
  ///
  /// Не диалог и не всплывающее сообщение: человек должен видеть это всё
  /// время, пока смотрит товары, а не один раз при входе.
  Widget _draftNotice() {
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: draftBackground,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: draftBorder),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline, color: draftAccent, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              // Говорим по-разному: «ничего не опубликовано» и «новое ждёт
              // публикации» это разные новости, и вторую человек иначе
              // пропустит — витрина-то у него уже работает.
              _publication.isPublished
                  ? 'Новые позиции ещё не опубликованы: '
                        '${_publication.unpublishedCount} шт. Покупатели их '
                        'не видят, пока вы не нажмёте «Опубликовать».'
                  : 'Товары ещё не опубликованы. Покупатели их не видят: '
                        'вернитесь назад и нажмите «Опубликовать».',
              style: const TextStyle(
                color: draftText,
                fontSize: 13,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Лента групп с обложками и плиткой «плюс».
  ///
  /// Высота считается, а не подбирается на глаз: обложка 88, отступ 4 и две
  /// строки подписи по 12 кегля. При 116 подпись из двух строк не влезала, и
  /// у групп с длинным названием («Бесплатно (животные и вязка)») экран
  /// показывал полосатую ленту переполнения. Поймали 14.09.2026.
  Widget _groupsStrip() {
    // Лента по высоте содержимого, а не числом: при коротких названиях
    // фиксированная высота оставляла пустую полосу снизу (23.09.2026).
    /*
     * ПЛИТКА «БЕЗ КЛАСТЕРА» (15.12.2026).
     *
     * Нужна, когда кластеры у человека уже есть, а новый товар он класть в
     * них не хочет. Без неё экран всегда открывал первый кластер, и завести
     * позицию мимо кластеров было нечем.
     *
     * Стоит ПЕРВОЙ в ленте: это «никуда», и искать её в конце, за десятком
     * кластеров, человек не станет.
     */
    Widget plitkaBezKlastera() {
      return GestureDetector(
        onTap: () => setState(() {
          _bezKlastera = true;
          _openGroupId = null;
        }),
        child: SizedBox(
          width: 116,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: double.infinity,
                height: 88,
                decoration: BoxDecoration(
                  color: formBackground,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: _bezKlastera ? activeIconColor : Colors.transparent,
                    width: 2,
                  ),
                ),
                child: const Icon(Icons.inventory_2_outlined,
                    color: textSecondary, size: 24),
              ),
              const SizedBox(height: 4),
              Flexible(
                child: Text(
                  'Без кластера',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: _bezKlastera ? textPrimary : textSecondary,
                    fontSize: 11,
                    height: 1.2,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    Widget tile(BuildContext context, int index) {
          if (index == _publication.groups.length) {
            // Плитка «плюс» той же формы и того же размера, что обложка
            // группы, и прижата к верху: лента идёт одной строкой, и плитка
            // другой высоты сбивает её.
            return SizedBox(
              width: 116,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  GestureDetector(
                    onTap: _createGroup,
                    child: Container(
                      width: double.infinity,
                      height: 88,
                      decoration: BoxDecoration(
                        color: formBackground,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(Icons.add_circle_outline,
                          color: textSecondary, size: 24),
                    ),
                  ),
                ],
              ),
            );
          }

          final group = _publication.groups[index];
          final isOpen = group.id == _openGroupId;

          return GestureDetector(
            onTap: () => setState(() {
              _openGroupId = group.id;
              _bezKlastera = false;
            }),
            onLongPress: () => _deleteGroup(group),
            child: SizedBox(
              width: 116,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Stack(
                    children: [
                      Container(
                        // Ширину задаём явно. Container с ребёнком и без
                        // ширины сжимается до этого ребёнка, и группа без
                        // обложки выходила узкой полоской в ширину значка,
                        // а с обложкой — нормальной плиткой.
                        width: double.infinity,
                        height: 88,
                        decoration: BoxDecoration(
                          color: formBackground,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: isOpen ? activeIconColor : Colors.transparent,
                            width: 2,
                          ),
                          image: group.image == null
                              ? null
                              : DecorationImage(
                                  image: NetworkImage(group.image!),
                                  fit: BoxFit.cover,
                                ),
                        ),
                        child: group.image != null
                            ? null
                            : const Icon(Icons.photo_outlined,
                                color: textMuted, size: 24),
                      ),

                      // Значок фотоаппарата в углу: обложку ставят прямо
                      // отсюда. Прятать это в длинное нажатие нельзя — про
                      // длинное нажатие человек не догадается.
                      Positioned(
                        right: 4,
                        bottom: 4,
                        child: GestureDetector(
                          onTap: () => _editGroup(group),
                          child: Container(
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.55),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Icon(Icons.photo_camera_outlined,
                                color: Colors.white, size: 16),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),

                  // Flexible, а не голый Text: человек мог увеличить шрифт в
                  // системе, и тогда даже посчитанной высоты не хватит.
                  // Подпись в этом случае обрежется, а не порвёт ленту.
                  Flexible(
                    child: Text(
                      group.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: isOpen ? textPrimary : textSecondary,
                        fontSize: 11,
                        height: 1.2,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Плитку показываем ТОЛЬКО когда товары без кластера уже есть
            // (15.12.2026): пустой пункт в ленте сбивал с толку, а завести
            // позицию мимо кластеров можно прямо в её форме.
            if (_publication.ungrouped.isNotEmpty) ...[
              plitkaBezKlastera(),
              const SizedBox(width: 0),
            ],
            for (var index = 0; index < _publication.groups.length + 1; index++) ...[
              const SizedBox(width: 12),
              tile(context, index),
            ],
          ],
        ),
      ),
    );
  }

  Widget _positionsGrid(ProductGroup? group) {
    // Группа не выбрана — показываем позиции, лежащие в витрине без
    // кластера (15.12.2026). Раньше тут всегда было пусто, и заведённый без
    // группы товар человек больше не видел.
    final positions = group?.products ?? _publication.ungrouped;

    return TileGrid(
      children: [
        ...positions.map(_positionCard),
        // Плитка «Добавить позицию» ровно того же размера и формы, что
        // картинка позиции, и прижата к верху: подписи под карточками разной
        // длины, и плитка в 180 точек торчала из ряда.
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GestureDetector(
              onTap: _addPosition,
              child: AspectRatio(
                aspectRatio: 1,
                child: Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: formBackground,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.add_circle_outline,
                          color: textSecondary, size: 24),
                      SizedBox(height: 8),
                      Text('Добавить позицию',
                          style: TextStyle(color: textSecondary, fontSize: 13)),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _positionCard(ProductPosition position) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
          Stack(
            children: [
              AspectRatio(
                aspectRatio: 1,
                child: Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: formBackground,
                    borderRadius: BorderRadius.circular(8),

                    // Жёлтая рамка = позиция не опубликована.
                    //
                    // Полоса наверху говорит, что что-то ждёт публикации, а
                    // рамка отвечает, что именно: в витрине из двадцати
                    // позиций новую иначе ищут перебором. Опубликованные
                    // позиции рамки не получают вовсе, чтобы отличие
                    // бросалось в глаза.
                    border: position.isPublished
                        ? null
                        : Border.all(color: draftAccent, width: 3),
                    image: position.image == null
                        ? null
                        : DecorationImage(
                            image: NetworkImage(position.image!),
                            fit: BoxFit.cover,
                          ),
                  ),
                  child: position.image != null
                      ? null
                      : const Icon(Icons.photo_outlined,
                          color: textMuted, size: 24),
                ),
              ),
              Positioned(
                right: 6,
                bottom: 6,
                child: GestureDetector(
                  onTap: () => _setPositionImages(position),
                  child: Container(
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Icon(Icons.photo_camera_outlined,
                        color: Colors.white, size: 18),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),

          // Название и карандаш в одной строке: правка начинается там же, где
          // человек читает название, а не в отдельном меню.
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  position.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    // Название тем же жёлтым, что и рамка: на сводке позиция
                    // отмечена именно так, и человек должен узнавать одно и
                    // то же состояние на обоих экранах.
                    color: position.isPublished ? textPrimary : draftAccent,
                    fontSize: 14,
                  ),
                ),
              ),
              GestureDetector(
                onTap: () => _editPosition(position),
                child: const Padding(
                  padding: EdgeInsets.only(left: 6, top: 2),
                  child: Icon(Icons.edit_outlined,
                      color: activeIconColor, size: 18),
                ),
              ),
            ],
          ),

          const SizedBox(height: 2),
          Text(
            _price(position.price),
            style: const TextStyle(color: textSecondary, fontSize: 13),
          ),

          /*
           * КЛАСТЕР ЭТО ГРУППА, В КОТОРОЙ ЛЕЖИТ ПОЗИЦИЯ (15.12.2026).
           *
           * Так было: здесь всегда стояло название самой позиции. Это была
           * заглушка с макета, оставленная до того, как заказчик назвал,
           * что кластер значит. Выглядело как ошибка: куртка лежит в
           * «Куртки зима», а в строке написано «Ветровка с капюшоном».
           *
           * Теперь пишем название группы. У позиции без группы названия
           * кластера нет, и там по решению заказчика остаётся имя товара,
           * как было.
           */
          const SizedBox(height: 4),
          _attributeLine('Кластер', _nazvanieKlastera(position), muted: true),

          // Цвет товара и его размеры (14.09.2026).
          //
          // Отдельной строкой, а не среди характеристик раздела: «Цвет» и
          // «Размер» в списке ниже это ОПИСАНИЕ модели, которое продавец
          // выбрал в форме, а здесь то, что реально лежит на складе и
          // заказывается.
          if (position.color != null || position.variants.isNotEmpty)
            _variantsLine(position),

          // Характеристики раздела, КРОМЕ цвета и размера: они уже показаны
          // строкой выше, и притом по-настоящему — тем, что лежит на складе.
          // Строка характеристики это описание модели, и рядом со строкой
          // склада она читалась как задвоение (Аня 14.09.2026).
          for (final attribute in position.attributes)
            if (!_isVariantAttribute(attribute.title))
              _attributeLine(attribute.title, attribute.value),
      ],
    );
  }

  /// Характеристика про цвет или размер?
  ///
  /// Такие в карточке не показываем: цвет и размеры товара приходят из его
  /// собственных полей и из вариантов, а характеристика раздела говорила бы о
  /// том же самом вторым голосом.
  bool _isVariantAttribute(String title) {
    final lower = title.toLowerCase();

    return lower.contains('цвет') || lower.contains('размер');
  }

  /// Строка «Цвет и размеры»: квадратик цвета и перечень размеров.
  ///
  /// Цвет у товара один: другой цвет это другой товар в том же кластере.
  /// Размеры перечисляем все, что заведены, — они и есть то, что покупатель
  /// выбирает в карточке.
  Widget _variantsLine(ProductPosition position) {
    final colorName = position.color?.name;

    // Сначала КОД из справочника, и только потом словарь названий: код ведёт
    // администратор, и он точнее нашей таблицы известных слов.
    final swatch = _hex(position.color?.code) ??
        (colorName == null ? null : colorByName(colorName));

    final sizes = <String>[];

    for (final variant in position.variants) {
      final size = variant.dimension?.name;

      if (size != null && size.isNotEmpty && !sizes.contains(size)) {
        sizes.add(size);
      }
    }

    // Цвет и размеры РАЗНЫМИ строками: в узкой колонке сетки они склеивались
    // в кашу, и длинный перечень размеров переносился прямо посреди
    // квадратика цвета.
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (swatch != null)
            Text.rich(
              TextSpan(
                children: [
                  const TextSpan(
                    text: 'Цвет: ',
                    style: TextStyle(color: textSecondary, fontSize: 13),
                  ),
                  WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: colorSwatch(swatch, size: 16),
                  ),
                ],
              ),
            ),
          if (sizes.isNotEmpty)
            Padding(
              padding: EdgeInsets.only(top: swatch != null ? 2 : 0),
              child: Text.rich(
                TextSpan(
                  children: [
                    const TextSpan(
                      text: 'Размеры: ',
                      style: TextStyle(color: textSecondary, fontSize: 13),
                    ),
                    TextSpan(
                      text: sizes.join(', '),
                      style: const TextStyle(color: textPrimary, fontSize: 13),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// «#43A047» в цвет. Пусто, если код кривой или его нет.
  Color? _hex(String? code) {
    final hex = (code ?? '').replaceFirst('#', '').trim();

    if (hex.length != 6) return null;

    final value = int.tryParse(hex, radix: 16);

    return value == null ? null : Color(0xFF000000 | value);
  }

  /// Цена без хвоста «.0»: 4559.0 читается как ошибка, а не как цена.
  String _price(num value) {
    final rounded = value % 1 == 0 ? value.toInt().toString() : '$value';
    final digits = rounded.split('').reversed.toList();
    final grouped = <String>[];

    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && i % 3 == 0) grouped.add(' ');

      grouped.add(digits[i]);
    }

    return '${grouped.reversed.join()} ₽';
  }

  /// Строка «Размер: 54» под карточкой.
  ///
  /// Одним текстовым блоком, а не строкой из двух колонок: у длинного
  /// значения вторая строка уезжала вправо, под колонку значения, и подписи
  /// шли рваной лесенкой. Text.rich переносит всё по левому краю.
  ///
  /// Набор характеристик у каждого раздела свой, поэтому строки не зашиты, а
  /// приходят с сервера: в мебели тут будут «Материал» и «Ширина».
  /// Название кластера позиции: группа, в которой она лежит.
  ///
  /// Группу ищем среди групп этой витрины по её номеру. Не нашли или группы
  /// нет вовсе — отдаём имя позиции, как было до 15.12.2026.
  String _nazvanieKlastera(ProductPosition position) {
    for (final group in _publication.groups) {
      if (group.id == position.groupId) return group.name;
    }

    return position.name;
  }

  Widget _attributeLine(String title, String value, {bool muted = false}) {
    // Цветов у позиции бывает несколько: сервер отдаёт их одной строкой через
    // запятую. Разбираем и рисуем квадратиками.
    final swatches = isColorAttribute(title)
        ? value
              .split(',')
              .map((item) => colorByName(item))
              .whereType<Color>()
              .toList()
        : const <Color>[];

    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '${_shortTitle(title)}: ',
              style: const TextStyle(color: textSecondary, fontSize: 13),
            ),
            if (swatches.isNotEmpty)
              for (final color in swatches)
                WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: colorSwatch(color, size: 16),
                  ),
                )
            else
              TextSpan(
                text: value,
                style: TextStyle(
                  color: muted ? textMuted : textPrimary,
                  fontSize: 13,
                ),
              ),
          ],
        ),
        textAlign: TextAlign.start,
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }

  /// Название характеристики для карточки.
  ///
  /// В форме поле называется так, как его завёл администратор, — «Выберите
  /// размер». Под карточкой это читается странно: там уже выбранное значение,
  /// а не приглашение выбрать. Приглашение отрезаем.
  String _shortTitle(String title) {
    for (final prefix in const ['Выберите ', 'Выбери ', 'Выбрать ', 'Укажите ']) {
      if (title.startsWith(prefix)) {
        final rest = title.substring(prefix.length);

        if (rest.isEmpty) return title;

        return rest[0].toUpperCase() + rest.substring(1);
      }
    }

    return title;
  }
}
