// ============================================================
// "Безопасность аккаунта"
// ============================================================
//
// ЗАЧЕМ (21.12.2026, просьба Александра). Блок «Безопасность» на экране
// конфиденциальности: через что человек завёлся, есть ли у него свой пароль,
// как его придумать, сменить и как удалить аккаунт.
//
// ГЛАВНОЕ, ЧТО ТУТ НАДО ПОНИМАТЬ. У человека, вошедшего через ВК или Яндекс,
// пароля НЕТ: сервер записал за него случайную строку, которой он не знает.
// Поэтому он не войдёт с компьютера, где его соцсети нет, не восстановит
// доступ и не удалит аккаунт. Сервер теперь отмечает, придумал ли человек
// пароль сам, и по этой отметке экран решает, что показать.

import 'package:lidle/services/api_service.dart';
import 'package:lidle/services/token_service.dart';

/// Что сервер рассказывает о безопасности аккаунта.
class SvedeniyaBezopasnosti {
  /// Как человек завёлся: `email`, `vk` или `yandex`.
  final String sposob;

  /// Придумал ли он пароль сам.
  final bool estParol;

  /// Когда ставил пароль последний раз. Пусто, если своего пароля нет.
  final String? kogdaParol;

  /// Можно ли прямо сейчас придумать первый пароль. Нельзя, пока почта
  /// служебная или неподтверждённая: восстанавливать пароль было бы некуда.
  final bool mozhnoZadatParol;

  /// Настоящая почта. Пусто, если у человека служебный адрес.
  final String? pochta;

  /// Подтверждена ли почта.
  final bool pochtaPodtverzhdena;

  /// Пора ли напомнить про пароль: соцвход, пароля нет, прошло три дня.
  /// Сколько раз показывать окно, решает приложение.
  final bool poraNapomnit;

  const SvedeniyaBezopasnosti({
    required this.sposob,
    required this.estParol,
    required this.kogdaParol,
    required this.mozhnoZadatParol,
    required this.pochta,
    required this.pochtaPodtverzhdena,
    required this.poraNapomnit,
  });

  /// Название способа входа по-человечески.
  String get sposobNazvanie {
    switch (sposob) {
      case 'vk':
        return 'ВК';
      case 'yandex':
        return 'Яндекс';
      default:
        return 'почту';
    }
  }

  /// Заводился ли человек через соцсеть.
  bool get cherezSocset => sposob == 'vk' || sposob == 'yandex';

  factory SvedeniyaBezopasnosti.razobrat(Map<String, dynamic> dannye) {
    return SvedeniyaBezopasnosti(
      sposob: (dannye['registered_via'] ?? 'email').toString(),
      estParol: dannye['has_password'] == true,
      kogdaParol: dannye['password_set_at']?.toString(),
      mozhnoZadatParol: dannye['can_set_password'] == true,
      pochta: dannye['email']?.toString(),
      pochtaPodtverzhdena: dannye['email_verified'] == true,
      poraNapomnit: dannye['remind_password'] == true,
    );
  }
}

class BezopasnostService {
  /// Забрать сведения из профиля.
  ///
  /// Отдельным запросом, а не из общего состояния профиля: блок открывают
  /// редко, зато после смены пароля данные должны обновиться сразу, а общее
  /// состояние живёт из кеша.
  static Future<SvedeniyaBezopasnosti?> svedeniya() async {
    final token = TokenService.currentToken;

    if (token == null || token.isEmpty) return null;

    final otvet = await ApiService.get('/me', token: token);

    final spisok = otvet['data'];

    if (spisok is! List || spisok.isEmpty || spisok.first is! Map) return null;

    final chelovek = Map<String, dynamic>.from(spisok.first as Map);

    final blok = chelovek['security'];

    if (blok is! Map) return null;

    return SvedeniyaBezopasnosti.razobrat(Map<String, dynamic>.from(blok));
  }

  /// Придумать первый пароль. Старый не спрашиваем: его не существует.
  static Future<Map<String, dynamic>> zadatParol(String parol) async {
    final token = TokenService.currentToken;

    return await ApiService.post(
      '/me/settings/password/create',
      {'password': parol, 'password_confirmation': parol},
      token: token,
    );
  }

  /// Сменить пароль, зная старый.
  ///
  /// Ручка объявлена как PUT и живёт под `settings`. В приложении лежал вызов
  /// на `/me/password` через POST: он не сработал бы ни разу, но его никто и
  /// не звал, экрана смены пароля не было вовсе.
  static Future<Map<String, dynamic>> smenitParol({
    required String tekushchiy,
    required String novyy,
  }) async {
    final token = TokenService.currentToken;

    return await ApiService.put(
      '/me/settings/password',
      {
        'current_password': tekushchiy,
        'password': novyy,
        'password_confirmation': novyy,
      },
      token: token,
    );
  }

  /// Выслать код на почту для удаления аккаунта.
  static Future<Map<String, dynamic>> kodNaUdalenie() async {
    final token = TokenService.currentToken;

    return await ApiService.post(
      '/me/settings/account/delete-code',
      <String, dynamic>{},
      token: token,
    );
  }
}
