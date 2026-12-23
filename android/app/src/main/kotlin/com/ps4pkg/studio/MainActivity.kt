package com.ps4pkg.studio

import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private fun versionCodeOf(p: PackageInfo): Long =
        if (Build.VERSION.SDK_INT >= 28) p.longVersionCode else p.versionCode.toLong()

    @Suppress("DEPRECATION")
    private fun signersOf(p: PackageInfo): Set<String> {
        val sigs = if (Build.VERSION.SDK_INT >= 28) {
            p.signingInfo?.apkContentsSigners
        } else {
            p.signatures
        } ?: return emptySet()
        return sigs.map { it.toCharsString() }.toSet()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ps4pkg/updater")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "cacheDir" -> result.success(cacheDir.absolutePath)
                    "inspect" -> {
                        val path = call.argument<String>("path")
                        try {
                            if (path == null) throw IllegalArgumentException("path missing")
                            val flags =
                                if (Build.VERSION.SDK_INT >= 28) PackageManager.GET_SIGNING_CERTIFICATES
                                else PackageManager.GET_SIGNATURES
                            val installed = packageManager.getPackageInfo(packageName, flags)
                            val archive = packageManager.getPackageArchiveInfo(path, flags)
                            val out = HashMap<String, Any?>()
                            out["installedVersion"] = versionCodeOf(installed)
                            if (archive != null) {
                                out["archiveVersion"] = versionCodeOf(archive)
                                val a = signersOf(archive)
                                val b = signersOf(installed)
                                out["sameSignature"] =
                                    if (a.isEmpty() || b.isEmpty()) null else a.intersect(b).isNotEmpty()
                            }
                            result.success(out)
                        } catch (e: Exception) {
                            result.error("inspect", e.message, null)
                        }
                    }
                    "install" -> {
                        val path = call.argument<String>("path")
                        if (path == null) {
                            result.error("arg", "path missing", null)
                        } else {
                            try {
                                if (Build.VERSION.SDK_INT >= 26 && !packageManager.canRequestPackageInstalls()) {
                                    startActivity(
                                        Intent(
                                            Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                            Uri.parse("package:$packageName")
                                        )
                                    )
                                    result.success("needs_permission")
                                } else {
                                    val uri = FileProvider.getUriForFile(
                                        this, "$packageName.fileprovider", File(path)
                                    )
                                    val i = Intent(Intent.ACTION_VIEW).apply {
                                        setDataAndType(uri, "application/vnd.android.package-archive")
                                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                                    }
                                    startActivity(i)
                                    result.success("started")
                                }
                            } catch (e: Exception) {
                                result.error("install", e.message, null)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
