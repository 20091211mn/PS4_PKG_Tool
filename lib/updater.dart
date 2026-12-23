import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// رقم البناء ومستودع الإصدارات (يمررهما الـ CI بـ --dart-define).
const int kBuildNumber = int.fromEnvironment('BUILD_NUMBER', defaultValue: 0);
const String kRepo = String.fromEnvironment('REPO', defaultValue: '20091211mn/PS4_PKG_Tool');

class UpdateInfo {
  UpdateInfo(this.build, this.tag, this.apk, this.notes);
  final int build;
  final String tag;
  final String apk;
  final String notes;
}

enum UpdateStep { done, needsPermission, blockedSignature, notNewer, failed }

class AppUpdater {
  static const _ch = MethodChannel('ps4pkg/updater');
  static final GlobalKey<NavigatorState> navKey = GlobalKey<NavigatorState>();

  static Future<String> _get(String url) async {
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await c.getUrl(Uri.parse(url));
      req.headers.set(HttpHeaders.userAgentHeader, 'ps4-pkg-tool');
      final res = await req.close();
      if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
      return await res.transform(utf8.decoder).join();
    } finally {
      c.close(force: true);
    }
  }

  /// آخر نسخة منشورة (ملف صغير بدون حدود API) أو null لو أنت على الأحدث.
  static Future<UpdateInfo?> check() async {
    final m = jsonDecode(await _get('https://github.com/$kRepo/releases/download/app-meta/latest.json')) as Map<String, dynamic>;
    final build = (m['build'] as num).toInt();
    final apk = (m['apk'] ?? '') as String;
    if (apk.isEmpty || build <= kBuildNumber) return null;
    return UpdateInfo(build, (m['tag'] ?? 'v1.0.$build') as String, apk, ((m['notes'] ?? '') as String).trim());
  }

  static Future<String> _download(String url, void Function(double) onProgress) async {
    final dir = await _ch.invokeMethod<String>('cacheDir');
    final file = File('$dir/update.apk');
    if (await file.exists()) await file.delete();
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await c.getUrl(Uri.parse(url));
      final res = await req.close();
      if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
      final total = res.contentLength;
      var got = 0;
      final sink = file.openWrite();
      try {
        await for (final chunk in res) {
          sink.add(chunk);
          got += chunk.length;
          if (total > 0) onProgress(got / total);
        }
      } finally {
        await sink.close();
      }
      return file.path;
    } finally {
      c.close(force: true);
    }
  }

  /// تنزيل + فحص التوقيع والإصدار + فتح المثبّت.
  static Future<(UpdateStep, String?)> run(UpdateInfo u, void Function(double) onProgress) async {
    try {
      final path = await _download(u.apk, onProgress);
      try {
        final m = await _ch.invokeMapMethod<String, dynamic>('inspect', {'path': path});
        if (m != null) {
          if (m['sameSignature'] == false) return (UpdateStep.blockedSignature, null);
          final a = (m['archiveVersion'] as num?)?.toInt();
          final i = (m['installedVersion'] as num?)?.toInt();
          if (a != null && i != null && a <= i) return (UpdateStep.notNewer, null);
        }
      } catch (_) {}
      final r = await _ch.invokeMethod<String>('install', {'path': path});
      return (r == 'needs_permission' ? UpdateStep.needsPermission : UpdateStep.done, null);
    } catch (e) {
      return (UpdateStep.failed, '$e');
    }
  }

  static String message(UpdateStep s, String? err) {
    switch (s) {
      case UpdateStep.done:
        return 'فُتح المثبّت ✓ اضغط "تحديث" في نافذة التثبيت';
      case UpdateStep.needsPermission:
        return 'فعّل "السماح من هذا المصدر" ثم ارجع واضغط تحديث مرة ثانية';
      case UpdateStep.blockedSignature:
        return 'النسخة الجديدة بتوقيع مختلف: احذف التطبيق القديم وثبّت الجديد مرة واحدة';
      case UpdateStep.notNewer:
        return 'الملف المنزّل ليس أحدث من نسختك';
      case UpdateStep.failed:
        return 'فشل التحديث: ${err ?? ''}';
    }
  }

  /// عند فتح التطبيق: لو في نسخة جديدة يطلع سؤال تحديث.
  static Future<void> autoCheck() async {
    if (!Platform.isAndroid) return;
    try {
      await Future.delayed(const Duration(seconds: 3));
      final u = await check();
      final ctx = navKey.currentContext;
      if (u != null && ctx != null && ctx.mounted) await promptAndUpdate(ctx, u);
    } catch (_) {}
  }

  static Future<void> promptAndUpdate(BuildContext context, UpdateInfo u) async {
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('إصدار جديد ${u.tag}'),
        content: Text(u.notes.isEmpty ? 'يتوفر تحديث للتطبيق. تبي تحدّث الحين؟' : u.notes),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('لاحقاً')),
          ElevatedButton(onPressed: () => Navigator.pop(c, true), child: const Text('تحديث')),
        ],
      ),
    );
    if (go != true || !context.mounted) return;
    final progress = ValueNotifier<double>(0);
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (c) => AlertDialog(
        title: const Text('جاري تنزيل التحديث...'),
        content: ValueListenableBuilder<double>(
          valueListenable: progress,
          builder: (_, v, __) => Column(mainAxisSize: MainAxisSize.min, children: [
            LinearProgressIndicator(value: v == 0 ? null : v),
            const SizedBox(height: 10),
            Text('${(v * 100).toStringAsFixed(0)}%'),
          ]),
        ),
      ),
    );
    final r = await run(u, (v) => progress.value = v);
    if (context.mounted) {
      Navigator.of(context, rootNavigator: true).pop();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message(r.$1, r.$2)), duration: const Duration(seconds: 6)));
    }
  }
}

/// عنصر "فحص التحديث" في الإعدادات.
class UpdateTile extends StatefulWidget {
  const UpdateTile({super.key});
  @override
  State<UpdateTile> createState() => _UpdateTileState();
}

class _UpdateTileState extends State<UpdateTile> {
  bool _busy = false;
  String _sub = 'اضغط للفحص (البناء الحالي: $kBuildNumber)';

  Future<void> _tap() async {
    if (_busy) return;
    setState(() { _busy = true; _sub = 'جاري الفحص...'; });
    try {
      final u = await AppUpdater.check();
      if (!mounted) return;
      if (u == null) {
        setState(() => _sub = 'أنت على أحدث نسخة ✓ (البناء $kBuildNumber)');
      } else {
        setState(() => _sub = 'يتوفر ${u.tag}');
        await AppUpdater.promptAndUpdate(context, u);
      }
    } catch (e) {
      if (mounted) setState(() => _sub = 'تعذر الفحص: $e');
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
      title: const Text('فحص التحديث'),
      subtitle: Text(_sub),
      onTap: _tap,
    );
  }
}
