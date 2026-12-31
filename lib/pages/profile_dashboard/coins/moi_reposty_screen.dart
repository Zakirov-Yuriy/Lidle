// ============================================================
//  "Кто делился моими карточками"
// ============================================================

import 'package:flutter/material.dart';
import 'package:lidle/pages/products/product_details_screen.dart';
import 'package:lidle/services/api/moi_reposty_api.dart';
import 'package:lidle/models/home_models.dart';
import 'package:lidle/pages/full_category_screen/mini_property_details_screen.dart';

/// Экран статистики репостов продавца (задача 139, 31.12.2026).
///
/// ЗЕРКАЛО ЭКРАНА МОНЕТ. Там человек видит, сколько заработал на том, что
/// делился чужими карточками. Здесь видит обратное: кто делился его
/// собственными. Поэтому и оформление то же, и попасть сюда можно только
/// оттуда, кнопкой.
///
/// КНОПКИ НЕТ У ТЕХ, У КОГО НЕТ КАРТОЧЕК. Обычный покупатель увидел бы
/// навсегда пустой экран, и кнопка к нему выглядела бы поломкой. Признак
/// приходит с сервера: считаются именно карточки, а не репосты, иначе
/// новый продавец без единого репоста остался бы без экрана.
class MoiRepostyScreen extends StatefulWidget {
  const MoiRepostyScreen({super.key});

  static const Color fon = Color(0xFF243241);
  static const Color kartochka = Color(0xFF1F2C3A);
  static const Color akcent = Color(0xFF00B7FF);

  @override
  State<MoiRepostyScreen> createState() => _MoiRepostyScreenState();
}

class _MoiRepostyScreenState extends State<MoiRepostyScreen> {
  MoiReposty _dannye = const MoiReposty();

  bool _zagruzka = true;

  /// Какую страницу показали последней: список догружается прокруткой.
  int _stranica = 1;

  bool _dogruzhaem = false;

  final ScrollController _prokrutka = ScrollController();

  @override
  void initState() {
    super.initState();

    _prokrutka.addListener(_mozhetDogruzit);
    _zagruzit();
  }

  @override
  void dispose() {
    _prokrutka.dispose();
    super.dispose();
  }

  Future<void> _zagruzit() async {
    setState(() => _zagruzka = true);

    final itog = await MoiRepostyApi.zagruzit();

    if (!mounted) return;

    setState(() {
      _dannye = itog;
      _stranica = 1;
      _zagruzka = false;
    });
  }

  /// Дошли до низа: берём следующую страницу.
  void _mozhetDogruzit() {
    if (_dogruzhaem || _stranica >= _dannye.vsegoStranic) return;

    if (_prokrutka.position.pixels <
        _prokrutka.position.maxScrollExtent - 200) {
      return;
    }

    _dogruzit();
  }

