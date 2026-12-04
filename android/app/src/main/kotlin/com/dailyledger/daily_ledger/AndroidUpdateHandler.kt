package com.dailyledger.daily_ledger

import android.app.Activity
import android.content.ClipData
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.content.pm.Signature
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest

class WalletUpdateFileProvider : FileProvider()

class AndroidUpdateHandler(private val activity: Activity) : MethodChannel.MethodCallHandler {
    private val cache get() = File(activity.cacheDir, "updates")

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "stagingDirectory" -> {
                    check(cache.isDirectory || cache.mkdirs()) { "无法创建安装包缓存" }
                    val cutoff = System.currentTimeMillis() - 24 * 60 * 60 * 1000L
                    cache.listFiles()?.filter {
                        it.name.startsWith("release-") && it.lastModified() < cutoff
                    }?.forEach { it.deleteRecursively() }
                    result.success(cache.absolutePath)
                }
                "install" -> {
                    val file = checkedPackage(call)
                    activity.runOnUiThread {
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                                !activity.packageManager.canRequestPackageInstalls()) {
                                result.success("permissionRequired")
                                return@runOnUiThread
                            }
                            val uri = FileProvider.getUriForFile(
                                activity, "${activity.packageName}.updates", file
                            )
                            activity.startActivity(Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(uri, "application/vnd.android.package-archive")
                                clipData = ClipData.newRawUri("wallet update", uri)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            })
                            result.success("opened")
                        } catch (_: Exception) {
                            result.error("update_installer", "无法打开 Android 安装器", null)
                        }
                    }
                }
                "installSettings" -> activity.runOnUiThread {
                    try {
                        activity.startActivity(Intent(
                            Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                            Uri.parse("package:${activity.packageName}")
                        ))
                        result.success(null)
                    } catch (_: Exception) {
                        result.error("update_settings", "无法打开安装授权设置", null)
                    }
                }
                else -> result.notImplemented()
            }
        } catch (error: IllegalStateException) {
            result.error("update_invalid", error.message, null)
        } catch (_: Exception) {
            result.error("update_io", "安装包无法读取，请重新下载", null)
        }
    }

    @Suppress("DEPRECATION")
    private fun checkedPackage(call: MethodCall): File {
        val file = File(call.argument<String>("path") ?: "").canonicalFile
        val folder = file.parentFile
        val build = call.argument<Int>("build")
        val version = call.argument<String>("version")
        val digest = call.argument<String>("sha256")
        check(file.name == "update.apk" && folder != null && folder.parentFile == cache.canonicalFile &&
            folder.name.startsWith("release-") && file.isFile && file.length() in 1L..268435456L) {
            "安装包已失效，请重新下载"
        }
        check(Build.SUPPORTED_ABIS.contains("arm64-v8a")) { "本机不支持此 ARM64 安装包" }
        check(digest != null && digest.matches(Regex("[a-f0-9]{64}")) && sha256(file) == digest) {
            "安装包 SHA-256 校验失败"
        }
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P)
            PackageManager.GET_SIGNING_CERTIFICATES else PackageManager.GET_SIGNATURES
        val manager = activity.packageManager
        val candidate = manager.getPackageArchiveInfo(file.path, flags)
        val installed = manager.getPackageInfo(activity.packageName, flags)
        check(candidate != null && candidate.packageName == activity.packageName &&
            build != null && version != null && candidate.versionName == version &&
            versionCode(candidate) == build.toLong() && versionCode(candidate) > versionCode(installed)) {
            "安装包的应用标识或版本不匹配"
        }
        val installedSigners = signers(installed)
        check(installedSigners.isNotEmpty() && signers(candidate) == installedSigners) {
            "安装包签名与已安装应用不一致"
        }
        return file
    }

    @Suppress("DEPRECATION")
    private fun signers(info: PackageInfo): Set<Signature> =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P)
            info.signingInfo?.apkContentsSigners?.toSet().orEmpty()
        else info.signatures?.toSet().orEmpty()

    @Suppress("DEPRECATION")
    private fun versionCode(info: PackageInfo): Long =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) info.longVersionCode
        else info.versionCode.toLong()

    private fun sha256(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { source ->
            val buffer = ByteArray(64 * 1024)
            while (true) {
                val count = source.read(buffer)
                if (count < 0) break
                digest.update(buffer, 0, count)
            }
        }
        return digest.digest().joinToString("") { "%02x".format(it.toInt() and 0xff) }
    }
}
