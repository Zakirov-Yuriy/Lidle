// ============================================================
// Экран «Какие товары возит эта служба» (задача 119, 14.12.2026).
// ============================================================
//
// Продавец нажал СДЭК на экране доставки и попал сюда: список всех позиций
// витрины с галочками. Отметил те, что возит СДЭК, сохранил.
//
// ПУСТОЙ ВЫБОР ЗНАЧИТ «НЕ ВОЗИМ». Решение заказчика от 14.12.2026: если у
// товара не отмечено ни одной службы, покупателю доставка службой не
// предлагается вовсе. Это не то же самое, что «везём чем угодно».
//
// Галочки той же службы есть и в карточке самой позиции. Два места
// сознательно: здесь удобно разметить сразу всю витрину, там — заполнить
// одну вещь, не выходя из её формы.

import 'package:flutter/material.dart';
import 'package:lidle/constants.dart';
import 'package:lidle/core/logger.dart';
import 'package:lidle/services/api/products_delivery_api.dart';
import 'package:lidle/widgets/components/header.dart';

class ProductDeliveryProvidersScreen extends StatefulWidget {
  const ProductDeliveryProvidersScreen({
    super.key,
    required this.publicationId,
    required this.providerKey,
    required this.providerTitle,
  });

  final int publicationId;

  /// Ключ службы: cdek, yandex, ozon, dellin.
  final String providerKey;

  final String providerTitle;

  @override
  State<ProductDeliveryProvidersScreen> createState() =>
      _ProductDeliveryProvidersScreenState();
}

class _ProductDeliveryProvidersScreenState
    extends State<ProductDeliveryProvidersScreen> {
  static const bgColor = Color(0xFF1D2835);
  static const formBackground = Color(0xFF243241);
  static const textMuted = Colors.white54;

  List<DeliveryProviderProduct> _products = const [];

  /// Отмеченные позиции. Держим номера, а не объекты: после сохранения
  /// список перечитывается, и объекты становятся новыми.
  final Set<int> _vybrano = {};

  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final page = await ProductsDeliveryApi.providers(widget.publicationId);

      if (!mounted) return;

      setState(() {
        _products = page.products;
        _vybrano
          ..clear()
          ..addAll(
            page.products
                .where((p) => p.providers.contains(widget.providerKey))
                .map((p) => p.id),
          );
        _loading = false;
      });
    } catch (e) {
      log.d('Не удалось загрузить позиции для служб доставки: $e');

      if (!mounted) return;

      setState(() {
        _error = 'Не удалось загрузить товары';
        _loading = false;
      });
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);

    try {
      await ProductsDeliveryApi.setProvider(
        publicationId: widget.publicationId,
        provider: widget.providerKey,
        productIds: _vybrano.toList(),
      );

      if (!mounted) return;

      Navigator.pop(context, true);
    } catch (e) {
      log.d('Не удалось сохранить службу у позиций: $e');

      if (!mounted) return;

      setState(() => _saving = false);

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Не удалось сохранить, попробуйте ещё раз')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: bgColor,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(bottom: 10, right: 23, top: 20),
              child: Row(children: [Header()]),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 25),
              child: GestureDetector(
                onTap: () => Navigator.pop(context),
                child: const Row(
                  children: [
                    Icon(Icons.arrow_back_ios,
                        color: activeIconColor, size: 16),
                    Text(
                      'Назад',
                      style: TextStyle(
                        color: activeIconColor,
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(left: 25, right: 25, top: 7),
              child: Text(
                widget.providerTitle,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
            ),
            const Padding(
              padding: EdgeInsets.only(left: 25, right: 25, top: 6),
              child: Text(
                'Отметьте товары, которые возит эта служба. Без отметки '
                'доставка этой службой покупателю не предлагается.',
                style: TextStyle(color: textMuted, fontSize: 13),
              ),
            ),
            const SizedBox(height: 14),
            Expanded(child: _body()),
            _bottom(),
          ],
        ),
      ),
    );
  }

  Widget _body() {
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(color: activeIconColor),
      );
    }

    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!, style: const TextStyle(color: Colors.white70)),
            const SizedBox(height: 12),
            TextButton(
              onPressed: () {
                setState(() {
                  _loading = true;
                  _error = null;
                });
                _load();
              },
              child: const Text(
                'Повторить',
                style: TextStyle(color: activeIconColor),
              ),
            ),
          ],
        ),
      );
    }

    if (_products.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(horizontal: 25),
        child: Text(
          'В этой витрине пока нет товаров. Заведите товар, и его можно '
          'будет отметить.',
          style: TextStyle(color: textMuted, fontSize: 14),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 25),
      itemCount: _products.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) => _tile(_products[index]),
    );
  }

  Widget _tile(DeliveryProviderProduct product) {
    final otmechen = _vybrano.contains(product.id);

    return GestureDetector(
      onTap: () {
        setState(() {
          if (otmechen) {
            _vybrano.remove(product.id);
          } else {
            _vybrano.add(product.id);
          }
        });
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: formBackground,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    product.name.isEmpty ? 'Без названия' : product.name,
                    style: const TextStyle(color: Colors.white, fontSize: 14),
                  ),
                  if (product.price != null && product.price!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      product.price!,
                      style: const TextStyle(color: textMuted, fontSize: 12),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            Icon(
              otmechen ? Icons.check_box : Icons.check_box_outline_blank,
              color: otmechen ? activeIconColor : Colors.white38,
              size: 24,
            ),
          ],
        ),
      ),
    );
  }

  Widget _bottom() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(25, 12, 25, 20),
      child: SizedBox(
        width: double.infinity,
        height: 48,
        child: ElevatedButton(
          onPressed: _saving || _loading ? null : _save,
          style: ElevatedButton.styleFrom(
            backgroundColor: activeIconColor,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          child: Text(
            _saving ? 'Сохраняем…' : 'Сохранить',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}
