package com.ancsbridge.watch.ui

import android.Manifest
import android.app.Activity
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.os.Bundle
import android.os.IBinder
import android.view.WindowManager
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.PagerState
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.rotary.onPreRotaryScrollEvent
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.health.connect.client.PermissionController
import androidx.wear.compose.foundation.lazy.ScalingLazyColumn
import androidx.wear.compose.foundation.lazy.ScalingLazyListState
import androidx.wear.compose.foundation.lazy.items
import androidx.wear.compose.foundation.lazy.rememberScalingLazyListState
import androidx.wear.compose.material.*
import androidx.wear.compose.material.dialog.Dialog
import com.ancsbridge.watch.ble.*
import com.ancsbridge.watch.health.TelemetrySyncManager
import com.ancsbridge.watch.health.WatchTelemetrySnapshot
import com.ancsbridge.watch.pan.WatchNetworkMode
import kotlinx.coroutines.delay
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

class MainActivity : ComponentActivity() {

    private var bleService by mutableStateOf<AncsBleService?>(null)

    private val serviceConnection = object : ServiceConnection {
        override fun onServiceConnected(name: ComponentName?, binder: IBinder?) {
            val service = (binder as? AncsBleService.LocalBinder)?.getService()
            bleService = service
        }

        override fun onServiceDisconnected(name: ComponentName?) {
            bleService = null
        }
    }

    private val healthPermissionLauncher = registerForActivityResult(
        PermissionController.createRequestPermissionResultContract()
    ) {
        bleService?.syncTelemetryNow()
    }

    private val runtimePermissionLauncher = registerForActivityResult(
        ActivityResultContracts.RequestMultiplePermissions()
    ) {
        startAndBindBleService()
        requestHealthConnectPermissions()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        runtimePermissionLauncher.launch(
            arrayOf(
                Manifest.permission.BLUETOOTH_SCAN,
                Manifest.permission.BLUETOOTH_CONNECT,
                Manifest.permission.BLUETOOTH_ADVERTISE,
                Manifest.permission.POST_NOTIFICATIONS,
                Manifest.permission.ANSWER_PHONE_CALLS,
                Manifest.permission.CALL_PHONE,
                Manifest.permission.READ_PHONE_STATE,
                Manifest.permission.BODY_SENSORS,
                Manifest.permission.ACTIVITY_RECOGNITION
            )
        )

        setContent {
            MaterialTheme {
                WatchBridgePagerApp(service = bleService)
            }
        }
    }

    private fun requestHealthConnectPermissions() {
        runCatching {
            healthPermissionLauncher.launch(TelemetrySyncManager.REQUIRED_HEALTH_PERMISSIONS)
        }
    }

    private fun startAndBindBleService() {
        val intent = Intent(this, AncsBleService::class.java)
        runCatching { startForegroundService(intent) }
        bindService(intent, serviceConnection, Context.BIND_AUTO_CREATE)
    }

