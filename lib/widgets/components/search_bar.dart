// ============================================================
//  "Панель поиска"
// ============================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:lidle/constants.dart';
import 'package:lidle/services/token_service.dart';
import 'package:lidle/widgets/components/custom_error_snackbar.dart';

class SearchBarWidget extends StatefulWidget {
  const SearchBarWidget({
    super.key,
    this.onMenuPressed,
    this.onSettingsPressed,
    this.onSearchChanged,
    this.onBarcodePressed,
  });

  final VoidCallback? onMenuPressed;

  final VoidCallback? onSettingsPressed;

  final ValueChanged<String>? onSearchChanged;

  /*
   * СКАНЕР ШТРИХ-КОДА (просьба Александра 31.12.2026).
   *
   * Человек стоит в настоящем магазине продавца и хочет заказать товар с
   * полки. Он наводит камеру на штрих-код, и товар попадает в корзину.
   *
   * Значок стоит здесь, рядом с фильтром, а не в корзине или в меню: в
   * магазине человек ищет товар, и ищет он его именно отсюда.
   */
  final VoidCallback? onBarcodePressed;

  @override
  State<SearchBarWidget> createState() => _SearchBarWidgetState();
}

class _SearchBarWidgetState extends State<SearchBarWidget> {
  final TextEditingController _searchController = TextEditingController();

  /*
   * ЖДЁМ, ПОКА ЧЕЛОВЕК ДОПЕЧАТАЕТ (14.12.2026).
   *
   * Было так: каждая буква тут же уходила в поиск, а поиск это три
   * запроса на сервер (объявления, товары, компании) и пересборка всего
   * списка. На слове «мариуполь» получалось девять таких заходов подряд.
   *
   * Приложение не успевало отвечать клавиатуре, та через две с половиной
   * секунды считала ввод потерянным и досылала набранное заново. В строке
   * оказывалось «мариупольмариуполь», и сервер честно искал эту
   * бессмыслицу. В логе это видно по строкам «Timeout waiting for IME».
   * Поймала Анна 14.12.2026.
   *
   * Теперь ждём 400 миллисекунд тишины и только тогда ищем. Очистку поля
   * пропускаем сразу: человек стёр слово и ждёт свою ленту обратно.
   */
  Timer? _pauza;

  void _vvod(String query) {
    _pauza?.cancel();

    if (query.trim().isEmpty) {
      widget.onSearchChanged?.call(query);

      return;
    }

    _pauza = Timer(const Duration(milliseconds: 400), () {
      if (!mounted) return;

      widget.onSearchChanged?.call(query);
    });
  }

  @override
  void dispose() {
    _pauza?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          GestureDetector(
            onTap: () {
              final token = TokenService.currentToken;
              if (token == null || token.isEmpty) {
                // ❌ Неавторизованный пользователь не может открыть меню
                SnackBarHelper.showAuthRequired(
                  context,
                  'Войдите в свой профиль или создайте новый, чтобы продолжить',
                );
                return;
              }
              
              // ✅ Авторизованный пользователь может открыть меню
              widget.onMenuPressed?.call();
            },
            child: const Icon(Icons.menu, color: textPrimary, size: 28),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Container(
              height: 48,
              padding: const EdgeInsets.symmetric(horizontal: 13),
              decoration: BoxDecoration(
                color: secondaryBackground,
                borderRadius: BorderRadius.circular(5),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _searchController,
                      style: const TextStyle(color: textPrimary, fontSize: 16),

                      decoration: InputDecoration(
                        hintText: searchPlaceholder,
                        hintStyle: const TextStyle(
                          color: textMuted,
                          fontSize: 16,
                        ),
                        border: InputBorder.none,
                        contentPadding: EdgeInsets.zero,
                      ),
                      onChanged: _vvod,
                    ),
                  ),
                  if (widget.onBarcodePressed != null) ...[
                    const SizedBox(width: 8),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: widget.onBarcodePressed,
                      child: const Padding(
                        // Поле для пальца шире самого значка: попасть в
                        // двадцать четыре точки между строкой ввода и
                        // фильтром иначе трудно.
                        padding: EdgeInsets.symmetric(horizontal: 2),
                        child: Icon(
                          Icons.qr_code_scanner,
                          color: textPrimary,
                          size: 24,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: widget.onSettingsPressed,
                    child: SvgPicture.asset(
                      settingsIconAsset,
                      height: 24,
                      width: 24,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
