// ============================================================
// "Виджет: Экран QR-кода объявления"
// ============================================================

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:lidle/widgets/components/header.dart';
import 'package:lidle/core/config/app_config.dart';
import 'package:lidle/services/api_service.dart';
import 'package:lidle/services/token_service.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:lidle/widgets/share/okno_podelitsya.dart';

class AdvertQrScreen extends StatefulWidget {
  /// Товар, а не объявление (25.12.2026). От этого зависит адрес ссылки:
  /// у объявления он `/advertisements/…`, у товара `/products/…`. Экран
  /// один, потому что всё остальное, картинка кода, сохранение и отправка,
  /// у них одинаковое.
  final bool tovar;

  final int advertId;
  final String advertTitle;
  final String advertPrice;

  const AdvertQrScreen({
    super.key,
    this.tovar = false,
    required this.advertId,
    required this.advertTitle,
    required this.advertPrice,
  });

  @override
  State<AdvertQrScreen> createState() => _AdvertQrScreenState();
}

class _AdvertQrScreenState extends State<AdvertQrScreen> {
  static const bgColor = Color(0xFF243241);
  static const accentColor = Color(0xFF00B7FF);
  static const textSecondary = Colors.white54;

  late GlobalKey qrKey;

  @override
  void initState() {
    super.initState();
    qrKey = GlobalKey();
  }

  /// Генерирует slug из названия объявления
  /// Пример: "Продаётся дом в Приморском районе" → "prodaetsya-dom-v-primorskom-rayone"
  String _generateSlugFromTitle(String title) {
    // Карта для транслитерации кириллицы
    const translitMap = {
      'а': 'a', 'б': 'b', 'в': 'v', 'г': 'g', 'д': 'd', 'е': 'e', 'ё': 'e',
      'ж': 'zh', 'з': 'z', 'и': 'i', 'й': 'y', 'к': 'k', 'л': 'l', 'м': 'm',
      'н': 'n', 'о': 'o', 'п': 'p', 'р': 'r', 'с': 's', 'т': 't', 'у': 'u',
      'ф': 'f', 'х': 'h', 'ц': 'ts', 'ч': 'ch', 'ш': 'sh', 'щ': 'sch',
      'ъ': '', 'ы': 'y', 'ь': '', 'э': 'e', 'ю': 'yu', 'я': 'ya'
    };
    
    // Переводим в нижний регистр
    String slug = title.toLowerCase();
    
    // Транслитерируем кириллицу
    slug = slug.replaceAllMapped(RegExp('[а-яё]'), (match) {
      return translitMap[match.group(0)] ?? '';
    });
    
    // Удаляем все спецсимволы кроме букв, цифр и дефиса
    slug = slug.replaceAll(RegExp(r'[^a-z0-9\s-]'), '');
    
    // Заменяем пробелы и множественные дефисы на один дефис
    slug = slug.replaceAll(RegExp(r'\s+'), '-');
    slug = slug.replaceAll(RegExp(r'-+'), '-');
    
    // Удаляем дефис в начале и конце
    slug = slug.replaceAll(RegExp(r'^-+|-+$'), '');
    
    // Ограничиваем длину до 80 символов
    if (slug.length > 80) {
      slug = slug.substring(0, 80).replaceAll(RegExp(r'-+$'), '');
    }
    
    return slug;
  }

  /// Получить URL объявления.
  /// Домен берём из окружения (dev.lidle.io на dev, продовый домен на проде),
  /// чтобы ссылка вела на тот же сервер, где реально есть объявление, а не
  /// всегда на прод. Формат: {домен}/ru/advertisements/{id}-{slug}
  String _getAdvertUrl() {
    // У товара свой раздел на сайте и свой вид ссылки, без слага.
    if (widget.tovar) {
      return '${AppConfig().websiteUrl}/products/${widget.advertId}';
    }

    final slug = _generateSlugFromTitle(widget.advertTitle);

    return '${AppConfig().websiteUrl}/advertisements/${widget.advertId}-$slug';
  }

  /// 📤 Регистрирует «поделились» по объявлению для статистики (share_count).
  /// На бэке дедупа для шеринга нет — считается каждый шеринг. Некритично:
  /// ошибки глушим внутри shareAdvert, ответ не ждём.
  void _registerShare() {
    if (widget.advertId <= 0) return;

    if (widget.tovar) {
      ApiService.shareProduct(
        widget.advertId,
        token: TokenService.currentToken,
      );

      return;
    }

    ApiService.shareAdvert(
      widget.advertId,
      token: TokenService.currentToken,
    );
  }

