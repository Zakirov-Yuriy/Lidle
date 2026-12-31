// ============================================================
//  "Доступ к телефонной книге в настройках"
// ============================================================

import 'package:flutter/material.dart';
import 'package:lidle/services/telefonnaya_kniga.dart';
import 'package:permission_handler/permission_handler.dart';

/// Телефонная книга в настройках конфиденциальности (просьба Александра
/// 31.12.2026).
///
/// ЗАЧЕМ. Доступ к книге человек даёт один раз на экране приглашений, а
/// передумать может когда угодно. Искать, где это отключается, он пойдёт
/// именно в конфиденциальность, и не найти там ничего значит оставить его
/// с ощущением, что мы держим его книгу у себя.
///
/// А МЫ ЕЁ НЕ ДЕРЖИМ. Ни на сервере, ни на телефоне: номера читаются,
/// отправляются на сверку и забываются. Это прямо написано на экране,
/// потому что человеку важно не то, как у нас устроено, а то, что о нём
/// знают.
class BlokTelefonnoyKnigi extends StatefulWidget {
  const BlokTelefonnoyKnigi({super.key});

  @override
  State<BlokTelefonnoyKnigi> createState() => _BlokTelefonnoyKnigiState();
}

class _BlokTelefonnoyKnigiState extends State<BlokTelefonnoyKnigi> {
  bool _est = false;
  bool _zanyat = false;

  @override
  void initState() {
    super.initState();
    _obnovit();
  }

  Future<void> _obnovit() async {
    final est = await TelefonnayaKniga.estDostup();

    if (!mounted) return;

    setState(() => _est = est);
  }

  Future<void> _dat() async {
    setState(() => _zanyat = true);

    final dali = await TelefonnayaKniga.sprosit();

    if (!mounted) return;

    setState(() {
      _zanyat = false;
      _est = dali;
    });

    if (!dali) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Доступ не дали. Его можно включить в настройках телефона.',
          ),
        ),
      );
    }
  }

  Future<void> _otozvat() async {
    final soglasen = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: const Color(0xFF17212B),
        title: const Text(
          'Отозвать доступ?',
          style: TextStyle(color: Colors.white),
        ),
        content: const Text(
          'Мы забудем всё, что прочли из книги. На наших серверах её нет: '
          'номера сверяются и сразу забываются.\n\n'
          'Дальше откроются настройки телефона, где можно снять само '
          'разрешение. Сами снять его мы не можем, это делает только '
          'владелец телефона.',
          style: TextStyle(color: Colors.white70, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            // Белым, как везде в приложении: синяя кнопка рядом с красной
            // выглядит как третий выбор, которого нет.
            child: const Text('Не сейчас',
                style: TextStyle(color: Colors.white)),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text(
              'Отозвать',
              style: TextStyle(color: Colors.redAccent),
            ),
          ),
        ],
      ),
    );

    if (soglasen != true || !mounted) return;

    await TelefonnayaKniga.otozvat();

    if (!mounted) return;

    setState(() => _est = false);

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Готово. Прочитанное забыто.')),
    );

    /*
     * НАСТРОЙКИ ОТКРЫВАЕМ ПОСЛЕ, а не вместо. Человек нажал «Отозвать» и
     * должен увидеть, что это сработало у нас, прежде чем уходить
     * разбираться с системным разрешением.
     */
    await openAppSettings();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(25, 24, 25, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Телефонная книга',
            style: TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w400,
            ),
          ),

          const SizedBox(height: 8),

          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF1C2733),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      _est ? Icons.check_circle_outline : Icons.block,
                      size: 18,
                      color: _est ? Colors.greenAccent : Colors.white38,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _est ? 'Доступ открыт' : 'Доступа нет',
                      style: const TextStyle(color: Colors.white, fontSize: 15),
                    ),
                  ],
                ),

                const SizedBox(height: 10),

                const Text(
                  'Книга нужна, чтобы показать, кто из ваших знакомых уже '
                  'в ЛИДЛЕ, и позвать остальных. Номера сверяются и сразу '
                  'забываются: на наших серверах телефонная книга не '
                  'хранится.',
                  style: TextStyle(
                    color: Colors.white54,
                    fontSize: 13,
                    height: 1.4,
                  ),
                ),

                const SizedBox(height: 12),

                SizedBox(
                  width: double.infinity,
                  child: _zanyat
                      ? const Center(
                          child: Padding(
                            padding: EdgeInsets.all(8),
                            child: SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ),
                        )
                      : _est
                          ? SizedBox(
                              height: 44,
                              child: OutlinedButton(
                                // Та же форма, что у кнопок безопасности
                                // ниже: разные скругления на одном экране
                                // выглядят как две разные программы.
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.redAccent,
                                  side: const BorderSide(
                                      color: Colors.redAccent),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                                onPressed: _otozvat,
                                child: const Text('Отозвать доступ'),
                              ),
                            )
                          : SizedBox(
                              height: 44,
                              child: ElevatedButton(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF00A6FF),
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                                onPressed: _dat,
                                child: const Text('Разрешить доступ'),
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
}
