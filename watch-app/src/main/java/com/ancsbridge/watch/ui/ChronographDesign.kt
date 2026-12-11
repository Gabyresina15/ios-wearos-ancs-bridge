package com.ancsbridge.watch.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.MutatePriority
import androidx.compose.foundation.gestures.ScrollableState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.wear.compose.material.Text
import kotlinx.coroutines.channels.Channel
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.sin

// Precision Dark-Titanium Chronograph Palette (aligned with reference emblem)
val ChronoObsidian = Color(0xFF090A0E)
val ChronoTitaniumTrack = Color(0xFF1D2028)
val ChronoSurface = Color(0xFF12151C)
val ChronoElevated = Color(0xFF181C25)
val ChronoBorder = Color(0xFF272D3A)
val ChronoSkyCyan = Color(0xFF22D3EE)
val ChronoMintEmerald = Color(0xFF10B981)
val ChronoAquaTeal = Color(0xFF14B8A6)
val ChronoCoral = Color(0xFFF43F5E)
val ChronoAmber = Color(0xFFF59E0B)
val ChronoSilver = Color(0xFFF4F6FA)
val ChronoSlate = Color(0xFF949CA9)

val ChronoPrimaryGradient = Brush.linearGradient(
    colors = listOf(ChronoSkyCyan, ChronoMintEmerald)
)

val ChronoHeroCardGradient = Brush.verticalGradient(
    colors = listOf(Color(0xFF171B24), Color(0xFF101319))
)

/**
 * 60 FPS single-actor rotary scroll engine for physical rotating bezel & crown events.
 * Coalesces bursts of ticks inside one continuous `MutatePriority.UserInput` scroll session
 * synchronized with vsync (`withFrameNanos`), preventing coroutine cancellation stutter.
 */
@Composable
fun rememberSmoothRotaryScrollHandler(
    getTargetState: () -> ScrollableState
): (Float) -> Unit {
    val currentGetter by rememberUpdatedState(getTargetState)
    val deltaChannel = remember { Channel<Float>(capacity = Channel.UNLIMITED) }

    LaunchedEffect(Unit) {
        var pendingPixels = 0f
        while (true) {
            pendingPixels += deltaChannel.receive()
            while (true) {
                val next = deltaChannel.tryReceive().getOrNull() ?: break
                pendingPixels += next
            }

            val target = currentGetter()
            if (abs(pendingPixels) < 0.25f) {
                pendingPixels = 0f
                continue
            }

            runCatching {
                target.scroll(MutatePriority.UserInput) {
                    var idleFrames = 0
                    while (idleFrames < 8) {
                        withFrameNanos { }
                        if (currentGetter() !== target) {
                            pendingPixels = 0f
                            break
                        }
                        while (true) {
                            val extra = deltaChannel.tryReceive().getOrNull() ?: break
                            pendingPixels += extra
                        }
                        if (abs(pendingPixels) >= 0.5f) {
                            val step = if (abs(pendingPixels) < 2.5f) {
                                pendingPixels
                            } else {
                                pendingPixels * 0.52f
                            }
                            val consumed = scrollBy(step)
                            pendingPixels -= step
                            if (abs(consumed) < 0.05f && abs(step) > 1f) {
                                pendingPixels = 0f
                            }
                            idleFrames = 0
                        } else {
                            pendingPixels = 0f
                            idleFrames++
                        }
                    }
                }
            }.onFailure {
                pendingPixels = 0f
            }
        }
    }

    return remember {
        { pixels: Float ->
            if (pixels != 0f) {
                deltaChannel.trySend(pixels * 1.15f)
            }
        }
    }
}

/**
 * Zero-allocation perimeter ambient chronograph ring + 12 radial ticks + 3 luminous arcs.
 */
