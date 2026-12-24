// ============================================================
// "Виджет: Экран автовыгрузки через CRM систему"
// ============================================================
//
// Позволяет пользователю подключить фид внешней CRM (Topnlab):
// вставить ссылку на фид и запустить автозагрузку объявлений.
// Импортированные объявления привязываются к текущему пользователю.
//
// API:
// - GET    /me/crm-feeds        — список подключённых фидов
// - POST   /me/crm-feeds        — подключить фид (feed_url или file)
// - DELETE /me/crm-feeds/{id}   — удалить фид
//
// Файлом принимается и XML, и таблица Excel (02.11.2026, задача 90): для
// сервера это один и тот же фид, вид источника он определяет по расширению.

import 'package:lidle/services/my_adverts_service.dart';
import 'package:lidle/pages/profile_menu/crm_feed/crm_feed_preview_screen.dart';
import 'package:lidle/pages/profile_menu/crm_feed/crm_feed_products_screen.dart';
import 'package:lidle/pages/profile_menu/crm_feed/crm_feed_catalog_dialog.dart';

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:lidle/pages/profile_menu/crm_feed/crm_feed_preview_screen.dart';
import 'package:lidle/pages/profile_menu/crm_feed/crm_feed_mapping_screen.dart';
import 'package:lidle/widgets/components/header.dart';
import 'package:lidle/services/api_service.dart';
import 'package:lidle/services/token_service.dart';
import 'package:lidle/constants.dart';
import 'package:lidle/core/logger.dart';
import 'package:lidle/widgets/components/help_tile.dart';
import 'package:lidle/services/help_service.dart';

class CrmFeedScreen extends StatefulWidget {
  static const routeName = '/crm_feed';

  /// Раздел сайта, выбранный ПЕРЕД входом сюда (07.10.2026).
  ///
  /// Экран говорит только про него: и проверка незавершённых объявлений, и
  /// предпросмотр считают по этому разделу. Без него (переход по старому
  /// маршруту) всё работает как раньше, по всем разделам сразу.
  final int? catalogId;
  final String? catalogName;

  const CrmFeedScreen({super.key, this.catalogId, this.catalogName});

  @override
  State<CrmFeedScreen> createState() => _CrmFeedScreenState();
}

class _CrmFeedScreenState extends State<CrmFeedScreen> {
  static const bgColor = Color(0xFF243241);
  static const cardColor = Color(0xFF1F2C3A);

  final TextEditingController _urlController = TextEditingController();

  List<dynamic> _feeds = [];
  bool _isLoading = true;
  bool _isSubmitting = false;

  /*
   * РАЗДЕЛ, ВЫБРАННЫЙ ПРЯМО ЗДЕСЬ (24.12.2026).
   *
   * На этот экран приходят двумя путями. Через плюсик в нижнем меню раздел
   * выбирают заранее, и он приезжает в `widget.catalogId`. А через
   * настройки экран открывается без раздела вовсе, и файл уходил на сервер
   * ни к чему не привязанным.
   *
   * Чем это плохо: вид загрузки сервер определяет по разделу. Нет раздела,
   * значит загрузка считается объявлениями, даже если в файле товары. Так у
   * нас две загрузки и ушли в объявления, а человек не понял, куда делись
   * его товары.
   *
   * Теперь, если раздела нет, спрашиваем его перед отправкой, тем же
   * экраном выбора, что и при заходе через плюсик. Выбранное запоминаем на
   * время работы с экраном: подряд грузят обычно в один раздел.
   */
  int? _vybrannyyRazdel;
  String? _imyaVybrannogo;

  /// Раздел, с которым работаем: пришедший снаружи или выбранный здесь.
  int? get _razdel => widget.catalogId ?? _vybrannyyRazdel;

  String? get _imyaRazdela => widget.catalogName ?? _imyaVybrannogo;

  /// Спросить раздел, если его ещё нет.
  ///
  /// Возвращает false, если человек ушёл назад, ничего не выбрав. Это
  /// осознанный отказ, а не ошибка: просто не грузим.
  Future<bool> _ubeditsyaVRazdele() async {
    if (_razdel != null) return true;

    final vybor = await CrmFeedCatalogDialog.show(context);

    if (vybor == null || !mounted) return false;

    setState(() {
      _vybrannyyRazdel = vybor.id;
      _imyaVybrannogo = vybor.name;
    });

    return true;
  }
  String? _error;

