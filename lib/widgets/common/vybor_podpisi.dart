// ============================================================
// "Чем подписать комментарий: собой или компанией"
// ============================================================
//
// Две строки с кружками, как обычный выбор одного из двух. Ставится в
// диалогах отзыва и ответа над кнопками (17.12.2026, просьба Александра).
//
// ЕСЛИ ПОДПИСЫВАТЬСЯ НЕЧЕМ, БЛОКА НЕТ ВОВСЕ. Выбор из одного варианта это не
// выбор, а лишняя строка на экране. Право решает сервер и присылает его в
// профиле, см. `PodpisAvtora`.

import 'package:flutter/material.dart';

import 'package:lidle/constants.dart';
import 'package:lidle/services/podpis_avtora.dart';

class VyborPodpisi extends StatelessWidget {
  /// Выбрано «от компании».
  final bool otKompanii;

  /// Null означает, что выбирать сейчас нельзя: идёт отправка.
  final ValueChanged<bool>? onChanged;

  /// Цвет отмеченного кружка. Фирменный синий, как у кнопок.
  final Color accent;

  const VyborPodpisi({
    super.key,
    required this.otKompanii,
    required this.onChanged,
    this.accent = activeIconColor,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: PodpisAvtora.mozhno,
      builder: (context, mozhno, _) {
        if (!mozhno) return const SizedBox.shrink();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Подписать',
              style: TextStyle(color: Colors.white70, fontSize: 14),
            ),
            const SizedBox(height: 8),
            _stroka(
              vybrano: !otKompanii,
              imya: PodpisAvtora.svoyoImya(),
              podpis: 'от себя',
              znachenie: false,
            ),
            const SizedBox(height: 4),
            _stroka(
              vybrano: otKompanii,
              imya: PodpisAvtora.nazvanie,
              podpis: 'от компании',
              znachenie: true,
            ),
            const SizedBox(height: 16),
          ],
        );
      },
    );
  }

  Widget _stroka({
    required bool vybrano,
    required String imya,
    required String podpis,
    required bool znachenie,
  }) {
    final dostupno = onChanged != null;

    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: dostupno ? () => onChanged!(znachenie) : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
        child: Row(
          children: [
            Icon(
              vybrano ? Icons.radio_button_checked : Icons.radio_button_off,
              size: 20,
              color: vybrano
                  ? (dostupno ? accent : accent.withValues(alpha: .5))
                  : Colors.white38,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    imya,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: dostupno ? Colors.white : Colors.white54,
                      fontSize: 14,
                    ),
                  ),
                  Text(
                    podpis,
                    style: const TextStyle(color: Colors.white38, fontSize: 12),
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
