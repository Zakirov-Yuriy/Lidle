// ============================================================
//  "Окно ввода промокода на вложения"
// ============================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lidle/constants.dart';
import 'package:lidle/google_play_build.dart';
import 'package:lidle/services/api/vlozheniya_api.dart';

/// Ввод промокода прямо из переписки (решение Анны 30.12.2026).
///
/// ЗДЕСЬ, А НЕ В НАСТРОЙКАХ. Человек нажал на серую скрепку посреди
/// разговора: он хочет отправить фотографию сейчас. Отправить его в
/// настройки профиля значит прервать разговор и почти наверняка потерять
/// намерение по дороге.
///
/// СНАЧАЛА ОБЪЯСНЕНИЕ, ПОТОМ ПОЛЕ. Окно, которое сразу просит код, выглядит
/// как требование заплатить. Сначала надо сказать, что происходит и что
/// текстом писать можно по-прежнему.
class OknoPromokoda extends StatefulWidget {
  const OknoPromokoda({super.key, required this.dostup});

  final DostupKVlozheniyam dostup;

  /// Открыть окно. Возвращает true, если код приняли.
  static Future<bool> pokazat(
    BuildContext context,
    DostupKVlozheniyam dostup,
  ) async {
    final itog = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => OknoPromokoda(dostup: dostup),
    );

    return itog == true;
  }

  @override
  State<OknoPromokoda> createState() => _OknoPromokodaState();
}

class _OknoPromokodaState extends State<OknoPromokoda> {
  /*
   * КОНТРОЛЛЕР ЖИВЁТ В STATE И УНИЧТОЖАЕТСЯ В dispose. Созданный в build,
   * он теряет набранное при каждой перерисовке, а не уничтоженный роняет
   * приложение после закрытия окна. Обжигались на этом.
   */
  final TextEditingController _pole = TextEditingController();

  bool _otpravlyaem = false;

  String? _oshibka;

  @override
  void dispose() {
    _pole.dispose();
    super.dispose();
  }

  bool get _netMesta => widget.dostup.prichina == 'net_mesta';

  String get _zagolovok {
    if (_netMesta) return 'Место для файлов закончилось';

    // В сборке для Google Play заголовок не намекает на оплату.
    return kGooglePlayBuild ? 'Вложения включаются промокодом'
        : 'Вложения не подключены';
  }

  String get _obyasnenie {
    if (_netMesta) {
      /*
       * ЧЕСТНО ПРО ОГРАНИЧЕНИЕ. Код с тем же объёмом ничего не изменит:
       * занятое место никуда не денется. Умолчать значит получить человека,
       * который ввёл код и пришёл ругаться, что ничего не заработало.
       */
      return 'Фотографии и файлы из этой переписки заняли весь объём. '
          'Текстом писать можно по-прежнему. Промокод поможет, только если '
          'в нём объём больше нынешнего.';
    }

    /*
     * В СБОРКЕ ДЛЯ GOOGLE PLAY НИ СЛОВА ПРО ОПЛАТУ (просьба Александра
     * 30.12.2026). Окна покупки в приложении нет, включается промокодом,
     * и текст должен говорить ровно это. Упоминание «подключивших
     * возможность» читается как покупка и тянет за собой вопрос
     * проверяющего, почему она не через биллинг Google.
     */
    if (kGooglePlayBuild) {
      return 'Фотографии, файлы и голосовые включаются промокодом. '
          'Текстом писать можно всегда. Введите код, если он у вас есть.';
    }

    return 'Фотографии, файлы и голосовые работают в переписках с компаниями, '
        'подключившими эту возможность. Текстом писать можно всегда. '
        'Если у вас есть промокод, введите его здесь.';
  }

  Future<void> _vklyuchit() async {
    final kod = _pole.text.trim();

    if (kod.isEmpty) {
      setState(() => _oshibka = 'Введите код.');

      return;
    }

    setState(() {
      _otpravlyaem = true;
      _oshibka = null;
    });

    try {
      final soobshchenie = await VlozheniyaApi.promokod(kod);

      if (!mounted) return;

      /*
       * МЕССЕНДЖЕР БЕРЁМ ДО ЗАКРЫТИЯ ОКНА. После `pop` этот виджет снят, и
       * обращение к его контексту роняет приложение. А сам мессенджер
       * принадлежит экрану под окном и остаётся жив.
       */
      final messenger = ScaffoldMessenger.of(context);

      Navigator.of(context).pop(true);

      messenger.showSnackBar(SnackBar(content: Text(soobshchenie)));
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _otpravlyaem = false;

        /*
         * ОДИН ОТВЕТ НА ВСЕ СЛУЧАИ, как и на сервере: не найден, уже
         * использован, просрочен. Разные ответы позволяли бы подбирать
         * коды, проверяя, какой существует.
         */
        _oshibka = 'Код не найден или уже использован.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      // Поднимаем над клавиатурой: иначе поле ввода окажется под ней.
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Container(
        decoration: const BoxDecoration(
          color: formBackground,
          borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),

              const SizedBox(height: 16),

              Text(
                _zagolovok,
                style: const TextStyle(
                  color: textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),

              const SizedBox(height: 8),

              Text(
                _obyasnenie,
                style: const TextStyle(
                  color: textSecondary,
                  fontSize: 13,
                  height: 1.4,
                ),
              ),

              const SizedBox(height: 16),

              TextField(
                controller: _pole,
                enabled: !_otpravlyaem,
                autocorrect: false,
                enableSuggestions: false,
                textCapitalization: TextCapitalization.characters,
                inputFormatters: [
                  // Коды мы выдаём только заглавными: человек наберёт
                  // строчными, и пусть это не будет его проблемой.
                  TextInputFormatter.withFunction(
                    (staroe, novoe) => novoe.copyWith(
                      text: novoe.text.toUpperCase(),
                    ),
                  ),
                  LengthLimitingTextInputFormatter(32),
                ],
                style: const TextStyle(color: textPrimary, fontSize: 16),
                decoration: InputDecoration(
                  hintText: 'Промокод',
                  hintStyle: const TextStyle(color: Colors.white38),
                  errorText: _oshibka,
                  filled: true,
                  fillColor: Colors.black26,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide.none,
                  ),
                ),
                onSubmitted: (_) => _otpravlyaem ? null : _vklyuchit(),
              ),

              const SizedBox(height: 12),

              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: activeIconColor,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  onPressed: _otpravlyaem ? null : _vklyuchit,
                  child: _otpravlyaem
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text(
                          'Включить',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                ),
              ),

              const SizedBox(height: 8),

              Center(
                child: TextButton(
                  onPressed: _otpravlyaem
                      ? null
                      : () => Navigator.of(context).pop(false),
                  child: const Text(
                    'Не сейчас',
                    style: TextStyle(color: textSecondary),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
