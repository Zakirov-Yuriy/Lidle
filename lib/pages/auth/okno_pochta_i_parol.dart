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
// ДВА ШАГА В ОДНОМ ОКНЕ. Почту нельзя принять на слово: она становится
// логином и адресом для восстановления доступа, и ошибка в одной букве
// стоит человеку аккаунта. Поэтому после ввода уходит код, и второй шаг
// просит его здесь же, не уводя никуда.

import 'package:flutter/material.dart';

import 'package:lidle/services/auth_service.dart';
import 'package:lidle/services/bezopasnost_service.dart';

/// Показать окно. Возвращает true, если человек что-то сохранил.
Future<bool> pokazatPochtuIParol(
  BuildContext context, {
  required bool nuzhnaPochta,
  required String sposob,
}) async {
  final itog = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _OknoPochtaIParol(
      nuzhnaPochta: nuzhnaPochta,
      sposob: sposob,
    ),
  );

  return itog == true;
}

class _OknoPochtaIParol extends StatefulWidget {
  /// Соцсеть почту не отдала, и у человека служебный адрес.
  final bool nuzhnaPochta;

  /// Как он вошёл: «ВК», «Яндекс», «почту».
  final String sposob;

  const _OknoPochtaIParol({required this.nuzhnaPochta, required this.sposob});

  @override
  State<_OknoPochtaIParol> createState() => _OknoPochtaIParolState();
}

class _OknoPochtaIParolState extends State<_OknoPochtaIParol> {
  static const _fon = Color(0xFF1F2C3A);
  static const _pole = Color(0xFF243241);
  static const _akcent = Color(0xFF00B7FF);

  final _pochta = TextEditingController();
  final _parol = TextEditingController();
  final _povtor = TextEditingController();
  final _kod = TextEditingController();

  /// Второй шаг: код из письма.
  bool _zhdemKod = false;

  bool _idet = false;
  String? _oshibka;

  @override
  void dispose() {
    _pochta.dispose();
    _parol.dispose();
    _povtor.dispose();
    _kod.dispose();
    super.dispose();
  }

  /// Проверить пароль, если его вообще вводят. Пустой это «не сейчас».
  String? _bedaSParolem() {
    final parol = _parol.text.trim();
    final povtor = _povtor.text.trim();

    if (parol.isEmpty && povtor.isEmpty) return null;

    if (parol.length < 8) return 'Пароль не короче восьми знаков.';

    if (parol != povtor) return 'Пароли не совпадают.';

    return null;
  }

  Future<void> _dalshe() async {
    final beda = _bedaSParolem();

    if (beda != null) {
      setState(() => _oshibka = beda);

      return;
    }

    final pochta = _pochta.text.trim();
    final parol = _parol.text.trim();

    if (widget.nuzhnaPochta && pochta.isEmpty) {
      setState(() => _oshibka = 'Укажите почту: без неё не выйдет восстановить доступ.');

      return;
    }

    if (!widget.nuzhnaPochta && parol.isEmpty) {
      setState(() => _oshibka = 'Придумайте пароль или закройте окно.');

      return;
    }

    setState(() {
      _idet = true;
      _oshibka = null;
    });

    try {
      // Почты нет: сначала код на неё, пароль поставим после подтверждения.
      if (widget.nuzhnaPochta) {
        final otvet = await AuthService.claimSocialEmail(email: pochta);

        if (!mounted) return;

        if (otvet['success'] == true) {
          setState(() {
            _zhdemKod = true;
            _idet = false;
          });

          return;
        }

        setState(() {
          _idet = false;
          _oshibka = otvet['message']?.toString() ?? 'Не получилось отправить код.';
        });

        return;
      }

      await _sohranitParol(parol);
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _idet = false;
        _oshibka = 'Не получилось. Попробуйте ещё раз.';
      });
    }
  }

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

      // Почта принята. Если человек заодно придумал пароль, ставим и его.
      final parol = _parol.text.trim();

      if (parol.isEmpty) {
        Navigator.of(context).pop(true);

        return;
      }

      await _sohranitParol(parol);
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _idet = false;
        _oshibka = 'Не получилось. Попробуйте ещё раз.';
      });
    }
  }

  Future<void> _sohranitParol(String parol) async {
    final otvet = await BezopasnostService.zadatParol(parol);

    if (!mounted) return;

    if (otvet['success'] == true) {
      Navigator.of(context).pop(true);

      return;
    }

    setState(() {
      _idet = false;
      _oshibka = otvet['message']?.toString() ?? 'Не получилось сохранить пароль.';
    });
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
        _zhdemKod ? 'Введите код из письма' : _zagolovok(),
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
              _zhdemKod
                  ? 'Отправили письмо на ${_pochta.text.trim()}. Код живёт час.'
                  : _poyasnenie(),
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 14,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 10),
            if (_zhdemKod)
              _poleVvoda(_kod, 'Код из письма', cifry: true)
            else ...[
              if (widget.nuzhnaPochta) _poleVvoda(_pochta, 'Ваша почта'),
              _poleVvoda(_parol, 'Пароль', skrytyy: true),
              _poleVvoda(_povtor, 'Повторите пароль', skrytyy: true),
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
        TextButton(
          onPressed: _idet ? null : () => Navigator.of(context).pop(false),
          child: const Text(
            'Позже',
            style: TextStyle(color: Colors.white54, fontSize: 15),
          ),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: _akcent,
            foregroundColor: Colors.white,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          onPressed: _idet ? null : (_zhdemKod ? _proverit : _dalshe),
          child: _idet
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Text(_zhdemKod ? 'Подтвердить' : 'Сохранить'),
        ),
      ],
    );
  }

  String _zagolovok() =>
      widget.nuzhnaPochta ? 'Укажите почту и пароль' : 'Придумайте пароль';

  String _poyasnenie() {
    if (widget.nuzhnaPochta) {
      return 'Вы вошли через ${widget.sposob}, но почту она нам не передала. '
          'Без почты не придут письма о заказах и не получится опубликовать '
          'объявление. Пароль нужен, чтобы входить с компьютера и вернуть '
          'доступ, если соцсеть окажется недоступна. Вход через '
          '${widget.sposob} при этом останется.';
    }

    return 'Вы входите через ${widget.sposob}, и пароля у вас нет. Без него не '
        'получится войти с компьютера и восстановить доступ, если соцсеть '
        'окажется недоступна. Вход через ${widget.sposob} при этом останется.';
  }

  Widget _poleVvoda(
    TextEditingController upravlenie,
    String podskazka, {
    bool skrytyy = false,
    bool cifry = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: upravlenie,
        obscureText: skrytyy,
        keyboardType: cifry
            ? TextInputType.number
            : (skrytyy ? TextInputType.text : TextInputType.emailAddress),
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
        ),
      ),
    );
  }
}
