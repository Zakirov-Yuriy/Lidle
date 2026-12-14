// ============================================================
// Экран «Добавить доставку» (макет 10.09.2026).
// ============================================================
//
// Повторяет экран групп товара: сверху название открытой группы, лента групп
// с обложками («Курьер»), ниже содержимое — способы доставки карточками с
// картинкой, названием и ценой «от».
//
// Так и задумано заказчиком: человек только что заводил товар точно таким же
// экраном, и второй раз объяснять ему, как это работает, не приходится.
//
// Доставка принадлежит публикации. Когда появится экран точки продаж, её
// можно будет поднять на уровень точки — экран от этого не изменится.

import 'package:flutter/material.dart';
import 'package:lidle/constants.dart';
import 'package:lidle/core/logger.dart';
import 'package:lidle/models/products/product_delivery.dart';
import 'package:lidle/models/products/product_publication.dart';
import 'package:lidle/pages/products/add_product/group_dialog.dart';
import 'package:lidle/pages/products/add_product/product_delivery_option_screen.dart';
import 'package:lidle/pages/products/add_product/product_delivery_providers_screen.dart';
import 'package:lidle/pages/products/add_product/product_review_screen.dart';
import 'package:lidle/pages/products/add_product/tile_grid.dart';
import 'package:lidle/services/api/products_delivery_api.dart';
import 'package:lidle/widgets/components/header.dart';

class ProductDeliveryScreen extends StatefulWidget {
  const ProductDeliveryScreen({
    super.key,
    required this.publication,
    this.openReview = true,
  });

  final ProductPublication publication;

  /// Куда ведёт «Сохранить»: на сводку публикации или назад.
  ///
  /// Со сводки сюда и приходят, и открывать её второй раз поверх себя же
  /// значит уложить в стопку две одинаковые страницы: кнопка «назад» потом
  /// проведёт человека по ним обеим.
  final bool openReview;

  @override
  State<ProductDeliveryScreen> createState() => _ProductDeliveryScreenState();
}

class _ProductDeliveryScreenState extends State<ProductDeliveryScreen> {
  PublicationDelivery _delivery = const PublicationDelivery();

  /// Какая группа раскрыта. Номер, а не объект: после обновления с сервера
  /// объекты новые, а выбор человека должен остаться прежним.
  int? _openGroupId;

