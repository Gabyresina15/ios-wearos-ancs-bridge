package com.ancsbridge.watch.ble

import com.ancsbridge.watch.health.WatchTelemetrySnapshot
import org.json.JSONArray
import org.json.JSONObject
import java.nio.charset.StandardCharsets

/**
 * Contrato JSON versionado del canal puente reloj ↔ iOS.
 * Campos desconocidos y comandos desconocidos se ignoran (backward compatible).
 */
object BridgeProtocol {
    const val VERSION: Int = 2

    const val CMD_SET_NOTIF_MODE: String = "SET_NOTIF_MODE"
    const val CMD_SET_DND: String = "SET_DND"
    const val CMD_CAMERA_STATUS: String = "CAMERA_STATUS"
    const val CMD_SET_WATCH_PREFS: String = "SET_WATCH_PREFS"
    const val CMD_GET_WATCH_CFG: String = "GET_WATCH_CFG"
    const val CMD_SET_PRIORITY: String = "SET_PRIORITY"
    const val CMD_TEST_HAPTIC: String = "TEST_HAPTIC"
    const val CMD_SET_FLASHLIGHT: String = "SET_FLASHLIGHT"
    const val CMD_SYNC_TIME: String = "SYNC_TIME"

    const val EVT_CAMERA_OPEN: String = "CAMERA_OPEN"
    const val EVT_CAMERA_CAPTURE: String = "CAMERA_CAPTURE"
    const val EVT_FIND_PHONE: String = "FIND_PHONE"
    const val EVT_MEDIA_CMD: String = "MEDIA_CMD"
    const val EVT_WATCH_CFG: String = "WATCH_CFG"
    const val EVT_PRIORITY_SYNC: String = "PRIORITY_SYNC"

    const val MODE_KEY: String = "mode"
    const val LEGACY_MUTED_KEY: String = "muted"
    const val STATUS_KEY: String = "status"

    const val CAMERA_STATUS_READY: String = "ready"
    const val CAMERA_STATUS_NEED_FOREGROUND: String = "need_foreground"
    const val CAMERA_STATUS_DENIED: String = "denied"
    const val CAMERA_STATUS_CAPTURED: String = "captured"
    const val CAMERA_STATUS_ERROR: String = "error"
    const val CAMERA_STATUS_SAVING: String = "saving"

    data class WatchPrefsPatch(
        val hapticStrength: WatchHapticStrength? = null,
        val notificationPrivacy: Boolean? = null,
        val allowSilentIosAlerts: Boolean? = null,
        val tileMetric: WatchTilePrimaryMetric? = null,
        val dailyStepGoal: Int? = null,
        val autoPanEnabled: Boolean? = null,
        val autoReconnectEnabled: Boolean? = null
    )

    fun encodeNotificationMode(mode: WatchNotificationMode): ByteArray {
        val json = JSONObject()
            .put("v", VERSION)
            .put(MODE_KEY, mode.wireValue)
        return json.toString().toByteArray(StandardCharsets.UTF_8)
    }

    fun decodeNotificationMode(bytes: ByteArray?): WatchNotificationMode? {
        if (bytes == null || bytes.isEmpty()) return null
        return decodeNotificationMode(String(bytes, StandardCharsets.UTF_8))
    }

    fun decodeNotificationMode(raw: String): WatchNotificationMode? {
        val trimmed = raw.trim()
        if (trimmed.isEmpty()) return null
        // Payload corto sin JSON (solo el valor wire).
        WatchNotificationMode.fromWire(trimmed)?.let { return it }
        return runCatching {
            val json = JSONObject(trimmed)
            WatchNotificationMode.fromWire(json.optString(MODE_KEY).ifBlank { null })
                ?: if (json.has(LEGACY_MUTED_KEY)) {
                    WatchNotificationMode.fromLegacyMutedFlag(json.optBoolean(LEGACY_MUTED_KEY))
                } else {
                    null
                }
        }.getOrNull()
    }

    fun decodeModeFromCommand(json: JSONObject): WatchNotificationMode? {
        WatchNotificationMode.fromWire(json.optString(MODE_KEY).ifBlank { null })?.let { return it }
        if (json.has(LEGACY_MUTED_KEY)) {
            return WatchNotificationMode.fromLegacyMutedFlag(json.optBoolean(LEGACY_MUTED_KEY))
        }
        return null
    }

    fun encodeSetNotifModeCommand(mode: WatchNotificationMode): String {
        return JSONObject()
            .put("v", VERSION)
            .put("cmd", CMD_SET_NOTIF_MODE)
            .put(MODE_KEY, mode.wireValue)
            .toString()
    }

