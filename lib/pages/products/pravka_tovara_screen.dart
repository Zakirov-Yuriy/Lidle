// ============================================================
// "Правка товара без витрины"
// ============================================================
//
// ЗАЧЕМ (25.12.2026). Товар, приехавший прайсом, не принадлежит ни одной
// витрине: импорт кладёт его прямо в общий список продавца, минуя публикации
// с кластерами. Обычная форма позиции для него не годится, она живёт внутри
// витрины и без неё не открывается.
//
// А править такой товар надо: цена и остаток меняются чаще всего, и гонять
// человека за этим в админку неправильно.
//
// Форма нарочно короткая: название, цена, остаток, описание и коды. Всё
// остальное, картинки, характеристики, размеры, живёт в полной форме
// позиции, и дублировать её здесь незачем.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lidle/services/api/products_cabinet_api.dart';
import 'package:lidle/widgets/scanner/skaner_koda.dart';

class PravkaTovaraScreen extends StatefulWidget {
  /// Товар, как его отдал кабинет: поля из MyProductResource.
  final Map<String, dynamic> tovar;

  const PravkaTovaraScreen({super.key, required this.tovar});

  @override
  State<PravkaTovaraScreen> createState() => _PravkaTovaraScreenState();
}

class _PravkaTovaraScreenState extends State<PravkaTovaraScreen> {
  static const Color fon = Color(0xFF243241);
  static const Color fonPolya = Color(0xFF1C2836);
  static const Color akcent = Color(0xFF00B7FF);

  late final TextEditingController _nazvanie;
  late final TextEditingController _cena;
  late final TextEditingController _ostatok;
  late final TextEditingController _opisanie;
  late final TextEditingController _shtrihKod;
  late final TextEditingController _nomerVMagazine;
  late final TextEditingController _kodMarkirovki;

  bool _sohranyaem = false;

  @override
  void initState() {
    super.initState();

    String tekst(String klyuch) => '${widget.tovar[klyuch] ?? ''}'.trim();

    _nazvanie = TextEditingController(text: tekst('name'));
    _opisanie = TextEditingController(text: tekst('description'));
    _shtrihKod = TextEditingController(text: tekst('barcode'));
    _nomerVMagazine = TextEditingController(text: tekst('shop_code'));
    _kodMarkirovki = TextEditingController(text: tekst('marking_code'));

    // Подсказка про архив появляется и исчезает по мере ввода: без этого
    // она показывалась только тем, у кого код уже был вписан раньше.
    _kodMarkirovki.addListener(() {
      if (mounted) setState(() {});
    });

    // Цена приходит числом, и хвост с нулями человеку не нужен.
    final cena = widget.tovar['price'];
    final chislo = cena is num ? cena : num.tryParse('${cena ?? ''}');

    _cena = TextEditingController(
      text: chislo == null ? '' : chislo.toStringAsFixed(0),
    );

    _ostatok = TextEditingController(text: tekst('stock_quantity'));
  }

  @override
  void dispose() {
    _nazvanie.dispose();
    _cena.dispose();
    _ostatok.dispose();
    _opisanie.dispose();
    _shtrihKod.dispose();
    _nomerVMagazine.dispose();
    _kodMarkirovki.dispose();
    super.dispose();
  }

  int? get _nomer {
    final id = widget.tovar['id'];

    return id is int ? id : int.tryParse('${id ?? ''}');
  }

