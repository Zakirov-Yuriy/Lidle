// ============================================================
// Товары, приехавшие загрузкой: тот же экран, что у объявлений.
// ============================================================
//
// ЗАЧЕМ (23.12.2026). Человек грузит прайс таблицей, товары заводятся, а
// экран после загрузки показывал «Объявления загружаются» и ноль. Объявлений
// действительно ноль: загрузка была товарная. Человек решал, что ничего не
// вышло, и грузил файл снова.
//
// Отдельная беда: товары из прайса не принадлежат ни одной витрине. Импорт
// кладёт их прямо в общий список продавца, минуя публикации с кластерами.
// Поэтому в приложении их не было видно нигде, и поправить их было негде.
//
// Экран повторяет экран объявлений из фида: счётчик сверху, «Выбрать все»,
// галочки на карточках, массовая публикация и массовое удаление. Чего у
// товаров нет, того и не рисуем: обработки ИИ у них не бывает, и ждать её
// здесь нечего.
//
// Отдельным файлом, а не веткой внутри экрана объявлений: тот весь построен
// вокруг объявления с его модерацией и ИИ, и вшивать в него второй вид
// содержимого значит однажды сломать работающее. Для человека это один и тот
// же экран, он открывается с того же места.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lidle/services/api_service.dart';
import 'package:lidle/services/api/products_cabinet_api.dart';
import 'package:lidle/widgets/components/custom_checkbox.dart';

class CrmFeedProductsScreen extends StatefulWidget {
  /// Номер загрузки. Товары отбираются по нему: у них нет ни витрины, ни
  /// раздела, по которому их можно было бы собрать иначе.
  final int feedId;

  /// Раздел, выбранный перед загрузкой. Только для заголовка.
  final String? catalogName;

  const CrmFeedProductsScreen({
    super.key,
    required this.feedId,
    this.catalogName,
  });

  @override
  State<CrmFeedProductsScreen> createState() => _CrmFeedProductsScreenState();
}

class _CrmFeedProductsScreenState extends State<CrmFeedProductsScreen> {
  static const Color accentColor = Color(0xFF00B7FF);
  static const Color greenColor = Color(0xFF00D084);
  static const Color redColor = Color(0xFFFF3B30);
  static const Color bgColor = Color(0xFF243241);
  static const Color cardColor = Color(0xFF1F2C3A);

  /// Статусы товара, числа те же, что в словаре супер-админки.
  static const int statusModeracii = 0;
  static const int statusVProdazhe = 1;
  static const int statusSnyat = 2;

  List<Map<String, dynamic>> _tovary = [];
  bool _zagruzka = true;
  bool _zanyato = false;

  final Set<int> _vybrany = {};
  bool _vybranyVse = false;

  /// Что сказал сервер про эту загрузку: «создано 4, обновлено 0…».
  String? _itog;

  /// Пока импорт идёт, число товаров растёт, и список перепрашиваем сами.
  Timer? _opros;
  bool _idetZagruzka = true;
  int _bylo = 0;
  int _bezRosta = 0;

  static const Duration _shagOprosa = Duration(seconds: 5);

  @override
  void initState() {
    super.initState();
    _obnovit();
    _vzyatItog();
    _zapustitOpros();
  }

  @override
  void dispose() {
    _opros?.cancel();
    super.dispose();
  }

  void _zapustitOpros() {
    _opros?.cancel();
    _opros = Timer.periodic(_shagOprosa, (_) {
      if (!mounted || _zanyato) return;

      _obnovit(tiho: true);
      _vzyatItog();
    });
  }

  /// Итог загрузки берём из списка загрузок: сервер пишет его туда сам.
  Future<void> _vzyatItog() async {
    try {
      final otvet = await ApiService.get('/me/crm-feeds');
      final data = otvet['data'];

      if (data is! List) return;

      for (final zapis in data) {
        if (zapis is! Map) continue;

        if ('${zapis['id']}' != '${widget.feedId}') continue;

        final tekst = '${zapis['last_status'] ?? ''}'.trim();

        if (!mounted) return;

        setState(() => _itog = tekst.isEmpty ? null : tekst);

        return;
      }
    } catch (_) {
      // Итог это подпись, а не содержимое экрана. Не достали, значит не
      // показываем строку, список от этого не страдает.
    }
  }