  /// Службы доставки с признаком подключения (задача 119, 14.12.2026).
  List<DeliveryProviderChoice> _sluzhby = const [];

  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _reload();
    _zagruzitSluzhby();
  }

  Future<void> _reload() async {
    try {
      final fresh = await ProductsDeliveryApi.load(widget.publication.id);

      if (!mounted) return;

      setState(() {
        _delivery = fresh;
        _isLoading = false;

        final ids = fresh.groups.map((group) => group.id).toSet();

        if (_openGroupId == null || !ids.contains(_openGroupId)) {
          _openGroupId = fresh.groups.isEmpty ? null : fresh.groups.first.id;
        }
      });
    } catch (e) {
      log.e('Доставка не загрузилась: $e');

      if (mounted) setState(() => _isLoading = false);
    }
  }

  DeliveryGroup? get _openGroup {
    for (final group in _delivery.groups) {
      if (group.id == _openGroupId) return group;
    }

    return null;
  }

  /// Что показывать в содержимом: способы открытой группы, а если групп нет —
  /// те, что лежат без группы.
  List<DeliveryOption> get _visibleOptions =>
      _openGroup?.options ?? _delivery.ungrouped;

  // ── Группы ──────────────────────────────────────────────────────

  /// Завести группу: название и обложка одним диалогом.
  Future<void> _createGroup() async {
    final form = await showGroupDialog(context);

    if (form == null) return;

    try {
      final group = await ProductsDeliveryApi.createGroup(
        publicationId: widget.publication.id,
        name: form.name,
      );

      // Обложку грузим вторым запросом: у новой группы её некуда было
      // грузить, пока группы не было.
      if (form.photoPath != null) {
        await ProductsDeliveryApi.uploadGroupImage(group.id, form.photoPath!);
      }

      if (mounted) setState(() => _openGroupId = group.id);

      await _reload();
    } catch (e) {
      log.e('Группа доставки не завелась: $e');
      _say('Не получилось добавить группу.');
    }
  }

  /// Правка группы: тот же диалог с заполненными полями.
  ///
  /// Сюда ведут и строка названия, и значок фотоаппарата на обложке.
  Future<void> _editGroup(DeliveryGroup group) async {
    final form = await showGroupDialog(
      context,
      title: 'Изменить группу',
      initialName: group.name,
      imageUrl: group.image,
    );

    if (form == null) return;

    try {
      if (form.name != group.name) {
        await ProductsDeliveryApi.renameGroup(group.id, form.name);
      }

      if (form.photoPath != null) {
        await ProductsDeliveryApi.uploadGroupImage(group.id, form.photoPath!);
      }

      await _reload();
    } catch (e) {
      log.e('Группа не сохранилась: $e');
      _say('Не получилось сохранить группу.');
    }
  }

  Future<void> _deleteGroup(DeliveryGroup group) async {
    final confirmed = await _confirm(
      'Удалить группу?',
      group.options.isEmpty
          ? 'Группа пустая, удаляем.'
          : 'Способы доставки останутся, исчезнет только папка.',
    );

    if (!confirmed) return;

    try {
      await ProductsDeliveryApi.deleteGroup(group.id);

      if (mounted) setState(() => _openGroupId = null);

      await _reload();
    } catch (e) {
      log.e('Группа не удалилась: $e');
      _say('Не получилось удалить группу.');
    }
  }

  // ── Способы ─────────────────────────────────────────────────────

  /// Завести способ доставки: отдельным экраном, как позицию товара.
  Future<void> _addOption() async {
    await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => ProductDeliveryOptionScreen(
          publicationId: widget.publication.id,
          groups: _delivery.groups,
          groupId: _openGroupId,
        ),
      ),
    );

    await _reload();
  }

  /// Правка способа: тот же экран с заполненной формой.
  ///
  /// Сюда же ведут и карандаш, и значок фотоаппарата на карточке: картинка
  /// меняется там же, где остальное, а не отдельным жестом.
  Future<void> _editOption(DeliveryOption option) async {
    await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => ProductDeliveryOptionScreen(
          publicationId: widget.publication.id,
          groups: _delivery.groups,
          existing: option,
        ),
      ),
    );

    await _reload();
  }

  Future<void> _deleteOption(DeliveryOption option) async {
    final confirmed = await _confirm(
      'Удалить способ доставки?',
      '${option.name}\n\nУдаление безвозвратно.',
    );

    if (!confirmed) return;

    try {
      await ProductsDeliveryApi.deleteOption(option.id);

      await _reload();
    } catch (e) {
      log.e('Способ доставки не удалился: $e');
      _say('Не получилось удалить способ доставки.');
    }
  }

  /// «Сохранить»: к сводке публикации.
  ///
  /// Сохранять здесь нечего — группы и способы уходят на сервер сразу, как их
  /// завели. Кнопка означает «я закончил с доставкой».
  Future<void> _onSave() async {
    if (!widget.openReview) {
      Navigator.pop(context, true);

      return;
    }

    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ProductReviewScreen(publication: widget.publication),
      ),
    );

    if (mounted) await _reload();
  }

  // ── Диалоги ─────────────────────────────────────────────────────

  Future<bool> _confirm(String title, String text) async {
    final answer = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: secondaryBackground,
        title: Text(title,
            style: const TextStyle(color: textPrimary, fontSize: 17)),
        content: Text(text,
            style: const TextStyle(color: textSecondary, fontSize: 14)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Отмена', style: TextStyle(color: textSecondary)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Удалить',
                style: TextStyle(color: Color(0xFFE05B5B))),
          ),
        ],
      ),
    );

    return answer == true;
  }

  /*
   * КНОПКИ СЛУЖБ ДОСТАВКИ (задача 119, 14.12.2026).
   *
   * Службы приходят с сервера вместе с признаком, подключена ли она у этого
   * продавца. Своего списка здесь нет сознательно: он уже есть на сервере,
   * и второй, зашитый в приложение, однажды с ним разойдётся.
   *
   * Нажатие:
   *  - служба не подключена — ведём на экран служб доставки, там вставляют
   *    ключи от своего договора;
   *  - подключена — открываем список позиций витрины с галочками.
   *
   * Все кнопки в одну строку, как на экране автовыгрузки: FittedBox ужимает
   * строку на узком экране, вместо того чтобы разваливать её в столбик.
   */
  Widget _knopkiSluzhb() {
    if (_sluzhby.isEmpty) {
      return const Text(
        'Службы доставки пока недоступны',
        style: TextStyle(color: textMuted, fontSize: 13),
      );
    }

    final knopki = <Widget>[];

    for (final sluzhba in _sluzhby) {
      if (knopki.isNotEmpty) {
        knopki.add(const SizedBox(width: 8));
      }

      knopki.add(_knopkaSluzhby(sluzhba));
    }

    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Row(mainAxisSize: MainAxisSize.min, children: knopki),
    );
  }

  Widget _knopkaSluzhby(DeliveryProviderChoice sluzhba) {
    return GestureDetector(
      onTap: () => _otkrytSluzhbu(sluzhba),
      child: Container(
        height: 24,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: activeIconColor, width: 1.5),
        ),
        child: Text(
          sluzhba.title,
          style: const TextStyle(
            color: activeIconColor,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Future<void> _otkrytSluzhbu(DeliveryProviderChoice sluzhba) async {
    // Ключей от службы нет: отмечать товары нечем, сначала договор.
    if (!sluzhba.connected) {
      await Navigator.pushNamed(context, '/delivery_connections');

      // Человек мог подключить её прямо сейчас: перечитываем признаки.
      await _zagruzitSluzhby();

      return;
    }

    final izmenili = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        // Экран один на все службы: нажатие на любую кнопку открывает его
        // же, а внутри человек отмечает галочками все свои службы разом
        // (решение заказчика от 14.12.2026).
        builder: (_) => ProductDeliveryProvidersScreen(
          publicationId: widget.publication.id,
        ),
      ),
    );

    if (izmenili == true) {
      _say('Службы доставки сохранены');
    }
  }

  /// Список служб с признаком подключения. Отказ сервера экран не роняет:
  /// без служб просто не показываем кнопки.
  Future<void> _zagruzitSluzhby() async {
    try {
      final page = await ProductsDeliveryApi.providers(widget.publication.id);

      if (!mounted) return;

      setState(() => _sluzhby = page.providers);
    } catch (e) {
      log.d('Список служб доставки не пришёл: $e');
    }
  }

  void _say(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: secondaryBackground),
    );
  }

  // ── Вёрстка ─────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: primaryBackground,
      body: SafeArea(
        child: _isLoading
            ? const Center(
                child: CircularProgressIndicator(color: activeIconColor))
            : _buildBody(),
      ),
    );
  }

  Widget _buildBody() {
    final group = _openGroup;

    return Column(
      children: [
        const Header(),
        const SizedBox(height: 12),

        Padding(
          padding: const EdgeInsets.symmetric(horizontal: defaultPadding),
          child: Row(
            children: [
              GestureDetector(
                onTap: () => Navigator.pop(context),
                // Нажатие на всю строку, а не только на стрелку: попасть пальцем
                // в иконку шириной 16 точек трудно, а заголовок рядом читается
                // как часть той же кнопки «назад».
                behavior: HitTestBehavior.opaque,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.arrow_back_ios,
                      color: textPrimary, size: 18),
                    const SizedBox(width: 8),
                    const Text(
                      'Добавить доставку',
                      style: TextStyle(
                        color: textPrimary,
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              GestureDetector(
                onTap: () => Navigator.pop(context),
                child: const Text('Отмена',
                    style: TextStyle(color: activeIconColor, fontSize: 16)),
              ),
            ],
          ),
        ),

        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              defaultPadding,
              16,
              defaultPadding,
              24,
            ),
            children: [
              _hintLink('Как это работает?'),
              _hintLink('Что такое группы?'),

              const SizedBox(height: 12),
              const Text('Категория',
                  style: TextStyle(color: textPrimary, fontSize: 15)),
              const SizedBox(height: 8),

              // Тот же блок, что на экране товара: человек проваливается сюда
              // через несколько экранов и должен видеть, к чему заводит
              // доставку.
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: formBackground,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.publication.categoryName.isEmpty
                          ? 'Раздел не указан'
                          : widget.publication.categoryName,
                      style: TextStyle(
                        color: widget.publication.categoryName.isEmpty
                            ? textMuted
                            : textPrimary,
                        fontSize: 15,
                      ),
                    ),
                    if (widget.publication.categoryPath.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        widget.publication.categoryPath,
                        style: const TextStyle(color: textMuted, fontSize: 12),
                      ),
                    ],
                  ],
                ),
              ),

              // Службы доставки (задача 119, 14.12.2026). Подробности в
              // _knopkiSluzhb.
              const SizedBox(height: 16),
              const Text('Доставка службами',
                  style: TextStyle(color: textPrimary, fontSize: 15)),
              const SizedBox(height: 8),
              _knopkiSluzhb(),

              const SizedBox(height: 16),
              const Text('Название группы',
                  style: TextStyle(color: textPrimary, fontSize: 15)),
              const SizedBox(height: 8),
              GestureDetector(
                onTap: group == null ? null : () => _editGroup(group),
                child: Container(
                  height: 48,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: BoxDecoration(
                    color: formBackground,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          group?.name ?? 'Группы пока нет',
                          style: TextStyle(
                            color: group == null ? textMuted : textPrimary,
                            fontSize: 15,
                          ),
                        ),
                      ),
                      if (group != null)
                        const Icon(Icons.edit_outlined,
                            color: activeIconColor, size: 18),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 16),
              _groupsStrip(),

              const SizedBox(height: 7),
              Text(
                group == null
                    ? 'Способы доставки'
                    : 'Содержимое группы: ${group.name}',
                style: const TextStyle(
                  color: textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 12),
              _optionsGrid(),
            ],
          ),
        ),

        Padding(
          padding: const EdgeInsets.fromLTRB(
            defaultPadding,
            0,
            defaultPadding,
            16,
          ),
          child: GestureDetector(
            onTap: _onSave,
            child: Container(
              height: 52,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: activeIconColor,
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Text(
                'Сохранить',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _hintLink(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(
          text,
          style: const TextStyle(color: activeIconColor, fontSize: 14),
        ),
      );

  /// Лента групп с обложками и плиткой «плюс».
  ///
  /// Высота считается по содержимому: обложка 88, отступ и две строки
  /// названия. При 116 длинное название («Доставка самокатом») не помещалось и
  /// вылезало полосатой лентой (23.09.2026).
  Widget _groupsStrip() {
    // Лента по высоте содержимого, а не числом: при коротких названиях
    // фиксированная высота оставляла пустую полосу снизу (23.09.2026).
    Widget tile(BuildContext context, int index) {
          if (index == _delivery.groups.length) {
            return SizedBox(
              width: 116,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  GestureDetector(
                    onTap: _createGroup,
                    child: Container(
                      width: double.infinity,
                      height: 88,
                      decoration: BoxDecoration(
                        color: formBackground,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(Icons.add_circle_outline,
                          color: textSecondary, size: 24),
                    ),
                  ),
                ],
              ),
            );
          }

          final group = _delivery.groups[index];
          final isOpen = group.id == _openGroupId;

          return GestureDetector(
            onTap: () => setState(() => _openGroupId = group.id),
            onLongPress: () => _deleteGroup(group),
            child: SizedBox(
              width: 116,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Stack(
                    children: [
                      Container(
                        width: double.infinity,
                        height: 88,
                        decoration: BoxDecoration(
                          color: formBackground,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: isOpen ? activeIconColor : Colors.transparent,
                            width: 2,
                          ),
                          image: group.image == null
                              ? null
                              : DecorationImage(
                                  image: NetworkImage(group.image!),
                                  fit: BoxFit.cover,
                                ),
                        ),
                        child: group.image != null
                            ? null
                            : const Icon(Icons.photo_outlined,
                                color: textMuted, size: 24),
                      ),
                      Positioned(
                        right: 4,
                        bottom: 4,
                        child: GestureDetector(
                          onTap: () => _editGroup(group),
                          child: Container(
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.55),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Icon(Icons.photo_camera_outlined,
                                color: Colors.white, size: 16),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    group.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: isOpen ? textPrimary : textSecondary,
                      fontSize: 11,
                      height: 1.2,
                    ),
                  ),
                ],
              ),
            ),
          );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var index = 0; index < _delivery.groups.length + 1; index++) ...[
              if (index > 0) const SizedBox(width: 12),
              tile(context, index),
            ],
          ],
        ),
      ),
    );
  }

  Widget _optionsGrid() {
    return TileGrid(
      children: [
        ..._visibleOptions.map(_optionCard),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GestureDetector(
              onTap: _addOption,
              child: AspectRatio(
                aspectRatio: 1,
                child: Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: formBackground,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.add_circle_outline,
                          color: textSecondary, size: 24),
                      SizedBox(height: 8),
                      Text('Добавить позицию',
                          style: TextStyle(color: textSecondary, fontSize: 13)),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _optionCard(DeliveryOption option) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
          GestureDetector(
            onLongPress: () => _deleteOption(option),
            child: Stack(
              children: [
                AspectRatio(
                  aspectRatio: 1,
                  child: Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: formBackground,
                      borderRadius: BorderRadius.circular(8),
                      image: option.image == null
                          ? null
                          : DecorationImage(
                              image: NetworkImage(option.image!),
                              fit: BoxFit.cover,
                            ),
                    ),
                    child: option.image != null
                        ? null
                        : const Icon(Icons.local_shipping_outlined,
                            color: textMuted, size: 24),
                  ),
                ),
                Positioned(
                  right: 6,
                  bottom: 6,
                  child: GestureDetector(
                    onTap: () => _editOption(option),
                    child: Container(
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Icon(Icons.photo_camera_outlined,
                          color: Colors.white, size: 18),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  option.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: textPrimary, fontSize: 14),
                ),
              ),
              GestureDetector(
                onTap: () => _editOption(option),
                child: const Padding(
                  padding: EdgeInsets.only(left: 6, top: 2),
                  child: Icon(Icons.edit_outlined,
                      color: activeIconColor, size: 18),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            option.priceLabel,
            style: const TextStyle(color: textSecondary, fontSize: 13),
          ),
      ],
    );
  }
}
