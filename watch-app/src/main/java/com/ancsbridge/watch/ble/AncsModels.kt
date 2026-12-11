package com.ancsbridge.watch.ble

import android.bluetooth.BluetoothManager
import android.content.Context
import android.os.Build
import android.provider.Settings
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.charset.StandardCharsets
import java.time.LocalDateTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import kotlin.math.roundToInt

object AppleBleUuids {
    val CCCD: UUID = UUID.fromString("00002902-0000-1000-8000-00805f9b34fb")

    val GENERIC_HEART_RATE_SERVICE: UUID = UUID.fromString("0000180d-0000-1000-8000-00805f9b34fb")
    val HEART_RATE_MEASUREMENT_CHAR: UUID = UUID.fromString("00002a37-0000-1000-8000-00805f9b34fb")

    val GAP_SERVICE: UUID = UUID.fromString("00001800-0000-1000-8000-00805f9b34fb")
    val GAP_DEVICE_NAME_CHAR: UUID = UUID.fromString("00002a00-0000-1000-8000-00805f9b34fb")

    val DIS_SERVICE: UUID = UUID.fromString("0000180a-0000-1000-8000-00805f9b34fb")
    val DIS_MODEL_NUMBER_CHAR: UUID = UUID.fromString("00002a24-0000-1000-8000-00805f9b34fb")

    val CTS_SERVICE: UUID = UUID.fromString("00001805-0000-1000-8000-00805f9b34fb")
    val CTS_CURRENT_TIME_CHAR: UUID = UUID.fromString("00002a2b-0000-1000-8000-00805f9b34fb")

    val BAS_SERVICE: UUID = UUID.fromString("0000180f-0000-1000-8000-00805f9b34fb")
    val BAS_BATTERY_LEVEL_CHAR: UUID = UUID.fromString("00002a19-0000-1000-8000-00805f9b34fb")

    val ANCS_SERVICE: UUID = UUID.fromString("7905f431-b5ce-4e99-a40f-4b1e122d00d0")
    val ANCS_NOTIFICATION_SOURCE: UUID = UUID.fromString("9fbf120d-6301-42d9-8c58-25e699a21dbd")
    val ANCS_CONTROL_POINT: UUID = UUID.fromString("69d1d8f3-45e1-49a8-9821-9bbdfdaad9d9")
    val ANCS_DATA_SOURCE: UUID = UUID.fromString("22eac6e9-24d6-4bb5-be44-b36ace7c7bfb")

    val AMS_SERVICE: UUID = UUID.fromString("89d3502b-0f36-433a-8ef4-c502ad55f8dc")
    val AMS_REMOTE_COMMAND: UUID = UUID.fromString("9b3c81d8-57b1-4a8a-b8df-0e56f7ca51c2")
    val AMS_ENTITY_UPDATE: UUID = UUID.fromString("2f7cabce-808d-411f-9a0c-bb92ba96c102")
    val AMS_ENTITY_ATTRIBUTE: UUID = UUID.fromString("c6b2f38c-23ab-46d8-a6ab-a3a870bbd5d7")

    // Canal BLE GATT nativo directo (Reloj <-> App Nativa iOS sin servidor cloud)
    val BRIDGE_SYNC_SERVICE: UUID = UUID.fromString("d973f2e0-b19e-11e2-9e96-0800200c9a66")
    val BRIDGE_TELEMETRY_CHAR: UUID = UUID.fromString("d973f2e1-b19e-11e2-9e96-0800200c9a66")
    val BRIDGE_COMMAND_CONFIG_CHAR: UUID = UUID.fromString("d973f2e2-b19e-11e2-9e96-0800200c9a66")
    val BRIDGE_WATCH_EVENT_CHAR: UUID = UUID.fromString("d973f2e3-b19e-11e2-9e96-0800200c9a66")
    val BRIDGE_NOTIF_MODE_CHAR: UUID = UUID.fromString("d973f2e4-b19e-11e2-9e96-0800200c9a66")
}

/**
 * Resuelve dinámicamente el nombre real y modelo del reloj Wear OS desde el sistema Android y Bluetooth.
 */