    override fun onDestroy() {
        super.onDestroy()
        runCatching { unbindService(serviceConnection) }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
fun WatchBridgePagerApp(service: AncsBleService?) {
    val focusRequester = remember { FocusRequester() }
    val timeFormatter = remember { SimpleDateFormat("HH:mm", Locale.getDefault()) }

    // 4 páginas: 0 = Bandeja | 1 = Mi iPhone (inicio) | 2 = Panel Rápido | 3 = Fitness & Salud
    val pagerState = rememberPagerState(initialPage = 1, pageCount = { 4 })
    val notifListState = rememberScalingLazyListState()
    val controlListState = rememberScalingLazyListState()
    val quickPanelListState = rememberScalingLazyListState()
    val healthListState = rememberScalingLazyListState()

    val connState by service?.connectionState?.collectAsState()
        ?: remember { mutableStateOf(BleConnectionState.DISCONNECTED) }
    val phoneName by service?.connectedDeviceName?.collectAsState()
        ?: remember { mutableStateOf("Buscando iPhone...") }
    val iphoneBattery by service?.iphoneBatteryPercent?.collectAsState()
        ?: remember { mutableStateOf(null) }
    val nowPlaying by service?.nowPlaying?.collectAsState()
        ?: remember { mutableStateOf(NowPlayingState()) }
    val phoneContext by service?.phoneContext?.collectAsState()
        ?: remember { mutableStateOf(PhoneContextState()) }
    val telemetry by service?.latestTelemetry?.collectAsState()
        ?: remember { mutableStateOf(null) }
    val notifications by service?.notifications?.collectAsState()
        ?: remember { mutableStateOf(emptyList()) }
    val notificationMode by service?.notificationMode?.collectAsState()
        ?: remember { mutableStateOf(WatchNotificationMode.NORMAL) }
    val hapticStrength by service?.hapticStrength?.collectAsState()
        ?: remember { mutableStateOf(WatchHapticStrength.DEFAULT) }
    val notificationPrivacy by service?.notificationPrivacy?.collectAsState()
        ?: remember { mutableStateOf(false) }
    val dailyStepGoal by service?.dailyStepGoal?.collectAsState()
        ?: remember { mutableStateOf(8000) }
    val flashlightMode by service?.flashlightMode?.collectAsState()
        ?: remember { mutableStateOf(WatchFlashlightMode.OFF) }
    val priorityBundles by service?.priorityBundles?.collectAsState()
        ?: remember { mutableStateOf(emptySet()) }
    val networkMode by service?.networkMode?.collectAsState()
        ?: remember { mutableStateOf(WatchNetworkMode.OFFLINE) }
    val cameraPrompt by service?.cameraPrompt?.collectAsState()
        ?: remember { mutableStateOf(null) }
    val isMeasuringHr by service?.isMeasuringHr?.collectAsState()
        ?: remember { mutableStateOf(false) }
    val isFindingPhone by service?.isFindingPhone?.collectAsState()
        ?: remember { mutableStateOf(false) }
    val isWatchRinging by service?.isWatchRinging?.collectAsState()
        ?: remember { mutableStateOf(false) }

    var selectedNotification by remember { mutableStateOf<AncsNotification?>(null) }

    val isConnected = connState == BleConnectionState.READY || phoneContext.companionConnected
    val incomingCall = notifications.firstOrNull { it.isIncomingCall }
    val effectivePhoneBattery = phoneContext.phoneBatteryPercent ?: iphoneBattery

    val dispatchRotary = rememberSmoothRotaryScrollHandler {
        when (pagerState.currentPage) {
            0 -> notifListState
            1 -> controlListState
            2 -> quickPanelListState
            else -> healthListState
        }
    }

    LaunchedEffect(incomingCall?.uid) {
        if (incomingCall != null && pagerState.currentPage != 1) {
            pagerState.animateScrollToPage(1)
        }
    }

    // Re-enfoca automáticamente el bisel giratorio tras cambiar de página o cerrar cualquier diálogo
    LaunchedEffect(
        pagerState.currentPage,
        pagerState.isScrollInProgress,
        selectedNotification == null,
        isWatchRinging,
        flashlightMode.isActive
    ) {
        if (!pagerState.isScrollInProgress &&
            selectedNotification == null &&
            !isWatchRinging &&
            !flashlightMode.isActive
        ) {
            runCatching { focusRequester.requestFocus() }
        }
    }

    val activeListState by remember {
        derivedStateOf {
            when (pagerState.currentPage) {
                0 -> notifListState
                1 -> controlListState
                2 -> quickPanelListState
                else -> healthListState
            }
        }
    }

    Scaffold(
        timeText = { TimeText() },
        vignette = { Vignette(vignettePosition = VignettePosition.TopAndBottom) },
        positionIndicator = { PositionIndicator(scalingLazyListState = activeListState) }
    ) {
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(ChronoObsidian)
                .chronographBezelBackdrop(isConnected = isConnected)
                .onPreRotaryScrollEvent { event ->
                    dispatchRotary(event.verticalScrollPixels)
                    true
                }
                .focusRequester(focusRequester)
                .focusable()
        ) {
            HorizontalPager(
                state = pagerState,
                beyondBoundsPageCount = 1,
                modifier = Modifier.fillMaxSize()
            ) { page ->
                when (page) {
                    0 -> ChronoNotificationsPage(
                        listState = notifListState,
                        notifications = notifications,
                        notificationMode = notificationMode,
                        notificationPrivacy = notificationPrivacy,
                        priorityBundles = priorityBundles,
                        phoneName = phoneName,
                        timeFormatter = timeFormatter,
                        onSelectMode = { service?.setNotificationMode(it) },
                        onClearAll = { service?.clearAllNotifications() },
                        onSelectNotification = { selectedNotification = it }
                    )

                    1 -> ChronoHomePage(
                        listState = controlListState,
                        phoneName = phoneName,
                        connLabel = connState.label,
                        isConnected = isConnected,
                        phoneBattery = effectivePhoneBattery,
                        phoneIsCharging = phoneContext.phoneIsCharging,
                        networkMode = networkMode,
                        companionConnected = phoneContext.companionConnected,
                        nextCalendarEvent = phoneContext.nextCalendarEvent,
                        incomingCall = incomingCall,
                        isFindingPhone = isFindingPhone,
                        cameraPrompt = cameraPrompt,
                        nowPlaying = nowPlaying,
                        notifCount = notifications.size,
                        onRefreshConnection = { service?.refreshConnectionOrReconnect() },
                        onAnswerCall = { service?.answerOrAcceptNotification(it) },
                        onRejectCall = { service?.rejectOrDismissNotification(it) },
                        onTriggerCamera = { service?.triggerRemoteCamera() },
                        onToggleFindPhone = { service?.toggleFindMyIphone() },
                        onMediaCommand = { service?.sendAmsMediaCommand(it) }
                    )

                    2 -> ChronoQuickPanelPage(
                        listState = quickPanelListState,
                        notificationMode = notificationMode,
                        flashlightMode = flashlightMode,
                        isFindingPhone = isFindingPhone,
                        notificationPrivacy = notificationPrivacy,
                        hapticStrength = hapticStrength,
                        cameraPrompt = cameraPrompt,
                        onCycleMode = { service?.cycleNotificationMode() },
                        onToggleFlashlight = { service?.toggleFlashlight() },
                        onTriggerCamera = { service?.triggerRemoteCamera() },
                        onToggleFindPhone = { service?.toggleFindMyIphone() },
                        onTogglePrivacy = { service?.toggleNotificationPrivacy() },
                        onCycleHaptic = { service?.cycleHapticStrength() }
                    )

                    else -> ChronoHealthPage(
                        listState = healthListState,
                        telemetry = telemetry,
                        dailyStepGoal = dailyStepGoal,
                        isMeasuringHr = isMeasuringHr,
                        phoneName = phoneName,
                        onTriggerHr = { service?.triggerHeartRateMeasurementNow() },
                        onRefreshConnection = { service?.refreshConnectionOrReconnect() }
                    )
                }
            }

            ChronoPageIndicator(
                pagerState = pagerState,
                modifier = Modifier
                    .align(Alignment.TopCenter)
                    .padding(top = 6.dp)
            )
        }

        // Diálogo de Linterna de Pantalla Completa
        Dialog(
            showDialog = flashlightMode.isActive,
            onDismissRequest = { service?.setFlashlightMode(WatchFlashlightMode.OFF) }
        ) {
            WatchFlashlightOverlay(
                flashlightMode = flashlightMode,
                onCycleColor = { service?.setFlashlightMode(flashlightMode.nextActiveMode()) },
                onDismiss = { service?.setFlashlightMode(WatchFlashlightMode.OFF) }
            )
        }

        // Diálogo de alarma "Buscando tu reloj" disparada desde el iPhone
        Dialog(
            showDialog = isWatchRinging,
            onDismissRequest = { service?.stopWatchFindAlarm(notifyPhone = true) }
        ) {
            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .background(ChronoObsidian)
                    .padding(18.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.Center
            ) {
                ChronoVectorIcon(glyph = ChronoGlyph.RADAR, tint = ChronoCoral, size = 28.dp)
                Spacer(modifier = Modifier.height(8.dp))
                Text(
                    text = "Buscando tu reloj",
                    fontSize = 14.sp,
                    fontWeight = FontWeight.Bold,
                    color = ChronoSilver,
                    textAlign = TextAlign.Center
                )
                Spacer(modifier = Modifier.height(4.dp))
                Text(
                    text = "Alerta enviada desde $phoneName",
                    fontSize = 11.sp,
                    color = ChronoSlate,
                    textAlign = TextAlign.Center
                )
                Spacer(modifier = Modifier.height(14.dp))
                Button(
                    onClick = { service?.stopWatchFindAlarm(notifyPhone = true) },
                    modifier = Modifier
                        .fillMaxWidth(0.88f)
                        .height(42.dp),
                    colors = ButtonDefaults.buttonColors(backgroundColor = ChronoMintEmerald)
                ) {
                    Text(
                        text = "Encontrado • Detener",
                        fontSize = 11.sp,
                        fontWeight = FontWeight.Bold,
                        color = Color.Black
                    )
                }
            }
        }

        // Diálogo de lectura completa de notificación (con soporte directo de bisel giratorio)
        val detailItem = selectedNotification
        Dialog(
            showDialog = detailItem != null,
            onDismissRequest = { selectedNotification = null }
        ) {
            if (detailItem != null) {
                val detailScroll = rememberScalingLazyListState()
                val detailFocus = remember { FocusRequester() }
                val dispatchDetailRotary = rememberSmoothRotaryScrollHandler { detailScroll }

                LaunchedEffect(detailItem.uid) {
                    runCatching { detailFocus.requestFocus() }
                }

                ScalingLazyColumn(
                    modifier = Modifier
                        .fillMaxSize()
                        .background(ChronoObsidian)
                        .padding(horizontal = 12.dp)
                        .onPreRotaryScrollEvent { event ->
                            dispatchDetailRotary(event.verticalScrollPixels)
                            true
                        }
                        .focusRequester(detailFocus)
                        .focusable(),
                    state = detailScroll,
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    item(key = "detail_app") {
                        Text(
                            text = detailItem.appDisplayName,
                            fontSize = 11.sp,
                            fontWeight = FontWeight.Bold,
                            color = appColorForBundle(detailItem.appIdentifier)
                        )
                    }
                    item(key = "detail_title") {
                        Text(
                            text = detailItem.title,
                            fontSize = 14.sp,
                            fontWeight = FontWeight.Bold,
                            color = ChronoSilver,
                            textAlign = TextAlign.Center
                        )
                    }
                    item(key = "detail_body") {
                        Text(
                            text = detailItem.message.ifEmpty { detailItem.subtitle },
                            fontSize = 12.sp,
                            color = Color(0xFFE4E4E7),
                            textAlign = TextAlign.Center
                        )
                    }
                    if (detailItem.positiveActionLabel.isNotBlank()) {
                        item(key = "detail_pos") {
                            Button(
                                onClick = {
                                    service?.answerOrAcceptNotification(detailItem)
                                    selectedNotification = null
                                },
                                modifier = Modifier.fillMaxWidth(0.9f),
                                colors = ButtonDefaults.buttonColors(backgroundColor = Color(0xFF065F46))
                            ) {
                                Text(detailItem.positiveActionLabel, fontSize = 11.sp, color = Color.White)
                            }
                        }
                    }
                    item(key = "detail_actions") {
                        Row(
                            modifier = Modifier.fillMaxWidth(0.9f),
                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            Button(
                                onClick = {
                                    service?.rejectOrDismissNotification(detailItem)
                                    selectedNotification = null
                                },
                                modifier = Modifier.weight(1f),
                                colors = ButtonDefaults.buttonColors(backgroundColor = Color(0xFF4C1D24))
                            ) {
                                Text("Descartar", fontSize = 10.sp, color = Color(0xFFFDA4AF))
                            }
                            Button(
                                onClick = { selectedNotification = null },
                                modifier = Modifier.weight(1f),
                                colors = ButtonDefaults.buttonColors(backgroundColor = ChronoSurface)
                            ) {
                                Text("Cerrar", fontSize = 10.sp, color = ChronoSilver)
                            }
                        }
                    }
                }
            }
        }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun ChronoPageIndicator(pagerState: PagerState, modifier: Modifier = Modifier) {
    val currentPage by remember { derivedStateOf { pagerState.currentPage } }
    Row(
        modifier = modifier,
        horizontalArrangement = Arrangement.spacedBy(5.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        repeat(4) { idx ->
            val active = currentPage == idx
            Box(
                modifier = Modifier
                    .size(width = if (active) 14.dp else 5.dp, height = 5.dp)
                    .clip(CircleShape)
                    .background(if (active) ChronoSkyCyan else Color(0xFF343B4B))
            )
        }
    }
}

// =========================================================================
// PÁGINA 0 (IZQUIERDA): BANDEJA DE NOTIFICACIONES
// =========================================================================

@Composable
private fun ChronoNotificationsPage(
    listState: ScalingLazyListState,
    notifications: List<AncsNotification>,
    notificationMode: WatchNotificationMode,
    notificationPrivacy: Boolean,
    priorityBundles: Set<String>,
    phoneName: String,
    timeFormatter: SimpleDateFormat,
    onSelectMode: (WatchNotificationMode) -> Unit,
    onClearAll: () -> Unit,
    onSelectNotification: (AncsNotification) -> Unit
) {
    ScalingLazyColumn(
        modifier = Modifier.fillMaxSize(),
        state = listState,
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        item(key = "notif_header") {
            Column(
                horizontalAlignment = Alignment.CenterHorizontally,
                modifier = Modifier.padding(top = 16.dp)
            ) {
                Text(
                    text = "Bandeja (${notifications.size})",
                    fontSize = 13.sp,
                    fontWeight = FontWeight.Bold,
                    color = ChronoSilver
                )
                Spacer(modifier = Modifier.height(2.dp))
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp)
                ) {
                    ChronoVectorIcon(
                        glyph = when (notificationMode) {
                            WatchNotificationMode.MUTE -> ChronoGlyph.BELL_SILENT
                            WatchNotificationMode.DND -> ChronoGlyph.MOON
                            WatchNotificationMode.NORMAL -> ChronoGlyph.BELL
                        },
                        tint = if (notificationMode == WatchNotificationMode.NORMAL) ChronoMintEmerald else ChronoCoral,
                        size = 11.dp
                    )
                    Text(
                        text = when (notificationMode) {
                            WatchNotificationMode.MUTE -> "Silencio sin vibración"
                            WatchNotificationMode.DND -> "No molestar activo"
                            WatchNotificationMode.NORMAL -> "Alertas activas"
                        },
                        fontSize = 10.sp,
                        color = if (notificationMode == WatchNotificationMode.NORMAL) ChronoMintEmerald else ChronoCoral
                    )
                }
            }
        }

        item(key = "notif_controls") {
            Row(
                modifier = Modifier.fillMaxWidth(0.9f),
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                NotificationModeChips(
                    mode = notificationMode,
                    onSelect = onSelectMode,
                    modifier = Modifier.weight(1f)
                )
                if (notifications.isNotEmpty()) {
                    Box(
                        modifier = Modifier
                            .size(34.dp)
                            .clip(CircleShape)
                            .background(ChronoSurface)
                            .border(1.dp, ChronoBorder, CircleShape)
                            .clickable(onClick = onClearAll),
                        contentAlignment = Alignment.Center
                    ) {
                        ChronoVectorIcon(glyph = ChronoGlyph.CLEAN, tint = ChronoSlate, size = 14.dp)
                    }
                }
            }
        }

        if (notifications.isEmpty()) {
            item(key = "notif_empty") {
                Column(
                    modifier = Modifier
                        .fillMaxWidth(0.86f)
                        .padding(top = 14.dp),
                    horizontalAlignment = Alignment.CenterHorizontally
                ) {
                    Text(
                        text = when (notificationMode) {
                            WatchNotificationMode.DND -> "No molestar"
                            WatchNotificationMode.MUTE -> "En silencio"
                            WatchNotificationMode.NORMAL -> "Todo al día"
                        },
                        fontSize = 12.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = ChronoSilver
                    )
                    Spacer(modifier = Modifier.height(4.dp))
                    Text(
                        text = when (notificationMode) {
                            WatchNotificationMode.DND ->
                                "No se publican mensajes del iPhone hasta desactivarlo."
                            WatchNotificationMode.MUTE ->
                                "Los mensajes llegan a la bandeja sin vibrar."
                            WatchNotificationMode.NORMAL ->
                                "Los mensajes de $phoneName aparecerán aquí."
                        },
                        fontSize = 10.sp,
                        color = ChronoSlate,
                        textAlign = TextAlign.Center
                    )
                }
            }
        } else {
            items(notifications, key = { it.uid }) { item ->
                val appAccent = appColorForBundle(item.appIdentifier)
                val isVip = priorityBundles.contains(item.appIdentifier)
                val masked = notificationPrivacy && !item.isIncomingCall

                Column(
                    modifier = Modifier
                        .fillMaxWidth(0.92f)
                        .clip(RoundedCornerShape(20.dp))
                        .background(ChronoSurface)
                        .border(
                            1.dp,
                            if (isVip) ChronoAmber.copy(alpha = 0.4f) else ChronoBorder,
                            RoundedCornerShape(20.dp)
                        )
                        .clickable { onSelectNotification(item) }
                        .padding(12.dp)
                ) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Box(
                                modifier = Modifier
                                    .size(7.dp)
                                    .clip(CircleShape)
                                    .background(if (isVip) ChronoAmber else appAccent)
                            )
                            Spacer(modifier = Modifier.width(6.dp))
                            Text(
                                text = if (isVip) "★ ${item.appDisplayName}" else item.appDisplayName,
                                fontSize = 11.sp,
                                fontWeight = FontWeight.Bold,
                                color = if (isVip) ChronoAmber else appAccent,
                                maxLines = 1
                            )
                        }
                        Text(
                            text = timeFormatter.format(Date(item.timestamp)),
                            fontSize = 10.sp,
                            color = ChronoSlate
                        )
                    }
                    Spacer(modifier = Modifier.height(3.dp))
                    if (masked) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(5.dp)
                        ) {
                            ChronoVectorIcon(glyph = ChronoGlyph.LOCK, tint = ChronoSkyCyan, size = 12.dp)
                            Text(
                                text = "Tocá para revelar alerta",
                                fontSize = 11.sp,
                                color = ChronoSlate,
                                maxLines = 1
                            )
                        }
                    } else {
                        Text(
                            text = item.title,
                            fontSize = 12.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = ChronoSilver,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                        val body = item.message.ifEmpty { item.subtitle }
                        if (body.isNotEmpty()) {
                            Spacer(modifier = Modifier.height(2.dp))
                            Text(
                                text = body,
                                fontSize = 11.sp,
                                color = Color(0xFFD4D4D8),
                                maxLines = 2,
                                overflow = TextOverflow.Ellipsis
                            )
                        }
                    }
                }
            }
        }
    }
}

