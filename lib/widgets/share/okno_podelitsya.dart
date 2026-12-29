// ============================================================
//  "Окно: Поделиться ссылкой"
// ============================================================

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lidle/constants.dart';
import 'package:lidle/core/logger.dart';
import 'package:lidle/services/api/chat_api.dart';
import 'package:lidle/services/api/znakomye_api.dart';
import 'package:lidle/services/vneshnie_prilozheniya.dart';

/// Кому можно отправить одним нажатием.
class _Adresat {
  final int userId;
  final String podpis;
  final String? avatar;

  /// Номер уже существующей переписки. Пусто, если переписки ещё нет и её
  /// предстоит завести.
  final int? chatId;

  const _Adresat({
    required this.userId,
    required this.podpis,
    this.avatar,
    this.chatId,
  });
}

/// Окно «Поделиться ссылкой» (задача 133, 29.12.2026).
///
/// ЗАЧЕМ СВОЁ, А НЕ СИСТЕМНОЕ. Системное окно рисует Android: у него свой
/// заголовок, который нельзя поменять, и туда нельзя поставить наших людей.
/// Заказчик просил как в Инстаграме: сверху те, кому отправляют чаще всего,
/// под чертой внешние приложения.
///
/// ВЕРХНЯЯ СТРОКА это переписки, которые уже есть, а если их нет, знакомые
/// из телефонной книги, у которых есть Лидле. Отдельного списка «кому я уже
/// отправлял» мы не ведём нарочно: отправив карточку, человек заводит с
/// адресатом переписку, и тот сам поднимается наверх списка.
///
/// ОТПРАВКА ВНУТРЬ ЛИДЛЕ это сообщение с привязкой к карточке. У адресата
/// оно выглядит не ссылкой, а карточкой с фотографией и ценой, которую
/// можно открыть: эта вёрстка в чате есть с октября, мы её не трогаем, а
/// пользуемся.
class OknoPodelitsya extends StatefulWidget {
  const OknoPodelitsya({
    super.key,
    required this.tekst,
    required this.tekstVnutr,
    required this.ssylka,
    required this.vidKartochki,
    required this.kartochkaId,
    this.prokrutka,
  });

  /// Управление прокруткой шторки. Нужно, чтобы содержимое и сама шторка
  /// тянулись пальцем как одно целое.
  final ScrollController? prokrutka;

  /// Полный текст для внешних приложений: название, цена, ссылка.
  ///
  /// НАРУЖУ ССЫЛКА НУЖНА: человек по ту сторону Телеграма приложения не
  /// имеет, и кроме ссылки у него ничего нет.
  final String tekst;

  /*
   * Короткий текст для отправки ВНУТРЬ Лидле.
   *
   * ВНУТРИ ССЫЛКА ЛИШНЯЯ. Собеседник уже в приложении, и карточка придёт
   * ему карточкой: с фотографией, названием, ценой и кнопкой «Перейти».
   * Повторять под ней то же самое, да ещё с приглашением присоединиться к
   * Лидле, значит показывать человеку приглашение туда, где он уже
   * находится (правка заказчика 29.12.2026).
   *
   * Совсем пустым текст быть не может: сервер его требует. Поэтому здесь
   * название карточки, одной строкой.
   */
  final String tekstVnutr;

  /// Только ссылка: её копируют кнопкой и показывают в окне.
  final String ssylka;

  /// advert или product: с чем именно делятся.
  final String vidKartochki;

  final int kartochkaId;

  /// Открыть окно. Возвращает true, если человек куда-то отправил.
  static Future<bool> pokazat(
    BuildContext context, {
    required String tekst,
    required String tekstVnutr,
    required String ssylka,
    required String vidKartochki,
    required int kartochkaId,
  }) async {

    final itog = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      /*
       * ШТОРКУ МОЖНО ПОТЯНУТЬ ВВЕРХ (правка заказчика 29.12.2026).
       *
       * Снизу она открывается компактной: люди сеткой, приложения лентой
       * вбок. Если потянуть её вверх, приложения перестают быть лентой и
       * раскладываются сеткой по четыре в ряд, с обычной прокруткой вниз.
       *
       * ЗАЧЕМ. Приложений на телефоне десятки, и перебирать их лентой
       * вбок утомительно: видно четыре, а сколько там дальше, непонятно.
       */
      builder: (_) => DraggableScrollableSheet(
        initialChildSize: 0.52,
        minChildSize: 0.35,
        maxChildSize: 0.92,
        expand: false,
        builder: (_, prokrutka) => OknoPodelitsya(
          tekst: tekst,
          tekstVnutr: tekstVnutr,
          ssylka: ssylka,
          vidKartochki: vidKartochki,
          kartochkaId: kartochkaId,
          prokrutka: prokrutka,
        ),
      ),
    );

