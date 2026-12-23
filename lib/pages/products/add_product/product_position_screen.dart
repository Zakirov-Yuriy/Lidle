// ============================================================
// Экран «Добавить позицию» (макет 09.09.2026).
// ============================================================
//
// Позиция это обычный товар: она сохраняется той же ручкой `/me/products`,
// что и всё остальное в кабинете, и попадает на витрину отдельной карточкой
// с кнопкой «в корзину».
//
// Поля «Тип одежды», «С принтом», «Выберите размер», «Цвет» на макете
// выглядят как обычные выпадашки, но это ХАРАКТЕРИСТИКИ РАЗДЕЛА: их набор
// заводит администратор в супер-админке, и для другого раздела он будет
// другим. Поэтому они рисуются динамически теми же виджетами и диалогами,
// что и в форме подачи объявления, — см. ProductAttributesForm.
//
// Блок «Кластер» ведёт на экран кластеров, у которого пока нет бэкенда:
// заказчик не назвал, что кластер значит. Подробности там же.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lidle/constants.dart';
import 'package:lidle/core/logger.dart';
import 'package:lidle/models/filter_models.dart';
import 'package:lidle/models/products/product_publication.dart';
import 'package:lidle/pages/dynamic_filter/widgets/labeled_dropdown.dart';
import 'package:lidle/widgets/dialogs/selection_dialog.dart';
import 'package:lidle/pages/products/add_product/product_attributes_form.dart';
import 'package:lidle/pages/products/add_product/photo_source_sheet.dart';
import 'package:lidle/pages/products/add_product/product_clusters_screen.dart';
import 'package:lidle/services/api/products_cabinet_api.dart';
import 'package:lidle/widgets/scanner/skaner_koda.dart';
import 'package:lidle/services/api/products_delivery_api.dart';
import 'package:lidle/widgets/components/custom_checkbox.dart';
import 'package:lidle/widgets/components/header.dart';

class ProductPositionScreen extends StatefulWidget {
  const ProductPositionScreen({
    super.key,
    required this.publication,
    this.group,
    this.nextPosition = 1,
    this.existing,
    this.shtrihKod,
  });

  final ProductPublication publication;
  /// Группа, она же кластер, в которую кладём позицию.
  ///
  /// Пусто значит, что позиция заводится БЕЗ ГРУППЫ (15.12.2026): кластер
  /// нужен не всем, человек с одним товаром обходится без него, а отнести
  /// позицию в группу можно потом, на экране кластеров.
  final ProductGroup? group;

  /// Номер позиции по умолчанию: следующий по счёту в группе.
  final int nextPosition;

  /// Позиция, которую правим. Пусто — заводим новую.
  ///
  /// Экран один на оба случая намеренно: поля, характеристики и проверки у
  /// заведения и правки одни и те же, а вторая форма разъехалась бы с первой
  /// на первой же правке макета.
  final ProductPosition? existing;

  /// Код, прочитанный сканером на экране витрины (задача 38, 23.12.2026).
  /// Подставляется в поле штрих-кода у НОВОГО товара: человек только что
  /// отсканировал упаковку, и вводить тот же код руками незачем.
  final String? shtrihKod;

  @override
  State<ProductPositionScreen> createState() => _ProductPositionScreenState();
}

class _ProductPositionScreenState extends State<ProductPositionScreen> {
  /// Столько символов просит макет в описании позиции.
  static const int _minDescription = 70;

  /// Столько же картинок, сколько у объявления и у товара в кабинете.
  static const int _maxPhotos = 15;

  final _name = TextEditingController();
  final _position = TextEditingController();
  final _price = TextEditingController();
  final _quantity = TextEditingController();
  final _description = TextEditingController();

  /*
   * ЗАДАЧА 38 (23.12.2026): коды товара.
   *
   * `_shtrihKod` это код с упаковки, его читает сканер. `_nomerVMagazine`
   * это внутренний номер товара в учётной системе магазина, тот самый, что
   * напечатан на ценнике отдельной строкой.
   *
   * С артикулом продавца не путать: артикул человек показывает покупателю, а
   * эти два покупателю не видны вовсе.
   */
  final _shtrihKod = TextEditingController();
  final _nomerVMagazine = TextEditingController();

  final _attributes = ProductAttributesController();

  /// Бренды продавца в этом разделе и выбранный. Поле выбора, а не ввод:
  /// бренд у публикации уже есть, а вписанное руками название заводило бы
  /// новый бренд на каждую опечатку.
  List<ProductBrand> _brands = const [];
  ProductBrand? _brand;

  List<Attribute> _fields = const [];

  // ── Цвет и размеры (14.09.2026) ────────────────────────────────────────
  //
  // Товар это модель ОДНОГО ЦВЕТА с набором размеров: чёрная куртка S…XXL —
  // одна позиция, такая же зелёная — вторая позиция в том же кластере.
  // Поэтому цвет здесь один, а размеров сразу несколько.
  //
  // Размеры хранятся вариантами товара: у каждого свой остаток, и заказывают
  // именно размер. Экран об этом не знает — он просто присылает список.
  List<ProductColor> _colors = const [];
  List<ProductDimension> _dimensions = const [];

  // Нужны ли этому разделу цвет и размеры (17.09.2026).
  //
  // Решает не приложение, а администратор: он заводит разделу характеристики
  // «Цвет» и «Размер», а сервер присылает готовый ответ. До этого поля
  // рисовались всем подряд, и продавец, заводящий блюдо в разделе «Доставка
  // ресторана», видел «Цвет» и «Выберите размер» (нашёл Саша 17.09.2026).
  //
  // По умолчанию true: старый сервер признака не присылает, и спрятать поля
  // у всех значило бы сломать одежду ради еды.
  bool _hasColors = true;
  bool _hasSizes = true;