  /// Функция для поделиться ссылкой на объявление
  Future<void> _shareLink() async {
    try {
      _registerShare();
      final advertUrl = _getAdvertUrl();
      final message = 'Посмотри это объявление в LIDLE:\n${widget.advertTitle}\n${widget.advertPrice} ₽\n$advertUrl';

      if (!mounted) return;

      /*
       * СВОЁ ОКНО ВМЕСТО СИСТЕМНОГО (правка Анны 31.12.2026).
       *
       * Экраны с кодом пропустили, когда переводили остальные: рядом тут
       * есть отправка самой картинки, и я решил, что весь экран про
       * картинку. А кнопка «Поделиться ссылкой» отправляет текст, и ей
       * положено то же окно, что и везде: сверху переписки и знакомые,
       * которым объявление уйдёт карточкой.
       *
       * Кнопка ниже, которая шлёт сам код картинкой, остаётся системной:
       * наше окно умеет отправлять только текст.
       */
      await OknoPodelitsya.pokazat(
        context,
        tekst: message,
        tekstVnutr: widget.advertTitle,
        ssylka: advertUrl,
        vidKartochki: 'advert',
        kartochkaId: widget.advertId,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Ошибка при шаринге: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  /// Функция для поделиться QR кодом
  Future<void> _shareQrCode() async {
    try {
      _registerShare();
      // Получаем изображение из RepaintBoundary
      final boundary = qrKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return;

      final image = await boundary.toImage(pixelRatio: 3.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      final bytes = byteData!.buffer.asUint8List();

      // Получаем временную директорию
      final tempDir = await getTemporaryDirectory();
      final file = File('${tempDir.path}/qr_code_advert_${widget.advertId}.png');

      // Сохраняем файл
      await file.writeAsBytes(bytes);

      // Делимся файлом
      await Share.shareXFiles(
        [XFile(file.path)],
        text: 'QR код объявления: ${widget.advertTitle}',
        subject: 'QR код объявления LIDLE',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Ошибка при шаринге: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  /// Функция для сохранения QR кода в галерею
  Future<void> _saveQrToGallery() async {
    try {
      // Запрашиваем разрешения на сохранение
      PermissionStatus status;
      if (Platform.isAndroid) {
        final androidInfo = await DeviceInfoPlugin().androidInfo;
        if (androidInfo.version.sdkInt >= 33) {
          status = await Permission.photos.request();
        } else {
          status = await Permission.storage.request();
        }
      } else if (Platform.isIOS) {
        status = await Permission.photos.request();
      } else {
        status = PermissionStatus.granted;
      }

      if (!status.isGranted) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('⚠️ Требуется разрешение на сохранение файлов'),
              backgroundColor: Colors.orange,
              duration: Duration(seconds: 3),
            ),
          );
        }
        return;
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Сохранение QR кода...'),
            duration: Duration(seconds: 2),
          ),
        );
      }

      // Получаем изображение из RepaintBoundary
      final boundary = qrKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return;

      final image = await boundary.toImage(pixelRatio: 3.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      final bytes = byteData!.buffer.asUint8List();

      // Получаем временную директорию
      final tempDir = await getTemporaryDirectory();
      final fileName = 'lidle_qr_advert_${widget.advertId}.png';
      final file = File('${tempDir.path}/$fileName');

      // Сохраняем файл временно
      await file.writeAsBytes(bytes);

      // Сохраняем в галерею используя методы платформы
      if (Platform.isAndroid) {
        await _saveToAndroidGallery(file);
      } else if (Platform.isIOS) {
        await _saveToIOSGallery(file);
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('✅ QR код успешно сохранен в галерею!'),
            backgroundColor: Colors.green,
            duration: const Duration(seconds: 2),
          ),
        );
      }

      // Очищаем временный файл
      if (await file.exists()) {
        await file.delete();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('❌ Ошибка при сохранении: $e'),
            backgroundColor: Colors.red,
            duration: const Duration(seconds: 3),
          ),
        );
      }
    }
  }

  /// Сохранить QR код в галерею Android
  Future<void> _saveToAndroidGallery(File file) async {
    try {
      final directory = Directory('/storage/emulated/0/DCIM/Camera');

      if (!await directory.exists()) {
        await directory.create(recursive: true);
      }

      final fileName = 'LIDLE_QR_${DateTime.now().millisecondsSinceEpoch}.png';
      final savedFile = File('${directory.path}/$fileName');

      await file.copy(savedFile.path);
    } catch (e) {
      try {
        final appDocDir = await getApplicationDocumentsDirectory();
        final picturesDir = Directory('${appDocDir.parent.path}/Pictures/LIDLE');

        if (!await picturesDir.exists()) {
          await picturesDir.create(recursive: true);
        }

        final fileName = 'LIDLE_QR_${DateTime.now().millisecondsSinceEpoch}.png';
        final savedFile = File('${picturesDir.path}/$fileName');
        await file.copy(savedFile.path);
      } catch (e2) {
        throw Exception('Ошибка сохранения на Android: $e, fallback: $e2');
      }
    }
  }

  /// Сохранить QR код в галерею iOS
  Future<void> _saveToIOSGallery(File file) async {
    try {
      final appDocDir = await getApplicationDocumentsDirectory();
      final fileName = 'LIDLE_QR_${DateTime.now().millisecondsSinceEpoch}.png';
      final savedFile = File('${appDocDir.path}/$fileName');
      await file.copy(savedFile.path);
    } catch (e) {
      throw Exception('Ошибка сохранения на iOS: $e');
    }
  }

  /// Функция для печати QR кода
  Future<void> _printQrCode() async {
    try {
      Navigator.pushNamed(context, '/qr_print_templates');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Ошибка: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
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
            // ───── Header ─────
            Padding(
              padding: const EdgeInsets.only(bottom: 20, right: 23),
              child: Row(children: const [Header()]),
            ),

            // ───── Back row ─────
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 25),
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
                        const Icon(
                          Icons.arrow_back_ios,
                          color: Colors.white,
                          size: 16,
                        ),
                        const SizedBox(width: 8),
                        const Text(
                          'Ваш QR-код',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  )
                ],
              ),
            ),

            const SizedBox(height: 10),

            // ───── Advert Info ─────
            Center(
              child: Column(
                children: [
                  const Text(
                    'Название объявления:',
                    style: TextStyle(
                      color: textSecondary,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    widget.advertTitle,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 8),

            Center(
              child: RichText(
                text: TextSpan(
                  children: [
                    const TextSpan(
                      text: 'Цена: ',
                      style: TextStyle(
                        color: textSecondary,
                        fontSize: 13,
                      ),
                    ),
                    TextSpan(
                      text: '${widget.advertPrice} ₽',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 15),

            // ───── QR CODE (CENTER) ─────
            Center(
              child: RepaintBoundary(
                key: qrKey,
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: QrImageView(
                    data: _getAdvertUrl(),
                    version: QrVersions.auto,
                    size: 280.0,
                    gapless: false,
                  ),
                ),
              ),
            ),

            const SizedBox(height: 15),

            // ───── Button 1: Share Link ─────
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 25),
              child: SizedBox(
                width: double.infinity,
                height: 47,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: accentColor,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                  onPressed: _shareLink,
                  icon: SvgPicture.asset(
                    'assets/home_page/share_outlined.svg',
                    width: 20,
                    height: 20,
                  ),
                  label: const Text(
                    'Поделиться ссылкой',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),

            const SizedBox(height: 12),

            // ───── Button 2: Save QR ─────
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 25),
              child: SizedBox(
                width: double.infinity,
                height: 47,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: accentColor,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                  onPressed: _saveQrToGallery,
                  icon: SvgPicture.asset(
                    'assets/user_qr/download-01.svg',
                    width: 20,
                    height: 20,
                  ),
                  label: const Text(
                    'Сохранение qr-код на телефон',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),

            const SizedBox(height: 12),

            // ───── Button 3: Print QR ─────
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 25),
              child: SizedBox(
                width: double.infinity,
                height: 47,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: accentColor),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                  onPressed: _printQrCode,
                  icon: const Icon(
                    Icons.print,
                    color: accentColor,
                  ),
                  label: const Text(
                    'Распечатать qr-код',
                    style: TextStyle(
                      color: accentColor,
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ),

            const SizedBox(height: 12),

            // ───── Button 4: Share QR ─────
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 25),
              child: SizedBox(
                width: double.infinity,
                height: 47,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: accentColor),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                  onPressed: _shareQrCode,
                  icon: SvgPicture.asset(
                    'assets/user_qr/share-01.svg',
                    width: 20,
                    height: 20,
                    colorFilter: const ColorFilter.mode(
                      accentColor,
                      BlendMode.srcIn,
                    ),
                  ),
                  label: const Text(
                    'Поделиться qr-код',
                    style: TextStyle(
                      color: accentColor,
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ),

            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}