    return itog ?? false;
  }

  @override
  State<OknoPodelitsya> createState() => _OknoPodelitsyaState();
}

class _OknoPodelitsyaState extends State<OknoPodelitsya> {
  List<_Adresat> _lyudi = [];
  List<VneshneePrilozhenie> _prilozheniya = [];

  bool _gruzim = true;

  /*
   * КОГО ВЫБРАЛИ (правка заказчика 29.12.2026).
   *
   * Сначала нажатие отправляло сразу, а галочка значила «уже отправлено».
   * Выглядело это как «выбрано», и человек ждал кнопку отправки, не
   * понимая, что сообщения уже ушли.
   *
   * Теперь нажатие только выбирает, а отправляет кнопка внизу. Выбрать
   * можно сразу нескольких, обычным нажатием: долгое нажатие для этого
   * никто искать не станет.
   */
  final Set<int> _vybrano = {};

  /// Идёт отправка: кнопка заменяется кружком, повторно не нажать.
  bool _shlyom = false;

  /*
   * СВОИ СЛОВА К КАРТОЧКЕ (правка заказчика 29.12.2026).
   *
   * Обычно пишут что-то вроде «смотри, как раз то, что ты искала». Без
   * этого карточка падает в чат молча, и собеседник не понимает, зачем
   * ему её прислали.
   *
   * КОНТРОЛЛЕР ЖИВЁТ В STATE И УНИЧТОЖАЕТСЯ В dispose. Уничтоженный сразу
   * после закрытия окна, он роняет приложение: окно доигрывает анимацию и
   * обращается к уже убитому полю. Обжигались на этом дважды, 23 и 25
   * декабря.
   */
  final TextEditingController _soobshchenie = TextEditingController();

  /*
   * ПОИСК ПО ЛЮДЯМ (правка заказчика 29.12.2026).
   *
   * Переписок и знакомых из книги со временем становятся десятки, и
   * прокручивать ряд пальцем, разыскивая нужного, неудобно. Проще
   * набрать первые буквы имени.
   */
  final TextEditingController _poisk = TextEditingController();

  String _chtoIshchem = '';

  @override
  void dispose() {
    widget.prokrutka?.removeListener(_vysotaIzmenilas);
    _soobshchenie.dispose();
    _poisk.dispose();
    super.dispose();
  }

  /// Люди, подходящие под строку поиска.
  ///
  /// ВЫБРАННЫЕ ОСТАЮТСЯ ВИДНЫ ВСЕГДА, даже если не подходят под поиск:
  /// иначе человек выберет одного, начнёт искать второго, и первый
  /// исчезнет с глаз. Выбор при этом сохранится, но выглядеть будет так,
  /// будто он пропал.
  List<_Adresat> get _vidimye {
    final iskomoe = _chtoIshchem.trim().toLowerCase();

    if (iskomoe.isEmpty) return _lyudi;

    return _lyudi
        .where((l) =>
            _vybrano.contains(l.userId) ||
            l.podpis.toLowerCase().contains(iskomoe))
        .toList();
  }

  @override
  void initState() {
    super.initState();
    _sobrat();

    /*
     * СЛЕДИМ ЗА ВЫСОТОЙ ШТОРКИ. Пока она внизу, приложения идут лентой,
     * наверху раскладываются сеткой. Без этого слушателя перерисовки не
     * случится, и лента останется лентой до первого другого нажатия.
     */
    widget.prokrutka?.addListener(_vysotaIzmenilas);
  }

  /// Высота шторки, при которой уже переключились на сетку. Нужна, чтобы
  /// не перерисовывать окно на каждую точку движения пальца.
  bool _byloRazvernuto = false;

  void _vysotaIzmenilas() {
    final seychas = _razvernuta;

    if (seychas == _byloRazvernuto) return;

    _byloRazvernuto = seychas;

    if (mounted) setState(() {});
  }