  Future<void> _dogruzit() async {
    _dogruzhaem = true;

    final sleduyushchaya = _stranica + 1;

    final itog = await MoiRepostyApi.zagruzit(stranica: sleduyushchaya);

    if (!mounted) {
      _dogruzhaem = false;

      return;
    }

    setState(() {
      _dannye = MoiReposty(
        dostupno: _dannye.dostupno,
        vsego: _dannye.vsego,
        zaNedelyu: _dannye.zaNedelyu,
        zaMesyac: _dannye.zaMesyac,
        vsegoStranic: _dannye.vsegoStranic,
        spisok: [..._dannye.spisok, ...itog.spisok],
      );

      _stranica = sleduyushchaya;
    });

    _dogruzhaem = false;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: MoiRepostyScreen.fon,
      appBar: AppBar(
        backgroundColor: MoiRepostyScreen.fon,
        foregroundColor: Colors.white,
        elevation: 0,
        // Заголовок полностью, а не «Делились моим» (правка Анны
        // 31.12.2026): обрубок читается как начало фразы, которую забыли
        // дописать. Шрифт на пункт меньше, чтобы влезло на узких экранах.
        title: const Text(
          'Поделились моими карточками',
          style: TextStyle(fontSize: 16),
        ),
      ),
      body: SafeArea(
        child: _zagruzka
            ? const Center(
                child: CircularProgressIndicator(
                  color: MoiRepostyScreen.akcent,
                ),
              )
            : RefreshIndicator(
                onRefresh: _zagruzit,
                color: MoiRepostyScreen.akcent,
                child: _dannye.spisok.isEmpty
                    ? _pusto()
                    : ListView.builder(
                        controller: _prokrutka,
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),

                        /*
                         * ЧИСЛА ПРОКРУЧИВАЮТСЯ ВМЕСТЕ СО СПИСКОМ (правка
                         * Анны 31.12.2026).
                         *
                         * Раньше шапка стояла над списком и оставалась на
                         * месте. На невысоком экране она съедала четверть
                         * высоты там, где человек читает список. Теперь
                         * она первый элемент самого списка, плюс один к
                         * числу строк.
                         */
                        itemCount: _dannye.spisok.length + 1,
                        itemBuilder: (_, i) => i == 0
                            ? _shapka()
                            : _stroka(_dannye.spisok[i - 1]),
                      ),
              ),
      ),
    );
  }

  Widget _shapka() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 4, 0, 16),
      child: Row(
        children: [
          Expanded(child: _chislo('Всего', _dannye.vsego)),
          Expanded(child: _chislo('За неделю', _dannye.zaNedelyu)),
          Expanded(child: _chislo('За месяц', _dannye.zaMesyac)),
        ],
      ),
    );
  }

  Widget _chislo(String podpis, int skolko) {
    return Column(
      children: [
        Text(
          '$skolko',
          style: const TextStyle(
            color: MoiRepostyScreen.akcent,
            fontSize: 24,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          podpis,
          style: const TextStyle(color: Colors.white54, fontSize: 12),
        ),
      ],
    );
  }

  Widget _pusto() {
    /*
     * СПИСОК ОБЯЗАН ПРОКРУЧИВАТЬСЯ, даже когда он пуст: иначе на пустом
     * экране не работает жест «потянуть и обновить».
     */
    return ListView(
      children: [
        // Числа показываем и на пустом экране: ноль это тоже ответ.
        _shapka(),
        const SizedBox(height: 60),
        const Icon(Icons.share_outlined, size: 48, color: Colors.white24),
        const SizedBox(height: 12),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 32),
          child: Text(
            'Вашими карточками пока никто не делился.\n'
            'Когда поделятся, здесь будет видно кто и когда.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white54, height: 1.4),
          ),
        ),
      ],
    );
  }

  Widget _stroka(ChuzhoyRepost r) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: MoiRepostyScreen.kartochka,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white12,
            ),
            clipBehavior: Clip.antiAlias,
            child: r.ktoAvatar != null && r.ktoAvatar!.isNotEmpty
                ? Image.network(
                    r.ktoAvatar!,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) =>
                        const Icon(Icons.person, color: Colors.white38),
                  )
                : Icon(
                    r.gost ? Icons.person_outline : Icons.person,
                    color: Colors.white38,
                  ),
          ),

          const SizedBox(width: 12),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  // Гостя назвать нечем, и выдумывать ему имя нельзя.
                  r.gost ? 'Гость' : (r.ktoImya ?? 'Пользователь'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  r.kartochka,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white54, fontSize: 13),
                ),
                if (r.kogda != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    _kogda(r.kogda!),
                    style: const TextStyle(color: Colors.white38, fontSize: 11),
                  ),
                ],
              ],
            ),
          ),

          /*
           * ПЕРЕХОД К СВОЕЙ КАРТОЧКЕ, И У ОБЪЯВЛЕНИЙ ТОЖЕ.
           *
           * Сначала стрелка стояла только у товаров: про объявления я
           * просто забыл, и в списке половина строк вела куда-то, а
           * половина нет. Выглядело это как поломка, и правильно.
           * Поймала Анна 31.12.2026.
           *
           * Объявление открываем тем же экраном, что и лента. Прежний
           * экран `PropertyDetailsScreen` остался от макета и роняет
           * приложение: данные в нём прописаны жёстко, загрузка
           * закомментирована. На этом уже спотыкались в чате 09.10.2026.
           */
          IconButton(
            onPressed: () => _otkryt(r),
            icon: const Icon(Icons.chevron_right, color: Colors.white38),
          ),
        ],
      ),
    );
  }

  /// Открыть карточку, которой поделились.
  void _otkryt(ChuzhoyRepost r) {
    if (r.kartochkaId <= 0) return;

    if (r.vid == 'product') {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ProductDetailsScreen(productId: r.kartochkaId),
        ),
      );

      return;
    }

    /*
     * ЭКРАН ДОКАЧИВАЕТ ОБЪЯВЛЕНИЕ САМ, если в переданном мало полей.
     * Поэтому хватает номера и названия: цену и картинку он возьмёт с
     * сервера.
     */
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => MiniPropertyDetailsScreen(
          listing: Listing(
            id: '${r.kartochkaId}',
            imagePath: '',
            images: const [],
            title: r.kartochka,
            price: '',
            location: '',
            date: '',
          ),
        ),
      ),
    );
  }

  /// Когда это было, по-человечески.
  String _kogda(DateTime k) {
    final teper = DateTime.now();
    final raznica = teper.difference(k);

    if (raznica.inMinutes < 1) return 'только что';
    if (raznica.inMinutes < 60) return '${raznica.inMinutes} мин назад';
    if (raznica.inHours < 24) return '${raznica.inHours} ч назад';

    final d = k.day.toString().padLeft(2, '0');
    final m = k.month.toString().padLeft(2, '0');

    return '$d.$m.${k.year}';
  }
}
