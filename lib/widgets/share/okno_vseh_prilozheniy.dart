// ============================================================
//  "Окно со всеми приложениями телефона"
// ============================================================

import 'package:flutter/material.dart';
import 'package:lidle/constants.dart';
import 'package:lidle/services/vneshnie_prilozheniya.dart';

/// Все приложения, умеющие принять ссылку (просьба Александра 30.12.2026).
///
/// ЗАЧЕМ СВОЁ ОКНО, А НЕ СИСТЕМНОЕ. Кнопка «Ещё» открывала окно Android, и
/// человек проваливался из нашего приложения в чужое, нарисованное иначе.
/// Хуже того, он уже один раз выбирал, и второй выбор в другом оформлении
/// выглядит как сбой: будто первое окно не сработало.
///
/// ПОИСК ЕСТЬ, И ЭТО НЕ ИЗЛИШЕСТВО. На телефоне полсотни приложений,
/// принимающих текст. Искать нужное глазами по сетке дольше, чем набрать
/// три буквы.
class OknoVsehPrilozheniy extends StatefulWidget {
  const OknoVsehPrilozheniy({super.key, required this.prilozheniya});

  final List<VneshneePrilozhenie> prilozheniya;

  /// Открыть. Возвращает выбранное приложение или null.
  static Future<VneshneePrilozhenie?> pokazat(
    BuildContext context,
    List<VneshneePrilozhenie> prilozheniya,
  ) {
    return showModalBottomSheet<VneshneePrilozhenie>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => OknoVsehPrilozheniy(prilozheniya: prilozheniya),
    );
  }

  @override
  State<OknoVsehPrilozheniy> createState() => _OknoVsehPrilozheniyState();
}

class _OknoVsehPrilozheniyState extends State<OknoVsehPrilozheniy> {
  /// Контроллер держим в состоянии и уничтожаем в dispose: созданный в
  /// build теряет набранное при каждой перерисовке.
  final TextEditingController _pole = TextEditingController();

  String _iskat = '';

  @override
  void dispose() {
    _pole.dispose();
    super.dispose();
  }

  List<VneshneePrilozhenie> get _vidno {
    final zapros = _iskat.trim().toLowerCase();

    if (zapros.isEmpty) return widget.prilozheniya;

    return widget.prilozheniya
        .where((p) => p.podpis.toLowerCase().contains(zapros))
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final spisok = _vidno;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Container(
        decoration: const BoxDecoration(
          color: formBackground,
          borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
        ),
        // Высоту ограничиваем: окно на весь экран выглядит как переход на
        // другой экран, а человек всего лишь выбирает, куда отправить.
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.75,
        ),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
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

              const SizedBox(height: 14),

              const Text(
                'Куда отправить',
                style: TextStyle(
                  color: textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),

              const SizedBox(height: 12),

              TextField(
                controller: _pole,
                onChanged: (v) => setState(() => _iskat = v),
                style: const TextStyle(color: textPrimary, fontSize: 15),
                decoration: InputDecoration(
                  hintText: 'Поиск',
                  hintStyle: const TextStyle(color: Colors.white38),
                  prefixIcon: const Icon(Icons.search, color: Colors.white38),
                  filled: true,
                  fillColor: Colors.black26,
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),

              const SizedBox(height: 12),

              Flexible(
                child: spisok.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.symmetric(vertical: 32),
                        child: Center(
                          child: Text(
                            'Ничего не нашлось',
                            style: TextStyle(color: textSecondary),
                          ),
                        ),
                      )
                    : GridView.builder(
                        shrinkWrap: true,
                        padding: EdgeInsets.zero,
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 4,
                          mainAxisSpacing: 8,
                          crossAxisSpacing: 8,
                          // Высотой задаём клетку явно, а не пропорцией:
                          // подпись в две строки иначе не влезает и
                          // Flutter ругается переполнением.
                          mainAxisExtent: 96,
                        ),
                        itemCount: spisok.length,
                        itemBuilder: (_, i) {
                          final p = spisok[i];

                          return InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => Navigator.of(context).pop(p),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 52,
                                  height: 52,
                                  decoration: BoxDecoration(
                                    color: Colors.white12,
                                    borderRadius: BorderRadius.circular(26),
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: p.znachok != null
                                      ? Image.memory(p.znachok!, fit: BoxFit.cover)
                                      : const Icon(
                                          Icons.apps,
                                          color: Colors.white54,
                                        ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  p.podpis,
                                  maxLines: 2,
                                  textAlign: TextAlign.center,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 11,
                                    height: 1.2,
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