object WearDeviceIdentityResolver {
    private val samsungWatchModels = mapOf(
        "SM-R960" to "Galaxy Watch6 Classic",
        "SM-R965" to "Galaxy Watch6 Classic",
        "SM-R950" to "Galaxy Watch6 Classic",
        "SM-R955" to "Galaxy Watch6 Classic",
        "SM-R940" to "Galaxy Watch6",
        "SM-R945" to "Galaxy Watch6",
        "SM-R930" to "Galaxy Watch6",
        "SM-R935" to "Galaxy Watch6",
        "SM-L310" to "Galaxy Watch7",
        "SM-L315" to "Galaxy Watch7",
        "SM-L300" to "Galaxy Watch7",
        "SM-L305" to "Galaxy Watch7",
        "SM-L705" to "Galaxy Watch Ultra",
        "SM-R920" to "Galaxy Watch5 Pro",
        "SM-R925" to "Galaxy Watch5 Pro",
        "SM-R910" to "Galaxy Watch5",
        "SM-R900" to "Galaxy Watch5",
        "SM-R890" to "Galaxy Watch4 Classic",
        "SM-R880" to "Galaxy Watch4 Classic",
        "SM-R870" to "Galaxy Watch4",
        "SM-R860" to "Galaxy Watch4"
    )

    fun resolveWatchName(context: Context): String {
        val globalName = runCatching {
            Settings.Global.getString(context.contentResolver, Settings.Global.DEVICE_NAME)
        }.getOrNull()?.trim()

        val secureBtName = runCatching {
            Settings.Secure.getString(context.contentResolver, "bluetooth_name")
        }.getOrNull()?.trim()

        val adapterName = runCatching {
            @Suppress("MissingPermission")
            (context.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager)?.adapter?.name
        }.getOrNull()?.trim()

        val rawCandidate = listOfNotNull(globalName, secureBtName, adapterName)
            .firstOrNull { it.isNotBlank() && !it.startsWith("SM-", ignoreCase = true) }

        if (rawCandidate != null) {
            return rawCandidate
        }

        val rawModel = Build.MODEL.orEmpty().trim()
        val prefix = rawModel.take(7).uppercase()
        samsungWatchModels[prefix]?.let { return it }

        return if (rawModel.isNotBlank()) rawModel else "Reloj Wear OS"
    }
}

/**
 * Resuelve dinámicamente el nombre real del iPhone conectado combinando el servicio BLE GAP (0x2A00)
 * y el código de modelo de hardware BLE DIS (0x2A24).
 */
object AppleDeviceModelResolver {
    private val appleModels = mapOf(
        "iPhone17,2" to "iPhone 16 Pro Max",
        "iPhone17,1" to "iPhone 16 Pro",
        "iPhone17,3" to "iPhone 16",
        "iPhone17,4" to "iPhone 16 Plus",
        "iPhone17,5" to "iPhone 16e",
        "iPhone16,2" to "iPhone 15 Pro Max",
        "iPhone16,1" to "iPhone 15 Pro",
        "iPhone15,5" to "iPhone 15 Plus",
        "iPhone15,4" to "iPhone 15",
        "iPhone15,3" to "iPhone 14 Pro Max",
        "iPhone15,2" to "iPhone 14 Pro",
        "iPhone14,8" to "iPhone 14 Plus",
        "iPhone14,7" to "iPhone 14",
        "iPhone14,3" to "iPhone 13 Pro Max",
        "iPhone14,2" to "iPhone 13 Pro",
        "iPhone14,5" to "iPhone 13",
        "iPhone14,4" to "iPhone 13 mini",
        "iPhone13,4" to "iPhone 12 Pro Max",
        "iPhone13,3" to "iPhone 12 Pro",
        "iPhone13,2" to "iPhone 12"
    )

    fun resolveMarketingName(rawModelCode: String): String {
        val clean = rawModelCode.trim()
        return appleModels[clean] ?: clean
    }

    fun formatDisplayIdentity(gapName: String?, modelCode: String?): String {
        val resolvedModel = modelCode?.takeIf { it.isNotBlank() }?.let { resolveMarketingName(it) }
        val cleanName = gapName?.trim()?.takeIf { it.isNotBlank() }

        return when {
            cleanName != null && !cleanName.equals("iPhone", ignoreCase = true) -> cleanName
            resolvedModel != null -> resolvedModel
            cleanName != null -> cleanName
            else -> "iPhone vinculado"
        }
    }
}