  ProductColor? _color;
  final Set<int> _sizes = <int>{};

  /// Уже загруженные фотографии: готовые ссылки с сервера.
  ///
  /// Показываем их при правке, но дописать к ним новые нельзя: сервер
  /// заменяет набор целиком, а имена файлов в приложение не приезжают. Поэтому
  /// выбор новых означает замену, и экран говорит об этом прямо.
  final List<String> _saved = [];

  /// Выбранные фотографии позиции: пути к файлам на телефоне.
  ///
  /// Уходят на сервер уже ПОСЛЕ сохранения товара: ручка картинок принимает
  /// их только к существующей записи. Поэтому до нажатия «Сохранить» они
  /// живут здесь и показываются прямо с диска.
  final List<String> _photos = [];

  /*
   * СЛУЖБЫ ДОСТАВКИ ЭТОЙ ПОЗИЦИИ (задача 119, 14.12.2026).
   *
   * Продавец отмечает, какими службами возится эта вещь. Пустой набор
   * значит, что службами её не возят вовсе, и покупателю доставка службой
   * предложена не будет.
   *
   * Те же галочки есть на экране доставки, списком по всей витрине. Два
   * места сознательно: там удобно разметить сразу всё, здесь — заполнить
   * одну вещь, не выходя из её формы.
   */
  /*
   * КЛАСТЕР ВЫБИРАЕТСЯ ПРЯМО ЗДЕСЬ (15.12.2026, просьба заказчика).
   *
   * По умолчанию стоит тот, из которого человек пришёл. Нажатием он
   * выбирает любой свой кластер этой витрины или пункт «Без кластера», и
   * тогда позиция ляжет прямо в витрину.
   *
   * null означает «без кластера», и это осознанный выбор, а не «не знаю»:
   * поэтому при сохранении мы шлём group_id всегда, когда человек его
   * трогал.
   */
  ProductGroup? _gruppa;
  bool _gruppaVybrana = false;

  List<DeliveryProviderChoice> _sluzhby = const [];
  final Set<String> _vybranyeSluzhby = <String>{};

  bool _isLoading = true;
  bool _isSaving = false;
  final Map<String, String> _errors = {};

  @override
  void initState() {
    super.initState();

    final existing = widget.existing;

    _position.text = '${existing?.position ?? widget.nextPosition}';

    // Пока список не приехал, показываем бренд публикации: он верен в
    // большинстве случаев, и пустое поле на секунду выглядит потерей данных.
    final brandId = existing?.brandId ?? widget.publication.brandId;
    final brandName = widget.publication.brandName;

    if (brandId != null) {
      _brand = ProductBrand(id: brandId, name: brandName ?? '');
    }

    if (widget.shtrihKod != null && widget.shtrihKod!.isNotEmpty) {
      _shtrihKod.text = widget.shtrihKod!;
    }

    if (existing != null) {
      _name.text = existing.name;
      _price.text = existing.price.toString();
      _quantity.text = '${existing.stockQuantity}';
      _description.text = existing.description;
      _shtrihKod.text = existing.barcode;
      _nomerVMagazine.text = existing.shopCode;
      _saved.addAll(existing.images);
      _vybranyeSluzhby.addAll(existing.deliveryProviders);
    }

    _gruppa = widget.group;

    _loadFields();
    _zagruzitSluzhby();
  }

  @override
  void dispose() {
    _name.dispose();
    _position.dispose();
    _price.dispose();
    _quantity.dispose();
    _description.dispose();
    _shtrihKod.dispose();
    _nomerVMagazine.dispose();
    _attributes.dispose();
    super.dispose();
  }

  /// Список служб с признаком подключения. Отказ сервера форму не роняет:
  /// без списка блок просто не показывается.
  Future<void> _zagruzitSluzhby() async {
    try {
      final page = await ProductsDeliveryApi.providers(widget.publication.id);

      if (!mounted) return;

      setState(() {
        _sluzhby = page.providers;

        // У новой позиции сервер ещё ничего не знает, а у существующей
        // отметки могли поменять с экрана доставки: берём свежие.
        final existing = widget.existing;

        if (existing != null) {
          for (final product in page.products) {
            if (product.id != existing.id) continue;

            _vybranyeSluzhby
              ..clear()
              ..addAll(product.providers);
          }
        }
      });
    } catch (e) {
      log.d('Службы доставки для позиции не пришли: $e');
    }
  }