  /// Если включено — ИИ изменит заголовок и описание импортируемых объявлений.
  /// По умолчанию включено.
  bool _aiRewrite = true;

  @override
  void initState() {
    super.initState();
    _loadFeeds();

    // Проверку незавершённых объявлений спрашиваем ПОСЛЕ первого кадра
    // (20.10.2026). Из `initState` окно показывается в ещё не отрисованном
    // экране, и на части устройств оно не появляется вовсе: ошибка при этом
    // уходит в пустоту, потому что проверка обёрнута в тихий обработчик.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _checkPendingModeration();
    });
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  /// Проверка: если у пользователя есть неопубликованные объявления из фида
  /// (на модерации), не даём подключать новый фид — сначала нужно разобрать
  /// текущие. Показываем сообщение и уводим на экран предпросмотра.
  Future<void> _checkPendingModeration() async {
    try {
      // Токен не достаём руками: его подставит `ApiService`, как и во всех
      // остальных запросах этого экрана. Раньше здесь стоял выход «токена
      // нет», и в этом случае экран молчал вовсе.
      //
      // Считаем ТОЛЬКО по разделу, в который человек зашёл (20.10.2026):
      // зайдя в транспорт, он не должен получать окно про недвижимость.
      // Сервер при этом смотрит и на раздел объявления, и на раздел фида,
      // который его привёз, иначе счёт давал ноль там, где объявления есть.
      final count = await MyAdvertsService.getModerationCount(
        catalogId: widget.catalogId,
      );

      log.d('🔎 Незавершённых объявлений в разделе ${widget.catalogId}: $count');

      if (count > 0 && mounted) {
        // Выбор человека: уйти к объявлениям или остаться здесь
        // (07.10.2026). Так было: диалог уводил в предпросмотр при любом
        // ответе, и посмотреть список подключённых фидов или удалить
        // лишний было нельзя, экран просто не успевал открыться.
        final goToList = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
            backgroundColor: cardColor,
            title: const Text(
              'Есть незавершённые объявления',
              style: TextStyle(color: Colors.white),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'У вас есть объявления из фида на модерации ($count). '
                  'Сначала опубликуйте или разберите их, прежде чем '
                  'подключать новый фид.',
                  style: const TextStyle(color: Colors.white70),
                ),
                const SizedBox(height: 20),
                const Text(
                  'Видеообзор: работы, подключение фидов.\n'
                  'Логика обработки информации.\n'
                  'Публикация в открытый доступе объявления.\n'
                  'Автоподгрузка новых объявлений.',
                  style: TextStyle(
                    color: Colors.white70,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 6),
                GestureDetector(
                  onTap: _openVideoReview,
                  child: Text(
                    '[Смотреть видеообзор]',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: activeIconColor,
                    ),
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text(
                  'Отмена',
                  style: TextStyle(color: Colors.white70),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text(
                  'Перейти к объявлениям',
                  style: TextStyle(color: Color(0xFF00B7FF)),
                ),
              ),
            ],
          ),
        );

        // Отмена оставляет на этом экране: отсюда видно подключённые фиды,
        // их можно удалить и подключить новый.
        if (goToList == true && mounted) {
          // Открываем ПОСЛЕДНИЙ подключённый фид (20.10.2026).
          //
          // Раньше уходили на раздел целиком, и человек попадал на экран, где
          // всё по нулям: объявления там отбираются по фиду, а фид не задан.
          // Нужен тот, который он только что загрузил, то есть самый свежий,
          // сервер отдаёт список от новых к старым.
          final lastFeedId = _lastFeedId();

          await _otkrytZagruzku(
            lastFeedId,
            catalogName: _imyaRazdela,
            zamenit: true,
          );
        }
      }
    } catch (e) {
      // Не молчим (20.10.2026). Раньше любая ошибка проверки проглатывалась
      // без следа, и человек видел экран без плашки, не понимая, почему её
      // нет. Работу не блокируем, но говорим, что проверка не прошла.
      log.d('⚠️ Проверка незавершённых объявлений не прошла: $e');

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Не удалось проверить незавершённые объявления: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  /// Номер последнего подключённого фида из списка на экране.
  ///
  /// Список приходит от новых к старым, поэтому берём первый. Пусто, если
  /// фидов нет вовсе: тогда открываем раздел, как раньше.
  int? _lastFeedId() {
    for (final feed in _feeds) {
      if (feed is! Map) continue;

      final id = feed['id'];

      if (id is int) return id;

      final parsed = int.tryParse('$id');

      if (parsed != null) return parsed;
    }

    return null;
  }

  /// Товарная ли это загрузка.
  ///
  /// Сервер хранит вид у самой загрузки: `products` или `adverts`. Решает
  /// он его по каталогу, выбранному человеком перед загрузкой файла:
  /// товарный каталог означает товары. Поэтому гадать на стороне
  /// приложения не нужно, достаточно прочитать то, что он прислал.
  bool _tovarnaya(int feedId) {
    for (final feed in _feeds) {
      if (feed is! Map) continue;

      if ('${feed['id']}' != '$feedId') continue;

      return '${feed['kind'] ?? ''}' == 'products';
    }

    return false;
  }

  /// Знает ли экран вид этой загрузки.
  ///
  /// Список на экране мог устареть: человек только что загрузил файл, а
  /// список ещё не перечитан. Тогда спрашиваем сервер, см. ниже.
  bool _vidIzvesten(int feedId) {
    for (final feed in _feeds) {
      if (feed is! Map) continue;

      if ('${feed['id']}' == '$feedId') return true;
    }

    return false;
  }

  /// Спросить вид загрузки у сервера.
  ///
  /// Так было: вид брали только из списка на экране, и сразу после загрузки
  /// файла список ещё не содержал новую запись. Приложение не знало вид и
  /// по умолчанию открывало экран объявлений, где товарная загрузка
  /// показывала ноль. Поймали 23.12.2026.
  Future<bool> _sprositVid(int feedId) async {
    try {
      final otvet = await ApiService.get('/me/crm-feeds');
      final data = otvet['data'];

      if (data is! List) return false;

      for (final zapis in data) {
        if (zapis is! Map) continue;

        if ('${zapis['id']}' != '$feedId') continue;

        return '${zapis['kind'] ?? ''}' == 'products';
      }
    } catch (e) {
      log.d('Не удалось узнать вид загрузки $feedId: $e');
    }

    return false;
  }

  /// Открыть загрузку: товары или объявления, смотря что она везёт.
  ///
  /// Экран для человека один и тот же, открывается он отсюда же. Разное
  /// только содержимое: у объявлений своя модерация и обработка ИИ, у
  /// товаров ни того, ни другого не бывает.
  Future<void> _otkrytZagruzku(
    int? feedId, {
    String? catalogName,
    bool zamenit = false,
  }) async {
    final tovarnaya = feedId == null
        ? false
        : (_vidIzvesten(feedId) ? _tovarnaya(feedId) : await _sprositVid(feedId));

    if (!mounted) return;

    final marshrut = MaterialPageRoute(
      builder: (_) => tovarnaya && feedId != null
          ? CrmFeedProductsScreen(feedId: feedId, catalogName: catalogName)
          : CrmFeedPreviewScreen(
              feedId: feedId,
              catalogId: feedId == null ? widget.catalogId : null,
              catalogName: catalogName,
            ),
    );

    if (zamenit) {
      Navigator.pushReplacement(context, marshrut);

      return;
    }

    await Navigator.push(context, marshrut);

    if (!mounted) return;

    // Вернулись: состав мог измениться, спрашиваем заново.
    _loadFeeds();
    _checkPendingModeration();
  }

  /// Загрузить список подключённых фидов.
  Future<void> _loadFeeds() async {
    try {
      setState(() {
        _isLoading = true;
        _error = null;
      });

      // Токен не передаём — ApiService сам возьмёт актуальный из хранилища
      // и при 401 обновит его и повторит запрос.
      //
      // Раздел передаём, если он выбран (08.10.2026). Человек выбирает его
      // перед входом сюда, и дальше экран говорит только про него. Раньше
      // список показывал все фиды подряд: выбрал недвижимость, а в списке
      // ещё работа, подработка и услуги.
      final path = widget.catalogId != null
          ? '/me/crm-feeds?catalog_id=${widget.catalogId}'
          : '/me/crm-feeds';

      final response = await ApiService.get(path);

      // Экран мог закрыться, пока шёл запрос: сразу после загрузки файла мы
      // уходим на экран загруженного, и этот список уже некому показывать.
      // Без проверки Flutter ругается, что состояние меняют у мёртвого
      // экрана. Поймали 24.12.2026.
      if (!mounted) return;

      setState(() {
        _feeds = (response['data'] as List?) ?? [];
        _isLoading = false;
      });
    } catch (e) {
      log.d('Ошибка загрузки фидов CRM: $e');

      if (!mounted) return;

      setState(() {
        _error = 'Не удалось загрузить список фидов';
        _isLoading = false;
      });
    }
  }

  /// Показать сообщение о загрузке и перейти на экран предпросмотра
  /// объявлений из фида.
  Future<void> _showLoadingDialogAndGoToPreview() async {
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1A1A1A),
        title: const Text(
          'Фид подключён',
          style: TextStyle(color: Colors.white),
        ),
        content: const Text(
          'Загрузка и обработка объявлений из фида займёт '
          'некоторое время. Объявления будут появляться '
          'на экране по мере готовности.',
          style: TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text(
              'Перейти к объявлениям',
              style: TextStyle(color: Color(0xFF00B7FF)),
            ),
          ),
        ],
      ),
    );
    if (!mounted) return;

    /*
     * ОТКРЫВАЕМ ИМЕННО ТУ ЗАГРУЗКУ, КОТОРУЮ ТОЛЬКО ЧТО СДЕЛАЛИ
     * (правка 24.12.2026).
     *
     * Так было: эта плашка открывала объявления по разделу экрана. При
     * заходе через настройки раздела нет вовсе, и человек попадал в общий
     * список всего, что у него висит на модерации. Загрузил одежду, а
     * увидел стеллажи, подключённые неделю назад.
     *
     * Теперь открываем свою загрузку по её номеру, и экран выбирается по
     * её виду: товары или объявления. Список загрузок перед этим уже
     * перечитан, так что номер свежий.
     */
    await _otkrytZagruzku(_lastFeedId(), catalogName: _imyaRazdela);
  }

  /// Подключить фид по ссылке.
  Future<void> _connectFeed() async {
    final url = _urlController.text.trim();
    if (url.isEmpty) {
      _showSnack('Вставьте ссылку на фид');
      return;
    }
    if (!url.startsWith('http')) {
      _showSnack('Ссылка должна начинаться с http');
      return;
    }

    try {
      // Раздел спрашиваем ДО отправки, см. пояснение у `_ubeditsyaVRazdele`.
      if (!await _ubeditsyaVRazdele()) return;

      if (!mounted) return;

      setState(() => _isSubmitting = true);

      // Токен не передаём — ApiService сам возьмёт актуальный и обновит при 401.
      await ApiService.post(
        '/me/crm-feeds',
        {
          'feed_url': url,
          'is_active': true,
          'archive_missing': true,
          'ai_rewrite': _aiRewrite,
          // Раздел: выбранный до входа сюда или спрошенный только что.
          // Сервер сохранит его и вернёт в списке загрузок названием.
          if (_razdel != null) 'catalog_id': _razdel,
        },
      );

      _urlController.clear();
      await _loadFeeds();
      if (mounted) {
        await _showLoadingDialogAndGoToPreview();
      }
    } catch (e) {
      log.d('Ошибка подключения фида: $e');
      _showSnack('Не удалось подключить фид');
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  /// Предупреждение про фотографии перед выбором файла (03.11.2026).
  ///
  /// ЗАЧЕМ. Просьба заказчика. Продавцы несут выгрузку как есть и ждут, что
  /// фотографии появятся сами. А ссылки в ней бывают служебные, чужое
  /// хранилище их не отдаёт, и человек видит объявления без картинок и
  /// считает это поломкой. Сказать об этом надо ДО загрузки, а не после.
  ///
  /// Возвращает true, если человек готов продолжать.
  Future<bool> _warnAboutPhotos() async {
    final ready = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: cardColor,
        title: const Text(
          'Про фотографии',
          style: TextStyle(color: Colors.white),
        ),
        content: const Text(
          'Проверьте, что в файле есть ссылки на фотографии: мы скачаем их '
          'сами. Ссылки подходят любые, с вашего сайта или хранилища.\n\n'
          'Служебные ссылки площадок, например из выгрузки Авито, не '
          'подойдут: они отдают фотографии только самой площадке.\n\n'
          'Если ссылок нет, объявления загрузятся без фотографий, и вы '
          'сможете добавить их к каждому вручную.',
          style: TextStyle(color: Colors.white70, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text(
              'Отмена',
              style: TextStyle(color: Colors.white54),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              'Выбрать файл',
              style: TextStyle(
                color: activeIconColor,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );

    return ready == true;
  }

  /// Подключить фид файлом: XML или таблица Excel (задача 90, 02.11.2026).
  Future<void> _connectFeedFile() async {
    if (!await _warnAboutPhotos()) return;

    if (!mounted) return;

    try {
      // Таблица в этом же списке, а не отдельной кнопкой: для сервера это
      // такой же фид, только с другим разбором файла. Без `xlsx` в списке
      // выбранный файл просто не нажимался, и человек не понимал, почему.
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['xml', 'txt', 'xlsx', 'csv', 'ods'],
        withData: false,
      );

      if (result == null || result.files.single.path == null) {
        return; // пользователь отменил выбор
      }

      final filePath = result.files.single.path!;

      // Раздел спрашиваем ПОСЛЕ выбора файла, но ДО отправки: человек уже
      // решился грузить, и вопрос про раздел выглядит продолжением, а не
      // препятствием на входе.
      if (!await _ubeditsyaVRazdele()) return;

      if (!mounted) return;

      setState(() => _isSubmitting = true);

      final token = await TokenService.getCurrentToken();
      final response = await ApiService.uploadFile(
        '/me/crm-feeds',
        filePath: filePath,
        fieldName: 'file',
        token: token,
        fields: {
          // Раздел: выбранный до входа сюда или спрошенный только что.
          if (_razdel != null) 'catalog_id': '${_razdel}',
        },
      );

      // Отказ с объяснением показываем как есть (02.11.2026).
      //
      // Сервер отвечает понятным текстом: старый формат .xls просит
      // пересохранить, суточный предел загрузок называет числом. Раньше всё
      // это превращалось в общее «не удалось загрузить файл», и человек
      // пробовал снова тот же файл.
      // Проверка полей отвечает иначе, чем наши отказы: ключа `success` у неё
      // нет вовсе, зато есть `errors`. Смотрим на оба случая, иначе «не тот
      // тип файла» снова превратилось бы в общую ошибку.
      if (response['success'] == false || response['errors'] != null) {
        final message = response['message'];

        _showSnack(message is String && message.isNotEmpty
            ? message
            : 'Не удалось загрузить файл');

        return;
      }

      await _loadFeeds();

      // Та же плашка с переходом, что и при подключении ссылкой
      // (07.10.2026). Так было: после файла показывалась только короткая
      // подсказка внизу, экран оставался прежним, и человек не понимал, что
      // объявления уже грузятся и где их смотреть.
      if (mounted) {
        await _showLoadingDialogAndGoToPreview();
      }
    } catch (e) {
      log.d('Ошибка загрузки файла фида: $e');
      _showSnack('Не удалось загрузить файл');
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  /// Удалить фид.
  Future<void> _deleteFeed(dynamic id) async {
    try {
      await ApiService.delete('/me/crm-feeds/$id');
      _showSnack('Фид удалён');
      await _loadFeeds();
    } catch (e) {
      log.d('Ошибка удаления фида: $e');
      _showSnack('Не удалось удалить фид');
    }
  }

  void _showSnack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text)),
    );
  }

  /// Открыть видеообзор работы сервиса во внешнем приложении/браузере.
  Future<void> _openVideoReview() async {
    const url =
        'https://rutube.ru/video/private/6a98c7638b42fe9160f9fa29316957da/?p=Ajr9MeVNUKatNQ09qZjo8A&r=a';
    try {
      final uri = Uri.parse(url);
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else {
        log.w('Не удалось открыть ссылку на видеообзор: $url');
      }
    } catch (e) {
      log.e('Ошибка открытия видеообзора: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: bgColor,
      body: SafeArea(
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ───── Header ─────
              const Padding(
                padding: EdgeInsets.only(bottom: 20, right: 23),
                child: Row(children: [Header()]),
              ),

              // ───── Кнопка назад ─────
              Padding(
                padding: const EdgeInsets.only(left: 20, bottom: 10),
                child: GestureDetector(
                  onTap: () => Navigator.pop(context),
                  child: Row(
                    children: [
                      Icon(Icons.chevron_left,
                          color: activeIconColor, size: 26),
                      Text(
                        'Назад',
                        style: TextStyle(
                          color: activeIconColor,
                          fontSize: 18,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // ───── Заголовок ─────
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 25, vertical: 8),
                child: Text(
                  'Автовыгрузка через CRM систему',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
              ),

              // ───── Описание ─────
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 25, vertical: 4),
                child: Text(
                  'Вставьте ссылку на фид в формате (Яндекс) с вашей CRM системы. Ссылку запросите в поддержке вашей CRM системе. Объявления будут загружаться и обновляться автоматически на ЛИДЛЕ.',
                  style: TextStyle(
                    fontSize: 14,
                    color: Colors.white70,
                    height: 1.4,
                  ),
                ),
              ),

              // ───── Инструкция (задача 94, 13.11.2026) ─────
              //
              // Над полем ввода, а не под ним: человек приходит сюда с
              // вопросом, где брать ссылку, и ответ должен попасться
              // раньше пустого поля.
              const Padding(
                padding: EdgeInsets.only(top: 16),
                child: HelpTile(
                  slug: HelpService.feeds,
                  margin: EdgeInsets.fromLTRB(25, 0, 25, 0),
                ),
              ),

              // ───── Поле ввода ссылки ─────
              Padding(
                padding: const EdgeInsets.fromLTRB(25, 20, 25, 0),
                child: TextField(
                  controller: _urlController,
                  style: const TextStyle(color: Colors.white),
                  decoration: InputDecoration(
                    hintText: 'https://...',
                    hintStyle: const TextStyle(color: Colors.white38),
                    filled: true,
                    fillColor: cardColor,
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 14),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: activeIconColor),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide:
                          const BorderSide(color: Colors.white24),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: activeIconColor),
                    ),
                  ),
                ),
              ),

              // ───── Кнопка запуска ─────
              Padding(
                padding: const EdgeInsets.fromLTRB(25, 14, 25, 0),
                child: SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: _isSubmitting ? null : _connectFeed,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: activeIconColor,
                      padding: const EdgeInsets.symmetric(vertical: 15),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: _isSubmitting
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              color: Colors.white,
                              strokeWidth: 2,
                            ),
                          )
                        : const Text(
                            'Подключить и запустить',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                  ),
                ),
              ),

              // ───── Разделитель «или» ─────
              const Padding(
                padding: EdgeInsets.fromLTRB(25, 16, 25, 0),
                child: Row(
                  children: [
                    Expanded(child: Divider(color: Colors.white24)),
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: 12),
                      child: Text('или',
                          style: TextStyle(color: Colors.white54)),
                    ),
                    Expanded(child: Divider(color: Colors.white24)),
                  ],
                ),
              ),

              // ───── Кнопка загрузки файлом ─────
              Padding(
                padding: const EdgeInsets.fromLTRB(25, 14, 25, 0),
                child: SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _isSubmitting ? null : _connectFeedFile,
                    icon: Icon(Icons.attach_file,
                        color: activeIconColor, size: 20),
                    label: Text(
                      'Загрузить файлом (XML или Excel)',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: activeIconColor,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      side: BorderSide(color: activeIconColor),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
              ),

              // Подсказка про колонки таблицы (02.11.2026, задача 90).
              //
              // Без неё человек заполняет прайс наугад и получает отказ по
              // колонкам, которых он не знал. Названия тут те же, что ждёт
              // сервер; регистр и знаки в шапке не важны.
              const Padding(
                padding: EdgeInsets.fromLTRB(25, 8, 25, 0),
                child: Text(
                  'В таблице обязательны колонки «Название», «Цена» и '
                  '«Категория». Для квартир и домов нужна ещё «Тип сделки», '
                  'для товаров можно добавить «Остаток». Остальные колонки '
                  'необязательны.',
                  style: TextStyle(fontSize: 13, color: Colors.white54),
                ),
              ),

              // Блок про ИИ и видеообзор стоит ДО списка фидов
              // (08.10.2026). Раньше он был в самом низу, под списком, и
              // при нескольких подключённых фидах до него надо было
              // долистать. А переключатель влияет на импорт, то есть нужен
              // раньше, а не после.
              // ───── Переключатель: ИИ меняет заголовок и описание ─────
              Padding(
                padding: const EdgeInsets.fromLTRB(25, 20, 25, 0),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'ИИ изменит заголовок и описание вашего объявления',
                        style: TextStyle(
                          fontSize: 14,
                          color: Colors.white70,
                          height: 1.4,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    _AiRewriteSwitch(
                      value: _aiRewrite,
                      activeIconColor: activeIconColor,
                      onChanged: (v) => setState(() => _aiRewrite = v),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Ai',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: activeIconColor,
                      ),
                    ),
                  ],
                ),
              ),

              // ───── Описание видеообзора ─────
              const Padding(
                padding: EdgeInsets.fromLTRB(25, 24, 25, 0),
                child: Text(
                  'Видеообзор: работы, подключение фидов.\n'
                  'Логика обработки информации.\n'
                  'Публикация в открытый доступе объявления.\n'
                  'Автоподгрузка новых объявлений.',
                  style: TextStyle(
                    fontSize: 14,
                    color: Colors.white70,
                    height: 1.4,
                  ),
                ),
              ),

              // ───── Кликабельная ссылка на видеообзор ─────
              Padding(
                padding: const EdgeInsets.fromLTRB(25, 6, 25, 0),
                child: GestureDetector(
                  onTap: _openVideoReview,
                  child: Text(
                    '[Смотреть видеообзор]',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: activeIconColor,
                    ),
                  ),
                ),
              ),

              // ───── Список подключённых фидов ─────
              //
              // В заголовке называем раздел (08.10.2026). Список теперь
              // показывает только фиды выбранного раздела, и без подписи
              // короткий список выглядел бы так, будто фиды пропали.
              Padding(
                padding: const EdgeInsets.fromLTRB(25, 28, 25, 8),
                child: Text(
                  widget.catalogName != null
                      ? 'Подключённые фиды: ${widget.catalogName}'
                      : 'Подключённые фиды',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
              ),

              if (_isLoading)
                const Padding(
                  padding: EdgeInsets.all(25),
                  child: Center(
                    child: CircularProgressIndicator(color: activeIconColor),
                  ),
                )
              else if (_error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 25),
                  child: Text(
                    _error!,
                    style: const TextStyle(color: Colors.redAccent),
                  ),
                )
              else if (_feeds.isEmpty)
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 25, vertical: 10),
                  child: Text(
                    widget.catalogName != null
                        ? 'В разделе «${widget.catalogName}» пока нет '
                            'подключённых фидов'
                        : 'Пока нет подключённых фидов',
                    style: const TextStyle(color: Colors.white54),
                  ),
                )
              else
                ..._feeds.map((feed) => _feedCard(feed)).toList(),

              const SizedBox(height: 30),
            ],
          ),
        ),
      ),
    );
  }

  /// Карточка одного фида.
  Widget _feedCard(dynamic feed) {
    final id = feed['id'];
    final url = feed['feed_url'] ?? feed['feed_file'] ?? '';
    final isActive = feed['is_active'] == true;
    final lastStatus = feed['last_status'];
    final lastSynced = feed['last_synced_at'];
    final catalogName = feed['catalog_name'];
    final hasCatalog =
        catalogName != null && catalogName.toString().trim().isNotEmpty;

    // Нажатие на карточку открывает объявления ЭТОГО фида (07.10.2026).
    //
    // Так было: попав на этот экран, человек не мог посмотреть объявления
    // без возврата назад и повторного выбора раздела. Теперь фид и его
    // объявления связаны напрямую.
    return GestureDetector(
      onTap: () => _otkrytZagruzku(
        id is int ? id : int.tryParse('$id'),
        catalogName: catalogName?.toString(),
      ),
      child: Container(
      margin: const EdgeInsets.symmetric(horizontal: 25, vertical: 6),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isActive ? Icons.check_circle : Icons.pause_circle_filled,
                color: isActive ? Colors.greenAccent : Colors.orangeAccent,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  url.toString(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                ),
              ),
              GestureDetector(
                onTap: () => _confirmDelete(id),
                child: const Icon(Icons.delete_outline,
                    color: Colors.white54, size: 20),
              ),
            ],
          ),
          if (lastStatus != null) ...[
            const SizedBox(height: 8),
            Text(
              lastStatus.toString(),
              style: const TextStyle(color: Colors.white54, fontSize: 12),
            ),
          ],
          if (lastSynced != null) ...[
            const SizedBox(height: 4),
            Text(
              'Обновлено: $lastSynced',
              style: const TextStyle(color: Colors.white38, fontSize: 11),
            ),
          ],
          // Раздел сайта (07.10.2026). Без него в списке видно только путь к
          // файлу или длинную ссылку, и у кого фидов десяток, понять, что за
          // фид, нельзя вовсе.
          const SizedBox(height: 4),
          Text(
            hasCatalog
                ? 'Раздел: ${catalogName.toString()}'
                : 'Раздел: не указан',
            style: TextStyle(
              color: hasCatalog ? activeIconColor : Colors.white38,
              fontSize: 11,
              fontWeight: FontWeight.w500,
            ),
          ),

          // Сопоставление колонок (03.11.2026, задача 90).
          //
          // Только для загрузок таблицей: у фида по ссылке колонок нет, там
          // формат задан нами и разбирается словарём полей.
          //
          // Кнопка остаётся видимой и после настройки, нарочно: заказчик
          // просил, чтобы можно было открыть заново и поправить, когда
          // продавец добавит колонку или передумает.
          if (feed['source'] == 'excel') ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => _openMapping(id),
                icon: Icon(Icons.tune, color: activeIconColor, size: 18),
                label: Text(
                  'Настроить колонки',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: activeIconColor,
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  side: BorderSide(color: activeIconColor),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
      ),
    );
  }

  /// Открыть экран сопоставления колонок и обновить список после возврата.
  ///
  /// Список обновляем потому, что сохранение сопоставления сразу
  /// перезапускает загрузку, и состояние фида меняется.
  Future<void> _openMapping(dynamic id) async {
    final feedId = id is int ? id : int.tryParse('$id');

    if (feedId == null) return;

    final saved = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CrmFeedMappingScreen(feedId: feedId),
      ),
    );

    if (saved == true && mounted) await _loadFeeds();
  }

  void _confirmDelete(dynamic id) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: cardColor,
        title: const Text('Удалить фид?',
            style: TextStyle(color: Colors.white)),
        content: const Text(
          'Объявления, загруженные из этого фида, останутся. '
          'Новых обновлений не будет.',
          style: TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Отмена'),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              _deleteFeed(id);
            },
            child: const Text('Удалить',
                style: TextStyle(color: Colors.redAccent)),
          ),
        ],
      ),
    );
  }
}

/// Кастомный переключатель (тумблер) в стиле проекта.
///
/// Дизайн полностью повторяет чекбокс из общих компонентов:
/// капсула 37×20 с цветом 0xFF17212B и «пустой» круглой ручкой,
/// обводка которой окрашивается в [activeIconColor], когда включено.
class _AiRewriteSwitch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool> onChanged;
  final Color activeIconColor;

  const _AiRewriteSwitch({
    required this.value,
    required this.onChanged,
    required this.activeIconColor,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => onChanged(!value),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: 37,
        height: 20,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: const Color(0xFF17212B),
          borderRadius: BorderRadius.circular(30),
        ),
        child: AnimatedAlign(
          duration: const Duration(milliseconds: 200),
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            width: 20,
            height: 20,
            decoration: BoxDecoration(
              color: Colors.transparent,
              shape: BoxShape.circle,
              border: Border.all(
                color: value ? activeIconColor : Colors.white,
                width: 2,
              ),
            ),
          ),
        ),
      ),
    );
  }
}