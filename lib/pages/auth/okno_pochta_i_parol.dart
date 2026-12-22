// ============================================================
// "Окно: почта и пароль после быстрой регистрации"
// ============================================================
//
// ЗАЧЕМ (21.12.2026, просьба Александра через Анну). Человек вошёл через ВК
// или Яндекс в два касания и попал в приложение. Дальше ему не хватает двух
// вещей: настоящей почты, если соцсеть её не отдала, и своего пароля. Без
// первой он не получит писем и не опубликует объявление, без второго не
// войдёт с компьютера и не вернёт доступ.
//
// ПОЧЕМУ ОКНО, А НЕ ЭКРАН. Отдельный экран «Укажите свою почту» людей путал:
// они только что вошли в два касания и вдруг оказывались в анкете. Решение
// Анны от 21.12.2026: никаких новых экранов, человек попадает в приложение,
// а поверх него появляется окно, которое можно закрыть и вернуться к нему
// позже.
//
// ТРИ ШАГА, И ПАРОЛЬ ТОЛЬКО ТОМУ, КОМУ ОН НУЖЕН (решение Анны 22.12.2026).
//
// Было так: окно сразу просило и почту, и новый пароль. А человек, у
// которого аккаунт с этой почтой УЖЕ ЕСТЬ, вводил туда свой прежний пароль,
// думая, что подтверждает им аккаунт. Приложение пыталось задать пароль
// заново, сервер отвечал «Пароль уже задан», и человек видел красную надпись
// ровно в тот момент, когда всё получилось. Нашёл Александр.
//
// Стало так:
//   шаг 1  только почта;
//   шаг 2  код из письма;
//   шаг 3  пароль, И ТОЛЬКО ЕСЛИ такой почты у нас не было.
//
// Почту нашли, значит аккаунты объединились, человек вошёл в свой прежний
// аккаунт, и пароль у него там свой. Про пароль не спрашиваем вовсе, а
// говорим, что произошло: он вводил почту, а оказался в аккаунте с
// объявлениями, и без объяснения это пугает.
//
// ПОЧЕМУ НЕ ПРОВЕРЯЕМ ПОЧТУ СРАЗУ. Можно было бы спросить сервер «есть ли
// такая почта» прямо на первом шаге и сразу убрать поля пароля. Нельзя:
// тогда любой вошедший перебором узнавал бы, зарегистрирована ли у нас чужая
// почта. После кода из письма мы знаем, что почта его, и говорим прямо.

import 'dart:async';

import 'package:flutter/material.dart';

import 'package:lidle/constants.dart';
import 'package:lidle/services/auth_service.dart';
import 'package:lidle/services/bezopasnost_service.dart';

/// Показать окно. Возвращает true, если человек что-то сохранил.
///
/// [tekushchayaPochta] заполняется, когда почта у человека есть, но не
/// подтверждена: поле подставляется сразу, и он может либо подтвердить её
/// кодом, либо исправить опечатку и подтвердить новый адрес (22.12.2026).
Future<bool> pokazatPochtuIParol(
  BuildContext context, {
  required bool nuzhnaPochta,
  required String sposob,
  String? tekushchayaPochta,
}) async {
  final itog = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _OknoPochtaIParol(
      nuzhnaPochta: nuzhnaPochta,
      sposob: sposob,
      tekushchayaPochta: tekushchayaPochta,
    ),
  );

  return itog == true;
}

class _OknoPochtaIParol extends StatefulWidget {
  /// Соцсеть почту не отдала, и у человека служебный адрес.
  final bool nuzhnaPochta;

  /// Как он вошёл: «ВК», «Яндекс», «почту».
  final String sposob;

  /// Почта, которая у него уже есть, но не подтверждена.
  final String? tekushchayaPochta;

  const _OknoPochtaIParol({
    required this.nuzhnaPochta,
    required this.sposob,
    this.tekushchayaPochta,
  });

  @override
  State<_OknoPochtaIParol> createState() => _OknoPochtaIParolState();
}

/// Шаги окна по порядку.
enum _Shag {
  /// Поле почты.
  pochta,

  /// Код из письма.
  kod,

  /// Придумать пароль: только для новой почты.
  parol,

  /// Аккаунты объединились, спрашивать больше нечего.
  obedinili,
}

class _OknoPochtaIParolState extends State<_OknoPochtaIParol> {
  static const _fon = Color(0xFF1F2C3A);
  static const _pole = Color(0xFF243241);