  Future<void> _sobrat() async {
    /*
     * ПРИЛОЖЕНИЯ И ЛЮДИ СОБИРАЮТСЯ ПАРАЛЛЕЛЬНО: чтение телефонной книги
     * занимает секунды, и ждать его, чтобы показать иконку Telegram,
     * незачем.
     */
    final prilozheniya = VneshniePrilozheniya.ustanovlennye();
    final lyudi = _sobratLyudey();

    final itog = await Future.wait([prilozheniya, lyudi]);

    if (!mounted) return;

    setState(() {
      _prilozheniya = itog[0] as List<VneshneePrilozhenie>;
      _lyudi = itog[1] as List<_Adresat>;
      _gruzim = false;
    });
  }

  Future<List<_Adresat>> _sobratLyudey() async {
    final itog = <_Adresat>[];
    final uzheEst = <int>{};

    try {
      // Сначала переписки: с этими людьми человек уже разговаривает, они
      // и есть самые вероятные адресаты.
      final chaty = await ChatApi.getChats();

      for (final c in chaty) {
        // Сервер отдаёт собеседника полем `user`, а аватарку уже полным
        // адресом: собирать его самим не нужно.
        final sobesednik = c['user'];

        if (sobesednik is! Map) continue;

        final id = (sobesednik['id'] as num?)?.toInt();

        if (id == null || id <= 0 || !uzheEst.add(id)) continue;

        final imya = (sobesednik['name'] ?? '').toString().trim();

        itog.add(
          _Adresat(
            userId: id,
            podpis: imya.isEmpty ? 'Без имени' : imya,
            avatar: sobesednik['avatar']?.toString(),
            chatId: (c['id'] as num?)?.toInt(),
          ),
        );
      }
    } catch (e) {
      log.e('Поделиться: не достали переписки, $e');
    }

    /*
     * ЗНАКОМЫЕ ИЗ КНИГИ ДОБИРАЮТСЯ ПОСЛЕ ПЕРЕПИСОК и только если есть
     * разрешение. Спрашивать разрешение прямо здесь нельзя: человек нажал
     * «Поделиться», а не «дай доступ к контактам», и такой вопрос посреди
     * отправки выглядит как подвох.
     */
    if (await ZnakomyeApi.razresheno()) {
      for (final z in await ZnakomyeApi.najti()) {
        if (!uzheEst.add(z.id)) continue;

        itog.add(_Adresat(userId: z.id, podpis: z.podpis, avatar: z.avatar));
      }
    }

    return itog;
  }

