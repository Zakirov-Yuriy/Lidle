// ============================================================
//  "Вложение внутри сообщения"
// ============================================================

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:lidle/constants.dart';
import 'package:lidle/core/logger.dart';
import 'package:lidle/services/api/vlozheniya_api.dart';
import 'package:url_launcher/url_launcher.dart';

/// Вложения внутри пузыря сообщения (задача 133, пункт 4, 30.12.2026).
///
/// ТРИ ВИДА, ТРИ ВИДА ПОКАЗА. Фотография показывается картинкой, её можно
/// открыть во весь экран. Файл строкой с именем и размером: человеку надо
/// решить, качать ли его по мобильной связи. Голосовое проигрывателем.
///
/// ФОТОГРАФИИ СТАВИМ СЕТКОЙ, если их несколько. Пачка снимков про один
/// товар это одно высказывание, и показывать их столбиком во весь пузырь
/// значит растянуть переписку на экран.
class VlozheniyaSoobshcheniya extends StatelessWidget {
  const VlozheniyaSoobshcheniya({super.key, required this.vlozheniya});

  final List<VlozhenieChata> vlozheniya;

  @override
  Widget build(BuildContext context) {
    if (vlozheniya.isEmpty) return const SizedBox.shrink();

    final kartinki = vlozheniya.where((v) => v.izobrazhenie).toList();
    final ostalnye = vlozheniya.where((v) => !v.izobrazhenie).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (kartinki.isNotEmpty) _Kartinki(kartinki: kartinki),
        for (final v in ostalnye)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: v.golos ? _Golos(vlozhenie: v) : _Fayl(vlozhenie: v),
          ),
      ],
    );
  }
}

/// Фотографии: одна во всю ширину, несколько сеткой.
class _Kartinki extends StatelessWidget {
  const _Kartinki({required this.kartinki});

  final List<VlozhenieChata> kartinki;

  @override
  Widget build(BuildContext context) {
    if (kartinki.length == 1) {
      // Та же причина: внутри `IntrinsicWidth` ширину надо назвать явно,
      // иначе `double.infinity` ниже превращается в бесконечность и
      // роняет построение.
      return SizedBox(
        width: 266,
        child: _odna(context, kartinki.first, vysota: 180),
      );
    }

    /*
     * ШИРИНА ЗАДАНА ЯВНО, И ЭТО НЕ ПРИДИРКА К КРАСОТЕ.
     *
     * Пузырь сообщения обёрнут в `IntrinsicWidth`: он берёт ширину самого
     * широкого ребёнка, чтобы короткое «ок» не растягивалось во весь
     * экран. А `Wrap` своей ширины назвать не умеет и на такой вопрос
     * отвечает исключением. Падает при этом не одна картинка, а разом всё
     * построение ленты: переписка открывается пустой.
     *
     * `SizedBox` с заданной шириной отвечает за себя сам и ребёнка не
     * спрашивает, поэтому `Wrap` внутри него безопасен.
     *
     * 266 это три картинки по 86 и два промежутка по 4.
     */
    return SizedBox(
      width: 266,
      child: Wrap(
        spacing: 4,
        runSpacing: 4,
        children: [
          for (final k in kartinki)
            SizedBox(width: 86, height: 86, child: _odna(context, k)),
        ],
      ),
    );
  }

  Widget _odna(BuildContext context, VlozhenieChata v, {double? vysota}) {
    return GestureDetector(
      onTap: () => _otkrytVoVesEkran(context, v),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image.network(
          v.url,
          height: vysota,
          width: vysota == null ? null : double.infinity,
          fit: BoxFit.cover,
          // Пока картинка едет, место под неё уже занято: иначе переписка
          // прыгает, когда снимок догружается.
          loadingBuilder: (_, child, progress) {
            if (progress == null) return child;

            return Container(
              height: vysota ?? 86,
              width: double.infinity,
              color: Colors.black26,
              child: const Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            );
          },
          errorBuilder: (_, __, ___) => Container(
            height: vysota ?? 86,
            width: double.infinity,
            color: Colors.black26,
            child: const Icon(Icons.broken_image, color: Colors.white38),
          ),
        ),
      ),
    );
  }

  /// Открыть снимок во весь экран.
  void _otkrytVoVesEkran(BuildContext context, VlozhenieChata v) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
          ),
          body: Center(
            // Можно приблизить: разглядеть шов на обивке иначе нельзя.
            child: InteractiveViewer(
              maxScale: 4,
              child: Image.network(v.url),
            ),
          ),
        ),
      ),
    );
  }
}

/// Файл: имя, размер и переход к скачиванию.
class _Fayl extends StatelessWidget {
  const _Fayl({required this.vlozhenie});

  final VlozhenieChata vlozhenie;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () async {
        try {
          /*
           * ОТКРЫВАЕМ СНАРУЖИ, а не внутри приложения: читалки для
           * документов у нас нет, а браузер и системные программы умеют и
           * показать, и сохранить.
           */
          await launchUrl(
            Uri.parse(vlozhenie.url),
            mode: LaunchMode.externalApplication,
          );
        } catch (e) {
          log.e('Вложения: не открыли файл, $e');
        }
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.black26,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.insert_drive_file_outlined,
                size: 20, color: Colors.white70),
            const SizedBox(width: 8),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    vlozhenie.imya ?? 'Файл',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                  ),
                  if (vlozhenie.razmerStrokoy.isNotEmpty)
                    Text(
                      vlozhenie.razmerStrokoy,
                      style: const TextStyle(
                        color: Colors.white54,
                        fontSize: 11,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Голосовое: кнопка и длительность.
class _Golos extends StatefulWidget {
  const _Golos({required this.vlozhenie});

  final VlozhenieChata vlozhenie;

  @override
  State<_Golos> createState() => _GolosState();
}

class _GolosState extends State<_Golos> {
  /*
   * ПРОИГРЫВАТЕЛЬ ЖИВЁТ В STATE И УНИЧТОЖАЕТСЯ В dispose. Оставленный
   * после закрытия экрана, он продолжает играть в пустоту: человек вышел
   * из переписки, а голос звучит.
   */
  final AudioPlayer _igrok = AudioPlayer();

  bool _igraet = false;

  @override
  void initState() {
    super.initState();

    // Доиграло до конца: возвращаем кнопку в исходное.
    _igrok.onPlayerComplete.listen((_) {
      if (mounted) setState(() => _igraet = false);
    });
  }

  @override
  void dispose() {
    _igrok.dispose();
    super.dispose();
  }

  Future<void> _nazhali() async {
    try {
      if (_igraet) {
        await _igrok.pause();

        if (mounted) setState(() => _igraet = false);

        return;
      }

      await _igrok.play(UrlSource(widget.vlozhenie.url));

      if (mounted) setState(() => _igraet = true);
    } catch (e) {
      log.e('Вложения: не проиграли голосовое, $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _nazhali,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.black26,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              _igraet ? Icons.pause_circle_filled : Icons.play_circle_fill,
              size: 28,
              color: activeIconColor,
            ),
            const SizedBox(width: 8),
            const Icon(Icons.graphic_eq, size: 18, color: Colors.white38),
            const SizedBox(width: 8),
            Text(
              widget.vlozhenie.dlitelnostStrokoy,
              style: const TextStyle(color: Colors.white, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}
