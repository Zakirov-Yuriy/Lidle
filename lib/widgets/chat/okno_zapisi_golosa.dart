// ============================================================
//  "Окно записи голосового сообщения"
// ============================================================

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:lidle/constants.dart';
import 'package:lidle/core/logger.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';

/// Готовая запись: где лежит файл и сколько он длится.
class ZapisGolosa {
  final String put;
  final int sekund;

  const ZapisGolosa({required this.put, required this.sekund});
}

/// Запись голосового сообщения отдельным окном.
///
/// ОКНО БОЛЬШЕ НЕ ОТКРЫВАЕТСЯ (решение Анны 30.12.2026). Запись переехала
/// на удержание кнопки микрофона, как в Телеграме, см.
/// `widgets/chat/knopka_mikrofona.dart`. Файл оставлен ради класса
/// `ZapisGolosa` выше, которым пользуется новая кнопка, и на случай, если
/// к окну придётся вернуться.
///
/// ДЛИТЕЛЬНОСТЬ СЧИТАЕМ МЫ, а не сервер: у него нет разборщика звука, а
/// гадать по размеру файла значит показывать собеседнику неправду.
class OknoZapisiGolosa extends StatefulWidget {
  const OknoZapisiGolosa({super.key});

  /// Открыть окно. Возвращает запись или null, если передумали.
  static Future<ZapisGolosa?> pokazat(BuildContext context) {
    return showModalBottomSheet<ZapisGolosa>(
      context: context,
      backgroundColor: Colors.transparent,
      isDismissible: false,
      // Смахнуть вниз нельзя: запись бы осталась идти, а человек решил бы,
      // что отменил её.
      enableDrag: false,
      builder: (_) => const OknoZapisiGolosa(),
    );
  }

  @override
  State<OknoZapisiGolosa> createState() => _OknoZapisiGolosaState();
}

class _OknoZapisiGolosaState extends State<OknoZapisiGolosa> {
  final AudioRecorder _pisec = AudioRecorder();

  Timer? _chasy;

  int _sekund = 0;

  bool _idet = false;
  bool _otkazano = false;

  /// Где лежит записанное. Пусто, пока запись не остановлена.
  String? _gotovyyFayl;

  /// Предел длительности.
  ///
  /// Десять минут это и предел сервера, и здравый смысл: голосовое на
  /// полчаса никто не слушает.
  static const int _predelSekund = 600;

  @override
  void initState() {
    super.initState();
    _nachat();
  }

  @override
  void dispose() {
    _chasy?.cancel();

    /*
     * ОСТАНАВЛИВАЕМ ЗАПИСЬ ПРИ ЗАКРЫТИИ. Иначе микрофон остаётся занятым,
     * и в телефоне висит значок записи, хотя окна уже нет.
     */
    _pisec.dispose();

    super.dispose();
  }

  Future<void> _nachat() async {
    final razresheno = await Permission.microphone.request();

    if (!razresheno.isGranted) {
      if (mounted) setState(() => _otkazano = true);

      return;
    }

    try {
      final papka = await getTemporaryDirectory();

      final put =
          '${papka.path}/golos_${DateTime.now().millisecondsSinceEpoch}.m4a';

      await _pisec.start(
        // AAC в контейнере m4a: его понимают и телефоны, и браузеры, и
        // весит он в разы меньше несжатого звука.
        const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 64000),
        path: put,
      );

      if (!mounted) return;

      setState(() => _idet = true);

      _chasy = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;

        setState(() => _sekund++);

        if (_sekund >= _predelSekund) _ostanovit();
      });
    } catch (e) {
      log.e('Голос: не начали запись, $e');

      if (mounted) setState(() => _otkazano = true);
    }
  }

  Future<void> _ostanovit() async {
    _chasy?.cancel();

    try {
      final put = await _pisec.stop();

      if (!mounted) return;

      setState(() {
        _idet = false;
        _gotovyyFayl = put;
      });
    } catch (e) {
      log.e('Голос: не остановили запись, $e');
    }
  }

  Future<void> _otmenit() async {
    _chasy?.cancel();

    try {
      final put = await _pisec.stop();

      // Подчищаем за собой: запись никому не нужна, и оставлять её в
      // памяти телефона незачем.
      if (put != null) {
        final f = File(put);

        if (await f.exists()) await f.delete();
      }
    } catch (e) {
      log.e('Голос: не отменили запись, $e');
    }

    if (mounted) Navigator.of(context).pop();
  }

  String get _vremya {
    final minut = _sekund ~/ 60;
    final ostatok = _sekund % 60;

    return '$minut:${ostatok.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: formBackground,
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_otkazano) ...[
              const Text(
                'Нужен доступ к микрофону',
                style: TextStyle(color: textPrimary, fontSize: 16),
              ),
              const SizedBox(height: 8),
              const Text(
                'Разрешите запись звука в настройках телефона, тогда можно будет '
                'отправлять голосовые сообщения.',
                textAlign: TextAlign.center,
                style: TextStyle(color: textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 16),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Понятно'),
              ),
            ] else ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    _idet ? Icons.mic : Icons.mic_off,
                    color: _idet ? Colors.redAccent : Colors.white54,
                    size: 22,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _vremya,
                    style: const TextStyle(
                      color: textPrimary,
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 6),

              Text(
                _idet ? 'Идёт запись' : 'Запись готова',
                style: const TextStyle(color: textSecondary, fontSize: 13),
              ),

              const SizedBox(height: 16),

              Row(
                children: [
                  Expanded(
                    child: TextButton(
                      onPressed: _otmenit,
                      child: const Text(
                        'Отмена',
                        style: TextStyle(color: textSecondary),
                      ),
                    ),
                  ),
                  Expanded(
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: activeIconColor,
                      ),
                      onPressed: _idet
                          ? _ostanovit
                          : () {
                              final put = _gotovyyFayl;

                              if (put == null || _sekund < 1) {
                                Navigator.of(context).pop();

                                return;
                              }

                              Navigator.of(context).pop(
                                ZapisGolosa(put: put, sekund: _sekund),
                              );
                            },
                      child: Text(
                        _idet ? 'Остановить' : 'Отправить',
                        style: const TextStyle(color: Colors.white),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
