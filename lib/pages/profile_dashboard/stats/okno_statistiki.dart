import 'package:flutter/material.dart';
import 'package:lidle/constants.dart';
import 'package:lidle/services/api/stats_api.dart';

/// Окно «Статистика за вчера» (25.12.2026).
///
/// Открывается с карточки на экране профиля и из утреннего уведомления.
/// Показывает шесть показателей разом: сколько всего и сколько прибавилось
/// за вчерашний день.
///
/// Почему именно за вчера, а не за сегодня: день должен быть закрытым.
/// Цифра, которая меняется, пока на неё смотришь, не даёт сравнить сегодня
/// со вчера, а продавцу нужно именно сравнение.
Future<void> pokazatStatistikuZaVchera(BuildContext context) {
  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (_) => const _OknoStatistiki(),
  );
}

class _OknoStatistiki extends StatefulWidget {
  const _OknoStatistiki();

  @override
  State<_OknoStatistiki> createState() => _OknoStatistikiState();
}

class _OknoStatistikiState extends State<_OknoStatistiki> {
  SvodkaZaDen? _svodka;
  bool _gruzim = true;
  bool _oshibka = false;

  @override
  void initState() {
    super.initState();
    _zagruzit();
  }

  Future<void> _zagruzit() async {
    final svodka = await StatsApi.zaVchera();

    if (!mounted) return;

    setState(() {
      _svodka = svodka;
      _oshibka = svodka == null;
      _gruzim = false;
    });
  }

  /// Дата словами: «24 декабря».
  String _data(String iso) {
    const mesyatsy = [
      'января',
      'февраля',
      'марта',
      'апреля',
      'мая',
      'июня',
      'июля',
      'августа',
      'сентября',
      'октября',
      'ноября',
      'декабря',
    ];

    final den = DateTime.tryParse(iso);

    if (den == null) return '';

    return '${den.day} ${mesyatsy[den.month - 1]}';
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: primaryBackground,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 40),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Статистика за вчера',
              style: TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              _podzagolovok(),
              style: const TextStyle(color: textSecondary, fontSize: 12),
            ),
            const SizedBox(height: 14),
            ..._soderzhimoe(),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text(
                  'Закрыть',
                  style: TextStyle(color: Color(0xFF2F7FE0), fontSize: 15),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _podzagolovok() {
    if (_gruzim) return 'Считаем';

    if (_oshibka) return 'Не получилось посчитать';

    final den = _data(_svodka?.data ?? '');

    return den.isEmpty
        ? 'Объявления и товары вместе'
        : '$den, объявления и товары вместе';
  }

  List<Widget> _soderzhimoe() {
    if (_gruzim) {
      return const [
        Padding(
          padding: EdgeInsets.symmetric(vertical: 28),
          child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
        ),
      ];
    }

    if (_oshibka || _svodka == null) {
      return const [
        Padding(
          padding: EdgeInsets.symmetric(vertical: 20),
          child: Text(
            'Статистика сейчас недоступна. Попробуйте чуть позже.',
            style: TextStyle(color: Colors.white, fontSize: 14),
          ),
        ),
      ];
    }

    final svodka = _svodka!;

    return [
      ...svodka.pokazateli.map(_stroka),
      if (svodka.pustaya) ...[
        const SizedBox(height: 10),
        const Text(
          'Вчера по вашим карточкам событий не было.',
          style: TextStyle(color: textSecondary, fontSize: 12),
        ),
      ],
      const SizedBox(height: 10),
      Text(
        'Карточек в работе: ${svodka.kartochek}',
        style: const TextStyle(color: textSecondary, fontSize: 12),
      ),
    ];
  }

  /// Строка показателя: подпись, всего, прирост за вчера.
  ///
  /// Ноль пишем серым, а не зелёным: зелёный цвет здесь означает движение, и
  /// красить им отсутствие движения значило бы обманывать взгляд.
  Widget _stroka(PokazatelDnya p) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0xFF2B3B4D))),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              p.podpis,
              style: const TextStyle(color: Colors.white, fontSize: 14),
            ),
          ),
          Text(
            '${p.vsego}',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
          SizedBox(
            width: 56,
            child: Text(
              p.vchera > 0 ? '+${p.vchera}' : '0',
              textAlign: TextAlign.right,
              style: TextStyle(
                color: p.vchera > 0
                    ? const Color(0xFF3FBF6A)
                    : const Color(0xFF67737F),
                fontSize: 14,
                fontWeight: p.vchera > 0 ? FontWeight.w700 : FontWeight.w400,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