// =========================================================================
// PÁGINA 1 (CENTRO): CHRONOGRAPH HERO + LLAMADAS + MULTIMEDIA AMS
// =========================================================================

@Composable
private fun ChronoHomePage(
    listState: ScalingLazyListState,
    phoneName: String,
    connLabel: String,
    isConnected: Boolean,
    phoneBattery: Int?,
    phoneIsCharging: Boolean,
    networkMode: WatchNetworkMode,
    companionConnected: Boolean,
    nextCalendarEvent: String?,
    incomingCall: AncsNotification?,
    isFindingPhone: Boolean,
    cameraPrompt: String?,
    nowPlaying: NowPlayingState,
    notifCount: Int,
    onRefreshConnection: () -> Unit,
    onAnswerCall: (AncsNotification) -> Unit,
    onRejectCall: (AncsNotification) -> Unit,
    onTriggerCamera: () -> Unit,
    onToggleFindPhone: () -> Unit,
    onMediaCommand: (AmsRemoteCommandId) -> Unit
) {
    ScalingLazyColumn(
        modifier = Modifier.fillMaxSize(),
        state = listState,
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        item(key = "home_hero") {
            Column(
                modifier = Modifier
                    .padding(top = 14.dp)
                    .fillMaxWidth(0.92f)
                    .clip(RoundedCornerShape(24.dp))
                    .background(ChronoHeroCardGradient)
                    .border(
                        1.dp,
                        if (isConnected) ChronoMintEmerald.copy(alpha = 0.45f) else ChronoBorder,
                        RoundedCornerShape(24.dp)
                    )
                    .clickable(onClick = onRefreshConnection)
                    .padding(horizontal = 14.dp, vertical = 10.dp),
                horizontalAlignment = Alignment.CenterHorizontally
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.Center
                ) {
                    RadarHaloNode(isConnected = isConnected)
                    Spacer(modifier = Modifier.width(8.dp))
                    Column(horizontalAlignment = Alignment.Start) {
                        Text(
                            text = phoneName,
                            fontSize = 12.sp,
                            fontWeight = FontWeight.Bold,
                            color = ChronoSilver,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                        val batteryBadge = phoneBattery?.let {
                            val chg = if (phoneIsCharging) "⚡" else ""
                            " • $it%$chg"
                        } ?: ""
                        val netBadge = when (networkMode) {
                            WatchNetworkMode.WIFI -> " • Wi-Fi"
                            WatchNetworkMode.PAN -> " • PAN"
                            WatchNetworkMode.OFFLINE -> if (companionConnected) " • iOS App" else ""
                        }
                        Text(
                            text = connLabel + batteryBadge + netBadge,
                            fontSize = 10.sp,
                            color = if (isConnected) ChronoMintEmerald else ChronoSlate,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                }

                if (nextCalendarEvent != null) {
                    Spacer(modifier = Modifier.height(4.dp))
                    Text(
                        text = nextCalendarEvent,
                        fontSize = 10.sp,
                        color = ChronoSkyCyan,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }
            }
        }

        if (incomingCall != null) {
            item(key = "home_call") {
                Column(
                    modifier = Modifier
                        .fillMaxWidth(0.92f)
                        .clip(RoundedCornerShape(22.dp))
                        .background(Color(0xFF064E3B))
                        .border(1.dp, ChronoMintEmerald.copy(alpha = 0.55f), RoundedCornerShape(22.dp))
                        .padding(12.dp),
                    horizontalAlignment = Alignment.CenterHorizontally
                ) {
                    Text("Llamada entrante", fontSize = 10.sp, color = Color(0xFF6EE7B7))
                    Text(
                        text = incomingCall.title,
                        fontSize = 14.sp,
                        fontWeight = FontWeight.Bold,
                        color = ChronoSilver,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                    Spacer(modifier = Modifier.height(8.dp))
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceEvenly
                    ) {
                        Button(
                            onClick = { onRejectCall(incomingCall) },
                            modifier = Modifier.size(42.dp),
                            colors = ButtonDefaults.buttonColors(backgroundColor = ChronoCoral)
                        ) {
                            ChronoVectorIcon(glyph = ChronoGlyph.CLOSE, tint = Color.White, size = 16.dp)
                        }
                        Button(
                            onClick = { onAnswerCall(incomingCall) },
                            modifier = Modifier.size(42.dp),
                            colors = ButtonDefaults.buttonColors(backgroundColor = ChronoMintEmerald)
                        ) {
                            ChronoVectorIcon(glyph = ChronoGlyph.CHECK, tint = Color.Black, size = 16.dp)
                        }
                    }
                }
            }
        }

        item(key = "home_quick_pair") {
            Column(
                modifier = Modifier.fillMaxWidth(0.92f),
                horizontalAlignment = Alignment.CenterHorizontally
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    ChronoPillButton(
                        glyph = ChronoGlyph.CAMERA,
                        label = "Cámara",
                        tint = ChronoSkyCyan,
                        active = false,
                        onClick = onTriggerCamera,
                        modifier = Modifier.weight(1f)
                    )
                    ChronoPillButton(
                        glyph = ChronoGlyph.RADAR,
                        label = if (isFindingPhone) "Parar" else "Buscar",
                        tint = if (isFindingPhone) ChronoCoral else ChronoMintEmerald,
                        active = isFindingPhone,
                        onClick = onToggleFindPhone,
                        modifier = Modifier.weight(1f)
                    )
                }
                cameraPrompt?.let { prompt ->
                    Spacer(modifier = Modifier.height(4.dp))
                    Text(
                        text = prompt,
                        fontSize = 9.sp,
                        color = ChronoAmber,
                        textAlign = TextAlign.Center
                    )
                }
            }
        }

        item(key = "home_media") {
            Column(
                modifier = Modifier
                    .fillMaxWidth(0.92f)
                    .clip(RoundedCornerShape(24.dp))
                    .background(ChronoSurface)
                    .border(1.dp, ChronoBorder, RoundedCornerShape(24.dp))
                    .padding(vertical = 10.dp, horizontal = 12.dp),
                horizontalAlignment = Alignment.CenterHorizontally
            ) {
                if (nowPlaying.isIdle) {
                    Text(
                        text = "Nada sonando en este iPhone",
                        fontSize = 11.sp,
                        fontWeight = FontWeight.Bold,
                        color = ChronoSilver,
                        textAlign = TextAlign.Center
                    )
                    val lastLine = listOf(nowPlaying.lastTitle, nowPlaying.lastArtist)
                        .filter { it.isNotBlank() }
                        .joinToString(" — ")
                    if (lastLine.isNotBlank()) {
                        Spacer(modifier = Modifier.height(3.dp))
                        Text(
                            text = "Último: $lastLine",
                            fontSize = 9.sp,
                            color = ChronoSlate,
                            maxLines = 2,
                            textAlign = TextAlign.Center
                        )
                    }
                    Spacer(modifier = Modifier.height(8.dp))
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(34.dp)
                            .clip(RoundedCornerShape(17.dp))
                            .background(ChronoPrimaryGradient)
                            .clickable { onMediaCommand(AmsRemoteCommandId.PLAY) },
                        contentAlignment = Alignment.Center
                    ) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(6.dp)
                        ) {
                            ChronoVectorIcon(glyph = ChronoGlyph.PLAY, tint = Color.Black, size = 12.dp)
                            Text(
                                text = "Reproducir en el iPhone",
                                fontSize = 10.sp,
                                fontWeight = FontWeight.Bold,
                                color = Color.Black
                            )
                        }
                    }
                } else {
                    if (nowPlaying.playerName.isNotBlank() || nowPlaying.volumePercent != null) {
                        val playerBadge = buildString {
                            if (nowPlaying.playerName.isNotBlank()) append(nowPlaying.playerName)
                            nowPlaying.volumePercent?.let {
                                if (isNotEmpty()) append(" • ")
                                append("$it% vol")
                            }
                        }
                        Text(
                            text = playerBadge,
                            fontSize = 9.sp,
                            color = ChronoSkyCyan,
                            maxLines = 1
                        )
                        Spacer(modifier = Modifier.height(2.dp))
                    }
                    Text(
                        text = nowPlaying.title.ifBlank { "Reproduciendo" },
                        fontSize = 12.sp,
                        fontWeight = FontWeight.Bold,
                        color = ChronoSilver,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                    val subtitleLine = if (nowPlaying.album.isNotBlank()) {
                        "${nowPlaying.artist} • ${nowPlaying.album}"
                    } else {
                        nowPlaying.artist
                    }
                    Text(
                        text = subtitleLine,
                        fontSize = 10.sp,
                        color = ChronoSlate,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                    Spacer(modifier = Modifier.height(8.dp))
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceEvenly,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        ChronoRoundIconButton(
                            glyph = ChronoGlyph.PREV,
                            tint = ChronoSkyCyan,
                            sizeDp = 34
                        ) { onMediaCommand(AmsRemoteCommandId.PREVIOUS_TRACK) }

                        Box(
                            modifier = Modifier
                                .size(42.dp)
                                .clip(CircleShape)
                                .background(ChronoPrimaryGradient)
                                .clickable { onMediaCommand(AmsRemoteCommandId.PAUSE) },
                            contentAlignment = Alignment.Center
                        ) {
                            ChronoVectorIcon(glyph = ChronoGlyph.PAUSE, tint = Color.Black, size = 16.dp)
                        }

                        ChronoRoundIconButton(
                            glyph = ChronoGlyph.NEXT,
                            tint = ChronoSkyCyan,
                            sizeDp = 34
                        ) { onMediaCommand(AmsRemoteCommandId.NEXT_TRACK) }
                    }
                    Spacer(modifier = Modifier.height(6.dp))
                    Row(
                        modifier = Modifier.fillMaxWidth(0.76f),
                        horizontalArrangement = Arrangement.SpaceBetween
                    ) {
                        ChronoRoundIconButton(
                            glyph = ChronoGlyph.VOL_DOWN,
                            tint = ChronoSlate,
                            sizeDp = 28
                        ) { onMediaCommand(AmsRemoteCommandId.VOLUME_DOWN) }

                        ChronoRoundIconButton(
                            glyph = ChronoGlyph.VOL_UP,
                            tint = ChronoSlate,
                            sizeDp = 28
                        ) { onMediaCommand(AmsRemoteCommandId.VOLUME_UP) }
                    }
                }
            }
        }

        item(key = "home_hint") {
            Text(
                text = "Bandeja ($notifCount)  •  Panel Rápido",
                fontSize = 9.sp,
                color = ChronoSlate,
                modifier = Modifier.padding(bottom = 14.dp)
            )
        }
    }
}