fun Modifier.chronographBezelBackdrop(isConnected: Boolean): Modifier = this.drawWithCache {
    val outerStroke = 3.dp.toPx()
    val arcStroke = 2.5.dp.toPx()
    val tickInnerOffset = 5.5.dp.toPx()
    val inset = outerStroke * 0.8f
    val arcSize = Size(size.width - inset * 2f, size.height - inset * 2f)
    val topLeft = Offset(inset, inset)
    val center = Offset(size.width / 2f, size.height / 2f)
    val outerRadius = (minOf(size.width, size.height) / 2f) - inset * 0.4f
    val innerRadius = outerRadius - tickInnerOffset
    val tickAngles = FloatArray(12) { i -> (i * 30.0 * PI / 180.0).toFloat() }
    val statusArcColor = if (isConnected) ChronoMintEmerald else ChronoAmber

    onDrawBehind {
        drawArc(
            color = ChronoTitaniumTrack,
            startAngle = 0f,
            sweepAngle = 360f,
            useCenter = false,
            topLeft = topLeft,
            size = arcSize,
            style = Stroke(width = outerStroke)
        )

        for (rad in tickAngles) {
            val cosA = cos(rad)
            val sinA = sin(rad)
            drawLine(
                color = ChronoBorder,
                start = Offset(center.x + innerRadius * cosA, center.y + innerRadius * sinA),
                end = Offset(center.x + outerRadius * cosA, center.y + outerRadius * sinA),
                strokeWidth = 1.2.dp.toPx(),
                cap = StrokeCap.Round
            )
        }

        // Top-left Sky Cyan arc
        drawArc(
            color = ChronoSkyCyan.copy(alpha = 0.78f),
            startAngle = 195f,
            sweepAngle = 42f,
            useCenter = false,
            topLeft = topLeft,
            size = arcSize,
            style = Stroke(width = arcStroke, cap = StrokeCap.Round)
        )

        // Top-right Mint Emerald (or Amber when searching) arc
        drawArc(
            color = statusArcColor.copy(alpha = 0.85f),
            startAngle = 303f,
            sweepAngle = 42f,
            useCenter = false,
            topLeft = topLeft,
            size = arcSize,
            style = Stroke(width = arcStroke, cap = StrokeCap.Round)
        )

        // Bottom Aqua Teal arc
        drawArc(
            color = ChronoAquaTeal.copy(alpha = 0.72f),
            startAngle = 72f,
            sweepAngle = 36f,
            useCenter = false,
            topLeft = topLeft,
            size = arcSize,
            style = Stroke(width = arcStroke, cap = StrokeCap.Round)
        )
    }
}

/**
 * Glowing emerald radar halo node inspired by the reference emblem's 2-o'clock indicator.
 */
@Composable
fun RadarHaloNode(isConnected: Boolean, modifier: Modifier = Modifier) {
    val nodeColor = if (isConnected) ChronoMintEmerald else ChronoAmber
    Canvas(modifier = modifier.size(14.dp)) {
        val radius = size.minDimension / 2f
        drawCircle(
            color = nodeColor.copy(alpha = 0.22f),
            radius = radius
        )
        drawCircle(
            color = nodeColor.copy(alpha = 0.72f),
            radius = radius - 1.dp.toPx(),
            style = Stroke(width = 1.dp.toPx())
        )
        drawCircle(
            color = nodeColor,
            radius = radius * 0.44f
        )
    }
}

enum class ChronoGlyph {
    BELL,
    BELL_SILENT,
    MOON,
    FLASHLIGHT,
    CAMERA,
    RADAR,
    LOCK,
    UNLOCK,
    WAVE,
    HEART,
    PLAY,
    PAUSE,
    PREV,
    NEXT,
    VOL_DOWN,
    VOL_UP,
    CLEAN,
    CHECK,
    CLOSE
}

