// ============================================================
// Экран «Доставка службами» (задача 119, 14.12.2026).
// ============================================================
//
// Продавец нажал на службу на экране доставки и попал сюда. Здесь он видит
// ВСЕ службы, которые уже подключил, и галочками отмечает, какими из них
// возится товар. Покупатель потом выбирает из отмеченных.
//
// ОДИН ЭКРАН НА ВСЕ СЛУЖБЫ, а не свой на каждую (решение заказчика от
// 14.12.2026). Нажатие на СДЭК и на Яндекс открывает одно и то же: плодить
// одинаковые экраны и гонять по ним человека незачем.
//
// ГАЛОЧКИ СТАВЯТСЯ ТОВАРУ. Витрина обычно об одной-двух позициях, и тогда
// выбирать нечего. Если позиций больше, сверху появляется строка товара:
// переключил товар — увидел его службы. Уход с товара сохраняет то, что на
// нём отмечено, чтобы переключение ничего не теряло.
//
// ПУСТОЙ НАБОР ЗНАЧИТ «НЕ ВОЗИМ». Решение заказчика: без отметок доставка
// службой покупателю не предлагается вовсе.

import 'package:flutter/material.dart';
import 'package:lidle/constants.dart';
import 'package:lidle/core/logger.dart';
import 'package:lidle/services/api/products_cabinet_api.dart';
import 'package:lidle/services/api/products_delivery_api.dart';
import 'package:lidle/widgets/components/custom_checkbox.dart';
import 'package:lidle/widgets/components/header.dart';

class ProductDeliveryProvidersScreen extends StatefulWidget {
  const ProductDeliveryProvidersScreen({
    super.key,
    required this.publicationId,
  });

  final int publicationId;

  @override
  State<ProductDeliveryProvidersScreen> createState() =>
      _ProductDeliveryProvidersScreenState();
}

