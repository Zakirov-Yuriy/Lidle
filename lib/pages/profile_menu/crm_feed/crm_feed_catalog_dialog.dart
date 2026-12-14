// ============================================================
// "Виджет: выбор раздела перед автовыгрузкой через CRM"
// ============================================================
//
// Показывается ПЕРЕД экраном фида (07.10.2026). Человек сначала говорит,
// какой раздел он грузит или смотрит, и только потом видит плашку про
// незавершённые объявления и сам экран подключения.
//
// Зачем так. Раньше экран фида сразу считал все незавершённые объявления
// скопом: человек, который пришёл загрузить транспорт, упирался в
// неразобранную недвижимость и не понимал, при чём тут она.
//
// Разделы берём те же, что на экране подачи объявления, вместе с их
// картинками: это один и тот же справочник, и держать второй список
// руками означало бы, что рано или поздно они разойдутся.
//
// ЭТО ОБЫЧНЫЙ ЭКРАН, А НЕ ОКНО (задача 117, 14.12.2026). Раньше здесь было
// окно поверх затемнённого экрана, с подложкой и кнопкой «Отмена». Заказчик
// попросил такой же экран, как выбор категории при подаче объявления: тот же
// фон, та же шапка, та же кнопка «Назад», та же сетка разделов. Поэтому
// showDialog заменён на обычный переход, а «Отмена» убрана: назад ведёт
// кнопка «Назад».

import 'package:flutter/material.dart';
import 'package:lidle/constants.dart';
import 'package:lidle/widgets/components/header.dart';
import 'package:lidle/models/catalog_model.dart';
import 'package:lidle/services/api_service.dart';
import 'package:lidle/core/logger.dart';

class CrmFeedCatalogDialog extends StatefulWidget {
  const CrmFeedCatalogDialog({super.key});

  /// Открыть экран и дождаться выбора.
  ///
  /// Возвращает выбранный раздел или null, если человек ушёл назад. На null
  /// вызывающая сторона ничего не делает: это осознанный отказ, а не ошибка.
  static Future<Catalog?> show(BuildContext context) {
    return Navigator.push<Catalog>(
      context,
      MaterialPageRoute(builder: (_) => const CrmFeedCatalogDialog()),
    );
  }

  @override
  State<CrmFeedCatalogDialog> createState() => _CrmFeedCatalogDialogState();
}

class _CrmFeedCatalogDialogState extends State<CrmFeedCatalogDialog> {
  static const Color tileColor = Color(0xFF2A3A4F);

  List<Catalog> _catalogs = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final response = await ApiService.getCatalogs();

      if (!mounted) return;