  /*
   * ЦВЕТ КНОПКИ КАК НА ЭКРАНЕ ВХОДА (22.12.2026, просьба Александра).
   *
   * Берём `activeIconColor` из общих цветов приложения, тот же, что у кнопки
   * «Войти». Прежний оттенок был близкий, но свой, и рядом это было заметно.
   */
  static const _akcent = activeIconColor;

  /// Пока нужное не введено, кнопка такая же, как у неактивной кнопки входа.
  static const _akcentTusklyy = Colors.grey;

  final _pochta = TextEditingController();
  final _parol = TextEditingController();
  final _povtor = TextEditingController();
  final _kod = TextEditingController();

  late _Shag _shag;

  /// Когда ушёл последний код: человеку надо знать, какое письмо свежее.
  DateTime? _kodOtpravlen;

  /// Сколько секунд до того, как можно выслать код заново.
  int _ozhidanie = 0;
  Timer? _chasy;

  bool _idet = false;
  String? _oshibka;

  /// Показывать ли пароль вместо точек: по глазу справа в поле.
  bool _vidnoParol = false;
  bool _vidnoPovtor = false;

  @override
  void initState() {
    super.initState();

    /*
     * КНОПКА ГАСНЕТ, ПОКА НЕЧЕГО ОТПРАВЛЯТЬ (22.12.2026, просьба Александра).
     *
     * Слушаем все поля: кнопка должна оживать ровно в тот момент, когда
     * человек дописал нужное, а не после нажатия с отказом. Так же устроена
     * кнопка «Войти» на экране входа.
     */
    for (final pole in [_pochta, _parol, _povtor, _kod]) {
      pole.addListener(() {
        if (mounted) setState(() {});
      });
    }

    final estNepodtverzhdennaya =
        (widget.tekushchayaPochta ?? '').trim().isNotEmpty;

    // Почта есть, но не подтверждена: подставляем её, чтобы человек не
    // набирал адрес заново, и чтобы ему было видно, с какой опечаткой он
    // когда-то зарегистрировался.
    if (estNepodtverzhdennaya) {
      _pochta.text = widget.tekushchayaPochta!.trim();
    }

    // Почта у человека есть и подтверждена, нужен только пароль: первые два
    // шага ни к чему.
    _shag = (widget.nuzhnaPochta || estNepodtverzhdennaya)
        ? _Shag.pochta
        : _Shag.parol;
  }

  @override
  void dispose() {
    _chasy?.cancel();
    _pochta.dispose();
    _parol.dispose();
    _povtor.dispose();
    _kod.dispose();
    super.dispose();
  }

  /// Отсчёт до повторной отправки кода: минута, как и на других экранах.
  void _zapustitOtschet() {
    _chasy?.cancel();
    _ozhidanie = 60;

    _chasy = Timer.periodic(const Duration(seconds: 1), (chasy) {
      if (!mounted) {
        chasy.cancel();

        return;
      }

      setState(() {
        _ozhidanie = _ozhidanie > 0 ? _ozhidanie - 1 : 0;
      });

      if (_ozhidanie == 0) chasy.cancel();
    });
  }

  /// Шаг 1: отправить код на указанную почту.
  Future<void> _otpravitKod() async {
    final pochta = _pochta.text.trim();

    if (pochta.isEmpty) {
      setState(() => _oshibka = 'Укажите почту: без неё не выйдет восстановить доступ.');

      return;
    }

    if (!pochta.contains('@') || !pochta.contains('.')) {
      setState(() => _oshibka = 'Проверьте почту: похоже, в адресе опечатка.');

      return;
    }

    setState(() {
      _idet = true;
      _oshibka = null;
    });

    try {
      final otvet = await AuthService.claimSocialEmail(email: pochta);

      if (!mounted) return;

      if (otvet['success'] == true) {
        setState(() {
          _shag = _Shag.kod;
          _idet = false;
          _kodOtpravlen = DateTime.now();
        });

        _zapustitOtschet();

        return;
      }

      setState(() {
        _idet = false;
        _oshibka = otvet['message']?.toString() ?? 'Не получилось отправить код.';
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _idet = false;
        _oshibka = 'Не получилось. Попробуйте ещё раз.';
      });
    }
  }