enum class AmsPlaybackState(val code: Int) {
    PAUSED(0),
    PLAYING(1),
    REWINDING(2),
    FAST_FORWARDING(3);

    val isActivelyPlaying: Boolean
        get() = this == PLAYING || this == REWINDING || this == FAST_FORWARDING

    companion object {
        fun fromCode(code: Int): AmsPlaybackState =
            entries.firstOrNull { it.code == code } ?: PAUSED
    }
}

data class NowPlayingState(
    val title: String = "",
    val artist: String = "",
    val album: String = "",
    val playerName: String = "",
    val volumePercent: Int? = null,
    val playbackState: AmsPlaybackState = AmsPlaybackState.PAUSED,
    val playbackRate: Double = 0.0,
    val elapsedSeconds: Double = 0.0,
    val lastTitle: String = "",
    val lastArtist: String = "",
    val isTruncated: Boolean = false
) {
    val isPlaying: Boolean get() = playbackState.isActivelyPlaying
    val isIdle: Boolean get() = !isPlaying
}

enum class WatchNotificationMode(val wireValue: String, val displayLabel: String) {
    NORMAL("normal", "Normal"),
    MUTE("mute", "Silencio"),
    DND("dnd", "No molestar");

    val pausesAlerts: Boolean get() = this != NORMAL
    val blocksDelivery: Boolean get() = this == DND

    companion object {
        fun fromWire(value: String?): WatchNotificationMode? {
            if (value.isNullOrBlank()) return null
            return entries.firstOrNull { it.wireValue.equals(value, ignoreCase = true) }
        }

        fun fromLegacyMutedFlag(muted: Boolean): WatchNotificationMode =
            if (muted) DND else NORMAL
    }
}

enum class WatchHapticStrength(val wireValue: String, val displayLabel: String) {
    OFF("off", "Desactivada"),
    SUBTLE("subtle", "Sutil"),
    DEFAULT("default", "Estándar"),
    PROMINENT("prominent", "Prominente");

    fun next(): WatchHapticStrength = when (this) {
        DEFAULT -> PROMINENT
        PROMINENT -> SUBTLE
        SUBTLE -> OFF
        OFF -> DEFAULT
    }

    companion object {
        fun fromWire(raw: String?): WatchHapticStrength? {
            if (raw.isNullOrBlank()) return null
            return entries.firstOrNull { it.wireValue.equals(raw, ignoreCase = true) }
        }
    }
}

enum class WatchTilePrimaryMetric(val wireValue: String, val displayLabel: String) {
    HEALTH("health", "Composición corporal"),
    ACTIVITY("activity", "Actividad y pasos"),
    AGENDA("agenda", "Agenda y estado");

    companion object {
        fun fromWire(raw: String?): WatchTilePrimaryMetric? {
            if (raw.isNullOrBlank()) return null
            return entries.firstOrNull { it.wireValue.equals(raw, ignoreCase = true) }
        }
    }
}

enum class WatchFlashlightMode(val wireValue: String, val displayLabel: String) {
    OFF("off", "Apagada"),
    WHITE("white", "Blanca"),
    RED("red", "Roja"),
    SOS("sos", "SOS");

    val isActive: Boolean get() = this != OFF

    fun nextActiveMode(): WatchFlashlightMode = when (this) {
        OFF -> WHITE
        WHITE -> RED
        RED -> SOS
        SOS -> WHITE
    }

    companion object {
        fun fromWire(raw: String?): WatchFlashlightMode? {
            if (raw.isNullOrBlank()) return null
            return entries.firstOrNull { it.wireValue.equals(raw, ignoreCase = true) }
        }
    }
}

