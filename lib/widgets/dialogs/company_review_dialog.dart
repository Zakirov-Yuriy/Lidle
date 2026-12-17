// ============================================================
//  "Диалог отзыва на компанию (продавца)"
//  Открывается по тапу на звезду в блоке «Оставить оценку продавцу».
//  Оценка (1..5 звёзд) + текст. Шлёт POST /companies/{id}/reviews.
// ============================================================

import 'package:flutter/material.dart';
import 'package:lidle/constants.dart';
import 'package:lidle/services/api_service.dart';
import 'package:lidle/services/podpis_avtora.dart';
import 'package:lidle/widgets/common/vybor_podpisi.dart';

/// Показать диалог отзыва на компанию. Возвращает true, если отзыв отправлен.
/// [initialRating] — звезда, на которую нажал пользователь (1..5).
Future<bool?> showCompanyReviewDialog({
  required BuildContext context,
  required int companyId,
  required String title,
  int initialRating = 0,
  String? token,
}) {
  return showDialog<bool>(
    context: context,
    builder: (_) => CompanyReviewDialog(
      companyId: companyId,
      title: title,
      initialRating: initialRating,
      token: token,
    ),
  );
}

class CompanyReviewDialog extends StatefulWidget {
  /// Id компании (= id пользователя-продавца).
  final int companyId;

  /// Название продавца/компании для заголовка «Отзыв на …».
  final String title;

  /// Начальная оценка (звезда, на которую нажали).
  final int initialRating;

  /// Токен авторизации (отзыв требует регистрации).
  final String? token;

  const CompanyReviewDialog({
    super.key,
    required this.companyId,
    required this.title,
    this.initialRating = 0,
    this.token,
  });

  @override
  State<CompanyReviewDialog> createState() => _CompanyReviewDialogState();
}

class _CompanyReviewDialogState extends State<CompanyReviewDialog> {
  late int _rating =
      widget.initialRating < 0 ? 0 : (widget.initialRating > 5 ? 5 : widget.initialRating);
  final TextEditingController _controller = TextEditingController();
  bool _submitting = false;

  /// Чем подписать: собой или компанией. Начинаем с прошлого выбора
  /// (17.12.2026).
  bool _otKompanii = PodpisAvtora.vybor;


  /// Фирменный синий, как у остальных кнопок приложения (17.12.2026).
  /// До этого здесь был свой зелёный, и окно отзыва выбивалось из общего вида.
  static const _accent = activeIconColor;
  static const _star = Color(0xFFF5B301);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_rating == 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Поставьте оценку')),
      );
      return;
    }

    setState(() => _submitting = true);

    final error = await ApiService.submitCompanyReview(
      widget.companyId,
      rating: _rating,
      comment: _controller.text,
      token: widget.token,
      otKompanii: _otKompanii,
    );

    if (!mounted) return;
    setState(() => _submitting = false);

    if (error == null) {
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop(true);
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Спасибо за отзыв!'),
          backgroundColor: Colors.green,
        ),
      );
    } else {
      // Причина от бэка целиком, диалог остаётся открытым — текст можно
      // поправить и отправить снова.
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error),
          backgroundColor: Colors.red,
          duration: const Duration(seconds: 6),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: primaryBackground,
      insetPadding: const EdgeInsets.symmetric(horizontal: 30, vertical: 40),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Заголовок
            Text(
              'Отзыв на ${widget.title}',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 17,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 18),

            // Оценка
            const Text(
              'Оставить оценку',
              style: TextStyle(color: Colors.white70, fontSize: 14),
            ),
            const SizedBox(height: 8),
            Row(
              children: List.generate(5, (i) {
                final value = i + 1;
                return GestureDetector(
                  onTap: _submitting
                      ? null
                      : () => setState(() => _rating = value),
                  behavior: HitTestBehavior.opaque,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 6.0),
                    child: Icon(
                      value <= _rating ? Icons.star : Icons.star_border,
                      color: _star,
                      size: 34,
                    ),
                  ),
                );
              }),
            ),
            const SizedBox(height: 18),

            // Текст отзыва
            const Text(
              'Ваш отзыв о продавце',
              style: TextStyle(color: Colors.white70, fontSize: 14),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _controller,
              enabled: !_submitting,
              maxLines: 3,
              maxLength: 400,
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                hintText: 'Расскажите о работе с продавцом',
                hintStyle: const TextStyle(color: Colors.white38),
                helperText: 'Без телефонов и ссылок, до 400 знаков',
                helperStyle: const TextStyle(color: Colors.white38, fontSize: 12),
                filled: true,
                fillColor: formBackground,
                counterText: '',
                contentPadding: const EdgeInsets.all(12),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 16),

            VyborPodpisi(
              otKompanii: _otKompanii,
              onChanged: _submitting
                  ? null
                  : (znachenie) {
                      setState(() => _otKompanii = znachenie);
                      PodpisAvtora.zapomnitVybor(znachenie);
                    },
            ),

            // Кнопки
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed:
                      _submitting ? null : () => Navigator.of(context).pop(false),
                  child: const Text(
                    'Отмена',
                    style: TextStyle(color: Colors.white54),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: _submitting ? null : _submit,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _accent,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: _submitting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2,
                          ),
                        )
                      : const Text(
                          'Отправить',
                          style: TextStyle(color: Colors.white),
                        ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
