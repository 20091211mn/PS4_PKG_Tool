import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';

/// تحديثات "إضافات" (Code Push) عبر Shorebird: تنزل تعديلات الكود فقط
/// (حجمها صغير جداً) بدون تنزيل التطبيق كامل.
class AppUpdater {
  static final ShorebirdUpdater _u = ShorebirdUpdater();

  /// يفحص وينزّل التحديث بصمت عند فتح التطبيق (يتفعّل في التشغيل التالي).
  static Future<void> autoCheck() async {
    try {
      if (!_u.isAvailable) return;
      final s = await _u.checkForUpdate();
      if (s == UpdateStatus.outdated) await _u.update();
    } catch (_) {}
  }

  static Future<int?> currentPatch() async {
    try {
      if (!_u.isAvailable) return null;
      return (await _u.readCurrentPatch())?.number;
    } catch (_) {
      return null;
    }
  }
}

/// عنصر في صفحة الإعدادات: فحص وتنزيل الإضافات يدوياً.
class UpdateTile extends StatefulWidget {
  const UpdateTile({super.key});
  @override
  State<UpdateTile> createState() => _UpdateTileState();
}

class _UpdateTileState extends State<UpdateTile> {
  static final ShorebirdUpdater _u = ShorebirdUpdater();
  bool _busy = false;
  String _sub = 'اضغط للفحص عن إضافات جديدة';
  bool _restart = false;

  @override
  void initState() {
    super.initState();
    _showVersion();
  }

  Future<void> _showVersion() async {
    final p = await AppUpdater.currentPatch();
    if (!mounted) return;
    setState(() => _sub = p == null ? 'الإضافات: لا يوجد (النسخة الأساسية)' : 'رقم الإضافة الحالية: $p');
  }

  Future<void> _check() async {
    if (_busy) return;
    if (_restart) {
      SystemNavigator.pop();
      return;
    }
    setState(() { _busy = true; _sub = 'جاري الفحص...'; });
    try {
      if (!_u.isAvailable) {
        setState(() => _sub = 'التحديث التلقائي غير متاح في هذه النسخة. ثبّت نسخة Release الجديدة مرة واحدة.');
        return;
      }
      final s = await _u.checkForUpdate();
      switch (s) {
        case UpdateStatus.upToDate:
          setState(() => _sub = 'أنت على آخر إضافة ✓');
          break;
        case UpdateStatus.outdated:
          setState(() => _sub = 'جاري تنزيل الإضافة...');
          await _u.update();
          setState(() { _restart = true; _sub = 'تم التنزيل ✓ اضغط هنا لإغلاق التطبيق، ثم افتحه من جديد'; });
          break;
        case UpdateStatus.restartRequired:
          setState(() { _restart = true; _sub = 'الإضافة جاهزة ✓ اضغط هنا لإغلاق التطبيق ثم افتحه'; });
          break;
        default:
          setState(() => _sub = 'التحديث غير متاح حالياً');
      }
    } catch (e) {
      setState(() => _sub = 'فشل التحديث: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: _busy
          ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
          : const Icon(Icons.system_update, color: Color(0xFF7C4DFF)),
      title: const Text('تحديث الإضافات (بدون تنزيل التطبيق)'),
      subtitle: Text(_sub),
      onTap: _check,
    );
  }
}
