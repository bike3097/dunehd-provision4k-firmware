package com.dunehd.remote.data.security

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import com.dunehd.remote.core.DuneLog
import java.security.GeneralSecurityException
import java.security.KeyStore
import java.util.Base64
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** 凭据加解密接口：持久化层只接触密文，内存中的 DeviceConfig 使用明文。 */
interface CredentialCipher {
    fun encrypt(plainText: String): String
    fun decrypt(stored: String): String
}

/**
 * 使用 Android Keystore 中不可导出的 AES-GCM 密钥加密密码。
 * 密文格式：`enc:v1:` + Base64(12 字节 IV + 密文 + 16 字节认证标签)。
 * 旧版本明文密码不带前缀，读取时原样返回并在下次保存时自动迁移为密文。
 */
class AndroidKeystoreCredentialCipher : CredentialCipher {

    private val keyStore: KeyStore by lazy {
        KeyStore.getInstance(ANDROID_KEYSTORE).apply { load(null) }
    }

    @Synchronized
    private fun getOrCreateKey(): SecretKey {
        val existing = keyStore.getKey(KEY_ALIAS, null) as? SecretKey
        if (existing != null) return existing
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, ANDROID_KEYSTORE)
        val spec = KeyGenParameterSpec.Builder(
            KEY_ALIAS,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(KEY_SIZE_BITS)
            .build()
        generator.init(spec)
        DuneLog.i("Security", "Generated AES-256 credential key in Android Keystore")
        return generator.generateKey()
    }

    override fun encrypt(plainText: String): String {
        if (plainText.isEmpty()) return ""
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.ENCRYPT_MODE, getOrCreateKey())
        val encrypted = cipher.doFinal(plainText.toByteArray(Charsets.UTF_8))
        val combined = cipher.iv + encrypted
        return PREFIX + Base64.getEncoder().withoutPadding().encodeToString(combined)
    }

    override fun decrypt(stored: String): String {
        if (stored.isEmpty()) return ""
        if (!stored.startsWith(PREFIX)) return stored
        val combined = try {
            Base64.getDecoder().decode(stored.removePrefix(PREFIX))
        } catch (e: IllegalArgumentException) {
            DuneLog.w("Security", "Stored credential has invalid Base64 encoding", e)
            return ""
        }
        if (combined.size <= IV_SIZE_BYTES) {
            DuneLog.w("Security", "Stored credential payload is too short")
            return ""
        }
        return try {
            val cipher = Cipher.getInstance(TRANSFORMATION)
            val spec = GCMParameterSpec(TAG_LENGTH_BITS, combined, 0, IV_SIZE_BYTES)
            cipher.init(Cipher.DECRYPT_MODE, getOrCreateKey(), spec)
            val decrypted = cipher.doFinal(combined, IV_SIZE_BYTES, combined.size - IV_SIZE_BYTES)
            String(decrypted, Charsets.UTF_8)
        } catch (e: GeneralSecurityException) {
            DuneLog.w("Security", "Credential decryption failed", e)
            ""
        } catch (e: IllegalArgumentException) {
            DuneLog.w("Security", "Credential payload format invalid", e)
            ""
        }
    }

    private companion object {
        const val ANDROID_KEYSTORE = "AndroidKeyStore"
        const val KEY_ALIAS = "dune_remote_credentials"
        const val TRANSFORMATION = "AES/GCM/NoPadding"
        const val PREFIX = "enc:v1:"
        const val IV_SIZE_BYTES = 12
        const val TAG_LENGTH_BITS = 128
        const val KEY_SIZE_BITS = 256
    }
}
