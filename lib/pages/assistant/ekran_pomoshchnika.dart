// ============================================================
// "Экран разговора с помощником"
// ============================================================
//
// Задача 122, 17.12.2026. Открывается по кнопке, которая висит поверх всех
// экранов, см. `sloy_pomoshchnika.dart`.
//
// ШТОРКОЙ СНИЗУ, А НЕ ОТДЕЛЬНЫМ ЭКРАНОМ. Человек нажал кнопку, не уходя с
// того места, где он был: смотрел объявление, листал ленту, оформлял заказ.
// Отдельный экран означал бы, что он потерял это место, а помощник нужен как
// раз для того, чтобы не терять.
//
// РАЗГОВОР ИДЁТ С НАШИМ СЕРВЕРОМ, а не с Алисой: те же сценарии, что у
// навыка, см. `PomoshchnikService`.

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:lidle/constants.dart';
import 'package:lidle/main.dart' show navigatorKey;
import 'package:lidle/services/golos_service.dart';
import 'package:lidle/models/home_models.dart' as home;
import 'package:lidle/pages/full_category_screen/mini_property_details_screen.dart';
import 'package:lidle/pages/full_category_screen/real_estate_filtered_screen.dart';
import 'package:lidle/pages/products/product_details_screen.dart';
import 'package:lidle/services/pomoshchnik_service.dart';
import 'package:lidle/widgets/assistant/sloy_pomoshchnika.dart';

/// Открыть разговор. Кнопка на время разговора прячется.
///
/// БЕРЁМ ГЛОБАЛЬНЫЙ НАВИГАТОР, А НЕ КОНТЕКСТ КНОПКИ (17.12.2026).
///
/// Кнопка живёт слоем НАД навигатором, иначе её не было бы на всех экранах
/// сразу. Значит в её контексте навигатора нет вовсе, и попытка открыть
/// шторку оттуда падает с «Navigator operation requested with a context
/// that does not include a Navigator».
Future<void> pokazatPomoshchnika() async {
  final context = navigatorKey.currentContext;

  if (context == null) return;

  SloyPomoshchnika.skryta.value = true;

  try {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const EkranPomoshchnika(),
    );
  } finally {
    SloyPomoshchnika.skryta.value = false;
  }
}

class EkranPomoshchnika extends StatefulWidget {
  const EkranPomoshchnika({super.key});

  @override
  State<EkranPomoshchnika> createState() => _EkranPomoshchnikaState();
}

class _EkranPomoshchnikaState extends State<EkranPomoshchnika> {
  final TextEditingController _pole = TextEditingController();
  final ScrollController _lenta = ScrollController();

  /*
   * ЛЕНТА И ПАМЯТЬ ЛЕЖАТ НЕ ЗДЕСЬ, а в `RazgovorPomoshchnika`.
   *
   * Иначе они умирают вместе с экраном, и человек, закрывший шторку на
   * минуту, возвращается к чистому листу посреди записи на бронь.
   */
  List<ReplikaPomoshchnika> get _repliki => RazgovorPomoshchnika.repliki;

  bool _zhdem = false;

  /// Слушаем ли сейчас голос.
  bool _slushaem = false;

  /// Есть ли на телефоне распознавание речи.
  bool _golosEst = false;

  @override
  void initState() {
    super.initState();

    // Здороваемся только в пустом разговоре. Если человек закрыл шторку и
    // вернулся, он попадает туда же, где был, а не к новому приветствию.
    if (RazgovorPomoshchnika.pustoy) {
      _otpravit(novyy: true);
    } else {
      _vniz();
    }

    // Разрешение на микрофон спрашиваем ЗДЕСЬ, а не при запуске приложения:
    // человек уже открыл разговор, и просьба ему понятна.
    _gotovimGolos();
  }

  Future<void> _gotovimGolos() async {
    final est = await GolosService.podgotovit();

    if (mounted) setState(() => _golosEst = est);
  }

  @override
  void dispose() {
    GolosService.otmenit();
    _pole.dispose();
    _lenta.dispose();
    super.dispose();
  }

