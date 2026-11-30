// ============================================================
//  "Показатели карточки под фотографией"
// ============================================================

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:lidle/constants.dart';
import 'package:lidle/models/home_models.dart';

/// Ряд значков с числами под фотографией объявления (задача 94, 25.11.2026).
///
/// ЗАЧЕМ. Те же числа, что продавец видит в админке, наведя курсор на
/// объявление: сколько раз посмотрели, сколько раз перешли, сколько
/// оставили отзывов, сколько добавили в избранное и сколько раз поделились.
/// Человеку они говорят, насколько вещь ходовая, а продавцу, работает ли
/// его объявление.
///
/// ВМЕСТО СЛОВ ЗНАЧКИ, решение заказчика 25.11.2026. Пять подписей словами
/// под карточкой не помещаются ни на одном телефоне, а значок с числом
/// читается с одного взгляда.
///
/// ЗНАЧКИ СТОЯТ ВСЕГДА, А НОЛЬ НЕ ПИШЕТСЯ (правка заказчика 25.11.2026).
/// Сначала нулевые показатели прятались целиком, и у свежего объявления ряд
/// получался рваный: сегодня один значок, завтра три, послезавтра пять, и
/// каждый раз на новом месте. Теперь набор постоянный, а число появляется
/// рядом со значком, когда ему есть что показать. Пустой значок при этом
/// приглушён, чтобы ряд читался с одного взгляда: где число, там и было
/// событие.
///
/// ПЯТЬ ЗНАЧКОВ ВЕЗДЕ, и в ленте тоже: заказчик 25.11.2026 посмотрел на
/// живом экране и сказал, что помещаются. В ленте они просто мельче.
/// ОДИН РЯД НА ОБЪЯВЛЕНИЯ И ТОВАРЫ (25.11.2026). Поэтому виджет принимает
/// числа, а не модель: у товара и объявления они лежат в разных классах, а
/// выглядеть ряд должен одинаково. Для карточки из ленты есть короткий
/// способ, `AdvertStatsRow.listing(...)`.
class AdvertStatsRow extends StatelessWidget {
  const AdvertStatsRow({
    super.key,
    this.views = 0,
    this.clicks = 0,
    this.favorites = 0,
    this.comments = 0,
    this.shares = 0,
    this.compact = false,
    this.scale = 1.0,
    this.favorited = false,
    this.onFavorite,
    this.onComments,
    this.onShare,
  });

  /// Ряд по карточке ленты: объявление или товар, у них общая модель.
  AdvertStatsRow.listing(
    Listing listing, {
    super.key,
    this.compact = false,
    this.scale = 1.0,
  })  : views = listing.viewsCount,
        clicks = listing.clickCount,
        favorites = listing.favoritesCount,
        comments = listing.commentsCount,
        shares = listing.shareCount,
        // В ленте значки не нажимаются: вся карточка это одна кнопка,
        // ведущая в объявление, и значок внутри неё перехватывал бы
        // нажатие.
        favorited = false,
        onFavorite = null,
        onComments = null,
        onShare = null;

  final int views;
  final int clicks;
  final int favorites;
  final int comments;
  final int shares;

  /// Мелкий вид для ленты: тот же набор значков, но меньше размером и по
  /// левому краю, как остальные строки карточки.
  final bool compact;

  /// Множитель размеров, как у остальной карточки в ленте.
  final double scale;

  /*
   * ТРИ ЗНАЧКА ИЗ ПЯТИ НАЖИМАЮТСЯ (правка заказчика 26.11.2026).
   *
   * Сердце добавляет в избранное и закрашивается красным, пузырёк ведёт на
   * отзывы, самолётик открывает окно «Поделиться». Просмотры и переходы
   * нажимать не на что: это чистая статистика, и делать их кнопками значит
   * обещать действие, которого нет.
   *
   * В ЛЕНТЕ НИ ОДИН ИЗ НИХ НЕ НАЖИМАЕТСЯ, и это нарочно: там вся карточка
   * это одна большая кнопка, ведущая в объявление. Значок внутри неё
   * перехватывал бы нажатие, и человек, целясь в карточку, попадал бы в
   * избранное.
   *
   * Экран сам решает, что делать: ряд только зовёт обратно. Поэтому здесь
   * колбэки, а не знание про объявления и товары.
   */
  final bool favorited;

  final VoidCallback? onFavorite;

  final VoidCallback? onComments;

  final VoidCallback? onShare;

