package com.stikerku.stikerku

import android.content.ContentProvider
import android.content.ContentValues
import android.content.UriMatcher
import android.content.res.AssetFileDescriptor
import android.database.Cursor
import android.database.MatrixCursor
import android.net.Uri
import android.os.ParcelFileDescriptor
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.FileNotFoundException

/**
 * Official WhatsApp Sticker ContentProvider implementation.
 * Reads packs index from filesDir/sticker_packs/packs.json and serves
 * pack metadata, sticker lists, and asset files (.webp / tray.png).
 */
class StickerContentProvider : ContentProvider() {

    companion object {
        const val STICKER_PACK_IDENTIFIER_IN_QUERY = "sticker_pack_identifier"
        const val STICKER_PACK_NAME_IN_QUERY = "sticker_pack_name"
        const val STICKER_PACK_PUBLISHER_IN_QUERY = "sticker_pack_publisher"
        const val STICKER_PACK_ICON_IN_QUERY = "sticker_pack_icon"
        const val ANDROID_APP_DOWNLOAD_LINK_IN_QUERY = "android_play_store_link"
        const val IOS_APP_DOWNLOAD_LINK_IN_QUERY = "ios_app_download_link"
        const val PUBLISHER_EMAIL = "sticker_pack_publisher_email"
        const val PUBLISHER_WEBSITE = "sticker_pack_publisher_website"
        const val PRIVACY_POLICY_WEBSITE = "sticker_pack_privacy_policy_website"
        const val LICENSE_AGREEMENT_WEBSITE = "sticker_pack_license_agreement_website"
        const val IMAGE_DATA_VERSION = "image_data_version"
        const val AVOID_CACHE = "whatsapp_will_not_cache_stickers"
        const val ANIMATED_STICKER_PACK = "animated_sticker_pack"

        const val STICKER_FILE_NAME_IN_QUERY = "sticker_file_name"
        const val STICKER_FILE_EMOJI_IN_QUERY = "sticker_emoji"
        const val STICKER_FILE_ACCESSIBILITY_TEXT_IN_QUERY = "sticker_accessibility_text"

        private const val METADATA = "metadata"
        private const val STICKERS = "stickers"
        private const val STICKERS_ASSET = "stickers_asset"

        private const val METADATA_CODE = 1
        private const val METADATA_CODE_FOR_SINGLE_PACK = 2
        private const val STICKERS_CODE = 3
        private const val STICKERS_ASSET_CODE = 4
    }

    private lateinit var uriMatcher: UriMatcher
    private lateinit var authority: String

    override fun onCreate(): Boolean {
        val ctx = context ?: return false
        authority = "${ctx.packageName}.stickercontentprovider"
        uriMatcher = UriMatcher(UriMatcher.NO_MATCH).apply {
            addURI(authority, METADATA, METADATA_CODE)
            addURI(authority, "$METADATA/*", METADATA_CODE_FOR_SINGLE_PACK)
            addURI(authority, "$STICKERS/*", STICKERS_CODE)
            addURI(authority, "$STICKERS_ASSET/*/*", STICKERS_ASSET_CODE)
        }
        return true
    }

    private fun loadPacksJson(): JSONArray {
        val ctx = context ?: return JSONArray()
        val packsFile = File(File(ctx.filesDir, "sticker_packs"), "packs.json")
        if (!packsFile.exists()) return JSONArray()
        return try {
            val content = packsFile.readText()
            val root = JSONObject(content)
            root.optJSONArray("sticker_packs") ?: JSONArray()
        } catch (_: Exception) {
            JSONArray()
        }
    }

    override fun query(
        uri: Uri,
        projection: Array<out String>?,
        selection: String?,
        selectionArgs: Array<out String>?,
        sortOrder: String?
    ): Cursor? {
        return when (uriMatcher.match(uri)) {
            METADATA_CODE -> getPackListCursor(loadPacksJson(), null)
            METADATA_CODE_FOR_SINGLE_PACK -> {
                val id = uri.lastPathSegment ?: return null
                getPackListCursor(loadPacksJson(), id)
            }
            STICKERS_CODE -> {
                val id = uri.lastPathSegment ?: return null
                getStickersCursor(loadPacksJson(), id)
            }
            else -> throw IllegalArgumentException("Unknown URI: $uri")
        }
    }

