// ============================================================
// История монет ЛИДЛЕ
// ============================================================
//
// ЗАДАЧА 132 (24.12.2026). Монеты станут деньгами или скидкой, поэтому
// история нужна с первого дня: человек вправе видеть, откуда взялся его
// баланс. Без неё первый же спор не разрешить.

import 'package:flutter/material.dart';
import 'package:lidle/services/api/coins_api.dart';
import 'package:lidle/widgets/moneta/moneta_lidle.dart';
import 'package:lidle/services/api/moi_reposty_api.dart';
import 'package:lidle/pages/profile_dashboard/coins/moi_reposty_screen.dart';

class IstoriyaMonetScreen extends StatefulWidget {
  static const routeName = '/monety';

  const IstoriyaMonetScreen({super.key});

  @override
  State<IstoriyaMonetScreen> createState() => _IstoriyaMonetScreenState();
}

class _IstoriyaMonetScreenState extends State<IstoriyaMonetScreen> {
  static const Color fon = Color(0xFF243241);
  static const Color kartochka = Color(0xFF1F2C3A);
  static const Color akcent = Color(0xFF00B7FF);
  static const Color zoloto = Color(0xFFF6C64B);

  bool _zagruzka = true;

  /*
   * ЕСТЬ ЛИ У ЧЕЛОВЕКА СВОИ КАРТОЧКИ (задача 139, 31.12.2026).
   *
   * От этого зависит кнопка «Делились моим». У обычного покупателя её
   * нет: экран за ней был бы пустым навсегда, и кнопка выглядела бы
   * поломкой. Решает сервер, и считает он именно карточки, а не репосты,
   * иначе новый продавец без единого репоста остался бы без экрана.
   */
  bool _estKartochki = false;

  int _balans = 0;
  int _segodnya = 0;
  List<OperaciyaSMonetami> _istoriya = const [];

  @override
  void initState() {
    super.initState();
    _obnovit();
    _sprositProKartochki();
  }

  /// Узнать, показывать ли кнопку перехода к своим репостам.
  Future<void> _sprositProKartochki() async {
    final itog = await MoiRepostyApi.zagruzit();

    if (!mounted) return;

    setState(() => _estKartochki = itog.dostupno);
  }

  Future<void> _obnovit() async {
    if (mounted) setState(() => _zagruzka = true);

    try {
      final itog = await CoinsApi.vzyatBalans();

      if (!mounted) return;

      setState(() {
        _balans = itog.balans;
        _segodnya = itog.segodnya;
        _istoriya = itog.istoriya;
        _zagruzka = false;
      });
    } catch (_) {
      if (!mounted) return;

      setState(() => _zagruzka = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: fon,
      appBar: AppBar(
        backgroundColor: fon,
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Text('Монеты ЛИДЛЕ', style: TextStyle(fontSize: 17)),
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (_estKartochki) _knopkaMoiReposty(),
            _shapka(),
            Expanded(
              child: _zagruzka
                  ? const Center(
                      child: CircularProgressIndicator(color: akcent))
                  : RefreshIndicator(
                      onRefresh: _obnovit,
                      color: akcent,
                      child: _istoriya.isEmpty
                          ? _pusto()
                          : ListView.builder(
                              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                              itemCount: _istoriya.length,
                              itemBuilder: (_, nomer) =>
                                  _stroka(_istoriya[nomer]),
                            ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  /// Переход к статистике репостов своих карточек.
  ///
  /// НАД МОНЕТОЙ, а не под историей: человек с компанией приходит сюда
  /// чаще за этим, чем за своим балансом.
  Widget _knopkaMoiReposty() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: SizedBox(
        width: double.infinity,
        height: 44,
        child: ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: akcent,
            foregroundColor: Colors.white,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const MoiRepostyScreen()),
          ),
          icon: const Icon(Icons.share_outlined, size: 18),
          label: const Text('Кто делился моими карточками'),
        ),
      ),
    );
  }

  Widget _shapka() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Row(
        children: [
          const MonetaLidle(razmer: 52),
          const SizedBox(width: 14),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$_balans',
                style: const TextStyle(
                  color: zoloto,
                  fontSize: 30,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                _segodnya > 0
                    ? 'Сегодня начислено: $_segodnya'
                    : 'Сегодня начислений не было',
                style: const TextStyle(color: Colors.white54, fontSize: 13),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _stroka(OperaciyaSMonetami zapis) {
    final nachislenie = zapis.skolko >= 0;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: kartochka,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  zapis.prichinaSlovami.isEmpty
                      ? 'Начисление'
                      : zapis.prichinaSlovami,
                  style: const TextStyle(color: Colors.white, fontSize: 15),
                ),

                /*
                 * ЧЕМ ИМЕННО ПОДЕЛИЛИСЬ (правка 24.12.2026).
                 *
                 * Раньше все строки выглядели одинаково, «Поделился
                 * карточкой», и человек не мог понять, за что ему начислено.
                 * Теперь показываем артикул, тот же, что в поиске, и
                 * название карточки, если оно есть.
                 *
                 * Название может отсутствовать: карточку могли снять с
                 * публикации или удалить. Артикул при этом остаётся, и по
                 * нему всё равно видно, о чём речь.
                 */
                if (zapis.artikul != null || zapis.nazvanie != null) ...[
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      if (zapis.artikul != null) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: akcent.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            zapis.artikul!,
                            style: const TextStyle(
                              color: akcent,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                      ],
                      if (zapis.nazvanie != null)
                        Expanded(
                          child: Text(
                            zapis.nazvanie!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 12,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 3),
                Text(
                  _kogda(zapis.kogda),
                  style: const TextStyle(color: Colors.white38, fontSize: 12),
                ),
              ],
            ),
          ),
          Text(
            nachislenie ? '+${zapis.skolko}' : '${zapis.skolko}',
            style: TextStyle(
              color: nachislenie ? zoloto : const Color(0xFFFF6B6B),
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  /// Дата человеческими словами, без библиотеки: нам нужны только день,
  /// месяц и время.
  String _kogda(DateTime? vremya) {
    if (vremya == null) return '';

    const mesyacy = [
      'января', 'февраля', 'марта', 'апреля', 'мая', 'июня',
      'июля', 'августа', 'сентября', 'октября', 'ноября', 'декабря',
    ];

    final mestnoe = vremya.toLocal();
    final chasy = mestnoe.hour.toString().padLeft(2, '0');
    final minuty = mestnoe.minute.toString().padLeft(2, '0');

    return '${mestnoe.day} ${mesyacy[mestnoe.month - 1]}, $chasy:$minuty';
  }

  Widget _pusto() {
    return ListView(
      children: const [
        SizedBox(height: 120),
        Icon(Icons.savings_outlined, color: Colors.white24, size: 64),
        SizedBox(height: 16),
        Center(
          child: Text(
            'Монет пока нет',
            style: TextStyle(color: Colors.white, fontSize: 17),
          ),
        ),
        SizedBox(height: 8),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 40),
          child: Text(
            'Делитесь объявлениями и товарами с друзьями: за каждую'
            ' отправку начисляется монета, и ещё одна, когда по вашей'
            ' ссылке кто-то перейдёт.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white54, fontSize: 14),
          ),
        ),
      ],
    );
  }
}
