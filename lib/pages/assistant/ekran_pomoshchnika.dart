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
import 'package:url_launcher/url_launcher.dart';

import 'package:lidle/constants.dart';
import 'package:lidle/main.dart' show navigatorKey;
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

/// Одна реплика в ленте разговора.
class _Replika {
  final String tekst;
  final bool moya;
  final List<KnopkaPomoshchnika> knopki;

  const _Replika({
    required this.tekst,
    required this.moya,
    this.knopki = const [],
  });
}

class EkranPomoshchnika extends StatefulWidget {
  const EkranPomoshchnika({super.key});

  @override
  State<EkranPomoshchnika> createState() => _EkranPomoshchnikaState();
}

class _EkranPomoshchnikaState extends State<EkranPomoshchnika> {
  final TextEditingController _pole = TextEditingController();
  final ScrollController _lenta = ScrollController();

  final List<_Replika> _repliki = [];

  /// Память разговора. Сервер возвращает её с каждой репликой, и её надо
  /// отдавать обратно: без неё помощник забывает, о чём шла речь.
  Map<String, dynamic> _pamyat = const {};

  bool _zhdem = false;

  @override
  void initState() {
    super.initState();

    // Первая реплика наша: помощник здоровается и сам предлагает, с чего
    // начать. Пустой экран с мигающим курсором отпугивает.
    _otpravit(novyy: true);
  }

  @override
  void dispose() {
    _pole.dispose();
    _lenta.dispose();
    super.dispose();
  }

  Future<void> _otpravit({
    String tekst = '',
    Map<String, dynamic> payload = const {},
    bool novyy = false,
  }) async {
    if (_zhdem) return;

    setState(() {
      if (tekst.trim().isNotEmpty) {
        _repliki.add(_Replika(tekst: tekst.trim(), moya: true));
      }

      _zhdem = true;
    });

    _vniz();

    final otvet = await PomoshchnikService.otpravit(
      tekst: tekst,
      pamyat: _pamyat,
      payload: payload,
      novyy: novyy,
    );

    if (!mounted) return;

    setState(() {
      _zhdem = false;
      _pamyat = otvet.pamyat;
      _repliki.add(_Replika(
        tekst: otvet.tekst,
        moya: false,
        knopki: otvet.knopki,
      ));
    });

    _vniz();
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
    final ssylka = knopka.ssylka;

    // Кнопка со ссылкой ведёт на объявление: открываем его, а не отправляем
    // название кнопки как реплику.
    if (ssylka != null) {
      final adres = Uri.tryParse(ssylka);

      if (adres != null) {
        await launchUrl(adres, mode: LaunchMode.externalApplication);
      }

      return;
    }

    await _otpravit(tekst: knopka.nazvanie, payload: knopka.payload);
  }

  void _poslat() {
    final tekst = _pole.text.trim();

    if (tekst.isEmpty) return;

    _pole.clear();
    _otpravit(tekst: tekst);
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
        child: Column(
          children: [
            _shapka(),
            Expanded(child: _lentaReplik()),
            if (_zhdem) _ozhidanie(),
            _vvod(),
          ],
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
              color: activeIconColor,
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

  Widget _puzyr(_Replika replika) {
    final moya = replika.moya;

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
            color: moya ? activeIconColor : secondaryBackground,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Text(
            replika.tekst,
            style: const TextStyle(color: Colors.white, fontSize: 15, height: 1.35),
          ),
        ),
        if (replika.knopki.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: replika.knopki.map(_knopkaOtveta).toList(),
            ),
          ),
      ],
    );
  }

  Widget _knopkaOtveta(KnopkaPomoshchnika knopka) {
    final soSsylkoy = knopka.ssylka != null;

    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: _zhdem ? null : () => _nazhali(knopka),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: formBackground,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: activeIconColor.withValues(alpha: .5)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (soSsylkoy) ...[
              const Icon(Icons.open_in_new, color: activeIconColor, size: 15),
              const SizedBox(width: 6),
            ],
            Flexible(
              child: Text(
                knopka.nazvanie,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 13),
              ),
            ),
          ],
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
          color: activeIconColor,
        ),
      ),
    );
  }

  Widget _vvod() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _pole,
              enabled: !_zhdem,
              minLines: 1,
              maxLines: 4,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _poslat(),
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                hintText: 'Спросите о чём-нибудь',
                hintStyle: const TextStyle(color: Colors.white38),
                filled: true,
                fillColor: formBackground,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Material(
            color: activeIconColor,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: _zhdem ? null : _poslat,
              child: const SizedBox(
                width: 44,
                height: 44,
                child: Icon(Icons.send, color: Colors.white, size: 20),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