  /// Выслать код заново на ту же почту.
  Future<void> _vyslatZanovo() async {
    setState(() {
      _idet = true;
      _oshibka = null;
    });

    try {
      final otvet = await AuthService.claimSocialEmail(
        email: _pochta.text.trim(),
      );

      if (!mounted) return;

      setState(() {
        _idet = false;

        if (otvet['success'] == true) {
          _kod.clear();
          _kodOtpravlen = DateTime.now();
          _zapustitOtschet();
        } else {
          _oshibka = otvet['message']?.toString() ?? 'Не получилось отправить код.';
        }
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _idet = false;
        _oshibka = 'Не получилось. Попробуйте ещё раз.';
      });
    }
  }

  /// Шаг 2: проверить код. Отсюда дорога расходится надвое.
  Future<void> _proverit() async {
    final kod = _kod.text.trim();

    if (kod.isEmpty) {
      setState(() => _oshibka = 'Введите код из письма.');

      return;
    }

    setState(() {
      _idet = true;
      _oshibka = null;
    });

    try {
      final otvet = await AuthService.confirmSocialEmail(
        email: _pochta.text.trim(),
        code: kod,
      );

      if (!mounted) return;

      if (otvet['success'] != true) {
        setState(() {
          _idet = false;
          _oshibka = otvet['message']?.toString() ?? 'Код не подошёл.';
        });

        return;
      }

      /*
       * ПОЧТА БЫЛА УЖЕ ЗАРЕГИСТРИРОВАНА.
       *
       * Сервер объединил аккаунты и впустил человека в прежний. Пароль там
       * свой, и спрашивать его нечего: окно просто объясняет, что случилось.
       */
      if (otvet['merged'] == true) {
        _chasy?.cancel();

        setState(() {
          _idet = false;
          _shag = _Shag.obedinili;
        });

        return;
      }

      _chasy?.cancel();

      /*
       * ПАРОЛЬ СПРАШИВАЕМ, ТОЛЬКО ЕСЛИ ЕГО НЕТ (22.12.2026).
       *
       * Сюда приходят двое. Первый вошёл через соцсеть, пароля у него нет, и
       * шаг с паролем ему нужен. Второй регистрировался почтой и просто
       * подтверждает её: пароль у него свой, и показывать ему поля пароля
       * значит предлагать завести второй, которого сервер всё равно не
       * примет. Спрашиваем сервер, а не гадаем.
       */
      final svedeniya = await BezopasnostService.svedeniya();

      if (!mounted) return;

      if (svedeniya != null && svedeniya.estParol) {
        Navigator.of(context).pop(true);

        return;
      }

      setState(() {
        _idet = false;
        _shag = _Shag.parol;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _idet = false;
        _oshibka = 'Не получилось. Попробуйте ещё раз.';
      });
    }
  }

