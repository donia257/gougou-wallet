package com.dailyledger.daily_ledger

import android.content.Intent
import android.content.SharedPreferences
import android.content.pm.PackageManager
import android.os.Build
import android.provider.Settings
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyPermanentlyInvalidatedException
import android.security.keystore.KeyProperties
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricPrompt
import androidx.core.content.ContextCompat
import androidx.fragment.app.FragmentActivity
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.security.KeyStore
import java.security.SecureRandom
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey

class RecycleBiometricHandler(
    private val activity: FragmentActivity,
    private val preferences: SharedPreferences,
) : MethodChannel.MethodCallHandler {
    private val keyName = "wallet-recycle-fingerprint"
    private val flag = "recycle_fingerprint_enabled"
    private val authenticators = BiometricManager.Authenticators.BIOMETRIC_STRONG
    private var prompt: BiometricPrompt? = null
    private val supported get() = activity.packageManager.hasSystemFeature(PackageManager.FEATURE_FINGERPRINT)
    private val available get() = supported &&
        BiometricManager.from(activity).canAuthenticate(authenticators) == BiometricManager.BIOMETRIC_SUCCESS
    private val enabled get() = preferences.getBoolean(flag, false)

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "status" -> result.success(mapOf(
                    "supported" to supported, "available" to available, "enabled" to enabled,
                ))
                "enable" -> authenticate(enrolling = true, result)
                "unlock" -> authenticate(enrolling = false, result)
                "disable" -> {
                    check(prompt == null)
                    clearEnrollment()
                    result.success(null)
                }
                "settings" -> {
                    val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                        Intent(Settings.ACTION_BIOMETRIC_ENROLL)
                            .putExtra(Settings.EXTRA_BIOMETRIC_AUTHENTICATORS_ALLOWED, authenticators)
                    } else {
                        Intent(Settings.ACTION_SECURITY_SETTINGS)
                    }
                    activity.startActivity(intent)
                    result.success(null)
                }
                "cancel" -> {
                    prompt?.cancelAuthentication()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (_: Exception) {
            result.error("biometric_unavailable", "暂时无法使用系统指纹，请使用回收站密码", null)
        }
    }

    private fun keyStore(): KeyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }

    private fun clearEnrollment() {
        preferences.edit().remove(flag).apply()
        keyStore().deleteEntry(keyName)
    }

    @Suppress("DEPRECATION")
    private fun makeKey(): SecretKey {
        val spec = KeyGenParameterSpec.Builder(keyName, KeyProperties.PURPOSE_ENCRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_CBC)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_PKCS7)
            .setUserAuthenticationRequired(true)
            .setInvalidatedByBiometricEnrollment(true)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            spec.setUserAuthenticationParameters(0, KeyProperties.AUTH_BIOMETRIC_STRONG)
        } else {
            spec.setUserAuthenticationValidityDurationSeconds(-1)
        }
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").run {
            init(spec.build())
            generateKey()
        }
    }

    private fun authenticate(enrolling: Boolean, result: MethodChannel.Result) {
        if (prompt != null || !available || enrolling == enabled) {
            result.success(false)
            return
        }
        val cipher = Cipher.getInstance("AES/CBC/PKCS7Padding")
        try {
            val key = if (enrolling) makeKey() else keyStore().getKey(keyName, null) as? SecretKey
            if (key == null) {
                clearEnrollment()
                result.error("biometric_changed", "请先用回收站密码解锁，再重新设置指纹", null)
                return
            }
            cipher.init(Cipher.ENCRYPT_MODE, key)
        } catch (_: KeyPermanentlyInvalidatedException) {
            clearEnrollment()
            result.error("biometric_changed", "手机指纹已变化，请用回收站密码重新设置", null)
            return
        }
        val biometric = BiometricPrompt(
            activity,
            ContextCompat.getMainExecutor(activity),
            object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationError(code: Int, message: CharSequence) {
                    prompt = null
                    if (enrolling) runCatching { clearEnrollment() }
                    result.success(false)
                }

                override fun onAuthenticationSucceeded(authentication: BiometricPrompt.AuthenticationResult) {
                    prompt = null
                    try {
                        val confirmed = checkNotNull(authentication.cryptoObject?.cipher)
                        // Complete one Keystore operation, which is authorized by this prompt only.
                        confirmed.doFinal(ByteArray(16).also { SecureRandom().nextBytes(it) })
                        if (enrolling) preferences.edit().putBoolean(flag, true).apply()
                        result.success(true)
                    } catch (_: Exception) {
                        if (enrolling) runCatching { clearEnrollment() }
                        result.error("biometric_unavailable", "指纹验证未完成，请使用回收站密码", null)
                    }
                }
            },
        )
        val info = BiometricPrompt.PromptInfo.Builder()
            .setTitle(if (enrolling) "启用回收站指纹解锁" else "解锁回收站")
            .setSubtitle("用手机验证指纹")
            .setNegativeButtonText("取消")
            .setAllowedAuthenticators(authenticators)
            .build()
        prompt = biometric
        try {
            biometric.authenticate(info, BiometricPrompt.CryptoObject(cipher))
        } catch (error: Exception) {
            prompt = null
            if (enrolling) runCatching { clearEnrollment() }
            throw error
        }
    }
}