  /// Отправить выбранным и закрыть окно.
  Future<void> _otpravitVybrannym() async {
    if (_shlyom || _vybrano.isEmpty) return;

    setState(() => _shlyom = true);

    var ushlo = 0;

    for (final komu in _lyudi.where((l) => _vybrano.contains(l.userId))) {
      try {
        /*
         * НОМЕР ЧАТА НУЖЕН И ПОСЛЕ ОТПРАВКИ: в него уйдёт приписка. При
         * первом сообщении человеку чата ещё нет, и его номер возвращает
         * сам сервер, когда заводит переписку.
         */
        /*
         * СВОИ СЛОВА СТАНОВЯТСЯ ТЕКСТОМ САМОГО СООБЩЕНИЯ, а не отдельной
         * репликой следом. Так выходит одно сообщение: сверху карточка,
         * под ней то, что человек написал. Два сообщения подряд от одного
         * отправителя читаются хуже и занимают пол-экрана.
         *
         * Нет слов, значит название карточки: пустой текст сервер не
         * примет.
         */
        final pripiska = _soobshchenie.text.trim();

        final tekstSoobshcheniya = pripiska.isEmpty ? widget.tekstVnutr : pripiska;

        if (komu.chatId != null) {
          await ChatApi.sendMessage(
            komu.chatId!,
            tekstSoobshcheniya,
            sourceType: widget.vidKartochki,
            sourceId: widget.kartochkaId,
          );
        } else {
          await ChatApi.startChat(
            komu.userId,
            tekstSoobshcheniya,
            sourceType: widget.vidKartochki,
            sourceId: widget.kartochkaId,
          );
        }

        ushlo++;
      } catch (e) {
        /*
         * ОДИН НЕ УШЁЛ, ОСТАЛЬНЫЕ ИДУТ. Человек выбрал пятерых, и
         * бросать всю отправку из-за одного неотвеченного запроса
         * неправильно: он не поймёт, кому дошло, а кому нет.
         */
        log.e('Поделиться: не отправили человеку ${komu.userId}, $e');
      }
    }

    if (!mounted) return;

    Navigator.of(context).pop(ushlo > 0);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ushlo == 0
              ? 'Не удалось отправить, попробуйте ещё раз'
              : (ushlo == 1 ? 'Отправлено' : 'Отправлено, получателей: $ushlo'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      // Высоту задаёт шторка: человек тянет её сам, от половины экрана
      // до почти полного.
      decoration: const BoxDecoration(
        color: formBackground,
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      /*
       * СНИЗУ ПОДЖАТО (правка заказчика 29.12.2026). Было шестнадцать
       * точек плюс безопасная зона, и под кнопками зиял пустой край.
       */
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SafeArea(
        top: false,
        /*
         * СОДЕРЖИМОЕ ПРОКРУЧИВАЕТСЯ ТЕМ ЖЕ УПРАВЛЕНИЕМ, ЧТО И ШТОРКА.
         *
         * Без этого шторку нельзя потянуть пальцем за середину: она
         * тянулась бы только за полоску сверху. С общим управлением
         * палец сначала поднимает шторку, а когда она уже наверху,
         * начинает листать содержимое.
         */
        child: SingleChildScrollView(
          controller: widget.prokrutka,
          child: Column(
            mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Полоска сверху: по ней видно, что окно можно смахнуть вниз.
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(top: 10, bottom: 12),
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),

            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                'Поделиться ссылкой',
                style: TextStyle(
                  color: textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),

            const SizedBox(height: 12),

            _ssylkaSKnopkoy(),

            if (_gruzim)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              )
            else ...[
              if (_lyudi.isNotEmpty) ...[
                // Поиск нужен, когда людей много. При трёх собеседниках
                // поле только отнимает место.
                if (_lyudi.length > 6) _polePoiska(),
                _setkaLyudey(),
              ],

              /*
               * НИЗ ОКНА МЕНЯЕТСЯ ПО ВЫБОРУ (правка заказчика 29.12.2026).
               *
               * Никто не выбран, значит человек собрался отправить наружу:
               * внизу ряд приложений. Выбрал кого-то в Лидле, значит
               * приложения сейчас не нужны, и на их место поднимается поле
               * сообщения с кнопкой. Так сделано у них, и это правильно:
               * два разных способа отправки не должны стоять рядом и
               * спорить друг с другом.
               */
              if (_vybrano.isEmpty) ...[
                _cherta(),
                _strokaPrilozheniy(),
              ] else ...[
                _poleSoobshcheniya(),
                _knopkaOtpravki(),
              ],
            ],

              // Низ поджат до минимума (правка заказчика 29.12.2026): под
              // кнопками оставалась широкая пустая полоса.
              const SizedBox(height: 4),
            ],
          ),
        ),
      ),
    );
  }

  Widget _ssylkaSKnopkoy() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white10,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                widget.ssylka,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: textSecondary, fontSize: 12),
              ),
            ),
            const SizedBox(width: 8),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () async {
                await Clipboard.setData(ClipboardData(text: widget.ssylka));

                if (!mounted) return;

                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Ссылка скопирована')),
                );
              },
              child: const Icon(Icons.copy, size: 18, color: textSecondary),
            ),
          ],
        ),
      ),
    );
  }

  /*
   * ЛЮДИ СЕТКОЙ ПО ТРОЕ В РЯД (правка заказчика 29.12.2026).
   *
   * Сначала был ряд с прокруткой вбок. Вбок прокручивают неохотно: видно
   * троих, а что дальше, непонятно. Сеткой сразу видно шестерых, а
   * остальные достаются обычной прокруткой вниз, к которой руки привычны.
   */
  Widget _setkaLyudey() {
    final spisok = _vidimye;

    if (spisok.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(
          child: Text(
            'Никого не нашли',
            style: TextStyle(color: textMuted, fontSize: 13),
          ),
        ),
      );
    }

    /*
     * СЕТКА ЗАНИМАЕТ СТОЛЬКО, СКОЛЬКО НУЖНО, НО НЕ БОЛЬШЕ ДВУХ РЯДОВ.
     *
     * Трое, значит один ряд и ничего лишнего. Шестеро, два ряда. Больше,
     * прокрутка внутри тех же двух рядов.
     *
     * ВЫСОТА РЯДА ЗАДАНА ЧИСЛОМ, а не пропорцией к ширине: пропорция на
     * широком экране давала высокие ячейки, и под тремя людьми зияла
     * пустота в треть окна (правка заказчика 29.12.2026).
     */
    const vysotaRyada = 96.0;
    const mezhduRyadami = 12.0;

    final ryadov = (spisok.length / 3).ceil().clamp(1, 2);

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: ryadov * vysotaRyada + (ryadov - 1) * mezhduRyadami + 18,
      ),
      child: GridView.builder(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
        shrinkWrap: true,
        // Прокрутку ведёт шторка: два механизма сразу спорят, и палец то
        // тянет окно, то листает список.
        physics: const ClampingScrollPhysics(),
        itemCount: spisok.length,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          mainAxisSpacing: mezhduRyadami,
          crossAxisSpacing: 8,
          mainAxisExtent: vysotaRyada,
        ),
        itemBuilder: (_, i) => _chelovek(spisok[i]),
      ),
    );
  }

  Widget _chelovek(_Adresat komu) {
    final vybran = _vybrano.contains(komu.userId);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() {
        if (!_vybrano.remove(komu.userId)) _vybrano.add(komu.userId);
      }),
      // Без заданной ширины: ячейку задаёт сетка, а внутри всё по центру.
      // С прежней шириной в 64 точки аватарки липли к левому краю ячейки.
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
            Stack(
              alignment: Alignment.center,
              children: [
                CircleAvatar(
                  radius: 26,
                  backgroundColor: Colors.white12,
                  backgroundImage:
                      (komu.avatar ?? '').isEmpty ? null : NetworkImage(komu.avatar!),
                  child: (komu.avatar ?? '').isEmpty
                      ? const Icon(Icons.person, color: textSecondary)
                      : null,
                ),

                /*
                 * ГАЛОЧКА В УГЛУ, А НЕ ПОВЕРХ ВСЕЙ АВАТАРКИ: лицо должно
                 * остаться видно. Иначе в ряду выбранных людей не
                 * различить, кого именно выбрал.
                 */
                if (vybran)
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        color: activeIconColor,
                        shape: BoxShape.circle,
                        // Обводка цветом окна: без неё галочка сливается с
                        // тёмной аватаркой.
                        border: Border.all(color: formBackground, width: 2),
                      ),
                      child: const Icon(
                        Icons.check,
                        size: 12,
                        color: Colors.white,
                      ),
                    ),
                  ),
              ],
            ),

            const SizedBox(height: 6),

            Text(
              komu.podpis,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(color: textSecondary, fontSize: 11),
            ),
        ],
      ),
    );
  }

  Widget _polePoiska() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      child: TextField(
        controller: _poisk,
        onChanged: (v) => setState(() => _chtoIshchem = v),
        style: const TextStyle(color: textPrimary, fontSize: 14),
        decoration: InputDecoration(
          hintText: 'Поиск',
          hintStyle: const TextStyle(color: textMuted, fontSize: 14),
          prefixIcon: const Icon(Icons.search, size: 18, color: textMuted),
          prefixIconConstraints: const BoxConstraints(minWidth: 36),
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(vertical: 10),
          filled: true,
          fillColor: Colors.white10,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide.none,
          ),
        ),
      ),
    );
  }

  Widget _poleSoobshcheniya() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: TextField(
        controller: _soobshchenie,
        style: const TextStyle(color: textPrimary, fontSize: 14),
        maxLength: 300,
        maxLines: 2,
        minLines: 1,
        decoration: InputDecoration(
          hintText: 'Напишите сообщение',
          hintStyle: const TextStyle(color: textMuted, fontSize: 14),
          // Счётчик символов прячем: он тут только мешает, а предел
          // всё равно не достигается в обычной приписке.
          counterText: '',
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 10,
          ),
          filled: true,
          fillColor: Colors.white10,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide.none,
          ),
        ),
      ),
    );
  }

  Widget _knopkaOtpravki() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: SizedBox(
        width: double.infinity,
        height: 44,
        child: ElevatedButton(
          onPressed: _shlyom ? null : _otpravitVybrannym,
          style: ElevatedButton.styleFrom(
            backgroundColor: activeIconColor,
            disabledBackgroundColor: activeIconColor.withValues(alpha: 0.5),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          child: _shlyom
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Text(
                  _vybrano.length == 1
                      ? 'Отправить'
                      : 'Отправить, выбрано ${_vybrano.length}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
        ),
      ),
    );
  }

  Widget _cherta() {
    return Container(
      height: 1,
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      color: Colors.white12,
    );
  }

  /*
   * РАЗВЁРНУТА ЛИ ШТОРКА.
   *
   * Пока она внизу, приложения идут лентой вбок: места мало, и список
   * должен быть одной строкой. Потянули вверх, места стало много, и
   * лента разворачивается сеткой по четыре в ряд.
   *
   * Порог взят чуть выше начальной высоты: шторка слегка пружинит при
   * открытии, и на точном совпадении картинка дёргалась бы.
   */
  bool get _razvernuta {
    final c = widget.prokrutka;

    if (c == null || !c.hasClients) return false;

    final vysota = MediaQuery.of(context).size.height;

    return c.position.viewportDimension > vysota * 0.6;
  }

  Widget _strokaPrilozheniy() {
    if (_razvernuta) return _setkaPrilozheniy();

    return SizedBox(
      /*
       * ВЫСОТА РЯДА: кружок 52, отступ 6, подпись 15, сверху 10. Меньше
       * ставить нельзя: на 82 точках подпись не влезала, и Flutter
       * ругался переполнением на шесть точек (29.12.2026).
       */
      height: 90,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
        // Плюс один: последней всегда идёт кнопка «Ещё».
        itemCount: _prilozheniya.length + 1,
        separatorBuilder: (_, __) => const SizedBox(width: 16),
        itemBuilder: (_, i) => _prilozhenie(i),
      ),
    );
  }

  /// Одна кнопка внешнего приложения. Общая для ленты и для сетки: вид
  /// у них одинаковый, разная только раскладка.
  Widget _prilozhenie(int i) {
    if (i == _prilozheniya.length) {
        return _knopka(
          znachok: Icons.more_horiz,
          cvet: Colors.white24,
          podpis: 'Ещё',
          nazhatie: () async {
            await VneshniePrilozheniya.vseOstalnye(widget.tekst);

            if (mounted) Navigator.of(context).pop(true);
          },
        );
      }

      final p = _prilozheniya[i];

      return _knopka(
        kartinka: p.znachok,
        // Запасной значок, если иконку нарисовать не вышло.
        znachok: Icons.apps,
        cvet: Colors.white12,
        podpis: p.podpis,
        nazhatie: () async {
          final poluchilos = await VneshniePrilozheniya.otpravit(p, widget.tekst);

          if (!mounted) return;

          if (poluchilos) {
            Navigator.of(context).pop(true);

            return;
          }

          // Не открылось: отдаём человека системному окну, чтобы он не
          // остался ни с чем.
          await VneshniePrilozheniya.vseOstalnye(widget.tekst);

          if (mounted) Navigator.of(context).pop(true);
        },
      );
  }

  /// Приложения сеткой: шторка поднята, места много.
  Widget _setkaPrilozheniy() {
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      shrinkWrap: true,
      // Прокручивать будет сама шторка, а не сетка: иначе два механизма
      // прокрутки спорят, и палец то тянет окно, то листает список.
      physics: const NeverScrollableScrollPhysics(),
      itemCount: _prilozheniya.length + 1,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 4,
        mainAxisSpacing: 12,
        crossAxisSpacing: 8,
        mainAxisExtent: 92,
      ),
      itemBuilder: (_, i) => _prilozhenie(i),
    );
  }

  Widget _knopka({
    required IconData znachok,
    required Color cvet,
    required String podpis,
    required VoidCallback nazhatie,
    Uint8List? kartinka,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: nazhatie,
      child: SizedBox(
        width: 64,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            /*
             * НАСТОЯЩАЯ ИКОНКА ПРИЛОЖЕНИЯ, если система её отдала. Свои
             * значки оставлены запасным вариантом: у кнопки «Ещё» иконки
             * нет и быть не может, она наша.
             */
            kartinka != null
                ? ClipRRect(
                    borderRadius: BorderRadius.circular(26),
                    child: Image.memory(
                      kartinka,
                      width: 52,
                      height: 52,
                      fit: BoxFit.cover,
                      // Иконки чужие, и среди них попадаются битые.
                      errorBuilder: (_, __, ___) => Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          color: cvet,
                          borderRadius: BorderRadius.circular(26),
                        ),
                        child: Icon(znachok, color: Colors.white, size: 24),
                      ),
                    ),
                  )
                : Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: cvet,
                      borderRadius: BorderRadius.circular(26),
                    ),
                    child: Icon(znachok, color: Colors.white, size: 24),
                  ),
            const SizedBox(height: 6),
            Text(
              podpis,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(color: textSecondary, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }
}