@Composable
fun ChronoVectorIcon(
    glyph: ChronoGlyph,
    tint: Color,
    size: Dp = 15.dp,
    modifier: Modifier = Modifier
) {
    Canvas(modifier = modifier.size(size)) {
        val w = this.size.width
        val h = this.size.height
        val sw = (w * 0.12f).coerceAtLeast(1.4.dp.toPx())
        val stroke = Stroke(width = sw, cap = StrokeCap.Round, join = StrokeJoin.Round)

        when (glyph) {
            ChronoGlyph.BELL, ChronoGlyph.BELL_SILENT -> {
                val bellPath = Path().apply {
                    moveTo(w * 0.24f, h * 0.68f)
                    lineTo(w * 0.29f, h * 0.36f)
                    cubicTo(w * 0.31f, h * 0.16f, w * 0.69f, h * 0.16f, w * 0.71f, h * 0.36f)
                    lineTo(w * 0.76f, h * 0.68f)
                    close()
                }
                drawPath(bellPath, color = tint, style = stroke)
                drawLine(tint, Offset(w * 0.18f, h * 0.70f), Offset(w * 0.82f, h * 0.70f), sw, StrokeCap.Round)
                drawArc(
                    color = tint,
                    startAngle = 0f,
                    sweepAngle = 180f,
                    useCenter = false,
                    topLeft = Offset(w * 0.40f, h * 0.72f),
                    size = Size(w * 0.20f, h * 0.16f),
                    style = stroke
                )
                if (glyph == ChronoGlyph.BELL_SILENT) {
                    drawLine(tint, Offset(w * 0.16f, h * 0.84f), Offset(w * 0.84f, h * 0.16f), sw, StrokeCap.Round)
                }
            }

            ChronoGlyph.MOON -> {
                drawArc(
                    color = tint,
                    startAngle = 45f,
                    sweepAngle = 240f,
                    useCenter = false,
                    topLeft = Offset(w * 0.16f, h * 0.14f),
                    size = Size(w * 0.68f, h * 0.72f),
                    style = stroke
                )
                drawArc(
                    color = tint,
                    startAngle = 20f,
                    sweepAngle = 135f,
                    useCenter = false,
                    topLeft = Offset(w * 0.38f, h * 0.18f),
                    size = Size(w * 0.42f, h * 0.48f),
                    style = stroke
                )
            }

            ChronoGlyph.FLASHLIGHT -> {
                val beam = Path().apply {
                    moveTo(w * 0.26f, h * 0.20f)
                    lineTo(w * 0.74f, h * 0.20f)
                    lineTo(w * 0.60f, h * 0.46f)
                    lineTo(w * 0.60f, h * 0.84f)
                    lineTo(w * 0.40f, h * 0.84f)
                    lineTo(w * 0.40f, h * 0.46f)
                    close()
                }
                drawPath(beam, color = tint, style = stroke)
                drawLine(tint, Offset(w * 0.50f, h * 0.06f), Offset(w * 0.50f, h * 0.12f), sw, StrokeCap.Round)
            }

            ChronoGlyph.CAMERA -> {
                drawRoundRect(
                    color = tint,
                    topLeft = Offset(w * 0.12f, h * 0.28f),
                    size = Size(w * 0.76f, h * 0.54f),
                    cornerRadius = androidx.compose.ui.geometry.CornerRadius(w * 0.14f),
                    style = stroke
                )
                drawLine(tint, Offset(w * 0.36f, h * 0.20f), Offset(w * 0.64f, h * 0.20f), sw, StrokeCap.Round)
                drawCircle(tint, radius = w * 0.15f, center = Offset(w * 0.50f, h * 0.55f), style = stroke)
            }

            ChronoGlyph.RADAR -> {
                val c = Offset(w * 0.50f, h * 0.50f)
                drawCircle(tint, radius = w * 0.14f, center = c)
                drawCircle(tint.copy(alpha = 0.85f), radius = w * 0.29f, center = c, style = stroke)
                drawCircle(tint.copy(alpha = 0.45f), radius = w * 0.43f, center = c, style = stroke)
            }

            ChronoGlyph.LOCK, ChronoGlyph.UNLOCK -> {
                drawRoundRect(
                    color = tint,
                    topLeft = Offset(w * 0.20f, h * 0.44f),
                    size = Size(w * 0.60f, h * 0.42f),
                    cornerRadius = androidx.compose.ui.geometry.CornerRadius(w * 0.12f),
                    style = stroke
                )
                drawArc(
                    color = tint,
                    startAngle = 180f,
                    sweepAngle = if (glyph == ChronoGlyph.LOCK) 180f else 135f,
                    useCenter = false,
                    topLeft = Offset(w * 0.30f, h * 0.14f),
                    size = Size(w * 0.40f, h * 0.48f),
                    style = stroke
                )
            }

            ChronoGlyph.WAVE -> {
                val wave = Path().apply {
                    moveTo(w * 0.08f, h * 0.52f)
                    lineTo(w * 0.28f, h * 0.52f)
                    lineTo(w * 0.40f, h * 0.20f)
                    lineTo(w * 0.56f, h * 0.80f)
                    lineTo(w * 0.70f, h * 0.42f)
                    lineTo(w * 0.92f, h * 0.52f)
                }
                drawPath(wave, color = tint, style = stroke)
            }

            ChronoGlyph.HEART -> {
                val heart = Path().apply {
                    moveTo(w * 0.50f, h * 0.82f)
                    cubicTo(w * 0.14f, h * 0.58f, w * 0.10f, h * 0.28f, w * 0.32f, h * 0.20f)
                    cubicTo(w * 0.44f, h * 0.16f, w * 0.50f, h * 0.28f, w * 0.50f, h * 0.32f)
                    cubicTo(w * 0.50f, h * 0.28f, w * 0.56f, h * 0.16f, w * 0.68f, h * 0.20f)
                    cubicTo(w * 0.90f, h * 0.28f, w * 0.86f, h * 0.58f, w * 0.50f, h * 0.82f)
                    close()
                }
                drawPath(heart, color = tint, style = stroke)
            }

            ChronoGlyph.PLAY -> {
                val play = Path().apply {
                    moveTo(w * 0.28f, h * 0.18f)
                    lineTo(w * 0.80f, h * 0.50f)
                    lineTo(w * 0.28f, h * 0.82f)
                    close()
                }
                drawPath(play, color = tint)
            }

            ChronoGlyph.PAUSE -> {
                drawLine(tint, Offset(w * 0.34f, h * 0.22f), Offset(w * 0.34f, h * 0.78f), sw * 1.4f, StrokeCap.Round)
                drawLine(tint, Offset(w * 0.66f, h * 0.22f), Offset(w * 0.66f, h * 0.78f), sw * 1.4f, StrokeCap.Round)
            }

            ChronoGlyph.PREV -> {
                drawLine(tint, Offset(w * 0.22f, h * 0.24f), Offset(w * 0.22f, h * 0.76f), sw, StrokeCap.Round)
                val tri = Path().apply {
                    moveTo(w * 0.78f, h * 0.22f)
                    lineTo(w * 0.34f, h * 0.50f)
                    lineTo(w * 0.78f, h * 0.78f)
                    close()
                }
                drawPath(tri, color = tint)
            }

            ChronoGlyph.NEXT -> {
                drawLine(tint, Offset(w * 0.78f, h * 0.24f), Offset(w * 0.78f, h * 0.76f), sw, StrokeCap.Round)
                val tri = Path().apply {
                    moveTo(w * 0.22f, h * 0.22f)
                    lineTo(w * 0.66f, h * 0.50f)
                    lineTo(w * 0.22f, h * 0.78f)
                    close()
                }
                drawPath(tri, color = tint)
            }

            ChronoGlyph.VOL_DOWN -> {
                drawLine(tint, Offset(w * 0.22f, h * 0.50f), Offset(w * 0.78f, h * 0.50f), sw, StrokeCap.Round)
            }

            ChronoGlyph.VOL_UP -> {
                drawLine(tint, Offset(w * 0.22f, h * 0.50f), Offset(w * 0.78f, h * 0.50f), sw, StrokeCap.Round)
                drawLine(tint, Offset(w * 0.50f, h * 0.22f), Offset(w * 0.50f, h * 0.78f), sw, StrokeCap.Round)
            }

            ChronoGlyph.CLEAN -> {
                drawLine(tint, Offset(w * 0.20f, h * 0.30f), Offset(w * 0.80f, h * 0.30f), sw, StrokeCap.Round)
                drawLine(tint, Offset(w * 0.30f, h * 0.52f), Offset(w * 0.76f, h * 0.52f), sw, StrokeCap.Round)
                drawLine(tint, Offset(w * 0.40f, h * 0.74f), Offset(w * 0.72f, h * 0.74f), sw, StrokeCap.Round)
            }

            ChronoGlyph.CHECK -> {
                val check = Path().apply {
                    moveTo(w * 0.20f, h * 0.52f)
                    lineTo(w * 0.42f, h * 0.74f)
                    lineTo(w * 0.82f, h * 0.28f)
                }
                drawPath(check, color = tint, style = stroke)
            }

            ChronoGlyph.CLOSE -> {
                drawLine(tint, Offset(w * 0.24f, h * 0.24f), Offset(w * 0.76f, h * 0.76f), sw, StrokeCap.Round)
                drawLine(tint, Offset(w * 0.76f, h * 0.24f), Offset(w * 0.24f, h * 0.76f), sw, StrokeCap.Round)
            }
        }
    }
}