  @override
  Widget build(BuildContext context) {
    const items = <_Stat>[
      _Stat('assets/product_card/stat_eye.svg', _Kind.views),
      _Stat('assets/product_card/stat_click.svg', _Kind.clicks),
      _Stat('assets/product_card/stat_heart.svg', _Kind.favorites),
      _Stat('assets/product_card/stat_comment.svg', _Kind.comments),
      // Самолётик, а не три точки с линиями (правка заказчика
      // 26.11.2026). Та же иконка, что на синей кнопке «Поделиться» в ряду
      // действий: одно действие должно выглядеть одинаково везде, а
      // прежний значок с этой кнопкой не перекликался никак.
      _Stat('assets/product_card/stat_send.svg', _Kind.shares),
    ];

    final iconSize = (compact ? 12.0 : 17.0) * scale;
    final fontSize = (compact ? 10.0 : 13.0) * scale;

    /*
     * РЯД РАСТЯНУТ НА ВСЮ ШИРИНУ БЛОКА (правка заказчика 30.11.2026).
     *
     * Было: значки стояли кучкой по середине, а по краям оставалось пустое
     * место. Заказчик попросил разнести их ровно от края до края, по ширине
     * снимка, и в ленте, и внутри объявления.
     *
     * КАК СДЕЛАНО. Пять равных долей, у каждого значка своя. Первый
     * прижимается к левому краю, последний к правому, остальные стоят по
     * середине своей доли. Промежутки от этого одинаковые при любых числах:
     * если бы ряд просто раздвигался по содержимому, значок с пятизначным
     * числом сдвигал бы соседей и ряд гулял бы от карточки к карточке.
     *
     * ЧТО ПРОИСХОДИТ, КОГДА ЧИСЛА РАСТУТ. Каждая доля сжимает своё
     * содержимое сама, `FittedBox`. Раньше при нехватке места сжимался весь
     * ряд целиком, теперь только та ячейка, которой не хватило. Остальные
     * остаются в обычном размере, и ряд не вылезает за карточку.
     *
     * Перенос на вторую строку по-прежнему не предусмотрен: карточка в
     * сетке идёт впритык по высоте, и вторая строка отняла бы место у цены
     * и даты.
     */
    return Row(
      children: [
        for (var i = 0; i < items.length; i++)
          Expanded(
            child: Align(
              alignment: i == 0
                  ? Alignment.centerLeft
                  : i == items.length - 1
                      ? Alignment.centerRight
                      : Alignment.center,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: _cell(
                  items[i],
                  _value(items[i].kind),
                  iconSize,
                  fontSize,
                ),
              ),
            ),
          ),
      ],
    );
  }

  int _value(_Kind kind) {
    return switch (kind) {
      _Kind.views => views,
      _Kind.clicks => clicks,
      _Kind.favorites => favorites,
      _Kind.comments => comments,
      _Kind.shares => shares,
    };
  }

  /// Что делает значок по нажатию. Пусто означает, что он не нажимается.
  VoidCallback? _tap(_Kind kind) {
    if (compact) return null;

    return switch (kind) {
      _Kind.favorites => onFavorite,
      _Kind.comments => onComments,
      _Kind.shares => onShare,
      _ => null,
    };
  }

  Widget _cell(_Stat item, int value, double iconSize, double fontSize) {
    // Пустой показатель: значок на месте, но тусклее и без числа. Так ряд
    // не прыгает от карточки к карточке, а взгляд всё равно цепляется за
    // то, где события были.
    var color = value > 0 ? textSecondary : textMuted;

    var asset = item.asset;

    // Избранное закрашивается, как сердце в шапке карточки: человек должен
    // видеть, что вещь у него сохранена, и отсюда тоже.
    if (item.kind == _Kind.favorites && favorited) {
      asset = 'assets/product_card/stat_heart_filled.svg';
      color = Colors.red;
    }

    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SvgPicture.asset(
          asset,
          width: iconSize,
          height: iconSize,
          colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
        ),
        if (value > 0) ...[
          SizedBox(width: 3 * scale),
          Text(
            _short(value),
            style: TextStyle(
              color: color,
              fontSize: fontSize,
              fontWeight: FontWeight.w400,
            ),
          ),
        ],
      ],
    );

    /*
     * ПОЛЯ У ВСЕХ ЯЧЕЕК ОДИНАКОВЫЕ, а не только у нажимаемых (правка
     * 30.11.2026). Иначе крайние значки стояли бы на разном расстоянии от
     * краёв блока: слева просмотры без полей, справа самолётик с полем.
     *
     * Поля сверху и снизу урезаны вдвое (просьба заказчика 26.11.2026): ряд
     * выглядел выше, чем нужно. В ленте их нет совсем, там карточка идёт
     * впритык по высоте.
     */
    final padded = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: (compact ? 2.0 : 4.0) * scale,
        vertical: compact ? 0.0 : 1.5 * scale,
      ),
      child: row,
    );

    final tap = _tap(item.kind);

    if (tap == null) return padded;

    /*
     * ПЛОЩАДЬ НАЖАТИЯ БОЛЬШЕ САМОГО ЗНАЧКА. Значок семнадцать точек в
     * поперечнике, попасть в него пальцем трудно, поэтому нажатие ловится
     * по всей площади ячейки, вместе с полями и пустым местом между
     * значком и числом.
     */
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: tap,
      child: padded,
    );
  }

  /// Число коротко.
  ///
  /// ДЛИННЫЕ ЧИСЛА ЛОМАЮТ РЯД: у ходового объявления просмотров бывает за
  /// десять тысяч, и «12 480» рядом с четырьмя другими значками не
  /// помещается. Точность здесь не нужна, нужен порядок величины.
  static String _short(int value) {
    if (value < 1000) return value.toString();

    if (value < 1000000) {
      final thousands = value / 1000;

      return thousands >= 10
          ? '${thousands.round()} тыс.'
          : '${thousands.toStringAsFixed(1).replaceAll('.', ',')} тыс.';
    }

    final millions = value / 1000000;

    return millions >= 10
        ? '${millions.round()} млн'
        : '${millions.toStringAsFixed(1).replaceAll('.', ',')} млн';
  }
}

enum _Kind { views, clicks, favorites, comments, shares }

class _Stat {
  const _Stat(this.asset, this.kind);

  final String asset;
  final _Kind kind;
}
