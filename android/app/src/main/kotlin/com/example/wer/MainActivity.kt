package com.example.wer

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import com.ryanheise.audioservice.AudioServicePlugin
import io.flutter.plugin.common.MethodChannel
import android.content.ContentUris
import android.provider.MediaStore
import android.os.Build
import android.media.MediaMetadataRetriever

class MainActivity: FlutterActivity() {
    private val CHANNEL = "com.example.wer/media"

    override fun provideFlutterEngine(context: android.content.Context): FlutterEngine {
        return AudioServicePlugin.getFlutterEngine(context)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler {
            call, result ->
            when (call.method) {
                "getAllSongs" -> result.success(getAllSongs())
                "getAlbumArt" -> {
                    val path = call.argument<String>("path")
                    if (path != null) {
                        result.success(getAlbumArt(path))
                    } else {
                        result.success(null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun getAllSongs(): List<Map<String, String>> {
        val songs = mutableListOf<Map<String, String>>()

        val collection = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL)
        } else {
            MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
        }

        val projection = arrayOf(
            MediaStore.Audio.Media._ID,
            MediaStore.Audio.Media.TITLE,
            MediaStore.Audio.Media.ARTIST,
            MediaStore.Audio.Media.DATA,
            MediaStore.Audio.Media.ALBUM,
            MediaStore.Audio.Media.DURATION,
        )

        val selection = "${MediaStore.Audio.Media.IS_MUSIC} != 0"
        val sortOrder = "${MediaStore.Audio.Media.TITLE} ASC"

        val query = contentResolver.query(
            collection,
            projection,
            selection,
            null,
            sortOrder
        )

        query?.use { cursor ->
            val idColumn = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media._ID)
            val titleColumn = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.TITLE)
            val artistColumn = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ARTIST)
            val dataColumn = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DATA)
            val albumColumn = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ALBUM)
            val durationColumn = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DURATION)

            while (cursor.moveToNext()) {
                val id = cursor.getLong(idColumn)
                val title = cursor.getString(titleColumn) ?: "Unknown"
                val artist = cursor.getString(artistColumn) ?: "Unknown Artist"
                val data = cursor.getString(dataColumn) ?: ""
                val album = cursor.getString(albumColumn) ?: "Unknown Album"
                val duration = cursor.getLong(durationColumn)

                songs.add(mapOf(
                    "id" to id.toString(),
                    "title" to title,
                    "artist" to artist,
                    "path" to data,
                    "album" to album,
                    "duration" to duration.toString(),
                ))
            }
        }

        return songs
    }

    // ✅ Fetches album art from Android's MediaStore database
    private fun getAlbumArt(path: String): ByteArray? {
        return try {
            // Query MediaStore for album ID using file path
            val uri = MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
            val projection = arrayOf(MediaStore.Audio.Media.ALBUM_ID)
            val cursor = contentResolver.query(
                uri,
                projection,
                "${MediaStore.Audio.Media.DATA} = ?",
                arrayOf(path),
                null
            )
            val albumId = cursor?.use {
                if (it.moveToFirst())
                    it.getLong(it.getColumnIndexOrThrow(MediaStore.Audio.Media.ALBUM_ID))
                else null
            } ?: return null

            // Fetch art from Android's album art database
            val artUri = android.net.Uri.parse(
                "content://media/external/audio/albumart/$albumId"
            )
            val inputStream = contentResolver.openInputStream(artUri)
            inputStream?.use { it.readBytes() }
        } catch (e: Exception) {
            null
        }
    }
}