// =========================================================================
// PÁGINA 2: PANEL RÁPIDO (PUCKS CIRCULARES TITANIO)
// =========================================================================

@Composable
private fun ChronoQuickPanelPage(
    listState: ScalingLazyListState,
    notificationMode: WatchNotificationMode,
    flashlightMode: WatchFlashlightMode,
    isFindingPhone: Boolean,
    notificationPrivacy: Boolean,
    hapticStrength: WatchHapticStrength,
    cameraPrompt: String?,
    onCycleMode: () -> Unit,
    onToggleFlashlight: () -> Unit,
    onTriggerCamera: () -> Unit,
    onToggleFindPhone: () -> Unit,
    onTogglePrivacy: () -> Unit,
    onCycleHaptic: () -> Unit
) {
    ScalingLazyColumn(
        modifier = Modifier.fillMaxSize(),
        state = listState,
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        item(key = "qp_header") {
            Column(
                horizontalAlignment = Alignment.CenterHorizontally,
                modifier = Modifier.padding(top = 16.dp)
            ) {
                Text(
                    text = "Panel Rápido",
                    fontSize = 13.sp,
                    fontWeight = FontWeight.Bold,
                    color = ChronoSilver
                )
                Text(
                    text = cameraPrompt ?: "${notificationMode.displayLabel} • Háptica ${hapticStrength.displayLabel.lowercase(Locale.ROOT)}",
                    fontSize = 9.sp,
                    color = if (cameraPrompt != null) ChronoAmber else ChronoSlate,
                    textAlign = TextAlign.Center,
                    maxLines = 2
                )
            }
        }

        item(key = "qp_row1") {
            Row(
                modifier = Modifier.fillMaxWidth(0.86f),
                horizontalArrangement = Arrangement.SpaceEvenly
            ) {
                QuickControlPuck(
                    glyph = when (notificationMode) {
                        WatchNotificationMode.NORMAL -> ChronoGlyph.BELL
                        WatchNotificationMode.MUTE -> ChronoGlyph.BELL_SILENT
                        WatchNotificationMode.DND -> ChronoGlyph.MOON
                    },
                    label = when (notificationMode) {
                        WatchNotificationMode.NORMAL -> "Normal"
                        WatchNotificationMode.MUTE -> "Silencio"
                        WatchNotificationMode.DND -> "DND"
                    },
                    active = notificationMode != WatchNotificationMode.NORMAL,
                    activeColor = ChronoCoral,
                    onClick = onCycleMode
                )
                QuickControlPuck(
                    glyph = ChronoGlyph.FLASHLIGHT,
                    label = if (flashlightMode.isActive) flashlightMode.displayLabel else "Linterna",
                    active = flashlightMode.isActive,
                    activeColor = ChronoAmber,
                    onClick = onToggleFlashlight
                )
            }
        }

        item(key = "qp_row2") {
            Row(
                modifier = Modifier.fillMaxWidth(0.86f),
                horizontalArrangement = Arrangement.SpaceEvenly
            ) {
                QuickControlPuck(
                    glyph = ChronoGlyph.CAMERA,
                    label = "Cámara",
                    active = false,
                    activeColor = ChronoSkyCyan,
                    onClick = onTriggerCamera
                )
                QuickControlPuck(
                    glyph = ChronoGlyph.RADAR,
                    label = if (isFindingPhone) "Parar" else "Buscar iOS",
                    active = isFindingPhone,
                    activeColor = ChronoCoral,
                    onClick = onToggleFindPhone
                )
            }
        }

        item(key = "qp_row3") {
            Row(
                modifier = Modifier.fillMaxWidth(0.86f),
                horizontalArrangement = Arrangement.SpaceEvenly
            ) {
                QuickControlPuck(
                    glyph = if (notificationPrivacy) ChronoGlyph.LOCK else ChronoGlyph.UNLOCK,
                    label = if (notificationPrivacy) "Privado" else "Visible",
                    active = notificationPrivacy,
                    activeColor = ChronoMintEmerald,
                    onClick = onTogglePrivacy
                )
                QuickControlPuck(
                    glyph = ChronoGlyph.WAVE,
                    label = hapticStrength.displayLabel.take(8),
                    active = hapticStrength == WatchHapticStrength.PROMINENT,
                    activeColor = ChronoSkyCyan,
                    onClick = onCycleHaptic
                )
            }
        }

        item(key = "qp_hint") {
            Text(
                text = "Mi iPhone  •  Fitness",
                fontSize = 9.sp,
                color = ChronoSlate,
                modifier = Modifier.padding(bottom = 14.dp)
            )
        }
    }
}