      setState(() {
        _catalogs = response.data;
        _loading = false;
      });
    } catch (e) {
      log.d('Не удалось загрузить разделы для выбора фида: $e');

      if (!mounted) return;

      setState(() {
        _error = 'Не удалось загрузить разделы';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    // Фон, шапка, кнопка «Назад» и поля экрана повторяют экран выбора
    // категории при подаче объявления: человек переходит сюда с него и
    // должен видеть то же самое, только с кнопками подключений.
    return Scaffold(
      backgroundColor: const Color(0xFF1D2835),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(bottom: 10, right: 23, top: 20),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [Header()],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 25),
            child: GestureDetector(
              onTap: () => Navigator.pop(context),
              child: const Row(
                children: [
                  Icon(
                    Icons.arrow_back_ios,
                    color: activeIconColor,
                    size: 16,
                  ),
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
              'Выберите категорию автовыгрузки',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.only(left: 25, right: 25, top: 8),
            child: Text(
              'Подключите',
              style: TextStyle(color: Colors.white70, fontSize: 13),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 25, right: 25, top: 8),
            child: _knopkiPodklyucheniy(),
          ),
          const Padding(
            padding: EdgeInsets.only(left: 25, right: 25, top: 12),
            child: Text(
              'Категории, доступные для загрузки или просмотра.',
              style: TextStyle(color: Colors.white70, fontSize: 13),
            ),
          ),
          const SizedBox(height: 14),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 25),
              child: _buildBody(),
            ),
          ),
        ],
      ),
    );
  }

  /*
   * КНОПКИ ПОДКЛЮЧЕНИЙ (задача 117, 14.12.2026).
   *
   * Каждый способ подключения это своя кнопка, и каждая ведёт на свой экран
   * настройки. Раньше здесь была просто строка текста, и человек не знал,
   * где эти подключения заводятся.
   *
   * XML и Excel своего экрана не имеют: файл загружают на экране
   * автовыгрузки, кнопкой «Загрузить файлом». Поэтому обе ведут туда.
   */
  /*
   * ВСЕ КНОПКИ СТОЯТ В ОДНУ СТРОКУ (задача 117, 14.12.2026).
   *
   * Так они занимают меньше места и видно больше разделов. Шире кнопки не
   * делаем: ширину каждой задаёт её же надпись.
   *
   * FittedBox нужен на узких экранах и при крупном системном шрифте: если
   * все они в строку не влезают, строка целиком ужимается, а не
   * разъезжается в столбик, как было с Wrap.
   */
  Widget _knopkiPodklyucheniy() {
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _knopkaPodklyucheniya('CRM', '/crm_connections'),
          const SizedBox(width: 8),
          _knopkaPodklyucheniya('1С', '/one_c'),
          const SizedBox(width: 8),
          _knopkaPodklyucheniya('XML', '/crm_feed'),
          const SizedBox(width: 8),
          _knopkaPodklyucheniya('Excel', '/crm_feed'),
          const SizedBox(width: 8),
          // MCP это экран ключей для ИИ-агентов: там выдают адрес
          // MCP-сервера и ключ к нему (задача 117, 14.12.2026).
          _knopkaPodklyucheniya('MCP', '/agent_keys'),
        ],
      ),
    );
  }

  Widget _knopkaPodklyucheniya(String nazvanie, String marshrut) {
    return GestureDetector(
      onTap: () {
        // Навигатор берём ДО закрытия окна: после pop этот контекст уже
        // снят с дерева, и открыть по нему новый экран нельзя.
        final navigator = Navigator.of(context);

        navigator.pop();
        navigator.pushNamed(marshrut);
      },
      child: Container(
        // Высота кнопки задана прямо: с обычными отступами она выходила
        // слишком рослой и занимала пол-экрана (задача 117, 14.12.2026).
        height: 24,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: activeIconColor, width: 1.5),
        ),
        child: Text(
          nazvanie,
          style: TextStyle(
            color: activeIconColor,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 40),
        child: Center(
          child: CircularProgressIndicator(
            valueColor: AlwaysStoppedAnimation(Colors.white),
            strokeWidth: 2,
          ),
        ),
      );
    }

    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 30),
        child: Column(
          children: [
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70),
            ),
            const SizedBox(height: 12),
            TextButton(
              onPressed: () {
                setState(() {
                  _loading = true;
                  _error = null;
                });
                _load();
              },
              child: Text(
                'Повторить',
                style: TextStyle(color: activeIconColor),
              ),
            ),
          ],
        ),
      );
    }

    if (_catalogs.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 30),
        child: Text(
          'Разделы пока недоступны',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white70),
        ),
      );
    }

    // Сетка один в один как на экране подачи объявления: те же отступы,
    // та же пропорция ячейки, то же скругление. Человек видит привычные
    // плитки, а не второй вариант того же списка (07.10.2026).
    return GridView.builder(
      shrinkWrap: true,
      padding: EdgeInsets.zero,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: 120 / 83,
      ),
      itemCount: _catalogs.length,
      itemBuilder: (context, index) => _buildTile(_catalogs[index]),
    );
  }

  /// Плитка раздела.
  ///
  /// Подписи под картинкой нет сознательно: название нарисовано на самой
  /// картинке, и вторая надпись снизу дублировала её и не помещалась в
  /// ячейку. Текст остаётся только в заглушке, когда картинки нет вовсе.
  Widget _buildTile(Catalog catalog) {
    final hasImage = catalog.thumbnail != null &&
        catalog.thumbnail!.isNotEmpty &&
        catalog.thumbnail!.startsWith('http');

    return GestureDetector(
      onTap: () => Navigator.pop(context, catalog),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(5),
        child: Stack(
          // Картинка занимает ячейку целиком, иначе не закругляются нижний
          // и правый углы (та же правка, что на экране подачи 22.09.2026).
          fit: StackFit.expand,
          children: [
            hasImage
                ? Image.network(
                    catalog.thumbnail!,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => _placeholder(catalog),
                    loadingBuilder: (context, child, progress) {
                      if (progress == null) return child;
                      return Container(color: tileColor);
                    },
                  )
                : _placeholder(catalog),
          ],
        ),
      ),
    );
  }

  Widget _placeholder(Catalog catalog) {
    return Container(
      color: tileColor,
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.category, color: Colors.white70, size: 24),
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                catalog.name,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white70, fontSize: 10),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