  /// Нажали на микрофон.
  Future<void> _golos() async {
    if (_slushaem) {
      await GolosService.ostanovit();

      if (mounted) setState(() => _slushaem = false);

      return;
    }

    setState(() => _slushaem = true);

    await GolosService.nachat(
      naTekst: (tekst, okonchatelno) {
        // Запись уже выключили: поздний ответ службы в поле не пускаем.
        // Иначе он возвращал туда фразу, которую человек только что
        // отправил, и в поле снова оказывалось сказанное (17.12.2026).
        if (!mounted || !_slushaem) return;

        setState(() {
          _pole.text = tekst;
          _pole.selection = TextSelection.collapsed(offset: tekst.length);

          // Человек договорил и выдержал паузу: микрофон выключается сам,
          // текст остаётся в поле, отправляет человек сам.
          if (okonchatelno) _slushaem = false;
        });
      },
    );
  }

  Future<void> _otpravit({
    String tekst = '',
    Map<String, dynamic> payload = const {},
    bool novyy = false,
  }) async {
    if (_zhdem) return;

    setState(() {
      if (tekst.trim().isNotEmpty) {
        _repliki.add(ReplikaPomoshchnika(tekst: tekst.trim(), moya: true));
      }

      _zhdem = true;
    });

    _vniz();

    final otvet = await PomoshchnikService.otpravit(
      tekst: tekst,
      pamyat: RazgovorPomoshchnika.pamyat,
      payload: payload,
      novyy: novyy,
    );

    if (!mounted) return;

    setState(() {
      _zhdem = false;
      RazgovorPomoshchnika.pamyat = otvet.pamyat;
      _repliki.add(ReplikaPomoshchnika(
        tekst: otvet.tekst,
        moya: false,
        knopki: otvet.knopki,
      ));
    });

    _vniz();
  }

  /// Начать разговор заново.
  void _zanovo() {
    setState(RazgovorPomoshchnika.sbros);

    _otpravit(novyy: true);
  }