// =========================================================================
// PÁGINA 3 (DERECHA): CHRONOGRAPH ACTIVITY GAUGE + APPLE HEALTH
// =========================================================================

@Composable
private fun ChronoHealthPage(
    listState: ScalingLazyListState,
    telemetry: WatchTelemetrySnapshot?,
    dailyStepGoal: Int,
    isMeasuringHr: Boolean,
    phoneName: String,
    onTriggerHr: () -> Unit,
    onRefreshConnection: () -> Unit
) {
    ScalingLazyColumn(
        modifier = Modifier.fillMaxSize(),
        state = listState,
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        item(key = "health_header") {
            Text(
                text = "Fitness & Salud",
                fontSize = 13.sp,
                fontWeight = FontWeight.Bold,
                color = ChronoSilver,
                modifier = Modifier.padding(top = 16.dp)
            )
        }

        item(key = "health_activity") {
            val steps = telemetry?.stepsToday ?: 0L
            val goal = dailyStepGoal.coerceAtLeast(1000)
            val goalPct = ((steps * 100L) / goal).coerceAtMost(999L)
            val stepsProgress = steps.toFloat() / goal.toFloat()
            val activeKcal = (steps * 0.042).toInt()
            val kcalGoal = (goal * 0.042).toFloat().coerceAtLeast(100f)
            val kcalProgress = activeKcal.toFloat() / kcalGoal
            val distanceKm = (steps * 0.00076).let { String.format(Locale.US, "%.2f km", it) }
            val hrVal = telemetry?.latestHeartRateBpm?.takeIf { it > 0 }?.toString() ?: "--"

            Column(
                modifier = Modifier
                    .fillMaxWidth(0.92f)
                    .clip(RoundedCornerShape(22.dp))
                    .background(ChronoSurface)
                    .border(1.dp, ChronoBorder, RoundedCornerShape(22.dp))
                    .padding(12.dp),
                horizontalAlignment = Alignment.CenterHorizontally
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceEvenly
                ) {
                    ChronoActivityGauge(
                        stepsProgress = stepsProgress,
                        kcalProgress = kcalProgress,
                        stepsText = "$steps",
                        goalPctText = "$goalPct%"
                    )
                    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Text(
                            text = "Meta $goal",
                            fontSize = 10.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = ChronoMintEmerald
                        )
                        Text(
                            text = "$activeKcal kcal",
                            fontSize = 10.sp,
                            color = ChronoSkyCyan
                        )
                        Text(
                            text = distanceKm,
                            fontSize = 10.sp,
                            color = ChronoSlate
                        )
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(4.dp)
                        ) {
                            ChronoVectorIcon(glyph = ChronoGlyph.HEART, tint = ChronoCoral, size = 11.dp)
                            Text(
                                text = "$hrVal BPM",
                                fontSize = 11.sp,
                                fontWeight = FontWeight.Bold,
                                color = ChronoCoral
                            )
                        }
                    }
                }
                Spacer(modifier = Modifier.height(8.dp))
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(34.dp)
                        .clip(RoundedCornerShape(17.dp))
                        .background(if (isMeasuringHr) ChronoCoral.copy(alpha = 0.25f) else ChronoElevated)
                        .border(
                            1.dp,
                            if (isMeasuringHr) ChronoCoral.copy(alpha = 0.65f) else ChronoBorder,
                            RoundedCornerShape(17.dp)
                        )
                        .clickable(onClick = onTriggerHr),
                    contentAlignment = Alignment.Center
                ) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        ChronoVectorIcon(glyph = ChronoGlyph.HEART, tint = ChronoCoral, size = 13.dp)
                        Text(
                            text = if (isMeasuringHr) "Midiendo PPG..." else "Medir pulso ahora",
                            fontSize = 10.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = ChronoSilver
                        )
                    }
                }
            }
        }

        item(key = "health_body_comp") {
            val weightStr = telemetry?.weightKg?.let { String.format(Locale.US, "%.1f kg", it) } ?: "-- kg"
            val fatStr = telemetry?.bodyFatPercentage?.let { String.format(Locale.US, "%.1f%%", it) } ?: "--%"
            val bmiStr = telemetry?.bmi?.let { String.format(Locale.US, "IMC %.1f", it) }
            val leanStr = telemetry?.leanMassKg?.let { String.format(Locale.US, "Magra %.1f kg", it) }

            Column(
                modifier = Modifier
                    .fillMaxWidth(0.92f)
                    .clip(RoundedCornerShape(22.dp))
                    .background(ChronoSurface)
                    .border(1.dp, ChronoSkyCyan.copy(alpha = 0.3f), RoundedCornerShape(22.dp))
                    .clickable(onClick = onRefreshConnection)
                    .padding(12.dp),
                horizontalAlignment = Alignment.CenterHorizontally
            ) {
                Text(
                    text = telemetry?.bodyCompSource ?: "Apple Health",
                    fontSize = 11.sp,
                    fontWeight = FontWeight.Bold,
                    color = ChronoSkyCyan
                )
                Spacer(modifier = Modifier.height(6.dp))
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceEvenly
                ) {
                    Column(horizontalAlignment = Alignment.CenterHorizontally) {
                        Text(
                            text = weightStr,
                            fontSize = 15.sp,
                            fontWeight = FontWeight.Bold,
                            color = ChronoSilver
                        )
                        Text("Peso", fontSize = 9.sp, color = ChronoSlate)
                    }
                    Column(horizontalAlignment = Alignment.CenterHorizontally) {
                        Text(
                            text = fatStr,
                            fontSize = 15.sp,
                            fontWeight = FontWeight.Bold,
                            color = ChronoAmber
                        )
                        Text("Grasa corp.", fontSize = 9.sp, color = ChronoSlate)
                    }
                }
                if (bmiStr != null || leanStr != null) {
                    Spacer(modifier = Modifier.height(4.dp))
                    Text(
                        text = listOfNotNull(bmiStr, leanStr).joinToString("  •  "),
                        fontSize = 10.sp,
                        color = ChronoMintEmerald
                    )
                } else if (telemetry?.weightKg == null) {
                    Spacer(modifier = Modifier.height(4.dp))
                    Text(
                        text = "Sincronizá Apple Health desde $phoneName",
                        fontSize = 9.sp,
                        color = ChronoSlate,
                        textAlign = TextAlign.Center
                    )
                }
            }
        }
    }
}