  /// Шаг 3: задать пароль.
  Future<void> _sohranitParol() async {
    final parol = _parol.text.trim();
    final povtor = _povtor.text.trim();

    if (parol.isEmpty) {
      setState(() => _oshibka = 'Придумайте пароль или закройте окно.');

      return;
    }

    if (parol.length < 8) {
      setState(() => _oshibka = 'Пароль не короче восьми знаков.');

      return;
    }

    if (parol != povtor) {
      setState(() => _oshibka = 'Пароли не совпадают.');

      return;
    }

    setState(() {
      _idet = true;
      _oshibka = null;
    });

    try {
      final otvet = await BezopasnostService.zadatParol(parol);

      if (!mounted) return;

      if (otvet['success'] == true) {
        Navigator.of(context).pop(true);

        return;
      }

      /*
       * ПАРОЛЬ УЖЕ ЕСТЬ, И ЭТО НЕ ОШИБКА.
       *
       * Запасная защита: если мы всё же попали сюда с аккаунтом, у которого
       * свой пароль, человеку нечего показывать красным. Он просил пароль,
       * пароль у него есть, окно просто закрывается.
       */
      if (otvet['error'] == 'password_already_set') {
        Navigator.of(context).pop(true);

        return;
      }

      setState(() {
        _idet = false;
        _oshibka = otvet['message']?.toString() ?? 'Не получилось сохранить пароль.';
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _idet = false;
        _oshibka = 'Не получилось. Попробуйте ещё раз.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: _fon,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      /*
       * ОКНО СЖАТО (21.12.2026, просьба Александра через Анну).
       *
       * На невысоких телефонах оно не помещалось целиком, и до кнопок
       * приходилось прокручивать. Своих отступов у материала тут щедро:
       * между заголовком и текстом, между текстом и полями, и особенно
       * перед кнопками. Задаём их сами, все одинаковые, по десять точек,
       * как между полями.
       */
      titlePadding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
      contentPadding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
      actionsPadding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      title: Text(
        _zagolovok(),
        style: const TextStyle(
          color: Colors.white,
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _poyasnenie(),
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 14,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 10),
            if (_shag == _Shag.pochta) _poleVvoda(_pochta, 'Ваша почта'),
            if (_shag == _Shag.kod) ...[
              _poleVvoda(_kod, 'Код из письма', cifry: true),
              // Выслать заново: человеку, который не нашёл письмо или взял
              // код из старого, нужен путь вперёд, а не только отказ.
              GestureDetector(
                onTap: (_idet || _ozhidanie > 0) ? null : _vyslatZanovo,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    _ozhidanie > 0
                        ? 'Выслать код заново можно через $_ozhidanie с'
                        : 'Выслать код заново',
                    style: TextStyle(
                      color: _ozhidanie > 0 ? Colors.white38 : _akcent,
                      fontSize: 14,
                    ),
                  ),
                ),
              ),
            ],
            if (_shag == _Shag.parol) ...[
              _poleVvoda(
                _parol,
                'Пароль',
                skrytyy: true,
                vidno: _vidnoParol,
                naGlaz: () => setState(() => _vidnoParol = !_vidnoParol),
              ),
              _poleVvoda(
                _povtor,
                'Повторите пароль',
                skrytyy: true,
                vidno: _vidnoPovtor,
                naGlaz: () => setState(() => _vidnoPovtor = !_vidnoPovtor),
              ),
            ],
            if (_oshibka != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  _oshibka!,
                  style: const TextStyle(color: Color(0xFFFF6B6B), fontSize: 13),
                ),
              ),
          ],
        ),
      ),
      actions: [
        if (_shag != _Shag.obedinili)
          TextButton(
            onPressed: _idet ? null : () => Navigator.of(context).pop(false),
            child: const Text(
              'Позже',
              style: TextStyle(color: Colors.white54, fontSize: 15),
            ),
          ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor:
                (_idet || !_mozhnoDalshe) ? _akcentTusklyy : _akcent,
            disabledBackgroundColor: _akcentTusklyy,
            foregroundColor: Colors.white,
            disabledForegroundColor: Colors.white70,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          onPressed: (_idet || !_mozhnoDalshe) ? null : _naGlavnuyuKnopku,
          child: _idet
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Text(_nazvanieKnopki()),
        ),
      ],
    );
  }

  void _naGlavnuyuKnopku() {
    switch (_shag) {
      case _Shag.pochta:
        _otpravitKod();
        break;
      case _Shag.kod:
        _proverit();
        break;
      case _Shag.parol:
        _sohranitParol();
        break;
      case _Shag.obedinili:
        Navigator.of(context).pop(true);
        break;
    }
  }

  /// Можно ли нажимать главную кнопку на текущем шаге.
  bool get _mozhnoDalshe {
    switch (_shag) {
      case _Shag.pochta:
        final pochta = _pochta.text.trim();

        return pochta.contains('@') && pochta.contains('.');

      case _Shag.kod:
        return _kod.text.trim().isNotEmpty;

      case _Shag.parol:
        final parol = _parol.text.trim();

        return parol.length >= 8 && parol == _povtor.text.trim();

      case _Shag.obedinili:
        return true;
    }
  }

  String _nazvanieKnopki() {
    switch (_shag) {
      case _Shag.pochta:
        return 'Продолжить';
      case _Shag.kod:
        return 'Подтвердить';
      case _Shag.parol:
        return 'Сохранить';
      case _Shag.obedinili:
        return 'Понятно';
    }
  }

  /// Почта есть, но не подтверждена: тексты на первом шаге другие.
  bool get _podtverzhdaem =>
      (widget.tekushchayaPochta ?? '').trim().isNotEmpty;

  String _zagolovok() {
    switch (_shag) {
      case _Shag.pochta:
        return _podtverzhdaem ? 'Подтвердите свою почту' : 'Укажите свою почту';
      case _Shag.kod:
        return 'Введите код из письма';
      case _Shag.parol:
        return 'Придумайте пароль';
      case _Shag.obedinili:
        return 'Это ваш аккаунт';
    }
  }

  String _poyasnenie() {
    switch (_shag) {
      case _Shag.pochta:
        /*
         * ПОЧТА ЕСТЬ, НО НЕ ПОДТВЕРЖДЕНА (22.12.2026).
         *
         * Говорим прямо, что мешает, и сразу даём починить опечатку: у троих
         * человек на проде письмо не дошло именно из-за неё, адрес вида
         * `...@gmail.ru` вместо `.com`. Без этого они подтверждались бы по
         * кругу и никогда не получили бы письма.
         */
        if (_podtverzhdaem) {
          return 'Почта не подтверждена, поэтому опубликовать объявление '
              'пока нельзя. Мы отправим код на этот адрес. Если в нём '
              'опечатка, исправьте прямо здесь: подтвердим новый.';
        }

        return 'Вы вошли через ${widget.sposob}, но почту она нам не '
            'передала. Без почты не придут письма о заказах и не получится '
            'опубликовать объявление. Если у вас уже есть аккаунт с этой '
            'почтой, мы войдём в него и привяжем к нему вход через '
            '${widget.sposob}.';

      case _Shag.kod:
        return _tekstProKod();

      case _Shag.parol:
        /*
         * Текст разный: человек пришёл сюда либо после подтверждения новой
         * почты, либо сразу, когда почта у него уже была, а пароля нет.
         */
        return 'Пароль нужен, чтобы входить с компьютера и вернуть доступ, '
            'если ${widget.sposob} окажется недоступна. Вход через '
            '${widget.sposob} при этом останется.';

      case _Shag.obedinili:
        return 'Эта почта уже была у вас зарегистрирована. Мы вошли в тот '
            'аккаунт и привязали к нему вход через ${widget.sposob}. Теперь '
            'входить можно любым способом, а пароль у этого аккаунта остался '
            'прежний.';
    }
  }

  /*
   * ТЕКСТ НА ШАГЕ С КОДОМ (22.12.2026).
   *
   * Раньше тут было «Код живёт час», а на сервере он живёт тридцать минут. И
   * не было сказано главного: если писем пришло несколько, годится только
   * последнее, прежние коды затираются. Именно на этом человек и застревал:
   * брал код из первого письма, полученного при регистрации почтой, и
   * получал отказ.
   */
  String _tekstProKod() {
    final pochta = _pochta.text.trim();
    final vremya = _kodOtpravlen;

    final kogda = vremya == null
        ? ''
        : ' в ${vremya.hour.toString().padLeft(2, '0')}:'
            '${vremya.minute.toString().padLeft(2, '0')}';

    return 'Отправили письмо на $pochta$kogda. Код действует 30 минут. '
        'Если писем несколько, берите из последнего: прежние коды больше не '
        'подходят.';
  }

  Widget _poleVvoda(
    TextEditingController upravlenie,
    String podskazka, {
    bool skrytyy = false,
    bool cifry = false,
    VoidCallback? naGlaz,
    bool vidno = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: upravlenie,
        obscureText: skrytyy && !vidno,
        /*
         * КЛАВИАТУРА ОБЫЧНАЯ, ДАЖЕ ПОД КОД (22.12.2026, просьба Александра).
         *
         * У кода стояла цифровая: на телефоне она открывается как панель
         * калькулятора, без букв и без возможности переключиться. Коды у нас
         * цифровые, но человек хочет видеть привычную клавиатуру, да и вставка
         * из письма с неё удобнее.
         *
         * `visiblePassword` у полей пароля вместо `text`: иначе система
         * подставляет свои предложения и иногда оставляет цифровую панель от
         * предыдущего поля, что и попало на снимок Александра.
         */
        keyboardType: cifry
            ? TextInputType.visiblePassword
            : (skrytyy
                ? TextInputType.visiblePassword
                : TextInputType.emailAddress),
        enableSuggestions: !skrytyy,
        autocorrect: false,
        style: const TextStyle(color: Colors.white, fontSize: 15),
        decoration: InputDecoration(
          filled: true,
          fillColor: _pole,
          hintText: podskazka,
          hintStyle: const TextStyle(color: Colors.white38, fontSize: 15),
          isDense: true,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide.none,
          ),
          // Глаз справа: такой же, как на экране регистрации.
          suffixIcon: naGlaz == null
              ? null
              : GestureDetector(
                  onTap: naGlaz,
                  child: Icon(
                    vidno ? Icons.visibility_off : Icons.visibility,
                    color: Colors.white38,
                    size: 20,
                  ),
                ),
          suffixIconConstraints: const BoxConstraints(
            minWidth: 40,
            minHeight: 20,
          ),
        ),
      ),
    );
  }
}