data class WatchDeviceConfig(
    val hapticStrength: WatchHapticStrength = WatchHapticStrength.DEFAULT,
    val notificationPrivacy: Boolean = false,
    val allowSilentIosAlerts: Boolean = true,
    val tileMetric: WatchTilePrimaryMetric = WatchTilePrimaryMetric.HEALTH,
    val dailyStepGoal: Int = 8000,
    val networkModeWire: String = "off",
    val autoPanEnabled: Boolean = true,
    val autoReconnectEnabled: Boolean = true,
    val flashlightMode: WatchFlashlightMode = WatchFlashlightMode.OFF,
    val clockDriftMs: Long = 0L
)

data class PhoneContextState(
    val phoneBatteryPercent: Int? = null,
    val phoneIsCharging: Boolean = false,
    val weatherTempC: Int? = null,
    val weatherCondition: String? = null,
    val nextCalendarEvent: String? = null,
    val companionPlatform: String = "iOS",
    val companionConnected: Boolean = false
)

data class SyncedIphoneTime(
    val epochMillis: Long,
    val formattedTime: String,
    val clockDriftMillis: Long,
    val systemClockUpdated: Boolean
)

object CtsTimeParser {
    private val formatter = DateTimeFormatter.ofPattern("dd/MM HH:mm:ss")

    fun parseCurrentTime(bytes: ByteArray): SyncedIphoneTime? {
        if (bytes.size < 7) return null
        return runCatching {
            val buffer = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN)
            val year = buffer.short.toInt() and 0xFFFF
            val month = buffer.get().toInt() and 0xFF
            val day = buffer.get().toInt() and 0xFF
            val hours = buffer.get().toInt() and 0xFF
            val minutes = buffer.get().toInt() and 0xFF
            val seconds = buffer.get().toInt() and 0xFF

            val fraction256 = if (bytes.size >= 9) {
                buffer.get()
                buffer.get().toInt() and 0xFF
            } else 0

            val nanos = ((fraction256 / 256.0) * 1_000_000_000L).toInt()
            val localDateTime = LocalDateTime.of(year, month, day, hours, minutes, seconds, nanos)
            val zonedDateTime = localDateTime.atZone(ZoneId.systemDefault())
            val iphoneEpochMillis = zonedDateTime.toInstant().toEpochMilli()
            val drift = iphoneEpochMillis - System.currentTimeMillis()

            SyncedIphoneTime(
                epochMillis = iphoneEpochMillis,
                formattedTime = localDateTime.format(formatter),
                clockDriftMillis = drift,
                systemClockUpdated = false
            )
        }.getOrNull()
    }
}

object AmsEntityParser {
    // Entity 0 (Player): Attribute 0 = Name, Attribute 1 = PlaybackInfo, Attribute 2 = Volume
    val SUBSCRIBE_PLAYER_PLAYBACK_INFO = byteArrayOf(0x00, 0x00, 0x01, 0x02)
    // Entity 2 (Track): Attribute 0 = Artist, Attribute 1 = Album, Attribute 2 = Title
    val SUBSCRIBE_TRACK_ARTIST_AND_TITLE = byteArrayOf(0x02, 0x00, 0x01, 0x02)

    data class PlaybackInfo(
        val state: AmsPlaybackState,
        val rate: Double,
        val elapsedSeconds: Double
    )

    fun parsePlaybackInfo(raw: String): PlaybackInfo {
        val parts = raw.split(',').map { it.trim() }
        val state = AmsPlaybackState.fromCode(parts.getOrNull(0)?.toIntOrNull() ?: 0)
        val rate = parts.getOrNull(1)?.toDoubleOrNull() ?: 0.0
        val elapsed = parts.getOrNull(2)?.toDoubleOrNull() ?: 0.0
        return PlaybackInfo(state, rate, elapsed)
    }

    fun applyEntityUpdate(current: NowPlayingState, bytes: ByteArray): NowPlayingState {
        if (bytes.size < 3) return current
        val entityId = bytes[0].toInt() and 0xFF
        val attrId = bytes[1].toInt() and 0xFF
        val flags = bytes[2].toInt() and 0xFF
        val truncated = (flags and 0x01) != 0
        val textValue = String(bytes, 3, bytes.size - 3, StandardCharsets.UTF_8).trim()

        val updated = applyAttributeText(current, entityId, attrId, textValue)
        return updated.copy(isTruncated = truncated)
    }