    private fun getPackListCursor(packs: JSONArray, filterId: String?): Cursor {
        val cursor = MatrixCursor(
            arrayOf(
                STICKER_PACK_IDENTIFIER_IN_QUERY,
                STICKER_PACK_NAME_IN_QUERY,
                STICKER_PACK_PUBLISHER_IN_QUERY,
                STICKER_PACK_ICON_IN_QUERY,
                ANDROID_APP_DOWNLOAD_LINK_IN_QUERY,
                IOS_APP_DOWNLOAD_LINK_IN_QUERY,
                PUBLISHER_EMAIL,
                PUBLISHER_WEBSITE,
                PRIVACY_POLICY_WEBSITE,
                LICENSE_AGREEMENT_WEBSITE,
                IMAGE_DATA_VERSION,
                AVOID_CACHE,
                ANIMATED_STICKER_PACK
            )
        )
        for (i in 0 until packs.length()) {
            val pack = packs.optJSONObject(i) ?: continue
            val id = pack.optString("identifier", "")
            if (filterId != null && id != filterId) continue
            cursor.addRow(
                arrayOf<Any>(
                    id,
                    pack.optString("name", "StikerKu Pack"),
                    pack.optString("publisher", "StikerKu"),
                    pack.optString("tray_image_file", "tray.png"),
                    pack.optString("android_play_store_link", ""),
                    pack.optString("ios_app_store_link", ""),
                    pack.optString("publisher_email", ""),
                    pack.optString("publisher_website", ""),
                    pack.optString("privacy_policy_website", ""),
                    pack.optString("license_agreement_website", ""),
                    pack.optString("image_data_version", "1"),
                    if (pack.optBoolean("avoid_cache", false)) 1 else 0,
                    if (pack.optBoolean("animated_sticker_pack", false)) 1 else 0
                )
            )
        }
        return cursor
    }

    private fun getStickersCursor(packs: JSONArray, packId: String): Cursor {
        val cursor = MatrixCursor(
            arrayOf(
                STICKER_FILE_NAME_IN_QUERY,
                STICKER_FILE_EMOJI_IN_QUERY,
                STICKER_FILE_ACCESSIBILITY_TEXT_IN_QUERY
            )
        )
        for (i in 0 until packs.length()) {
            val pack = packs.optJSONObject(i) ?: continue
            if (pack.optString("identifier") != packId) continue
            val stickers = pack.optJSONArray("stickers") ?: break
            for (j in 0 until stickers.length()) {
                val st = stickers.optJSONObject(j) ?: continue
                val fileName = st.optString("image_file", "")
                if (fileName.isEmpty()) continue
                val emojisArr = st.optJSONArray("emojis")
                val emojis = if (emojisArr != null && emojisArr.length() > 0) {
                    (0 until emojisArr.length()).joinToString(",") { emojisArr.optString(it, "😀") }
                } else {
                    "😀,✨"
                }
                val label = st.optString("name", "StikerKu")
                cursor.addRow(arrayOf<Any>(fileName, emojis, label))
            }
            break
        }
        return cursor
    }

    override fun openAssetFile(uri: Uri, mode: String): AssetFileDescriptor? {
        if (uriMatcher.match(uri) != STICKERS_ASSET_CODE) {
            throw FileNotFoundException("Unsupported asset URI: $uri")
        }
        val segments = uri.pathSegments
        if (segments.size != 3) {
            throw FileNotFoundException("Invalid asset URI segments: $uri")
        }
        val packId = segments[1]
        val fileName = segments[2]
        if (packId.contains("..") || fileName.contains("..") ||
            packId.contains("/") || fileName.contains("/")
        ) {
            throw SecurityException("Invalid path segment in URI: $uri")
        }

        val ctx = context ?: throw FileNotFoundException("Context unavailable")
        val assetFile = File(File(File(ctx.filesDir, "sticker_packs"), packId), fileName)
        if (!assetFile.exists()) {
            throw FileNotFoundException("Sticker asset not found: ${assetFile.absolutePath}")
        }
        val pfd = ParcelFileDescriptor.open(assetFile, ParcelFileDescriptor.MODE_READ_ONLY)
        return AssetFileDescriptor(pfd, 0, AssetFileDescriptor.UNKNOWN_LENGTH)
    }

    override fun getType(uri: Uri): String? {
        return when (uriMatcher.match(uri)) {
            METADATA_CODE -> "vnd.android.cursor.dir/vnd.$authority.$METADATA"
            METADATA_CODE_FOR_SINGLE_PACK -> "vnd.android.cursor.item/vnd.$authority.$METADATA"
            STICKERS_CODE -> "vnd.android.cursor.dir/vnd.$authority.$STICKERS"
            STICKERS_ASSET_CODE -> {
                val name = uri.lastPathSegment?.lowercase() ?: ""
                if (name.endsWith(".webp")) "image/webp" else "image/png"
            }
            else -> throw IllegalArgumentException("Unknown URI: $uri")
        }
    }

    override fun insert(uri: Uri, values: ContentValues?): Uri? =
        throw UnsupportedOperationException("Not supported")

    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?): Int =
        throw UnsupportedOperationException("Not supported")

    override fun update(
        uri: Uri,
        values: ContentValues?,
        selection: String?,
        selectionArgs: Array<out String>?
    ): Int = throw UnsupportedOperationException("Not supported")
}