  Future<void> _obnovit({bool tiho = false}) async {
    if (!tiho && mounted) setState(() => _zagruzka = true);

    try {
      final tovary = await ProductsCabinetApi.tovaryZagruzki(widget.feedId);

      if (!mounted) return;

      setState(() {
        _tovary = tovary;
        _zagruzka = false;

        // Пока число растёт, считаем, что импорт ещё идёт. Два опроса
        // подряд без прироста означают, что он закончился.
        if (tovary.length > _bylo) {
          _bezRosta = 0;
          _idetZagruzka = true;
        } else {
          _bezRosta++;

          if (_bezRosta >= 2) _idetZagruzka = false;
        }

        _bylo = tovary.length;

        // Выбранное могло исчезнуть: удалили или перезалили прайс.
        final nomera = tovary.map(_nomer).whereType<int>().toSet();

        _vybrany.retainWhere(nomera.contains);

        if (_vybrany.isEmpty) _vybranyVse = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() => _zagruzka = false);

      if (!tiho) _skazat('Не получилось загрузить товары: $e');
    }
  }

  int? _nomer(Map<String, dynamic> tovar) {
    final id = tovar['id'];

    return id is int ? id : int.tryParse('$id');
  }

  int _status(Map<String, dynamic> tovar) {
    final status = tovar['status'];

    return status is int ? status : (int.tryParse('$status') ?? statusModeracii);
  }

  void _skazat(String tekst) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(tekst), behavior: SnackBarBehavior.floating),
    );
  }

  /// Опубликовать или снять выбранные.
  Future<void> _postavitStatus(int status) async {
    final ids = _vybrany.toList();

    if (ids.isEmpty) return;

    setState(() => _zanyato = true);

    try {
      await ProductsCabinetApi.massovyyStatus(ids, status);

      if (!mounted) return;

      _skazat(status == statusVProdazhe
          ? 'Опубликовано товаров: ${ids.length}'
          : 'Снято с продажи: ${ids.length}');

      _snyatVybor();

      await _obnovit(tiho: true);
    } catch (e) {
      _skazat('$e'.replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _zanyato = false);
    }
  }

  Future<void> _udalitVybrannye() async {
    final ids = _vybrany.toList();

    if (ids.isEmpty) return;

    final udalyat = await showDialog<bool>(
      context: context,
      builder: (okno) => AlertDialog(
        backgroundColor: cardColor,
        title: const Text('Удалить товары?',
            style: TextStyle(color: Colors.white, fontSize: 18)),
        content: Text(
          'Будет удалено товаров: ${ids.length}. Те, что уже есть в заказах'
          ' покупателей, останутся: их карточки нужны в истории заказов.',
          style: const TextStyle(color: Colors.white70, fontSize: 15),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(okno).pop(false),
            child: const Text('Отмена',
                style: TextStyle(color: Colors.white54)),
          ),
          TextButton(
            onPressed: () => Navigator.of(okno).pop(true),
            child: const Text('Удалить', style: TextStyle(color: redColor)),
          ),
        ],
      ),
    );

    if (udalyat != true || !mounted) return;

    setState(() => _zanyato = true);

    try {
      final itog = await ProductsCabinetApi.massovoeUdalenie(ids);

      if (!mounted) return;

      final udaleno = itog['deleted'] ?? 0;
      final ostavleno = itog['kept'] ?? 0;

      _skazat(ostavleno == 0
          ? 'Удалено товаров: $udaleno'
          : 'Удалено: $udaleno. Оставлено из-за заказов: $ostavleno');

      _snyatVybor();

      await _obnovit(tiho: true);
    } catch (e) {
      _skazat('$e'.replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _zanyato = false);
    }
  }

  void _snyatVybor() {
    setState(() {
      _vybrany.clear();
      _vybranyVse = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Text('Назад', style: TextStyle(fontSize: 17)),
        titleSpacing: 0,
      ),
      body: SafeArea(
        child: Column(
          children: [
            _shapka(),
            Expanded(
              child: _zagruzka
                  ? const Center(
                      child: CircularProgressIndicator(color: accentColor))
                  : RefreshIndicator(
                      onRefresh: _obnovit,
                      color: accentColor,
                      child: _tovary.isEmpty
                          ? _pusto()
                          : ListView.builder(
                              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                              itemCount: _tovary.length,
                              itemBuilder: (_, nomer) =>
                                  _kartochka(_tovary[nomer]),
                            ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _shapka() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Text(
            widget.catalogName != null
                ? 'Товары из загрузки: ${widget.catalogName}'
                : 'Товары из загрузки',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 20,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
          child: Row(
            children: [
              if (_idetZagruzka) ...[
                const SizedBox(
                  width: 13,
                  height: 13,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: accentColor,
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(
                  _idetZagruzka
                      ? 'Загрузка, товаров пока: ${_tovary.length}'
                      : 'Всего в этой загрузке товаров: ${_tovary.length}',
                  style: const TextStyle(color: Colors.white54, fontSize: 13),
                ),
              ),
            ],
          ),
        ),

        /*
         * ИТОГ ОТНОСИТСЯ К ПОСЛЕДНЕМУ ФАЙЛУ, А СЧЁТЧИК ВЫШЕ КО ВСЕЙ
         * ЗАГРУЗКЕ (правка 24.12.2026).
         *
         * Прайс обновляют регулярно, и второй файл сервер подкладывает в ту
         * же запись загрузки, а не заводит новую. Поэтому в списке лежит
         * всё, что эта загрузка привозила за свою жизнь, а итог говорит
         * только про последний файл.
         *
         * Так было: рядом стояли «Загружено товаров: 9» и «без изменений
         * 5», и человек не понимал, откуда взялись лишние четыре. Теперь
         * подписано, что к чему относится.
         */
        if (_itog != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              'Последний файл: ${_itog!}',
              style: const TextStyle(color: Colors.white38, fontSize: 12),
            ),
          ),

        if (_tovary.isNotEmpty) _panelVybora(),
      ],
    );
  }

  Widget _panelVybora() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        children: [
          CustomCheckbox(
            value: _vybranyVse,
            onChanged: (znachenie) {
              setState(() {
                _vybranyVse = znachenie;

                if (znachenie) {
                  _vybrany.addAll(_tovary.map(_nomer).whereType<int>());
                } else {
                  _vybrany.clear();
                }
              });
            },
          ),
          const SizedBox(width: 8),
          const Text(
            'Выбрать все',
            style: TextStyle(
              color: Colors.white,
              fontSize: 15,
              fontWeight: FontWeight.w500,
            ),
          ),
          const Spacer(),
          if (_vybrany.isNotEmpty && !_zanyato) ...[
            GestureDetector(
              onTap: () => _postavitStatus(statusVProdazhe),
              child: const Text(
                'Опубликовать',
                style: TextStyle(
                  color: greenColor,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Container(
              width: 1,
              height: 19,
              color: Colors.grey.withValues(alpha: 0.5),
            ),
            const SizedBox(width: 10),
            GestureDetector(
              onTap: _udalitVybrannye,
              child: const Text(
                'Удалить',
                style: TextStyle(
                  color: redColor,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
          if (_zanyato)
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: accentColor,
              ),
            ),
        ],
      ),
    );
  }

  Widget _kartochka(Map<String, dynamic> tovar) {
    final nomer = _nomer(tovar);
    final status = _status(tovar);
    final vybran = nomer != null && _vybrany.contains(nomer);
    final nazvanie = '${tovar['name'] ?? ''}'.trim();
    final opisanie = '${tovar['description'] ?? ''}'.trim();
    final shtrih = '${tovar['barcode'] ?? ''}'.trim();
    final vMagazine = '${tovar['shop_code'] ?? ''}'.trim();

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(12),
        border: vybran ? Border.all(color: accentColor, width: 1.5) : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (nomer != null)
                CustomCheckbox(
                  value: vybran,
                  onChanged: (znachenie) {
                    setState(() {
                      if (znachenie) {
                        _vybrany.add(nomer);
                      } else {
                        _vybrany.remove(nomer);
                      }

                      _vybranyVse = false;
                    });
                  },
                ),
              const SizedBox(width: 12),
              _kartinka(tovar),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      nazvanie.isEmpty ? 'Без названия' : nazvanie,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            _cena(tovar),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _ostatok(tovar),
                          style: const TextStyle(
                            color: Colors.white54,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                    if (opisanie.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        opisanie,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white54,
                          fontSize: 12,
                        ),
                      ),
                    ],
                    if (shtrih.isNotEmpty || vMagazine.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        [
                          if (shtrih.isNotEmpty) 'Штрих-код: $shtrih',
                          if (vMagazine.isNotEmpty) 'В магазине: $vMagazine',
                        ].join('   '),
                        style: const TextStyle(
                          color: Colors.white38,
                          fontSize: 12,
                        ),
                      ),
                    ],
                    const SizedBox(height: 6),
                    _znachokStatusa(status),
                  ],
                ),
              ),
            ],
          ),

          // Кнопки показаны всегда, как на карточке объявления. Левая
          // меняется по состоянию: опубликованному товару публиковаться
          // незачем, ему нужно обратное действие.
          const Divider(color: Colors.white24, height: 24),
          Row(
            children: [
              Expanded(
                child: _knopka(
                  tekst: status == statusVProdazhe
                      ? 'Снять с продажи'
                      : 'Опубликовать',
                  cvet: status == statusVProdazhe ? Colors.white54 : greenColor,
                  deystvie: nomer == null || _zanyato
                      ? null
                      : () => _odinStatus(
                            nomer,
                            status == statusVProdazhe
                                ? statusSnyat
                                : statusVProdazhe,
                          ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _knopka(
                  tekst: 'Удалить',
                  cvet: redColor,
                  deystvie: nomer == null || _zanyato
                      ? null
                      : () => _udalitOdin(nomer),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _knopka({
    required String tekst,
    required Color cvet,
    required VoidCallback? deystvie,
  }) {
    return GestureDetector(
      onTap: deystvie,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          border: Border.all(color: cvet, width: 1.5),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          tekst,
          style: TextStyle(
            color: cvet,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  /// Действие на одной карточке: тем же запросом, что и массовое.
  Future<void> _odinStatus(int nomer, int status) async {
    setState(() => _zanyato = true);

    try {
      await ProductsCabinetApi.massovyyStatus([nomer], status);

      if (!mounted) return;

      _skazat(status == statusVProdazhe
          ? 'Товар опубликован'
          : 'Товар снят с продажи');

      await _obnovit(tiho: true);
    } catch (e) {
      _skazat('$e'.replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _zanyato = false);
    }
  }

  Future<void> _udalitOdin(int nomer) async {
    final udalyat = await showDialog<bool>(
      context: context,
      builder: (okno) => AlertDialog(
        backgroundColor: cardColor,
        title: const Text('Удалить товар?',
            style: TextStyle(color: Colors.white, fontSize: 18)),
        content: const Text(
          'Если товар уже есть в заказах покупателей, он останется:'
          ' его карточка нужна в истории заказов.',
          style: TextStyle(color: Colors.white70, fontSize: 15),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(okno).pop(false),
            child: const Text('Отмена',
                style: TextStyle(color: Colors.white54)),
          ),
          TextButton(
            onPressed: () => Navigator.of(okno).pop(true),
            child: const Text('Удалить', style: TextStyle(color: redColor)),
          ),
        ],
      ),
    );

    if (udalyat != true || !mounted) return;

    setState(() => _zanyato = true);

    try {
      final itog = await ProductsCabinetApi.massovoeUdalenie([nomer]);

      if (!mounted) return;

      _skazat(('${itog['deleted'] ?? 0}' == '0')
          ? 'Товар оставлен: он есть в заказах покупателей'
          : 'Товар удалён');

      await _obnovit(tiho: true);
    } catch (e) {
      _skazat('$e'.replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _zanyato = false);
    }
  }


  /// Картинка товара или заглушка на её месте.
  ///
  /// Заглушка нужна не для красоты: без неё карточки разной высоты и
  /// разного вида, и глазу не за что зацепиться при беглом просмотре сотни
  /// позиций. А товары из прайса часто приезжают вовсе без фотографий,
  /// потому что чужие хранилища их нам не отдают.
  Widget _kartinka(Map<String, dynamic> tovar) {
    final ssylka = _ssylkaNaFoto(tovar);

    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        width: 56,
        height: 56,
        child: ssylka == null
            ? _zaglushkaFoto()
            : Image.network(
                ssylka,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => _zaglushkaFoto(),
                loadingBuilder: (_, ditya, progress) =>
                    progress == null ? ditya : _zaglushkaFoto(),
              ),
      ),
    );
  }

  Widget _zaglushkaFoto() {
    return Container(
      color: Colors.white10,
      alignment: Alignment.center,
      child: const Icon(
        Icons.image_outlined,
        color: Colors.white24,
        size: 24,
      ),
    );
  }

  /// Первая годная ссылка на фотографию.
  ///
  /// Сервер отдаёт и одиночное поле, и список. У товаров из прайса там
  /// попадаются пустые строки и чужие адреса, которые не открываются,
  /// поэтому берём первое, что похоже на ссылку, а осечку ловит сама
  /// картинка.
  String? _ssylkaNaFoto(Map<String, dynamic> tovar) {
    final odna = '${tovar['image'] ?? ''}'.trim();

    if (odna.startsWith('http')) return odna;

    final spisok = tovar['images'];

    if (spisok is List) {
      for (final ssylka in spisok) {
        final tekst = '$ssylka'.trim();

        if (tekst.startsWith('http')) return tekst;
      }
    }

    return null;
  }

  String _cena(Map<String, dynamic> tovar) {
    final cena = tovar['price'];

    if (cena == null) return 'цена не указана';

    final chislo = cena is num ? cena : num.tryParse('$cena');

    if (chislo == null) return 'цена не указана';

    return '${chislo.toStringAsFixed(0)} ₽';
  }

  String _ostatok(Map<String, dynamic> tovar) {
    final ostatok = tovar['stock_quantity'];
    final chislo = ostatok is int ? ostatok : int.tryParse('$ostatok');

    return chislo == null ? 'остаток не указан' : '$chislo шт.';
  }

  Widget _znachokStatusa(int status) {
    final (tekst, cvet) = switch (status) {
      statusVProdazhe => ('В продаже', greenColor),
      statusSnyat => ('Снят с продажи', redColor),
      _ => ('Ждёт проверки', accentColor),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: cvet.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        tekst,
        style: TextStyle(color: cvet, fontSize: 12),
      ),
    );
  }

  Widget _pusto() {
    return ListView(
      children: [
        const SizedBox(height: 120),
        const Icon(Icons.inbox_outlined, color: Colors.white24, size: 64),
        const SizedBox(height: 16),
        const Center(
          child: Text(
            'Товары загружаются',
            style: TextStyle(color: Colors.white, fontSize: 17),
          ),
        ),
        const SizedBox(height: 8),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 40),
          child: Text(
            'Разбор файла занимает время. Потяните вниз, чтобы обновить'
            ' список.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white54, fontSize: 14),
          ),
        ),
        const SizedBox(height: 16),
        Center(
          child: TextButton(
            onPressed: _obnovit,
            child: const Text('Обновить',
                style: TextStyle(color: accentColor, fontSize: 15)),
          ),
        ),
      ],
    );
  }
}
