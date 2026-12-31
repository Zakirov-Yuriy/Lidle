// ============================================================
//  "Покупка сканером: собрать корзину в настоящем магазине"
// ============================================================

import 'package:flutter/material.dart';
import 'package:lidle/constants.dart';
import 'package:lidle/services/api/tovar_po_kodu_api.dart';
import 'package:lidle/services/cart_service.dart';
import 'package:lidle/widgets/scanner/skaner_koda.dart';
import 'package:lidle/pages/products/product_details_screen.dart';

/// Сбор корзины сканером (просьба Александра 31.12.2026).
///
/// ЗАЧЕМ. Человек пришёл в настоящий магазин продавца, видит товар на
/// полке и хочет его заказать. Он наводит камеру на штрих-код, и товар
/// попадает в корзину, как если бы он положил его в тележку.
///
/// КАМЕРА НЕ ЗАКРЫВАЕТСЯ ПОСЛЕ ПЕРВОГО ТОВАРА (решение Анны 31.12.2026).
/// Магазин обходят целиком, и открывать сканер заново под каждую покупку
/// значит сделать десять лишних нажатий там, где нужно ноль.
class PokupkaSkanerom {
  PokupkaSkanerom._();

  /// Открыть сканер покупок.
  ///
  /// Возвращает 'cart', если человек нажал «В корзину», или сам код, если
  /// товар не нашёлся и он захотел поискать его по названию. Пусто, если
  /// просто закрыл экран.
  static Future<String?> otkryt(BuildContext context) {
    return Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const _EkranPokupki()),
    );
  }
}

class _EkranPokupki extends StatefulWidget {
  const _EkranPokupki();

  @override
  State<_EkranPokupki> createState() => _EkranPokupkiState();
}

class _EkranPokupkiState extends State<_EkranPokupki> {
  /*
   * СЧЁТЧИК БЕРЁМ ИЗ КОРЗИНЫ, А НЕ СЧИТАЕМ САМИ (правка Анны 31.12.2026).
   *
   * Было так: считали свои добавления. Но товар с выбором размера уходит
   * в корзину из карточки, минуя нас, и счётчик врал. Корзина знает своё
   * содержимое и сообщает о каждом изменении, поэтому слушаем её.
   *
   * Заодно в счёт попадает то, что лежало в корзине до похода, а это
   * честнее: кнопка ведёт именно в неё.
   */
  int get _vsegoVKorzine => CartService.itemsCount.value;

  /// Сколько положили за этот поход. Показывается под счётчиком корзины:
  /// человек должен видеть, что именно его сканирование сработало.
  int _polozhili = 0;

  /// Что положили последним: человек должен видеть, что код сработал.
  String? _posledniy;

  @override
  void initState() {
    super.initState();

    // Корзина меняется и из карточки товара, поэтому перерисовываемся на
    // каждое её изменение, а не только на своё добавление.
    CartService.itemsCount.addListener(_korzinaIzmenilas);
  }

  @override
  void dispose() {
    CartService.itemsCount.removeListener(_korzinaIzmenilas);
    super.dispose();
  }

  void _korzinaIzmenilas() {
    if (mounted) setState(() {});
  }

  Future<void> _poKodu(String kod) async {
    final naydeno = await TovarPoKoduApi.najti(kod);

    if (!mounted) return;

    if (naydeno.isEmpty) {
      await _nenashli(kod);

      return;
    }

    /*
     * ОДИН ТОВАР КЛАДЁМ СРАЗУ. Спрашивать «точно ли этот», когда выбора
     * нет, значит требовать нажатие там, где человек уже всё решил,
     * наведя камеру.
     */
    if (naydeno.length == 1) {
      await _polozhit(naydeno.first);

      return;
    }

    await _vybrat(naydeno);
  }

  /// Положить товар в корзину.
  Future<void> _polozhit(TovarPoKodu tovar) async {
    if (!tovar.estVNalichii) {
      _skazat('${tovar.nazvanie}: закончился у продавца');

      return;
    }

    /*
     * НУЖЕН ВЫБОР РАЗМЕРА ИЛИ ЦВЕТА. Штрих-код висит на модели, а под ней
     * девять размеров, и положить наугад нельзя: человек получит не тот и
     * вернёт товар. Открываем карточку, пусть выберет сам.
     */
    if (tovar.nuzhenVybor) {
      await _otkrytKartochku(tovar);

      return;
    }

    final itog = await CartService.add(tovar.pokupatId ?? tovar.id);

    if (!mounted) return;

    if (!itog.isOk) {
      _skazat('Не удалось добавить. Проверьте связь.');

      return;
    }

    setState(() {
      _polozhili++;
      _posledniy = tovar.nazvanie;
    });

    _skazat('${tovar.nazvanie} в корзине');
  }