  Future<void> _sohranit() async {
    final nomer = _nomer;

    if (nomer == null) return;

    final nazvanie = _nazvanie.text.trim();

    if (nazvanie.length < 2) {
      _skazat('Название слишком короткое');

      return;
    }

    final cena = num.tryParse(_cena.text.trim().replaceAll(',', '.'));

    if (cena == null || cena < 0) {
      _skazat('Проверьте цену');

      return;
    }

    final ostatok = int.tryParse(_ostatok.text.trim());

    if (ostatok == null || ostatok < 0) {
      _skazat('Проверьте остаток');

      return;
    }

    setState(() => _sohranyaem = true);

    try {
      await ProductsCabinetApi.updatePosition(
        nomer,
        name: nazvanie,
        description: _opisanie.text.trim(),
        price: cena,
        stockQuantity: ostatok,

        // Пустая строка здесь значит «стереть код», и это осознанно:
        // человек мог вписать его по ошибке.
        barcode: _shtrihKod.text.trim(),
        shopCode: _nomerVMagazine.text.trim(),
        markingCode: _kodMarkirovki.text.trim(),
      );

      if (!mounted) return;

      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;

      setState(() => _sohranyaem = false);

      // Сервер отвечает понятным текстом, например про повтор штрих-кода.
      _skazat('$e'.replaceFirst('Exception: ', ''));
    }
  }

  void _skazat(String tekst) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(tekst), behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _otskanirovat() async {
    final kod = await otskanirovatKod(context);

    if (kod == null || !mounted) return;

    setState(() => _shtrihKod.text = kod);
  }

  /// Код маркировки читается тем же сканером: он печатается квадратом из
  /// точек, а форматы мы сканеру не ограничивали.
  Future<void> _otskanirovatMarkirovku() async {
    final kod = await otskanirovatKod(context);

    if (kod == null || !mounted) return;

    setState(() => _kodMarkirovki.text = kod);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: fon,
      appBar: AppBar(
        backgroundColor: fon,
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Text('Изменить товар', style: TextStyle(fontSize: 17)),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            _pole('Название', _nazvanie),
            _pole('Цена, руб.', _cena, tolkoChisla: true),
            _pole('Количество, шт.', _ostatok, tolkoChisla: true),
            _pole('Описание', _opisanie, strok: 4),
            _pole(
              'Штрих-код',
              _shtrihKod,
              bezProbelov: true,
              naSkaner: _otskanirovat,
            ),
            _pole('Номер в магазине', _nomerVMagazine, bezProbelov: true),
            _pole(
              'Код маркировки, честный знак',
              _kodMarkirovki,
              bezProbelov: true,
              naSkaner: _otskanirovatMarkirovku,
            ),

            // Предупреждение видно только у маркированного товара: остальным
            // оно ни к чему, а правило неочевидное.
            if (_kodMarkirovki.text.trim().isNotEmpty)
              const Padding(
                padding: EdgeInsets.only(bottom: 14),
                child: Text(
                  'У товара с кодом маркировки карточка уходит в архив, '
                  'когда остаток доходит до нуля. Из архива её можно вернуть.',
                  style: TextStyle(color: Colors.white70, fontSize: 12),
                ),
              ),

            const SizedBox(height: 10),
            GestureDetector(
              onTap: _sohranyaem ? null : _sohranit,
              child: Container(
                height: 48,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: _sohranyaem ? Colors.white24 : akcent,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: _sohranyaem
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text(
                        'Сохранить',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pole(
    String podpis,
    TextEditingController upravlenie, {
    bool tolkoChisla = false,
    bool bezProbelov = false,
    int strok = 1,
    VoidCallback? naSkaner,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            podpis,
            style: const TextStyle(color: Colors.white70, fontSize: 13),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: upravlenie,
                  maxLines: strok,
                  keyboardType:
                      tolkoChisla ? TextInputType.number : TextInputType.text,
                  inputFormatters: [
                    if (bezProbelov)
                      FilteringTextInputFormatter.deny(RegExp(r'\s')),
                  ],
                  style: const TextStyle(color: Colors.white, fontSize: 15),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: fonPolya,
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 12),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(9),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              if (naSkaner != null) ...[
                const SizedBox(width: 8),
                GestureDetector(
                  onTap: naSkaner,
                  child: Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: fonPolya,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: const Icon(Icons.qr_code_scanner,
                        color: akcent, size: 22),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