@Composable
private fun WatchFlashlightOverlay(
    flashlightMode: WatchFlashlightMode,
    onCycleColor: () -> Unit,
    onDismiss: () -> Unit
) {
    val activity = LocalContext.current as? Activity
    var sosLit by remember { mutableStateOf(true) }

    DisposableEffect(flashlightMode) {
        val window = activity?.window
        val previousBrightness =
            window?.attributes?.screenBrightness ?: WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
        if (window != null && flashlightMode.isActive) {
            val lp = window.attributes
            lp.screenBrightness = WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_FULL
            window.attributes = lp
            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        }
        onDispose {
            if (window != null) {
                val lp = window.attributes
                lp.screenBrightness = previousBrightness
                window.attributes = lp
                window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            }
        }
    }

    LaunchedEffect(flashlightMode) {
        if (flashlightMode == WatchFlashlightMode.SOS) {
            while (true) {
                sosLit = !sosLit
                delay(350L)
            }
        } else {
            sosLit = true
        }
    }

    val bgColor = when (flashlightMode) {
        WatchFlashlightMode.WHITE -> Color.White
        WatchFlashlightMode.RED -> Color(0xFFFF1E2D)
        WatchFlashlightMode.SOS -> if (sosLit) Color.White else Color.Black
        WatchFlashlightMode.OFF -> Color.Black
    }
    val fgColor = if (bgColor == Color.Black) Color.White else Color.Black

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(bgColor)
            .clickable(onClick = onCycleColor)
            .padding(16.dp),
        contentAlignment = Alignment.Center
    ) {
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Text(
                text = "Linterna: ${flashlightMode.displayLabel}",
                fontSize = 12.sp,
                fontWeight = FontWeight.Bold,
                color = fgColor
            )
            Spacer(modifier = Modifier.height(4.dp))
            Text(
                text = "Tocá para cambiar color",
                fontSize = 10.sp,
                color = fgColor.copy(alpha = 0.72f)
            )
        }
        Button(
            onClick = onDismiss,
            modifier = Modifier
                .align(Alignment.BottomCenter)
                .padding(bottom = 14.dp)
                .height(34.dp),
            colors = ButtonDefaults.buttonColors(backgroundColor = ChronoSurface)
        ) {
            Text("Apagar", fontSize = 10.sp, color = ChronoSilver)
        }
    }
}