  /// Блок галочек «Доставка службами».
  ///
  /// Неподключённую службу показываем тоже, но серой и с подписью: иначе
  /// человек не понимает, почему СДЭК, о котором он знает, пропал. Нажатие
  /// на неё ведёт на экран подключения.
  Widget _blokSluzhb() {
    if (_sluzhby.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 20),
        const Text(
          'Доставка службами',
          style: TextStyle(
            color: textPrimary,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Отметьте, какими службами возится этот товар. Без отметки '
          'доставка службой покупателю не предлагается.',
          style: TextStyle(color: textMuted, fontSize: 12),
        ),
        const SizedBox(height: 8),
        for (final sluzhba in _sluzhby) _strokaSluzhby(sluzhba),
      ],
    );
  }

  Widget _strokaSluzhby(DeliveryProviderChoice sluzhba) {
    final otmechena = _vybranyeSluzhby.contains(sluzhba.key);

    return GestureDetector(
      onTap: () async {
        if (!sluzhba.connected) {
          await Navigator.pushNamed(context, '/delivery_connections');
          await _zagruzitSluzhby();

          return;
        }

        setState(() {
          if (otmechena) {
            _vybranyeSluzhby.remove(sluzhba.key);
          } else {
            _vybranyeSluzhby.add(sluzhba.key);
          }
        });
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            // Чекбокс наш, тот же, что и на остальных экранах приложения.
            // У неподключённой службы вместо него замок: отмечать нечего,
            // нажатие ведёт на подключение.
            if (sluzhba.connected)
              CustomCheckbox(
                value: otmechena,
                onChanged: (_) {
                  setState(() {
                    if (otmechena) {
                      _vybranyeSluzhby.remove(sluzhba.key);
                    } else {
                      _vybranyeSluzhby.add(sluzhba.key);
                    }
                  });
                },
              )
            else
              const Icon(Icons.lock_outline, color: Colors.white38, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                sluzhba.connected
                    ? sluzhba.title
                    : '${sluzhba.title} — не подключена',
                style: TextStyle(
                  color: sluzhba.connected ? textPrimary : textMuted,
                  fontSize: 14,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _loadFields() async {
    // Бренды тянем рядом с полями и молча переживаем отказ: без списка
    // остаётся бренд публикации, и позиция всё равно сохранится.
    final brands = _loadBrands();

    try {
      final form = await ProductsCabinetApi.positionFields(
        widget.publication.categoryId,
      );

      final fields = form.fields;

      _brands = await brands;

      // Справочники цвета и размера: их ведёт администратор, один на всю
      // площадку. Ошибку глушим — без справочников форма всё равно должна
      // открыться, просто цвет с размерами выбрать будет нечем.
      try {
        final colors = await ProductsCabinetApi.colors();
        final dimensions = await ProductsCabinetApi.dimensions();

        _colors = colors;
        _dimensions = dimensions;
      } catch (e) {
        log.e('Справочники цвета и размера не загрузились: $e');
      }

      if (!mounted) return;

      setState(() {
        _fields = fields.where(_isRealField).toList();
        _hasColors = form.hasColors;
        _hasSizes = form.hasSizes;
        _brand = _knownBrand(_brand);
        _isLoading = false;

        _prefillVariants();

        // Подставляем сохранённое ПОСЛЕ полей: выбранные варианты приходят
        // номерами значений, а перевести их в названия можно только по
        // справочнику раздела.
        _attributes.fields = _fields;

        final existing = widget.existing;

        if (existing != null) _attributes.prefill(existing.attributes);
      });
    } catch (e) {
      log.e('Характеристики раздела не загрузились: $e');

      _brands = await brands;

      // Форму всё равно показываем: без характеристик товар сохранить можно,
      // а пустой экран человеку не объяснить.
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// Подставить цвет и размеры уже заведённой позиции.
  ///
  /// Цвет лежит на самой позиции, размеры — в её вариантах. Человек открывает
  /// чёрную куртку карандашом и видит выбранным чёрный и все её размеры:
  /// именно из этого состояния он делает зелёную «Сохранить как новый».
  void _prefillVariants() {
    final existing = widget.existing;

    if (existing == null) return;

    final colorId = existing.color?.id;

    if (colorId != null) {
      for (final color in _colors) {
        if (color.id == colorId) {
          _color = color;

          break;
        }
      }
    }

    for (final variant in existing.variants) {
      final sizeId = variant.dimension?.id;

      if (sizeId != null) _sizes.add(sizeId);
    }
  }

  Future<List<ProductBrand>> _loadBrands() async {
    try {
      return await ProductsCabinetApi.myBrands(
        categoryId: widget.publication.categoryId,
      );
    } catch (e) {
      log.d('Бренды не пришли: $e');

      return const [];
    }
  }

  /// Тот же бренд, но с названием из списка.
  ///
  /// В публикации приезжает только номер и название бренда публикации, а в
  /// списке у бренда есть ещё и счётчик товаров. Берём запись из списка, если
  /// она там есть.
  ProductBrand? _knownBrand(ProductBrand? brand) {
    if (brand == null) return null;

    for (final item in _brands) {
      if (item.id == brand.id) return item;
    }

    return brand.name.isEmpty ? null : brand;
  }

  /// Выбор бренда: свои в этом разделе плюс «Новый бренд».
  Future<void> _pickBrand() async {
    final chosen = await showModalBottomSheet<Object>(
      context: context,
      backgroundColor: primaryBackground,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(defaultPadding, 20, defaultPadding, 12),
              child: Text(
                'Бренд товара',
                style: TextStyle(
                  color: textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: _brands.length,
                itemBuilder: (context, index) {
                  final brand = _brands[index];

                  return ListTile(
                    title: Text(
                      brand.name,
                      style: const TextStyle(color: textPrimary, fontSize: 15),
                    ),
                    subtitle: Text(
                      brand.productsCount == 0
                          ? 'Пока без товаров'
                          : 'Товаров: ${brand.productsCount}',
                      style: const TextStyle(color: textMuted, fontSize: 12),
                    ),
                    trailing: brand.id == _brand?.id
                        ? const Icon(Icons.check,
                            color: activeIconColor, size: 20)
                        : null,
                    onTap: () => Navigator.pop(context, brand),
                  );
                },
              ),
            ),
            const Divider(color: Color(0xFF2A3744), height: 1),
            ListTile(
              leading: const Icon(Icons.add_circle_outline,
                  color: activeIconColor, size: 24),
              title: const Text(
                'Новый бренд',
                style: TextStyle(color: activeIconColor, fontSize: 15),
              ),
              onTap: () => Navigator.pop(context, 'new'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );

    if (!mounted) return;

    if (chosen is ProductBrand) {
      setState(() => _brand = chosen);

      return;
    }

    if (chosen == 'new') await _askNewBrand();
  }

  /// Завести бренд прямо из формы позиции.
  Future<void> _askNewBrand() async {
    final field = TextEditingController();

    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: secondaryBackground,
        title: const Text('Новый бренд',
            style: TextStyle(color: textPrimary, fontSize: 17)),
        content: TextField(
          controller: field,
          autofocus: true,
          style: const TextStyle(color: textPrimary),
          decoration: const InputDecoration(
            hintText: 'Введите название',
            hintStyle: TextStyle(color: textMuted),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Отмена', style: TextStyle(color: textSecondary)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, field.text.trim()),
            child: const Text('Создать',
                style: TextStyle(color: activeIconColor)),
          ),
        ],
      ),
    );

    // Контроллер НЕ освобождаем здесь намеренно.
    //
    // Диалог закрывается с анимацией, и его поле ввода живёт ещё несколько
    // кадров после того, как `showDialog` вернул результат. Освобождение в
    // этот момент оставляет живой TextField с мёртвым контроллером: на
    // телефоне это выглядит как намертво зависшее приложение, что и случилось
    // 10.09.2026 при заведении группы доставки.

    if (name == null || name.isEmpty || !mounted) return;

    try {
      final brand = await ProductsCabinetApi.createBrand(name);

      if (!mounted) return;

      setState(() {
        if (!_brands.any((item) => item.id == brand.id)) {
          _brands = [..._brands, brand];
        }

        _brand = brand;
      });
    } catch (e) {
      log.e('Бренд не завёлся: $e');
      _say('Бренд не завёлся. Попробуйте ещё раз.');
    }
  }

  /// Настоящее поле формы, а не служебная метка категории.
  ///
  /// Стили N и L/M это НЕ свойства товара, а метки раздела: «здесь можно
  /// заказывать» и «здесь можно бронировать». Значения у них есть (наличными,
  /// картой, переводом), поэтому общее правило рисовало их выпадашкой, и в
  /// форме позиции появлялось поле «Заказ и оплата», которое человек честно
  /// заполнял, а сохранять его некуда.
  bool _isRealField(Attribute field) {
    const service = {'N', 'N1', 'L', 'L1', 'M', 'M1'};

    if (service.contains(field.style) || service.contains(field.styleSingle)) {
      return false;
    }

    // Цвет и размер из характеристик раздела в форме НЕ показываем
    // (14.09.2026): у товара для этого есть свои поля — «Цвет» и «Выберите
    // размер», — и они не описание, а то, что реально лежит на складе.
    // Два поля про одно и то же человек заполняет по-разному, и потом их
    // значения расходятся.
    final title = field.title.toLowerCase();

    return !title.contains('цвет') && !title.contains('размер');
  }

  /// Сохранить.
  ///
  /// `asNew` — «Сохранить как новый товар»: человек открыл чёрную куртку,
  /// поменял цвет на зелёный и хочет ВТОРУЮ куртку в том же кластере, а не
  /// перекрашенную первую (решение заказчика 14.09.2026).
  ///
  /// Две кнопки, а не догадка по изменившемуся цвету: иначе исправить
  /// ошибочно выбранный цвет было бы нечем — каждая попытка плодила бы ещё
  /// один товар.
  Future<void> _save({bool asNew = false}) async {
    if (_isSaving) return;

    setState(() {
      _errors.clear();

      if (_name.text.trim().length < 2) {
        _errors['name'] = 'Напишите название позиции';
      }

      final price = num.tryParse(_price.text.replaceAll(' ', '').replaceAll(',', '.'));

      if (price == null || price <= 0) {
        _errors['price'] = 'Укажите цену';
      }

      if (int.tryParse(_quantity.text.trim()) == null) {
        _errors['quantity'] = 'Укажите количество';
      }

      final description = _description.text.trim();

      if (description.isNotEmpty && description.length < _minDescription) {
        _errors['description'] =
            'Не меньше $_minDescription символов, сейчас ${description.length}';
      }
    });

    final missing = _attributes.missingRequired();

    if (missing.isNotEmpty) {
      _say('Заполните: ${missing.join(', ')}.');

      return;
    }

    if (_errors.isNotEmpty) return;

    setState(() => _isSaving = true);

    try {
      // Бренд позиции: выбранный в форме, иначе бренд публикации.
      final brandId = _brand?.id ?? widget.publication.brandId;

      // «Сохранить как новый» ведёт себя ровно как заведение позиции:
      // существующую не трогаем вовсе.
      final existing = asNew ? null : widget.existing;
      final price = num.parse(_price.text.replaceAll(' ', '').replaceAll(',', '.'));

      if (existing != null) {
        await ProductsCabinetApi.updatePosition(
          existing.id,

          // Кластер при правке НЕ шлём. Позицию могли только что перенести в
          // другой кластер на экране кластеров, и отправив сюда группу, с
          // которой открыли форму, мы вернули бы её назад. Кластером
          // распоряжается экран кластеров, форма правит поля товара.
          //
          // При заведении новой позиции группа шлётся: там её ещё нет.
          //
          // А вот если человек ЯВНО выбрал кластер в этой форме, шлём и при
          // правке: это его решение, в том числе «Без кластера»
          // (15.12.2026).
          groupId: _gruppaVybrana ? _gruppa?.id : null,
          sbrositGruppu: _gruppaVybrana && _gruppa == null,
          position: int.tryParse(_position.text.trim()),
          name: _name.text.trim(),
          description: _description.text.trim(),
          price: price,
          stockQuantity: int.parse(_quantity.text.trim()),
          brandId: brandId,
          colorId: _color?.id,
          attributes: _attributes.payload(),

          // Коды товара (задача 38, 23.12.2026). Пустая строка здесь значит
          // «стереть»: человек мог вписать код по ошибке.
          barcode: _shtrihKod.text.trim(),
          shopCode: _nomerVMagazine.text.trim(),

          // Службы доставки этой позиции (задача 119, 14.12.2026).
          deliveryProviders: _vybranyeSluzhby.toList(),
        );
      }

      final productId = existing?.id ??
          await ProductsCabinetApi.createPosition(
            publicationId: widget.publication.id,
            groupId: _gruppa?.id,
            position: int.tryParse(_position.text.trim()),
            categoryId: widget.publication.categoryId,
            name: _name.text.trim(),
            description: _description.text.trim(),
            price: price,
            stockQuantity: int.parse(_quantity.text.trim()),
            brandId: brandId,
            colorId: _color?.id,
            attributes: _attributes.payload(),
            deliveryProviders: _vybranyeSluzhby.toList(),

            // Коды товара (задача 38, 23.12.2026).
            barcode: _shtrihKod.text.trim(),
            shopCode: _nomerVMagazine.text.trim(),

            // «Сохранить как новый товар»: фотографии берём у той позиции, из
            // которой делаем копию. Своих у нового цвета обычно нет, а
            // карточка без картинки выглядит недоделанной.
            copyImagesFrom: asNew ? widget.existing?.id : null,
          );

      // Размеры: у каждого свой остаток, поэтому на сервере это отдельные
      // товары-варианты. Синхронизируем с тем, что отмечено в форме.
      if (productId > 0) {
        await _syncSizes(
          productId: productId,
          price: price,
          quantity: int.parse(_quantity.text.trim()),
        );
      }

      // Фотографии заливаем вторым запросом, и его неудача позицию не
      // отменяет: товар уже заведён, и выбрасывать заполненную форму из-за
      // сорвавшейся картинки значит потерять работу человека. Просто
      // говорим, что фото не долетело.
      if (_photos.isNotEmpty && productId > 0) {
        try {
          await ProductsCabinetApi.uploadPositionImages(productId, _photos);
        } catch (e) {
          log.e('Фотографии позиции не загрузились: $e');

          if (mounted) {
            _say('Позиция сохранена, а фотографии не загрузились.'
                ' Добавьте их из карточки позиции.');
          }
        }
      }

      if (!mounted) return;

      Navigator.pop(context, true);
    } catch (e) {
      log.e('Позиция не сохранилась: $e');

      if (!mounted) return;

      setState(() => _isSaving = false);

      // Сервер отвечает понятным текстом («Заполните обязательные
      // характеристики: …»), поэтому показываем его, а не своё «ошибка».
      _say('$e'.replaceFirst('Exception: ', ''));
    }
  }

  /// Привести размеры товара к тому, что отмечено в форме.
  ///
  /// ОДНИМ запросом, а не по размеру на запрос: ограничитель сервера пускает
  /// пять действий в минуту, и девять размеров обрывали сохранение на
  /// середине с «429 Too Many Requests». Поймали 14.09.2026.
  ///
  /// Сервер сам решает, что завести и что убрать: мы присылаем полный список
  /// отмеченного. У размеров, которые остаются, свой остаток — их не трогают.
  Future<void> _syncSizes({
    required int productId,
    required num price,
    required int quantity,
  }) async {
    final kept = await ProductsCabinetApi.syncSizes(
      productId,
      sizes: _sizes.toList(),
      colorId: _color?.id,
      price: price,
      stockQuantity: quantity,
    );

    // Заказанный размер сервер не убирает: на него ссылается заказ
    // покупателя. Говорим об этом прямо, иначе человек решит, что снятие не
    // сработало.
    if (kept.isNotEmpty && mounted) {
      _say('Размеры, которые уже заказывали, остались: их нельзя убрать.');
    }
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
            : _buildForm(),
      ),
    );
  }

  Widget _buildForm() {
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
                    Text(
                      widget.existing == null
                      ? 'Добавить позицию'
                      : 'Изменить позицию',
                      style: const TextStyle(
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
            padding: const EdgeInsets.fromLTRB(
              defaultPadding,
              16,
              defaultPadding,
              24,
            ),
            children: [
              const Text('Изображение позиции',
                  style: TextStyle(color: textPrimary, fontSize: 15)),
              const SizedBox(height: 8),
              _imagePlaceholder(),

              const SizedBox(height: 20),
              _text('Название позиции', _name, hint: 'Введите',
                  error: _errors['name']),

              const SizedBox(height: 20),
              const Text('Выбор группы',
                  style: TextStyle(color: textPrimary, fontSize: 15)),
              const SizedBox(height: 8),
              _readonly(widget.group?.name ?? 'Без кластера'),

              const SizedBox(height: 20),
              _text('Номер позиции', _position,
                  hint: '1', keyboard: TextInputType.number),

              const SizedBox(height: 20),
              _text('Цена позиции', _price,
                  hint: 'Введите',
                  keyboard: TextInputType.number,
                  suffix: '₽',
                  error: _errors['price']),

              const SizedBox(height: 20),
              _text('Колл. (шт.)', _quantity,
                  hint: 'Введите',
                  keyboard: TextInputType.number,
                  error: _errors['quantity']),

              /*
               * КОДЫ ТОВАРА (задача 38, 23.12.2026).
               *
               * Два поля, а не одно: на ценнике это разные числа. Штрих-код
               * печатает производитель или сам магазин при взвешивании, а
               * внутренний номер живёт в учётной системе магазина.
               *
               * Оба необязательные: у большинства товаров их нет, и
               * заставлять продавца что-то выдумывать незачем.
               *
               * У штрих-кода кнопка камеры: продавец держит упаковку в
               * руках, и переписывать тринадцать цифр глазами мучительно.
               */
              const SizedBox(height: 20),
              _text('Штрих-код', _shtrihKod,
                  hint: 'Отсканируйте или введите',
                  bezProbelov: true,
                  naSkaner: _otskanirovatShtrihKod,
                  error: _errors['barcode']),

              const SizedBox(height: 20),
              _text('Номер в магазине', _nomerVMagazine,
                  hint: 'Внутренний номер товара',
                  bezProbelov: true,
                  error: _errors['shop_code']),

              const SizedBox(height: 20),
              // Характеристики раздела: «Тип одежды», «С принтом», «Размер»,
              // «Цвет». Их набор зависит от раздела и приходит с сервера.
              if (_fields.isEmpty)
                const ProductAttributesEmptyHint()
              else
                ProductAttributesForm(
                  controller: _attributes,
                  fields: _fields,
                ),

              const SizedBox(height: 20),
              const Text('Бренд товара',
                  style: TextStyle(color: textPrimary, fontSize: 15)),
              const SizedBox(height: 8),
              _brandField(),

              // ── Цвет и размеры (14.09.2026) ───────────────────────────
              //
              // Товар это модель ОДНОГО цвета с набором размеров. Другой цвет
              // это другой товар в том же кластере, поэтому цвет один, а
              // размеров сразу несколько.
              // Цвет и размеры — такими же плашками, как остальные поля
              // формы, и с тем же диалогом выбора. Свои квадратики и кнопки
              // выглядели чужеродно рядом с «Тип одежды» и «Бренд».
              // Показываем, только если раздел их предполагает: у блюда нет
              // ни цвета, ни размера, и пустые поля в форме человек читает
              // как «я что-то не заполнил».
              if (_hasColors) ...[
                const SizedBox(height: 20),
                LabeledDropdown(
                  label: 'Цвет',
                  hint: _color?.name ?? 'Выбрать',

                  // Без слова «Изменить»: длинный перечень размеров упирался
                  // в него и обрывался многоточием раньше времени, а стрелка
                  // и так говорит, что поле открывается.
                  icon: const Icon(Icons.keyboard_arrow_down,
                      color: textMuted, size: 20),
                  onTap: _colors.isEmpty ? null : _pickColor,
                ),
              ],

              if (_hasSizes) ...[
                const SizedBox(height: 20),
                LabeledDropdown(
                  label: 'Выберите размер',
                  hint: _sizesHint(),
                  icon: const Icon(Icons.keyboard_arrow_down,
                      color: textMuted, size: 20),
                  onTap: _dimensions.isEmpty ? null : _pickSizes,
                ),
                const SizedBox(height: 6),
                const Text(
                  'Можно отметить сразу несколько: у каждого размера свой '
                  'остаток, и покупатель выбирает размер в карточке.',
                  style: TextStyle(color: textMuted, fontSize: 13, height: 1.35),
                ),
              ],

              const SizedBox(height: 20),
              _text('Описание позиции', _description,
                  hint: 'Чем больше информации вы укажете о вашем товаре, тем'
                      ' более привлекательнее он будет для клиентов.'
                      ' Без ссылок, телефонов, матерных слов.',
                  maxLines: 5,
                  error: _errors['description']),
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Введите не менее $_minDescription символов',
                  style: const TextStyle(color: textMuted, fontSize: 12),
                ),
              ),

              _blokSluzhb(),

              const SizedBox(height: 20),
              const Text(
                'Кластер',
                style: TextStyle(
                  color: textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              const Text('Что такое кластер?',
                  style: TextStyle(color: activeIconColor, fontSize: 14)),
              const SizedBox(height: 4),
              const Text('Как это работает?',
                  style: TextStyle(color: activeIconColor, fontSize: 14)),
              const SizedBox(height: 12),
              _clusterRow(),

              const SizedBox(height: 24),
              GestureDetector(
                onTap: _isSaving ? null : _save,
                child: Container(
                  height: 52,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _isSaving ? textMuted : activeIconColor,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    _isSaving ? 'Сохраняем…' : 'Сохранить',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),

              // «Сохранить как новый товар» — только при правке.
              //
              // Так продавец заводит вторую куртку той же модели: открыл
              // чёрную, поменял цвет и размеры, нажал эту кнопку — рядом в
              // кластере появилась зелёная, а чёрная осталась как была.
              //
              // Отдельной кнопкой, а не догадкой по изменившемуся цвету:
              // иначе исправить ошибочно выбранный цвет было бы нечем, каждая
              // попытка плодила бы ещё один товар.
              if (widget.existing != null) ...[
                const SizedBox(height: 10),
                GestureDetector(
                  onTap: _isSaving ? null : () => _save(asNew: true),
                  child: Container(
                    height: 52,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: primaryBackground,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: activeIconColor),
                    ),
                    child: Text(
                      _isSaving ? 'Сохраняем…' : 'Сохранить как новый товар',
                      style: TextStyle(
                        color: _isSaving ? textMuted : activeIconColor,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Создаст такую же вещь другого цвета рядом, в этом же '
                  'кластере. Эта позиция останется без изменений.',
                  style: TextStyle(color: textMuted, fontSize: 12, height: 1.3),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// Выбрать фотографии позиции.
  ///
  /// Сами файлы уходят на сервер после сохранения товара: ручка картинок
  /// принимает их только к существующей записи. До этого показываем их прямо
  /// с диска, чтобы человек видел, что выбрал.
  Future<void> _addPhotos() async {
    final picked = await pickProductPhotos(context, multiple: true);

    if (picked.isEmpty || !mounted) return;

    var dropped = 0;

    setState(() {
      for (final path in picked) {
        if (_photos.contains(path)) continue;

        if (_photos.length >= _maxPhotos) {
          dropped++;

          continue;
        }

        _photos.add(path);
      }
    });

    if (dropped > 0) {
      _say('Больше $_maxPhotos фотографий к одной позиции не добавить.');
    }
  }

  /// Фотографии позиции: выбранные плитками и плитка «плюс».
  ///
  /// Первая фотография становится главной — той, что видно на витрине и в
  /// ленте. Поэтому она подписана: иначе человек узнаёт об этом уже после
  /// публикации.
  Widget _imagePlaceholder() {
    if (_photos.isEmpty && _saved.isEmpty) {
      return GestureDetector(
        onTap: _addPhotos,
        child: Container(
          height: 120,
          decoration: BoxDecoration(
            color: formBackground,
            borderRadius: BorderRadius.circular(8),
          ),
          child: const Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.add_circle_outline, color: textSecondary, size: 28),
              SizedBox(height: 8),
              Text('Добавить изображение',
                  style: TextStyle(color: textSecondary, fontSize: 14)),
            ],
          ),
        ),
      );
    }

    // Пока новых фотографий не выбрали, показываем загруженные. Как только
    // выбрали — показываем выбранные: именно они встанут вместо прежних.
    if (_photos.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final url in _saved)
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.network(
                    url,
                    width: 104,
                    height: 104,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Container(
                      width: 104,
                      height: 104,
                      color: formBackground,
                      child: const Icon(Icons.photo_outlined,
                          color: textMuted, size: 24),
                    ),
                  ),
                ),
              GestureDetector(
                onTap: _addPhotos,
                child: Container(
                  width: 104,
                  height: 104,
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
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              'Новые фотографии встанут вместо загруженных',
              style: TextStyle(color: textMuted, fontSize: 12),
            ),
          ),
        ],
      );
    }

    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (var index = 0; index < _photos.length; index++)
          SizedBox(
            width: 104,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Stack(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.file(
                        File(_photos[index]),
                        width: 104,
                        height: 104,
                        fit: BoxFit.cover,
                      ),
                    ),
                    Positioned(
                      top: 4,
                      right: 4,
                      child: GestureDetector(
                        onTap: () => setState(() => _photos.removeAt(index)),
                        child: Container(
                          padding: const EdgeInsets.all(2),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.5),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Icon(Icons.close,
                              color: Colors.white, size: 16),
                        ),
                      ),
                    ),
                  ],
                ),
                if (index == 0)
                  const Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Text('Главная',
                        style: TextStyle(color: textMuted, fontSize: 11)),
                  ),
              ],
            ),
          ),
        if (_photos.length < _maxPhotos)
          GestureDetector(
            onTap: _addPhotos,
            child: Container(
              width: 104,
              height: 104,
              decoration: BoxDecoration(
                color: formBackground,
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.add_circle_outline,
                  color: textSecondary, size: 28),
            ),
          ),
      ],
    );
  }

  /// Строка выбора бренда.
  Widget _brandField() {
    final brand = _brand;

    return GestureDetector(
      onTap: _pickBrand,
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
                brand?.name.isNotEmpty == true ? brand!.name : 'Выберите',
                style: TextStyle(
                  color: brand?.name.isNotEmpty == true ? textPrimary : textMuted,
                  fontSize: 15,
                ),
              ),
            ),
            const Icon(Icons.keyboard_arrow_down, color: textMuted, size: 20),
          ],
        ),
      ),
    );
  }

  /// Что написано в поле размеров.
  String _sizesHint() {
    if (_sizes.isEmpty) return 'Выбрать';

    final names = <String>[];

    for (final dimension in _dimensions) {
      if (_sizes.contains(dimension.id)) names.add(dimension.name);
    }

    return names.join(', ');
  }

  /// Цвет: один на товар.
  ///
  /// Тот же диалог, что у характеристик раздела. Он сам рисует квадратики,
  /// когда в заголовке есть слово «цвет», — поэтому заголовок именно «Цвет».
  Future<void> _pickColor() async {
    final byName = <String, ProductColor>{
      for (final color in _colors) color.name: color,
    };

    await showDialog(
      context: context,
      builder: (_) => SelectionDialog(
        title: 'Цвет',
        options: byName.keys.toList(),
        selectedOptions: _color == null ? <String>{} : {_color!.name},
        allowMultipleSelection: false,
        onSelectionChanged: (chosen) {
          setState(() {
            // Пустой выбор это «цвет не указан»: он не обязателен, и человека,
            // передумавшего его указывать, не надо загонять в угол.
            _color = chosen.isEmpty ? null : byName[chosen.first];
          });
        },
      ),
    );
  }

  /// Размеры: сразу несколько.
  Future<void> _pickSizes() async {
    final byName = <String, ProductDimension>{
      for (final dimension in _dimensions) dimension.name: dimension,
    };

    final selected = <String>{
      for (final dimension in _dimensions)
        if (_sizes.contains(dimension.id)) dimension.name,
    };

    await showDialog(
      context: context,
      builder: (_) => SelectionDialog(
        title: 'Выберите размер',
        options: byName.keys.toList(),
        selectedOptions: selected,
        onSelectionChanged: (chosen) {
          setState(() {
            _sizes
              ..clear()
              ..addAll(
                chosen
                    .map((name) => byName[name]?.id)
                    .whereType<int>(),
              );
          });
        },
      ),
    );
  }

  /// Выбор кластера для этой позиции: свои группы витрины и «Без кластера».
  ///
  /// Группы берём у публикации, с которой открыли форму: перенос в другую
  /// витрину это не правка карточки, для него есть экран кластеров.
  Future<void> _vybratKlaster() async {
    final gruppy = widget.publication.groups;

    final vybor = await showModalBottomSheet<Object>(
      context: context,
      backgroundColor: primaryBackground,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 20, 16, 12),
              child: Text(
                'Кластер позиции',
                style: TextStyle(
                  color: textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            ListTile(
              title: const Text(
                'Без кластера',
                style: TextStyle(color: textPrimary, fontSize: 15),
              ),
              subtitle: const Text(
                'Товар лежит прямо в витрине',
                style: TextStyle(color: textMuted, fontSize: 12),
              ),
              trailing: _gruppa == null
                  ? const Icon(Icons.check, color: activeIconColor)
                  : null,
              onTap: () => Navigator.pop(context, 'bez'),
            ),
            if (gruppy.isNotEmpty) const Divider(color: Colors.white12, height: 1),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: gruppy.length,
                itemBuilder: (context, index) {
                  final gruppa = gruppy[index];

                  return ListTile(
                    title: Text(
                      gruppa.name,
                      style: const TextStyle(color: textPrimary, fontSize: 15),
                    ),
                    subtitle: Text(
                      'Позиций: ${gruppa.productsCount}',
                      style: const TextStyle(color: textMuted, fontSize: 12),
                    ),
                    trailing: gruppa.id == _gruppa?.id
                        ? const Icon(Icons.check, color: activeIconColor)
                        : null,
                    onTap: () => Navigator.pop(context, gruppa),
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );

    if (vybor == null || !mounted) return;

    setState(() {
      _gruppaVybrana = true;
      _gruppa = vybor is ProductGroup ? vybor : null;
    });
  }

  Widget _clusterRow() {
    return Row(
      children: [
        Expanded(
          child: GestureDetector(
            onTap: _vybratKlaster,
            child: Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            alignment: Alignment.centerLeft,
            decoration: BoxDecoration(
              color: formBackground,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              // Показываем, В КАКОМ кластере позиция лежит сейчас. Слово
              // «Перейти» ничего не сообщало: человек открывал экран, чтобы
              // узнать то, что можно было написать здесь.
              (_gruppa?.name ?? '').isEmpty ? 'Без кластера' : _gruppa!.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: textPrimary, fontSize: 15),
            ),
          ),
          ),
        ),
        const SizedBox(width: 12),
        GestureDetector(
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => ProductClustersScreen(
                // Кластеры показываются по РАЗДЕЛУ, а не по витрине: у
                // продавца в разделе бывает несколько витрин, и переносить
                // позицию он хочет между любыми своими группами.
                categoryId: widget.publication.categoryId,
                positionName: _name.text.trim().isEmpty
                    ? 'Позиция'
                    : _name.text.trim(),

                // Позицию, из карточки которой пришли, экран подсветит и
                // отметит сразу: за переносом именно её сюда и идут.
                highlightProductId: widget.existing?.id,
              ),
            ),
          ),
          child: Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: formBackground,
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Icon(Icons.arrow_forward_ios,
                color: textSecondary, size: 16),
          ),
        ),
      ],
    );
  }

  /// Прочитать штрих-код камерой и положить в поле (задача 38, 23.12.2026).
  Future<void> _otskanirovatShtrihKod() async {
    final kod = await otskanirovatKod(context);

    if (kod == null || kod.isEmpty || !mounted) return;

    setState(() {
      _shtrihKod.text = kod;
      _errors.remove('barcode');
    });
  }

  Widget _text(
    String label,
    TextEditingController controller, {
    String hint = '',
    int maxLines = 1,
    TextInputType keyboard = TextInputType.text,
    String? suffix,
    String? error,

    /// Кнопка камеры справа от поля (задача 38, 23.12.2026). Пусто значит,
    /// что сканировать нечего.
    VoidCallback? naSkaner,

    /// Коды пишутся слитно: пробел в них означает опечатку или случайную
    /// вставку из буфера, а внешний сканер иногда дописывает перевод строки.
    bool bezProbelov = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: textPrimary, fontSize: 15)),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: error == null ? formBackground : const Color(0xFF381A1A),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: TextField(
                  controller: controller,
                  maxLines: maxLines,
                  keyboardType: keyboard,
                  inputFormatters: bezProbelov
                      ? [FilteringTextInputFormatter.deny(RegExp(r'\s'))]
                      : null,
                  style: const TextStyle(color: textPrimary, fontSize: 15),
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    hintText: hint,
                    hintStyle: const TextStyle(color: textMuted, fontSize: 14),
                    contentPadding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
              ),
            ),
            if (naSkaner != null) ...[
              const SizedBox(width: 12),
              GestureDetector(
                onTap: naSkaner,
                child: Container(
                  width: 48,
                  height: 48,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: formBackground,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.qr_code_scanner,
                      color: activeIconColor, size: 24),
                ),
              ),
            ],
            if (suffix != null) ...[
              const SizedBox(width: 12),
              Container(
                width: 48,
                height: 48,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: formBackground,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(suffix,
                    style: const TextStyle(color: textPrimary, fontSize: 16)),
              ),
            ],
          ],
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(error,
                style: const TextStyle(color: Color(0xFFE45B5B), fontSize: 12)),
          ),
      ],
    );
  }

  Widget _readonly(String value) {
    return Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        color: formBackground,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(value,
          style: const TextStyle(color: textPrimary, fontSize: 15)),
    );
  }
}
