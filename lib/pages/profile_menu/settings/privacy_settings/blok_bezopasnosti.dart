// ============================================================
// "Блок безопасности на экране конфиденциальности"
// ============================================================
//
// ЗАЧЕМ (21.12.2026, просьба Александра). На экране конфиденциальности была
// одна строка про интернет-соединение. Теперь под ней видно, через что заведён
// аккаунт, есть ли у человека свой пароль, и отсюда же можно его придумать,
// сменить, восстановить и удалить аккаунт.
//
// ПОЧЕМУ ЭТО ВАЖНО ИМЕННО ДЛЯ СОЦВХОДА. Человек вошёл через ВК с телефона и
// живёт спокойно, пока не сядет за компьютер, где ВК не установлен. Почту он
// знает, а пароля у него нет: его придумал сервер. Войти он не может,
// восстанавливать нечего, удалить аккаунт тоже нельзя.

import 'package:flutter/material.dart';

import 'package:lidle/pages/auth/account_recovery.dart';
import 'package:lidle/pages/auth/okno_pochta_i_parol.dart';
import 'package:lidle/pages/profile_menu/settings/delete_account/delete_account_screen.dart';
import 'package:lidle/pages/profile_menu/settings/privacy_settings/ekran_parolya.dart';
import 'package:lidle/services/bezopasnost_service.dart';

class BlokBezopasnosti extends StatefulWidget {
  const BlokBezopasnosti({super.key});

  @override
  State<BlokBezopasnosti> createState() => _BlokBezopasnostiState();
}

class _BlokBezopasnostiState extends State<BlokBezopasnosti> {
  static const _pole = Color(0xFF1F2C3A);
  static const _akcent = Color(0xFF00B7FF);

  SvedeniyaBezopasnosti? _svedeniya;
  bool _idet = true;

  @override
  void initState() {
    super.initState();
    _zagruzit();
  }

  Future<void> _zagruzit() async {
    try {
      final svedeniya = await BezopasnostService.svedeniya();

      if (!mounted) return;

      setState(() {
        _svedeniya = svedeniya;
        _idet = false;
      });
    } catch (_) {
      if (!mounted) return;

      setState(() => _idet = false);
    }
  }

  Future<void> _otkrytParol(bool estParol) async {
    final gotovo = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => EkranParolya(estParol: estParol)),
    );

    // Пароль могли задать или сменить: перечитываем, иначе кнопка осталась бы
    // прежней до следующего захода на экран.
    if (gotovo == true) await _zagruzit();
  }

  /*
   * ПОДТВЕРДИТЬ ПОЧТУ ОТСЮДА (22.12.2026).
   *
   * Подтвердить почту изнутри приложения было нечем: экран с кодом
   * показывается только при входе, а вошедшему человеку доступ продлевается
   * сам, и входа больше не случается. На проде так застряли 11 человек: почта
   * не подтверждена, объявление подать нельзя, сделать ничего нельзя. Нашёл
   * Александр.
   *
   * Тот же путь есть по кнопке «плюс», но там он возникает только когда
   * человек собрался подавать объявление. Здесь он на виду.
   */
  Future<void> _podtverditPochtu() async {
    final s = _svedeniya;

    if (s == null) return;

    final gotovo = await pokazatPochtuIParol(
      context,
      nuzhnaPochta: s.pochta == null,
      sposob: s.sposobNazvanie,
      tekushchayaPochta: s.pochtaPodtverzhdena ? null : s.pochta,
    );

    if (gotovo) await _zagruzit();
  }

  @override
  Widget build(BuildContext context) {
    // Человек не вошёл или сервер не ответил: блока просто нет. Пустая рамка
    // с надписью «не удалось» на экране настроек пугает сильнее, чем помогает.
    if (_idet || _svedeniya == null) return const SizedBox.shrink();

    final s = _svedeniya!;

    return Padding(
      padding: const EdgeInsets.fromLTRB(25, 28, 25, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Безопасность',
            style: TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w400,
            ),
          ),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: _pole,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _stroka('Аккаунт создан через', s.sposobNazvanie),
                const SizedBox(height: 6),
                _stroka(
                  'Почта',
                  s.pochta ?? 'не указана',
                  predupredit: s.pochta == null || !s.pochtaPodtverzhdena,
                ),
                const SizedBox(height: 6),
                _stroka(
                  'Пароль',
                  s.estParol
                      ? (s.kogdaParol != null
                          ? 'задан ${s.kogdaParol}'
                          : 'задан')
                      : 'не задан',
                  predupredit: !s.estParol,
                ),
                if (!s.estParol) ...[
                  const SizedBox(height: 10),
                  Text(
                    s.mozhnoZadatParol
                        ? 'Без пароля вы не войдёте с компьютера и не сможете '
                            'удалить аккаунт. Придумайте его, вход через '
                            '${s.sposobNazvanie} при этом останется.'
                        : 'Сначала укажите и подтвердите свою почту: пароль '
                            'будет некуда восстанавливать.',
                    style: const TextStyle(
                      color: Colors.white54,
                      fontSize: 14,
                      height: 1.35,
                    ),
                  ),
                ],
                // Почта не подтверждена: пока это так, объявление подать
                // нельзя, поэтому кнопка стоит выше пароля (22.12.2026).
                if (s.pochta == null || !s.pochtaPodtverzhdena) ...[
                  const SizedBox(height: 14),
                  _knopka(
                    s.pochta == null ? 'Укажите почту' : 'Подтвердить почту',
                    _podtverditPochtu,
                  ),
                ],
                const SizedBox(height: 14),
                if (s.estParol)
                  _knopka(
                    'Сменить пароль',
                    () => _otkrytParol(true),
                  )
                else
                  _knopka(
                    'Придумать пароль',
                    s.mozhnoZadatParol ? () => _otkrytParol(false) : null,
                  ),
                const SizedBox(height: 10),
                if (s.estParol)
                  GestureDetector(
                    // Почту подставляем сразу (21.12.2026): человек вошёл,
                    // мы её знаем, а на пустом поле кнопка восстановления
                    // молчала, и это выглядело как поломка.
                    onTap: () => Navigator.of(context).pushNamed(
                      AccountRecovery.routeName,
                      arguments: {'email': s.pochta ?? ''},
                    ),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(vertical: 4),
                      child: Text(
                        'Забыли пароль',
                        style: TextStyle(
                          color: _akcent,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: 6),
                GestureDetector(
                  onTap: () => Navigator.of(context)
                      .pushNamed(DeleteAccountScreen.routeName),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 4),
                    child: Text(
                      'Удалить аккаунт',
                      style: TextStyle(
                        color: Color(0xFFFF6B6B),
                        fontSize: 15,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _stroka(String podpis, String znachenie, {bool predupredit = false}) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$podpis: ',
          style: const TextStyle(color: Colors.white54, fontSize: 15),
        ),
        Expanded(
          child: Text(
            znachenie,
            style: TextStyle(
              color: predupredit ? const Color(0xFFFFB020) : Colors.white,
              fontSize: 15,
            ),
          ),
        ),
      ],
    );
  }

  Widget _knopka(String tekst, VoidCallback? naZhatie) {
    return SizedBox(
      width: double.infinity,
      height: 44,
      child: ElevatedButton(
        style: ElevatedButton.styleFrom(
          backgroundColor: _akcent,
          foregroundColor: Colors.white,
          disabledBackgroundColor: Colors.white24,
          disabledForegroundColor: Colors.white54,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
          ),
        ),
        onPressed: naZhatie,
        child: Text(tekst),
      ),
    );
  }
}