class _ProductDeliveryProvidersScreenState
    extends State<ProductDeliveryProvidersScreen> {
  static const bgColor = Color(0xFF1D2835);
  static const formBackground = Color(0xFF243241);

  List<DeliveryProviderChoice> _sluzhby = const [];
  List<DeliveryProviderProduct> _tovary = const [];

  /// Товар, службы которого сейчас на экране.
  int? _tovarId;

  /// Отмеченные службы текущего товара.
  final Set<String> _vybrano = <String>{};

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
        // Показываем только подключённые: отмечать службу, от которой нет
        // ключей, нечем, и покупателю она всё равно ничего не посчитает.
        _sluzhby = page.providers.where((s) => s.connected).toList();
        _tovary = page.products;
        _tovarId = page.products.isEmpty ? null : page.products.first.id;
        _postavitGalochki();
        _loading = false;
      });
    } catch (e) {
      log.d('Не удалось загрузить службы доставки позиций: $e');

      if (!mounted) return;

      setState(() {
        _error = 'Не удалось загрузить данные';
        _loading = false;
      });
    }
  }

  /// Подставить галочки текущего товара.
  void _postavitGalochki() {
    _vybrano.clear();

    for (final tovar in _tovary) {
      if (tovar.id != _tovarId) continue;

      _vybrano.addAll(tovar.providers);
    }
  }

  DeliveryProviderProduct? get _tovar {
    for (final tovar in _tovary) {
      if (tovar.id == _tovarId) return tovar;
    }

    return null;
  }

  /// Сохранить набор служб текущего товара.
  ///
  /// Возвращает true, если сохранилось. Сервер принимает набор целиком:
  /// снятая галочка иначе не передаётся.
  Future<bool> _sohranit({bool tiho = false}) async {
    final id = _tovarId;

    if (id == null) return false;

    if (!tiho) setState(() => _saving = true);

    try {
      await ProductsCabinetApi.updatePosition(
        id,
        deliveryProviders: _vybrano.toList(),
      );

      // Держим ответ у себя, чтобы переключение товаров показывало
      // сохранённое, а не прежнее.
      _tovary = _tovary
          .map((tovar) => tovar.id == id
              ? DeliveryProviderProduct(
                  id: tovar.id,
                  name: tovar.name,
                  image: tovar.image,
                  price: tovar.price,
                  providers: _vybrano.toList(),
                )
              : tovar)
          .toList();

      return true;
    } catch (e) {
      log.d('Не удалось сохранить службы у позиции: $e');

      if (mounted && !tiho) {
        setState(() => _saving = false);

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Не удалось сохранить, попробуйте ещё раз'),
          ),
        );
      }

      return false;
    }
  }

  Future<void> _sohranitIVyiti() async {
    final ok = await _sohranit();

    if (!mounted || !ok) return;

    Navigator.pop(context, true);
  }

  /// Выбор товара, когда позиций больше одной.
  Future<void> _vybratTovar() async {
    final vybor = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: formBackground,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
      ),
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Выберите товар',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: _tovary.length,
                itemBuilder: (context, index) {
                  final tovar = _tovary[index];

                  return ListTile(
                    title: Text(
                      tovar.name.isEmpty ? 'Без названия' : tovar.name,
                      style: const TextStyle(color: Colors.white),
                    ),
                    subtitle: Text(
                      tovar.providers.isEmpty
                          ? 'Службы не выбраны'
                          : 'Служб выбрано: ${tovar.providers.length}',
                      style: const TextStyle(color: textMuted, fontSize: 12),
                    ),
                    trailing: tovar.id == _tovarId
                        ? const Icon(Icons.check, color: activeIconColor)
                        : null,
                    onTap: () => Navigator.pop(context, tovar.id),
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );

    if (vybor == null || vybor == _tovarId) return;

    // Уходя с товара, сохраняем то, что на нём отмечено: иначе переключение
    // молча теряло бы галочки.
    await _sohranit(tiho: true);

    if (!mounted) return;

    setState(() {
      _tovarId = vybor;
      _postavitGalochki();
    });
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
            const Padding(
              padding: EdgeInsets.only(left: 25, right: 25, top: 7),
              child: Text(
                'Доставка службами',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
            ),
            const Padding(
              padding: EdgeInsets.only(left: 25, right: 25, top: 6),
              child: Text(
                'Отметьте, какими службами возится товар. Покупатель выберет '
                'из отмеченных. Без отметок доставка службой не предлагается.',
                style: TextStyle(color: textMuted, fontSize: 13),
              ),
            ),
            const SizedBox(height: 14),
            Expanded(child: _body()),
            if (!_loading && _error == null && _sluzhby.isNotEmpty) _bottom(),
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

    if (_tovary.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(horizontal: 25),
        child: Text(
          'В этой витрине пока нет товаров. Заведите товар, и ему можно будет '
          'выбрать службы доставки.',
          style: TextStyle(color: textMuted, fontSize: 14),
        ),
      );
    }

    if (_sluzhby.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 25),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'У вас пока не подключено ни одной службы доставки. Подключите '
              'свой договор, и службу можно будет выбрать товару.',
              style: TextStyle(color: textMuted, fontSize: 14),
            ),
            const SizedBox(height: 12),
            GestureDetector(
              onTap: () async {
                await Navigator.pushNamed(context, '/delivery_connections');

                if (!mounted) return;

                setState(() => _loading = true);
                await _load();
              },
              child: const Text(
                'Подключить службу',
                style: TextStyle(color: activeIconColor, fontSize: 14),
              ),
            ),
          ],
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 25),
      children: [
        // Строка товара нужна только там, где есть из чего выбирать.
        if (_tovary.length > 1) ...[
          const Text('Товар', style: TextStyle(color: textPrimary, fontSize: 15)),
          const SizedBox(height: 8),
          GestureDetector(
            onTap: _saving ? null : _vybratTovar,
            child: Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: formBackground,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _tovar?.name.isNotEmpty == true
                          ? _tovar!.name
                          : 'Выберите товар',
                      style: const TextStyle(
                          color: Colors.white, fontSize: 14),
                    ),
                  ),
                  const Text(
                    'Изменить',
                    style: TextStyle(color: activeIconColor, fontSize: 14),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
        ] else if (_tovar != null) ...[
          Text(
            _tovar!.name.isEmpty ? 'Без названия' : _tovar!.name,
            style: const TextStyle(color: Colors.white, fontSize: 14),
          ),
          const SizedBox(height: 16),
        ],
        for (final sluzhba in _sluzhby) _strokaSluzhby(sluzhba),
      ],
    );
  }

  Widget _strokaSluzhby(DeliveryProviderChoice sluzhba) {
    final otmechena = _vybrano.contains(sluzhba.key);

    // Подложки у строки нет сознательно: ряд выглядит так же, как на
    // экране «Добавить оплату», значок слева, название, галочка справа.
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _perekluchit(sluzhba.key),
        child: Row(
          children: [
            _znachok(sluzhba.key),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    sluzhba.title,
                    style: const TextStyle(color: Colors.white, fontSize: 14),
                  ),

                  // Ключи вставлены, но служба чего-то не досчиталась:
                  // честнее сказать это прямо, чем молча не считать её
                  // покупателю.
                  if (!sluzhba.ready) ...[
                    const SizedBox(height: 2),
                    const Text(
                      'Подключение не завершено',
                      style: TextStyle(color: textMuted, fontSize: 12),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            CustomCheckbox(
              value: otmechena,
              onChanged: (_) => _perekluchit(sluzhba.key),
            ),
          ],
        ),
      ),
    );
  }

  /*
   * ЗНАЧОК СЛУЖБЫ (задача 119, 14.12.2026).
   *
   * Лежит в приложении, как и значки способов оплаты: это оформление, и
   * гонять его по сети незачем. Имена файлов по ключу службы, поэтому
   * заменить рисунок можно, положив файл с тем же именем, без правки кода.
   *
   * Если файла нет или он не открылся, рисуем запасной значок: пустое место
   * в ряду выглядит как поломка экрана.
   */
  static const Map<String, String> _znachki = {
    'cdek': 'assets/payment/delivery_cdek.png',
    'yandex': 'assets/payment/delivery_yandex.png',
    'ozon': 'assets/payment/delivery_ozon.png',
    'dellin': 'assets/payment/delivery_dellin.png',
  };

  Widget _znachok(String key) {
    final put = _znachki[key];

    if (put == null) return _zapasnoyZnachok();

    // Логотипы квадратные, поэтому место под них тоже квадратное: иначе
    // один значок окажется крупнее соседнего и ряд поедет.
    return ClipRRect(
      // Тот же радиус, что у нашего чекбокса: в одной строке квадрат с
      // острыми углами рядом со скруглённой галочкой смотрится чужеродно.
      borderRadius: BorderRadius.circular(5),
      child: SizedBox(
        width: 28,
        height: 28,
        child: Image.asset(
          put,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => _zapasnoyZnachok(),
        ),
      ),
    );
  }

  Widget _zapasnoyZnachok() => Container(
        width: 28,
        height: 28,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: formBackground,
          borderRadius: BorderRadius.circular(5),
        ),
        child: const Icon(
          Icons.local_shipping_outlined,
          color: activeIconColor,
          size: 15,
        ),
      );

  void _perekluchit(String key) {
    setState(() {
      if (_vybrano.contains(key)) {
        _vybrano.remove(key);
      } else {
        _vybrano.add(key);
      }
    });
  }

  Widget _bottom() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(25, 12, 25, 20),
      child: SizedBox(
        width: double.infinity,
        height: 48,
        child: ElevatedButton(
          onPressed: _saving || _tovarId == null ? null : _sohranitIVyiti,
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