@Composable
private fun ChronoPillButton(
    glyph: ChronoGlyph,
    label: String,
    tint: Color,
    active: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier
) {
    Row(
        modifier = modifier
            .height(36.dp)
            .clip(RoundedCornerShape(18.dp))
            .background(if (active) tint.copy(alpha = 0.22f) else ChronoSurface)
            .border(1.dp, if (active) tint.copy(alpha = 0.72f) else ChronoBorder, RoundedCornerShape(18.dp))
            .clickable(onClick = onClick)
            .padding(horizontal = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.Center
    ) {
        ChronoVectorIcon(glyph = glyph, tint = tint, size = 13.dp)
        Spacer(modifier = Modifier.width(5.dp))
        Text(
            text = label,
            fontSize = 10.sp,
            fontWeight = FontWeight.SemiBold,
            color = if (active) tint else ChronoSilver,
            maxLines = 1
        )
    }
}

@Composable
private fun ChronoRoundIconButton(
    glyph: ChronoGlyph,
    tint: Color,
    sizeDp: Int,
    onClick: () -> Unit
) {
    Box(
        modifier = Modifier
            .size(sizeDp.dp)
            .clip(CircleShape)
            .background(ChronoElevated)
            .border(1.dp, ChronoBorder, CircleShape)
            .clickable(onClick = onClick),
        contentAlignment = Alignment.Center
    ) {
        ChronoVectorIcon(glyph = glyph, tint = tint, size = (sizeDp * 0.44f).dp)
    }
}

@Composable
private fun QuickControlPuck(
    glyph: ChronoGlyph,
    label: String,
    active: Boolean,
    activeColor: Color,
    onClick: () -> Unit
) {
    val puckBg = if (active) activeColor.copy(alpha = 0.22f) else ChronoElevated
    val puckBorder = if (active) activeColor.copy(alpha = 0.85f) else ChronoBorder
    val iconTint = if (active) activeColor else ChronoSilver
    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        modifier = Modifier.width(68.dp)
    ) {
        Box(
            modifier = Modifier
                .size(46.dp)
                .clip(CircleShape)
                .background(puckBg)
                .border(1.5.dp, puckBorder, CircleShape)
                .clickable(onClick = onClick),
            contentAlignment = Alignment.Center
        ) {
            ChronoVectorIcon(glyph = glyph, tint = iconTint, size = 19.dp)
        }
        Spacer(modifier = Modifier.height(3.dp))
        Text(
            text = label,
            fontSize = 9.sp,
            fontWeight = FontWeight.SemiBold,
            color = if (active) activeColor else ChronoSlate,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            textAlign = TextAlign.Center
        )
    }
}