    fun encodeCameraEvent(capture: Boolean): String {
        return JSONObject()
            .put("v", VERSION)
            .put("evt", if (capture) EVT_CAMERA_CAPTURE else EVT_CAMERA_OPEN)
            .toString()
    }

    fun encodeCameraStatus(status: String): String {
        return JSONObject()
            .put("v", VERSION)
            .put("cmd", CMD_CAMERA_STATUS)
            .put(STATUS_KEY, status)
            .toString()
    }

    fun decodeCameraStatus(json: JSONObject): String? {
        val status = json.optString(STATUS_KEY)
        return status.ifBlank { null }
    }

    fun decodeWatchPrefsPatch(json: JSONObject): WatchPrefsPatch {
        val hap = if (json.has("hap")) WatchHapticStrength.fromWire(json.optString("hap")) else null
        val priv = if (json.has("priv")) json.optBoolean("priv") else null
        val sil = if (json.has("sil")) json.optBoolean("sil") else null
        val tile = if (json.has("tile")) WatchTilePrimaryMetric.fromWire(json.optString("tile")) else null
        val goal = if (json.has("goal")) json.optInt("goal").coerceIn(1000, 50000) else null
        val pan = if (json.has("pan")) json.optBoolean("pan") else null
        val rec = if (json.has("rec")) json.optBoolean("rec") else null
        return WatchPrefsPatch(
            hapticStrength = hap,
            notificationPrivacy = priv,
            allowSilentIosAlerts = sil,
            tileMetric = tile,
            dailyStepGoal = goal,
            autoPanEnabled = pan,
            autoReconnectEnabled = rec
        )
    }

    fun encodeWatchConfigEvent(cfg: WatchDeviceConfig): JSONObject {
        return JSONObject()
            .put("v", VERSION)
            .put("evt", EVT_WATCH_CFG)
            .put("hap", cfg.hapticStrength.wireValue)
            .put("priv", cfg.notificationPrivacy)
            .put("sil", cfg.allowSilentIosAlerts)
            .put("tile", cfg.tileMetric.wireValue)
            .put("goal", cfg.dailyStepGoal)
            .put("net", cfg.networkModeWire)
            .put("pan", cfg.autoPanEnabled)
            .put("rec", cfg.autoReconnectEnabled)
            .put("fl", cfg.flashlightMode.wireValue)
            .put("drift", cfg.clockDriftMs)
    }

    fun encodePrioritySyncEvent(bundles: Set<String>): JSONObject {
        val arr = JSONArray()
        for (bundle in bundles.sorted().take(12)) {
            arr.put(bundle)
        }
        return JSONObject()
            .put("v", VERSION)
            .put("evt", EVT_PRIORITY_SYNC)
            .put("bundles", arr)
    }

    fun encodeTelemetryJson(
        snapshot: WatchTelemetrySnapshot,
        watchModelName: String,
        notificationMode: WatchNotificationMode,
        isHfpConnected: Boolean,
        nowPlaying: NowPlayingState? = null
    ): String {
        fun buildPayload(maxTitleChars: Int, maxArtistChars: Int): String = JSONObject().apply {
            put("v", VERSION)
            put("bat", snapshot.watchBatteryPercent)
            if (snapshot.isCharging) put("chg", true)
            put("steps", snapshot.stepsToday)
            put("hr", snapshot.latestHeartRateBpm)
            if (notificationMode.blocksDelivery) put("dnd", true)
            put("notifMode", notificationMode.wireValue)
            if (isHfpConnected) put("hfp", true)
            put("model", watchModelName.take(21))
            if (nowPlaying != null) {
                val rawTitle = nowPlaying.title.takeIf { it.isNotBlank() && it != "Sin reproducción" }.orEmpty()
                val rawArtist = nowPlaying.artist.takeIf { it.isNotBlank() && it != "Control multimedia" }.orEmpty()
                val title = rawTitle.take(maxTitleChars)
                val artist = rawArtist.take(maxArtistChars)
                if (title.isNotBlank()) put("mTitle", title)
                if (artist.isNotBlank()) put("mArtist", artist)
                if (nowPlaying.isPlaying) put("mPlay", true)
                nowPlaying.volumePercent?.let { put("mVol", it) }
            }
            put("ts", snapshot.timestamp)
        }.toString()

        var json = buildPayload(maxTitleChars = 15, maxArtistChars = 10)
        if (json.toByteArray(StandardCharsets.UTF_8).size > 215) {
            json = buildPayload(maxTitleChars = 10, maxArtistChars = 6)
        }
        if (json.toByteArray(StandardCharsets.UTF_8).size > 215) {
            json = buildPayload(maxTitleChars = 0, maxArtistChars = 0)
        }
        return json
    }
}
