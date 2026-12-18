import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:lidle/constants.dart';
import 'package:lidle/core/config/app_config.dart';

/// Вход через Яндекс (задача 63, 10.12.2026).
///
/// КАК ЭТО РАБОТАЕТ. Приложение открывает НАШ адрес, а не адрес Яндекса:
/// `/v1/auth/yandex/start?mode=app`. Дальше бэкенд сам уводит человека к
/// Яндексу, принимает его обратно, заводит или находит аккаунт и
/// возвращает одноразовый талон ссылкой `lidle://auth/yandex?ticket=...`.
/// Этот экран ловит ту ссылку и отдаёт талон наружу, а талон меняется на
/// токены отдельным запросом.
///
/// ПОЧЕМУ ТАЛОН, А НЕ ТОКЕНЫ СРАЗУ. Возврат приходит в браузер, и токены
/// оказались бы в адресной строке: в истории, в логах, в чужих руках.
/// Талон живёт пять минут, работает один раз и сам по себе ничего не
/// открывает.
///
/// ПОЧЕМУ WEBVIEW, А НЕ СИСТЕМНЫЙ БРАУЗЕР. В WebView ссылку возврата мы
/// перехватываем сами, и приложению не нужны ни новые зависимости, ни
/// правка манифестов под схему `lidle://`. Ровно так же здесь сделан вход
/// через VK ID, см. `social_login_webview.dart`.
///
/// Ссылку ловим на трёх хуках сразу: `webview_flutter` не всегда зовёт
/// `onNavigationRequest` на последнем перенаправлении, и без подстраховки
/// вход иногда не доходил до конца.
class YandexLoginWebView extends StatefulWidget {
  /// Согласия, уже отмеченные на экране регистрации (задача 127,
  /// 18.12.2026). Уходят вместе с началом входа, чтобы новому человеку не
  /// показывали те же галочки второй раз, теперь уже на нашей странице.
  final Map<String, bool>? soglasiya;

  const YandexLoginWebView({super.key, this.soglasiya});

  @override
  State<YandexLoginWebView> createState() => _YandexLoginWebViewState();
}

class _YandexLoginWebViewState extends State<YandexLoginWebView> {
  /// Схема возврата. Её же отдаёт бэкенд в настройке `YANDEX_APP_LINK`.
  static const String _vozvrat = 'lidle://auth/yandex';

  late final WebViewController _controller;

  /// Талон приходит один раз, а хуков три: без этого флага экран
  /// закрывался бы трижды.
  bool _handled = false;

  @override
  void initState() {
    super.initState();

    final soglasiya = widget.soglasiya ?? const <String, bool>{};

    final hvost = soglasiya.entries
        .map((e) => '&consent_${e.key}=${e.value ? 1 : 0}')
        .join();

    final url = '${AppConfig().apiBaseUrl}/auth/yandex/start?mode=app$hvost';

    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            if (_poymatTalon(request.url)) {
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
          onPageStarted: (url) => _poymatTalon(url),
          onUrlChange: (change) {
            final u = change.url;
            if (u != null) _poymatTalon(u);
          },
        ),
      )
      ..loadRequest(Uri.parse(url));
  }

  /// Если это наша ссылка возврата с талоном, закрываем экран и отдаём его.
  bool _poymatTalon(String url) {
    if (_handled) return false;
    if (!url.startsWith(_vozvrat)) return false;

    final ticket = Uri.parse(url).queryParameters['ticket'];

    if (ticket == null || ticket.isEmpty) return false;

    _handled = true;

    if (mounted) {
      Navigator.of(context).pop(ticket);
    }

    return true;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: secondaryBackground,
      appBar: AppBar(
        backgroundColor: secondaryBackground,
        elevation: 0,
        iconTheme: const IconThemeData(color: textPrimary),
        title: const Text(
          'Вход через Яндекс',
          style: TextStyle(color: textPrimary, fontSize: 16),
        ),
      ),
      body: WebViewWidget(controller: _controller),
    );
  }
}