/**
 * Dual-arc precision chronograph fitness dial for Watch Page 3.
 */
@Composable
fun ChronoActivityGauge(
    stepsProgress: Float,
    kcalProgress: Float,
    stepsText: String,
    goalPctText: String,
    modifier: Modifier = Modifier
) {
    val clampedSteps = stepsProgress.coerceIn(0.03f, 1f)
    val clampedKcal = kcalProgress.coerceIn(0.03f, 1f)

    Box(
        modifier = modifier
            .size(106.dp)
            .drawWithCache {
                val outerStroke = 6.dp.toPx()
                val innerStroke = 4.5.dp.toPx()
                val outerInset = outerStroke * 0.8f
                val innerInset = outerInset + outerStroke + 4.dp.toPx()
                val outerSize = Size(size.width - outerInset * 2f, size.height - outerInset * 2f)
                val innerSize = Size(size.width - innerInset * 2f, size.height - innerInset * 2f)
                val outerTopLeft = Offset(outerInset, outerInset)
                val innerTopLeft = Offset(innerInset, innerInset)

                onDrawBehind {
                    drawArc(
                        color = ChronoTitaniumTrack,
                        startAngle = 0f,
                        sweepAngle = 360f,
                        useCenter = false,
                        topLeft = outerTopLeft,
                        size = outerSize,
                        style = Stroke(width = outerStroke)
                    )
                    drawArc(
                        color = ChronoMintEmerald,
                        startAngle = -90f,
                        sweepAngle = 360f * clampedSteps,
                        useCenter = false,
                        topLeft = outerTopLeft,
                        size = outerSize,
                        style = Stroke(width = outerStroke, cap = StrokeCap.Round)
                    )
                    drawArc(
                        color = ChronoTitaniumTrack,
                        startAngle = 0f,
                        sweepAngle = 360f,
                        useCenter = false,
                        topLeft = innerTopLeft,
                        size = innerSize,
                        style = Stroke(width = innerStroke)
                    )
                    drawArc(
                        color = ChronoSkyCyan,
                        startAngle = -90f,
                        sweepAngle = 360f * clampedKcal,
                        useCenter = false,
                        topLeft = innerTopLeft,
                        size = innerSize,
                        style = Stroke(width = innerStroke, cap = StrokeCap.Round)
                    )
                }
            },
        contentAlignment = Alignment.Center
    ) {
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Text(
                text = stepsText,
                fontSize = 15.sp,
                fontWeight = FontWeight.Bold,
                color = ChronoSilver
            )
            Text(
                text = goalPctText,
                fontSize = 9.sp,
                fontWeight = FontWeight.SemiBold,
                color = ChronoMintEmerald
            )
        }
    }
}