    fun buildEntityAttributeCommand(entityId: Byte, attrId: Byte): ByteArray =
        byteArrayOf(entityId, attrId)

    fun applyFullEntityAttribute(
        current: NowPlayingState,
        entityId: Int,
        attrId: Int,
        rawValue: ByteArray
    ): NowPlayingState {
        val textValue = String(rawValue, StandardCharsets.UTF_8).trim()
        return applyAttributeText(current, entityId, attrId, textValue).copy(isTruncated = false)
    }

    fun clearedForDisconnect(): NowPlayingState = NowPlayingState()

    private fun applyAttributeText(
        current: NowPlayingState,
        entityId: Int,
        attrId: Int,
        textValue: String
    ): NowPlayingState = when (entityId) {
        0 -> {
            when (attrId) {
                0 -> {
                    if (textValue.isEmpty()) {
                        current.copy(
                            playerName = "",
                            title = "",
                            artist = "",
                            album = "",
                            lastTitle = "",
                            lastArtist = "",
                            playbackState = AmsPlaybackState.PAUSED,
                            playbackRate = 0.0
                        )
                    } else {
                        current.copy(playerName = textValue)
                    }
                }
                1 -> applyPlaybackInfo(current, textValue)
                2 -> {
                    val volFloat = textValue.toFloatOrNull()
                    val pct = volFloat?.let { (it * 100f).roundToInt().coerceIn(0, 100) }
                    current.copy(volumePercent = pct ?: current.volumePercent)
                }
                else -> current
            }
        }
        2 -> applyTrackAttribute(current, attrId, textValue)
        else -> current
    }

    private fun applyPlaybackInfo(current: NowPlayingState, raw: String): NowPlayingState {
        val info = parsePlaybackInfo(raw)
        val wasPlaying = current.isPlaying
        val updated = current.copy(
            playbackState = info.state,
            playbackRate = info.rate,
            elapsedSeconds = info.elapsedSeconds
        )
        return if (!info.state.isActivelyPlaying && (wasPlaying || updated.title.isNotEmpty() || updated.artist.isNotEmpty())) {
            enterIdle(updated)
        } else {
            updated
        }
    }

    private fun enterIdle(current: NowPlayingState): NowPlayingState {
        val lastTitle = current.title.ifBlank { current.lastTitle }
        val lastArtist = current.artist.ifBlank { current.lastArtist }
        return current.copy(
            title = "",
            artist = "",
            album = "",
            lastTitle = lastTitle,
            lastArtist = lastArtist
        )
    }

    private fun applyTrackAttribute(current: NowPlayingState, attrId: Int, textValue: String): NowPlayingState {
        return if (current.isPlaying) {
            when (attrId) {
                0 -> current.copy(artist = textValue, lastArtist = textValue.ifBlank { current.lastArtist })
                1 -> current.copy(album = textValue)
                2 -> current.copy(title = textValue, lastTitle = textValue.ifBlank { current.lastTitle })
                else -> current
            }
        } else {
            when (attrId) {
                0 -> current.copy(lastArtist = textValue, artist = "")
                1 -> current.copy(album = "")
                2 -> current.copy(lastTitle = textValue, title = "")
                else -> current
            }
        }
    }
}

enum class AncsEventId(val code: Byte) {
    ADDED(0),
    MODIFIED(1),
    REMOVED(2);

    companion object {
        fun fromByte(b: Byte): AncsEventId? = entries.firstOrNull { it.code == b }
    }
}

enum class AncsAttributeId(val code: Byte) {
    APP_IDENTIFIER(0),
    TITLE(1),
    SUBTITLE(2),
    MESSAGE(3),
    MESSAGE_SIZE(4),
    DATE(5),
    POSITIVE_ACTION_LABEL(6),
    NEGATIVE_ACTION_LABEL(7);
}

enum class AncsActionId(val code: Byte) {
    POSITIVE(0),
    NEGATIVE(1)
}

enum class AmsRemoteCommandId(val code: Byte) {
    PLAY(0),
    PAUSE(1),
    TOGGLE_PLAY_PAUSE(2),
    NEXT_TRACK(3),
    PREVIOUS_TRACK(4),
    VOLUME_UP(5),
    VOLUME_DOWN(6)
}