  /// Выбор, когда код нашёлся у нескольких продавцов.
  Future<void> _vybrat(List<TovarPoKodu> spisok) async {
    final vybor = await showModalBottomSheet<TovarPoKodu>(
      context: context,
      backgroundColor: formBackground,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (_) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 16, 20, 4),
              child: Text(
                'Этот товар есть у нескольких продавцов',
                style: TextStyle(
                  color: textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Text(
                'Выберите тот магазин, в котором вы сейчас находитесь.',
                style: TextStyle(color: textSecondary, fontSize: 13),
              ),
            ),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: spisok.length,
                separatorBuilder: (_, __) =>
                    const Divider(height: 1, color: Colors.white12),
                itemBuilder: (_, i) {
                  final t = spisok[i];

                  final zhivoy = t.estVNalichii;

                  return ListTile(
                    onTap: zhivoy ? () => Navigator.of(context).pop(t) : null,

                    /*
                     * КАРТИНКА ОБЯЗАТЕЛЬНА (правка Анны 31.12.2026).
                     *
                     * В списке стоят товары с ОДНИМ И ТЕМ ЖЕ кодом, часто
                     * у одного продавца. Отличить их по названию и цене
                     * можно, но глазами человек ищет ту самую упаковку,
                     * которую держит в руках.
                     */
                    leading: SizedBox(
                      width: 48,
                      height: 48,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: t.kartinka != null && t.kartinka!.isNotEmpty
                            ? Image.network(
                                t.kartinka!,
                                fit: BoxFit.cover,
                                // Пока едет, место занято: иначе список
                                // дёргается на каждой догруженной картинке.
                                loadingBuilder: (_, child, progress) =>
                                    progress == null ? child : _zaglushka(),
                                errorBuilder: (_, __, ___) => _zaglushka(),
                              )
                            : _zaglushka(),
                      ),
                    ),

                    // Сначала название товара, а не магазина: в списке
                    // лежат разные товары с общим кодом, и различать их
                    // человек будет именно по названию.
                    title: Text(
                      t.nazvanie,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        color: zhivoy ? textPrimary : Colors.white38,
                      ),
                    ),

                    subtitle: Text(
                      [
                        if (t.magazin != null && t.magazin!.isNotEmpty)
                          t.magazin!,
                        if (t.adres != null && t.adres!.isNotEmpty) t.adres!,
                        if (!zhivoy) 'закончился',
                        // Видно заранее, что придётся выбрать размер: иначе
                        // человек нажмёт в ожидании корзины и удивится
                        // открывшейся карточке.
                        if (zhivoy && t.nuzhenVybor)
                          'выбрать размер или цвет',
                      ].join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: textSecondary,
                        fontSize: 12,
                      ),
                    ),

                    trailing: Text(
                      '${t.cena} ₽',
                      style: TextStyle(
                        color: zhivoy ? textPrimary : Colors.white38,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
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

    await _polozhit(vybor);
  }

  /// Открыть карточку, когда надо выбрать размер или цвет.
  Future<void> _otkrytKartochku(TovarPoKodu tovar) async {
    _skazat('${tovar.nazvanie}: выберите размер или цвет');

    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ProductDetailsScreen(
          productId: tovar.id,
          // Положив товар, карточка закроется сама, и человек вернётся к
          // камере.
          izSkanera: true,
        ),
      ),
    );

    // Счётчик обновится сам: мы слушаем корзину.
  }

  /// Код прочитали, а товара у нас нет.
  Future<void> _nenashli(String kod) async {
    final iskat = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: formBackground,
        title: const Text('Товар не найден',
            style: TextStyle(color: Colors.white)),
        content: Text(
          'Товара с кодом $kod на площадке нет. '
          'Возможно, он есть под другим названием: попробуем поискать?',
          style: const TextStyle(color: Colors.white70, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Сканировать дальше',
                style: TextStyle(color: Colors.white)),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Поискать'),
          ),
        ],
      ),
    );

    if (iskat != true || !mounted) return;

    /*
     * ВОЗВРАЩАЕМ КОД НАВЕРХ. Экран поиска живёт на главной, и открывать
     * его поверх сканера значит оставить камеру работать за спиной.
     */
    Navigator.of(context).pop(kod);
  }

  /// Место картинки, когда её нет или она ещё едет.
  Widget _zaglushka() {
    return Container(
      color: Colors.white12,
      alignment: Alignment.center,
      child: const Icon(Icons.image_outlined, size: 20, color: Colors.white38),
    );
  }

  void _skazat(String chto) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(chto), duration: const Duration(seconds: 2)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return EkranSkanera(
      podpis: 'Сканируйте товары',
      naKod: _poKodu,
      nizhniyBlok: Container(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.75),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.white24),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _vsegoVKorzine == 0
                        ? 'Наведите камеру на штрих-код'
                        : 'В корзине: $_vsegoVKorzine',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (_posledniy != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      _polozhili > 0
                          ? 'добавлено за поход: $_polozhili · $_posledniy'
                          : _posledniy!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white54,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: activeIconColor,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              // Пустая корзина: уводить человека некуда, пусть сканирует.
              onPressed: _vsegoVKorzine == 0
                  ? null
                  : () => Navigator.of(context).pop('cart'),
              child: const Text('В корзину'),
            ),
          ],
        ),
      ),
    );
  }
}
