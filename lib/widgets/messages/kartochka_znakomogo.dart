// ============================================================
//  "Знакомый из телефонной книги в списке переписок"
// ============================================================

import 'package:flutter/material.dart';
import 'package:lidle/constants.dart';
import 'package:lidle/services/telefonnaya_kniga.dart';

/// Знакомый из книги под списком переписок (просьба Александра 31.12.2026).
///
/// ЗАЧЕМ ОН ЗДЕСЬ. Человек открывает переписки, чтобы кому-то написать.
/// Если нужного собеседника в Лидле ещё нет, он упирается в пустоту и
/// уходит. Список знакомых прямо здесь отвечает на тот же вопрос: вот
/// кому можно написать сейчас, а вот кого можно позвать.
///
/// УДЕРЖАНИЕ УБИРАЕТ ЗАПИСЬ НАВСЕГДА (решение Анны 31.12.2026). В книге
/// лежат шиномонтаж, доставка и бывшие коллеги, и видеть их среди
/// переписок человек не обязан.
class KartochkaZnakomogo extends StatelessWidget {
  const KartochkaZnakomogo({
    super.key,
    required this.zapis,
    required this.naPriglashenie,
    required this.naPerepisku,
    required this.naUdalenie,
  });

  final ZapisKnigi zapis;

  /// Нажали «Пригласить» у того, кого в Лидле нет.
  final VoidCallback naPriglashenie;

  /// Нажали на того, кто уже в Лидле: открываем переписку.
  final VoidCallback naPerepisku;

  /// Удержали: убрать из списка.
  final VoidCallback naUdalenie;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: zapis.vLidle ? naPerepisku : naPriglashenie,
      onLongPress: naUdalenie,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white12,
              ),
              clipBehavior: Clip.antiAlias,
              child: zapis.avatar != null && zapis.avatar!.isNotEmpty
                  ? Image.network(
                      zapis.avatar!,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const Icon(
                        Icons.person,
                        color: Colors.white38,
                      ),
                    )
                  : const Icon(Icons.person, color: Colors.white38),
            ),

            const SizedBox(width: 12),

            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    zapis.podpis,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: textPrimary,
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    /*
                     * У ТОГО, КТО В ЛИДЛЕ, ПОКАЗЫВАЕМ ИМЯ ИЗ КНИГИ. Он
                     * записан там так, как человек привык его звать, и
                     * это помогает узнать знакомого под незнакомым ником.
                     * У остальных показываем номер: по нему видно, тот ли
                     * это человек, кого собираешься позвать.
                     */
                    zapis.vLidle ? zapis.imya : zapis.nomer,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: textSecondary,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(width: 8),

            if (zapis.vLidle)
              const Icon(Icons.chat_bubble_outline,
                  size: 20, color: activeIconColor)
            else
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: activeIconColor,
                  side: const BorderSide(color: activeIconColor),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  minimumSize: const Size(0, 34),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: naPriglashenie,
                child: const Text('Пригласить', style: TextStyle(fontSize: 13)),
              ),
          ],
        ),
      ),
    );
  }
}