enum class BleConnectionState(val label: String) {
    DISCONNECTED("Desconectado"),
    ADVERTISING("Esperando iPhone..."),
    CONNECTING("Conectando..."),
    BONDING("Vinculando..."),
    READY("Conectado")
}

data class AncsNotificationHeader(
    val eventId: AncsEventId,
    val eventFlags: Int,
    val categoryId: Int,
    val categoryCount: Int,
    val notificationUid: Int
) {
    val isSilent: Boolean get() = (eventFlags and 0x01) != 0
    val isImportant: Boolean get() = (eventFlags and 0x02) != 0
    val isPreExisting: Boolean get() = (eventFlags and 0x04) != 0
    val hasPositiveAction: Boolean get() = (eventFlags and 0x08) != 0
    val hasNegativeAction: Boolean get() = (eventFlags and 0x10) != 0
    val isIncomingCall: Boolean get() = categoryId == 1
}

data class AncsNotification(
    val uid: Int,
    val appIdentifier: String,
    val appDisplayName: String,
    val title: String,
    val subtitle: String,
    val message: String,
    val categoryId: Int = 0,
    val positiveActionLabel: String = "",
    val negativeActionLabel: String = "",
    val receivedInDndMode: Boolean = false,
    val timestamp: Long = System.currentTimeMillis()
) {
    val isIncomingCall: Boolean
        get() = categoryId == 1 || appIdentifier == "com.apple.mobilephone"
}

/**
 * Resuelve y cachea dinámicamente los nombres reales de las aplicaciones de iOS obtenidos
 * mediante el comando nativo ANCS GetAppAttributes (0x01).
 */
object AppBundleResolver {
    private const val PREFS_APP_NAMES = "ancs_dynamic_app_names"
    private val memoryCache = ConcurrentHashMap<String, String>()

    private val defaultBundles = mapOf(
        "net.whatsapp.WhatsApp" to "WhatsApp",
        "net.whatsapp.WhatsAppSMB" to "WhatsApp Business",
        "com.burbn.instagram" to "Instagram",
        "com.atebits.Tweetie2" to "X",
        "com.google.Gmail" to "Gmail",
        "com.apple.MobileSMS" to "Mensajes",
        "com.apple.mobilephone" to "Teléfono",
        "com.apple.mobilecal" to "Calendario",
        "com.apple.mobilemail" to "Mail",
        "com.apple.facetime" to "FaceTime",
        "com.apple.Passbook" to "Wallet",
        "com.apple.Home" to "Casa",
        "ph.telegra.Telegraph" to "Telegram",
        "com.HammerAndChisel.Discord" to "Discord",
        "com.spotify.client" to "Spotify",
        "com.mercadopago.MercadoPago" to "Mercado Pago",
        "com.mercadolibre" to "Mercado Libre",
        "com.google.ios.youtube" to "YouTube",
        "com.zhiliaoapp.musically" to "TikTok",
        "com.ubercab.UberClient" to "Uber",
        "com.pedidoya.app" to "PedidosYa"
    )

    fun initialize(context: Context) {
        val prefs = context.getSharedPreferences(PREFS_APP_NAMES, Context.MODE_PRIVATE)
        for ((k, v) in prefs.all) {
            if (v is String && v.isNotBlank()) {
                memoryCache[k] = v
            }
        }
    }

    fun hasResolvedName(bundleId: String): Boolean {
        return memoryCache.containsKey(bundleId) || defaultBundles.containsKey(bundleId)
    }

    fun cacheResolvedAppName(context: Context, bundleId: String, displayName: String) {
        val clean = displayName.trim()
        if (bundleId.isBlank() || clean.isBlank()) return
        memoryCache[bundleId] = clean
        context.getSharedPreferences(PREFS_APP_NAMES, Context.MODE_PRIVATE)
            .edit().putString(bundleId, clean).apply()
    }

    fun resolveName(bundleId: String): String {
        if (bundleId.isBlank()) return "App"
        memoryCache[bundleId]?.let { return it }
        defaultBundles[bundleId]?.let { return it }
        return bundleId.substringAfterLast('.').replaceFirstChar { it.uppercase() }
    }
}