  /// Прокрутить ленту к последней реплике.
  void _vniz() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_lenta.hasClients) return;

      _lenta.animateTo(
        _lenta.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _nazhali(KnopkaPomoshchnika knopka) async {
    /*
     * «ПОКАЗАТЬ ВСЕ» СВОИМ ЭКРАНОМ (17.12.2026).
     *
     * У этой кнопки есть и ссылка, и раздел с городом рядом с ней. Ссылка
     * нужна Алисе, а мы открываем свой список: раздел и город сервер уже
     * прислал, собирать отбор на глаз не приходится.
     *
     * Проверяем это ПЕРЕД ссылкой, иначе человек снова уедет в браузер.
     */
    final spisok = knopka.payload['spisok'];

    if (spisok is Map) {
      await _otkrytSpisok(Map<String, dynamic>.from(spisok));

      return;
    }

    final ssylka = knopka.ssylka;

    // Кнопка со ссылкой ведёт на объявление или товар. Кнопка без ссылки
    // это подсказка: её название уходит как реплика.
    if (ssylka != null) {
      await _otkryt(ssylka);

      return;
    }

    await _otpravit(tekst: knopka.nazvanie, payload: knopka.payload);
  }

  /// Открыть список объявлений раздела своим экраном.
  Future<void> _otkrytSpisok(Map<String, dynamic> spisok) async {
    final razdel = int.tryParse('${spisok['category_id'] ?? ''}') ?? 0;

    if (razdel <= 0) return;

    final nazvanie = (spisok['category']?.toString() ?? '').trim();
    final gorod = (spisok['city']?.toString() ?? '').trim();

    // Шторку закрываем: список открывается на полный экран.
    if (mounted) Navigator.of(context).pop();

    final navigator = navigatorKey.currentState;

    if (navigator == null) return;

    await navigator.push(MaterialPageRoute(
      builder: (_) => RealEstateFilteredScreen(
        selectedCategory: nazvanie.isEmpty ? 'Объявления' : nazvanie,
        categoryId: razdel,
        selectedCity: gorod.isEmpty ? null : gorod,
      ),
    ));
  }

  /*
   * ОТКРЫВАЕМ СВОИМ ЭКРАНОМ, А НЕ БРАУЗЕРОМ (17.12.2026).
   *
   * Навык писался для Алисы, а там показать объявление больше нечем, кроме
   * ссылки на сайт. В приложении уводить человека в браузер незачем: у нас
   * есть своя карточка, и из неё работают звонок, переписка и избранное.
   *
   * Разбираем свой же адрес: `/advertisements/3862-...` это объявление,
   * `/products/15-...` это товар. Номер лежит до первого дефиса.
   *
   * Список отбора сюда не попадает: у кнопки «Показать все» рядом со
   * ссылкой лежит раздел с городом, и её разбирает `_otkrytSpisok` ещё
   * до этого места. В браузер уходит только чужой адрес.
   */
  /// Наши адреса, по которым узнаём свою же ссылку.
  static const Set<String> _nashiAdresa = {
    'lidle.ru',
    'www.lidle.ru',
    'lidle.io',
    'dev.lidle.io',
  };

  /// Разобрать свою ссылку на карточку: что открывать и под каким номером.
  ///
  /// Возвращает пусто для всего остального, в том числе для «Показать все»
  /// со списком отбора.
  ({bool tovar, int nomer})? _razobratKartochku(String? ssylka) {
    if (ssylka == null) return null;

    final adres = Uri.tryParse(ssylka);

    if (adres == null || !_nashiAdresa.contains(adres.host)) return null;

    final puti = adres.pathSegments;

    if (puti.length < 2) return null;
    if (puti[0] != 'advertisements' && puti[0] != 'products') return null;

    final nomer = int.tryParse(puti[1].split('-').first);

    if (nomer == null) return null;

    return (tovar: puti[0] == 'products', nomer: nomer);
  }

  /// Ведёт ли кнопка на нашу карточку. Нужно, чтобы отличить находку от
  /// подсказки при отрисовке.
  bool _nashaKartochka(String? ssylka) => _razobratKartochku(ssylka) != null;

  Future<void> _otkryt(String ssylka) async {
    final adres = Uri.tryParse(ssylka);

    if (adres == null) return;

    final kartochka = _razobratKartochku(ssylka);

    if (kartochka != null) {
      // Шторку закрываем: карточка открывается на полный экран, и
      // разговор под ней остался бы висеть.
      if (mounted) Navigator.of(context).pop();

      final navigator = navigatorKey.currentState;

      if (navigator == null) return;

      await navigator.push(MaterialPageRoute(
        builder: (_) => kartochka.tovar
            ? ProductDetailsScreen(productId: kartochka.nomer)
            : MiniPropertyDetailsScreen(
                // Карточка сама догрузит остальное по номеру, ровно как
                // при переходе с карты.
                listing: home.Listing(
                  id: kartochka.nomer.toString(),
                  imagePath: '',
                  images: const [],
                  title: '',
                  price: '',
                  location: '',
                  date: '',
                ),
              ),
      ));

      return;
    }

    await launchUrl(adres, mode: LaunchMode.externalApplication);
  }

  Future<void> _poslat() async {
    /*
     * ОТПРАВКА ВЫКЛЮЧАЕТ МИКРОФОН (17.12.2026).
     *
     * Человек наговорил и, не дожидаясь паузы, нажал отправку. Запись при
     * этом продолжалась, и служба дописывала распознанное обратно в поле:
     * запрос ушёл, а в строке снова лежало то же самое.
     *
     * Бросаем запись совсем, а не останавливаем: остановка досылает
     * последний результат, и он опять оказался бы в поле.
     */
    if (_slushaem) {
      setState(() => _slushaem = false);
      await GolosService.otmenit();
    }

    final tekst = _pole.text.trim();

    if (tekst.isEmpty) return;

    _pole.clear();

    await _otpravit(tekst: tekst);
  }

  @override
  Widget build(BuildContext context) {
    final vysota = MediaQuery.sizeOf(context).height * 0.85;

    return Padding(
      // Поднимаем шторку над клавиатурой: иначе поле ввода оказывается под ней.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        height: vysota,
        decoration: const BoxDecoration(
          color: primaryBackground,
          borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
        ),
        /*
         * ПОЛОСКА ЖЕСТОВ ВНИЗУ ЭКРАНА (17.12.2026).
         *
         * Шторка доходит до самого низа телефона, и поле ввода оказывалось
         * прижатым к системной полоске. В переписке такого нет, потому что
         * там экран обычный и отступ снизу учитывается сам.
         *
         * `SafeArea` снизу добавляет ровно столько, сколько занимает
         * полоска на этом телефоне. Сверху он не нужен: шторка и так
         * начинается ниже строки состояния.
         */
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              _shapka(),
              Expanded(child: _lentaReplik()),
              if (_zhdem) _ozhidanie(),
              _vvod(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _shapka() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: const BoxDecoration(
              color: tsvetPomoshchnika,
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.auto_awesome, color: Colors.white, size: 18),
          ),
          const SizedBox(width: 10),
          const Expanded(
            child: Text(
              'Помощник ЛИДЛЕ',
              style: TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          // Начать заново. Нужна, потому что разговор теперь живёт и после
          // закрытия шторки: без неё из недоделанного сценария не выйти.
          IconButton(
            onPressed: _zhdem ? null : _zanovo,
            tooltip: 'Начать заново',
            icon: const Icon(Icons.refresh, color: Colors.white54),
          ),
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close, color: Colors.white70),
          ),
        ],
      ),
    );
  }

  Widget _lentaReplik() {
    return ListView.builder(
      controller: _lenta,
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      itemCount: _repliki.length,
      itemBuilder: (context, i) => _puzyr(_repliki[i]),
    );
  }

  Widget _puzyr(ReplikaPomoshchnika replika) {
    final moya = replika.moya;

    // Находки ведут на карточку, подсказки продолжают разговор.
    final nahodki = <KnopkaPomoshchnika>[];
    final podskazki = <KnopkaPomoshchnika>[];

    for (final knopka in replika.knopki) {
      // «Показать все» это не находка: карточку оно не открывает, а ведёт
      // в список. Место ему среди подсказок, последней плиткой.
      final nahodka = knopka.ssylka != null && _nashaKartochka(knopka.ssylka);

      (nahodka ? nahodki : podskazki).add(knopka);
    }

    return Column(
      crossAxisAlignment:
          moya ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          constraints: BoxConstraints(
            maxWidth: MediaQuery.sizeOf(context).width * 0.78,
          ),
          decoration: BoxDecoration(
            color: moya ? tsvetPomoshchnika : secondaryBackground,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Text(
            replika.tekst,
            style: const TextStyle(color: Colors.white, fontSize: 15, height: 1.35),
          ),
        ),
        if (nahodki.isNotEmpty) _lentaNahodok(nahodki),
        if (podskazki.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: podskazki.map(_plitkaPodskazki).toList(),
            ),
          ),
      ],
    );
  }

  /*
   * НАХОДКИ ЛЕНТОЙ, А ПОДСКАЗКИ ПЛИТКАМИ (17.12.2026).
   *
   * Раньше и то и другое рисовалось одинаковыми кнопками в столбик, и
   * пять найденных квартир занимали пол-экрана, оттесняя сам разговор.
   *
   * Теперь это разные вещи, как у Авито и у Розетки:
   *  - находка это карточка, их несколько, они листаются вбок;
   *  - подсказка это действие, их мало, они стоят плитками под ответом.
   *
   * Отличаем по ссылке: находка ведёт на карточку объявления или товара,
   * подсказка продолжает разговор.
   */
  Widget _lentaNahodok(List<KnopkaPomoshchnika> knopki) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SizedBox(
        height: 78,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.zero,
          itemCount: knopki.length,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (_, i) => _kartochkaNahodki(knopki[i]),
        ),
      ),
    );
  }

  Widget _kartochkaNahodki(KnopkaPomoshchnika knopka) {
    /*
     * ФОТОГРАФИЯ ВМЕСТО ЗНАЧКА (17.12.2026).
     *
     * Анна: «вместо вот этой иконки слева поставить первую фотографию
     * этого объявления». Сервер кладёт её в payload кнопки, см.
     * `kartinkaVPayload` в навыке.
     *
     * Стрелку справа убрали: она занимала место, а то, что карточка
     * нажимается, и так понятно.
     */
    final kartinka = (knopka.payload['kartinka']?.toString() ?? '').trim();

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: _zhdem ? null : () => _nazhali(knopka),
      child: Container(
        width: 244,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: formBackground,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: tsvetPomoshchnika.withValues(alpha: .35)),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 58,
                height: 58,
                child: kartinka.isEmpty
                    ? _zaglushkaFoto()
                    : Image.network(
                        kartinka,
                        fit: BoxFit.cover,
                        // Пока грузится и если не загрузилась: карточка не
                        // должна прыгать и не должна показывать пустоту.
                        loadingBuilder: (_, rebenok, progress) =>
                            progress == null ? rebenok : _zaglushkaFoto(),
                        errorBuilder: (_, __, ___) => _zaglushkaFoto(),
                      ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                knopka.nazvanie,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12.5,
                  height: 1.25,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Чем закрыть место фотографии, когда её нет или она ещё грузится.
  Widget _zaglushkaFoto() {
    return Container(
      color: tsvetPomoshchnika.withValues(alpha: .15),
      child: const Icon(
        Icons.image_outlined,
        color: tsvetPomoshchnika,
        size: 20,
      ),
    );
  }

  Widget _plitkaPodskazki(KnopkaPomoshchnika knopka) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: _zhdem ? null : () => _nazhali(knopka),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.72,
        ),
        decoration: BoxDecoration(
          color: secondaryBackground,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: tsvetPomoshchnika.withValues(alpha: .4)),
        ),
        child: Text(
          knopka.nazvanie,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13.5,
            height: 1.2,
          ),
        ),
      ),
    );
  }

  Widget _ozhidanie() {
    return const Padding(
      padding: EdgeInsets.only(bottom: 8),
      child: SizedBox(
        height: 18,
        width: 18,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          color: tsvetPomoshchnika,
        ),
      ),
    );
  }

  /*
   * ПОЛЕ ВВОДА КАК В ПЕРЕПИСКЕ (17.12.2026, просьба Анны).
   *
   * Было три отдельных кругляша в ряд: поле, микрофон, отправка. Выглядело
   * чужеродно, потому что во всём остальном приложении ввод устроен иначе:
   * одна прямоугольная плашка, а значки лежат ВНУТРИ неё.
   *
   * Теперь так же: микрофон слева, отправка справа, между ними текст.
   * Значок отправки взят тот же, что в чатах, чтобы человек не гадал, одно
   * это действие или разные.
   */
  Widget _vvod() {
    return Padding(
      padding: const EdgeInsets.only(left: 16, right: 16, bottom: 16),
      child: Container(
        decoration: BoxDecoration(
          color: formBackground,
          borderRadius: BorderRadius.circular(10),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            // Микрофона нет вовсе, если распознавания на телефоне нет:
            // значок, который ничего не делает, хуже его отсутствия.
            if (_golosEst) ...[
              GestureDetector(
                onTap: _zhdem ? null : _golos,
                behavior: HitTestBehavior.opaque,
                child: SizedBox(
                  width: 24,
                  height: 24,
                  child: Icon(
                    _slushaem ? Icons.stop_circle : Icons.mic_none,
                    size: 22,
                    color: _slushaem ? Colors.redAccent : Colors.white54,
                  ),
                ),
              ),
              const SizedBox(width: 10),
            ],

            Expanded(
              child: TextField(
                controller: _pole,
                enabled: !_zhdem,
                keyboardType: TextInputType.multiline,
                minLines: 1,
                maxLines: 6,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _poslat(),
                style: const TextStyle(color: Colors.white, fontSize: 16),
                decoration: InputDecoration(
                  hintText: _slushaem ? 'Говорите…' : 'Спросите о чём-нибудь',
                  hintStyle: const TextStyle(
                    color: Colors.white38,
                    fontSize: 16,
                  ),
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ),

            const SizedBox(width: 10),

            GestureDetector(
              onTap: _zhdem ? null : _poslat,
              behavior: HitTestBehavior.opaque,
              child: Opacity(
                opacity: _zhdem ? .4 : 1,
                child: SizedBox(
                  width: 24,
                  height: 24,
                  child: SvgPicture.asset('assets/chat_page/send-03.svg'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