@Composable
private fun NotificationModeChips(
    mode: WatchNotificationMode,
    onSelect: (WatchNotificationMode) -> Unit,
    modifier: Modifier = Modifier
) {
    Row(
        modifier = modifier,
        horizontalArrangement = Arrangement.spacedBy(4.dp)
    ) {
        WatchNotificationMode.entries.forEach { option ->
            val selected = option == mode
            val bgColor = when {
                selected && option == WatchNotificationMode.NORMAL -> Color(0xFF0E2B24)
                selected -> Color(0xFF421922)
                else -> ChronoElevated
            }
            val borderColor = when {
                selected && option == WatchNotificationMode.NORMAL -> ChronoMintEmerald.copy(alpha = 0.65f)
                selected -> ChronoCoral.copy(alpha = 0.65f)
                else -> ChronoBorder
            }
            val txtColor = when {
                selected && option == WatchNotificationMode.NORMAL -> ChronoMintEmerald
                selected -> ChronoCoral
                else -> ChronoSlate
            }
            Box(
                modifier = Modifier
                    .weight(1f)
                    .height(34.dp)
                    .clip(RoundedCornerShape(17.dp))
                    .background(bgColor)
                    .border(1.dp, borderColor, RoundedCornerShape(17.dp))
                    .clickable { onSelect(option) },
                contentAlignment = Alignment.Center
            ) {
                Text(
                    text = when (option) {
                        WatchNotificationMode.NORMAL -> "On"
                        WatchNotificationMode.MUTE -> "Sil"
                        WatchNotificationMode.DND -> "DND"
                    },
                    fontSize = 10.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = txtColor
                )
            }
        }
    }
}

private fun appColorForBundle(bundleId: String): Color = when {
    bundleId.contains("whatsapp", ignoreCase = true) -> ChronoMintEmerald
    bundleId.contains("instagram", ignoreCase = true) -> Color(0xFFEC4899)
    bundleId.contains("mobilephone", ignoreCase = true) -> ChronoAquaTeal
    bundleId.contains("MobileSMS", ignoreCase = true) -> Color(0xFF38BDF8)
    bundleId.contains("telegra", ignoreCase = true) -> ChronoSkyCyan
    bundleId.contains("Gmail", ignoreCase = true) -> Color(0xFFF87171)
    bundleId.contains("mercadopago", ignoreCase = true) -> Color(0xFF60A5FA)
    else -> ChronoSkyCyan
}
