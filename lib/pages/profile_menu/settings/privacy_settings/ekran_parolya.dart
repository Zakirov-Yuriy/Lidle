// ============================================================
// "Экран пароля: придумать или сменить"
// ============================================================
//
// ЗАЧЕМ (21.12.2026). Экрана пароля в приложении не было вовсе. Человек,
// заведённый по почте, не мог сменить пароль, а человек из соцсети не мог его
// даже завести, хотя без пароля он не войдёт с компьютера и не удалит
// аккаунт.
//
// ОДИН ЭКРАН НА ДВА СЛУЧАЯ. Разница между «придумать» и «сменить» ровно в
// одном поле: текущий пароль. Два почти одинаковых экрана разъехались бы уже
// на второй правке.

import 'package:flutter/material.dart';

import 'package:lidle/services/bezopasnost_service.dart';
import 'package:lidle/widgets/components/header.dart';

class EkranParolya extends StatefulWidget {
  /// Есть ли у человека свой пароль. От этого зависит, спрашивать ли текущий.
  final bool estParol;

  const EkranParolya({super.key, required this.estParol});

  @override
  State<EkranParolya> createState() => _EkranParolyaState();
}

class _EkranParolyaState extends State<EkranParolya> {
  static const _fon = Color(0xFF243241);
  static const _pole = Color(0xFF1F2C3A);
  static const _akcent = Color(0xFF00B7FF);

  final _tekushchiy = TextEditingController();
  final _novyy = TextEditingController();
  final _povtor = TextEditingController();

  bool _idet = false;
  String? _oshibka;

  @override
  void dispose() {
    _tekushchiy.dispose();
    _novyy.dispose();
    _povtor.dispose();
    super.dispose();
  }

  String get _zagolovok =>
      widget.estParol ? 'Смена пароля' : 'Придумать пароль';

  Future<void> _sohranit() async {
    final novyy = _novyy.text.trim();
    final povtor = _povtor.text.trim();
    final tekushchiy = _tekushchiy.text.trim();

    if (novyy.length < 8) {
      setState(() => _oshibka = 'Пароль не короче восьми знаков.');

      return;
    }

    if (novyy != povtor) {
      setState(() => _oshibka = 'Пароли не совпадают.');

      return;
    }

    if (widget.estParol && tekushchiy.isEmpty) {
      setState(() => _oshibka = 'Введите текущий пароль.');

      return;
    }

    setState(() {
      _idet = true;
      _oshibka = null;
    });

    try {
      final otvet = widget.estParol
          ? await BezopasnostService.smenitParol(
              tekushchiy: tekushchiy,
              novyy: novyy,
            )
          : await BezopasnostService.zadatParol(novyy);

      if (!mounted) return;

      if (otvet['success'] == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              widget.estParol
                  ? 'Пароль изменён.'
                  : 'Пароль задан. Теперь по нему можно войти с любого устройства.',
            ),
            backgroundColor: Colors.green,
          ),
        );

        Navigator.of(context).pop(true);

        return;
      }

      setState(() {
        _oshibka = otvet['message']?.toString() ?? 'Не получилось сохранить пароль.';
      });
    } catch (e) {
      if (!mounted) return;

      setState(() => _oshibka = 'Не получилось сохранить пароль. Попробуйте ещё раз.');
    } finally {
      if (mounted) setState(() => _idet = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _fon,
      body: SafeArea(
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(bottom: 20, right: 23),
                child: Row(children: [Header()]),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 25),
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: () => Navigator.pop(context),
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
                          Text(
                            _zagolovok,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text(
                        'Назад',
                        style: TextStyle(color: _akcent, fontSize: 16),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 25),
                child: Text(
                  widget.estParol
                      ? 'Введите текущий пароль и придумайте новый.'
                      : 'Пароль нужен, чтобы входить с компьютера и с других '
                          'телефонов, а ещё чтобы восстановить доступ, если '
                          'соцсеть окажется недоступна.',
                  style: const TextStyle(
                    color: Colors.white54,
                    fontSize: 15,
                    height: 1.4,
                  ),
                ),
              ),
              const SizedBox(height: 24),
              if (widget.estParol)
                _poleParolya(
                  podpis: 'Текущий пароль',
                  upravlenie: _tekushchiy,
                ),
              _poleParolya(podpis: 'Новый пароль', upravlenie: _novyy),
              _poleParolya(podpis: 'Повторите новый', upravlenie: _povtor),
              if (_oshibka != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(25, 4, 25, 0),
                  child: Text(
                    _oshibka!,
                    style: const TextStyle(
                      color: Color(0xFFFF6B6B),
                      fontSize: 14,
                    ),
                  ),
                ),
              const SizedBox(height: 24),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 25),
                child: SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _akcent,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    onPressed: _idet ? null : _sohranit,
                    child: _idet
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : Text(widget.estParol ? 'Сохранить' : 'Задать пароль'),
                  ),
                ),
              ),
              const SizedBox(height: 32),
            ],
          ),
        ),
      ),
    );
  }

  Widget _poleParolya({
    required String podpis,
    required TextEditingController upravlenie,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(25, 0, 25, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            podpis,
            style: const TextStyle(color: Colors.white, fontSize: 15),
          ),
          const SizedBox(height: 6),
          TextField(
            controller: upravlenie,
            obscureText: true,
            style: const TextStyle(color: Colors.white, fontSize: 16),
            decoration: InputDecoration(
              filled: true,
              fillColor: _pole,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 12,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(6),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
