package app.zelefin.client.ui

import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.CollectionsBookmark
import androidx.compose.material.icons.filled.Tv
import androidx.compose.material.icons.filled.Movie
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.filled.VideoLibrary
import androidx.compose.material.icons.filled.SmartDisplay
import androidx.compose.material.icons.filled.Videocam
import androidx.compose.material.icons.outlined.FavoriteBorder
import androidx.compose.material.icons.outlined.CollectionsBookmark
import androidx.compose.material.icons.outlined.Tv
import androidx.compose.material.icons.outlined.Movie
import androidx.compose.material.icons.outlined.Home
import androidx.compose.material.icons.outlined.VideoLibrary
import androidx.compose.material.icons.outlined.SmartDisplay
import androidx.compose.material.icons.outlined.Videocam
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.setValue
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp
import androidx.compose.ui.layout.SubcomposeLayout
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import app.zelefin.client.looksLikeRecordings
import androidx.compose.ui.unit.IntOffset
import kotlin.math.roundToInt
import androidx.compose.ui.unit.dp
import app.zelefin.client.AppTab
import app.zelefin.client.LibraryRoom
import app.zelefin.client.R

/**
 * Space scrolling content keeps clear of the floating dock, its mini player, and the navigation
 * bar. Tablets have no bottom dock (their tabs are at the top), only Now Playing.
 */
@Composable
fun dockContentReserve(): Dp {
    val mini = if (LocalDockChrome.current?.hasMiniPlayer == true) DockMiniPlayerHeight + DockGap else 0.dp
    if (LocalConfiguration.current.isLargeScreen()) return dockBottomInset() + mini + DockGap
    return dockBottomInset() + dockBarHeight() + mini + DockGap
}

internal val DockFill = Color(0xFF2C2C2E)
internal val DockBorder = Color.White.copy(alpha = 0.12f)
internal val DockSelectedFill = Color.White.copy(alpha = 0.14f)
internal val DockInactive = Color.White.copy(alpha = 0.92f)

class ZelefinHazeState

/** Draws floating chrome above the page so menus sit over the dock. */
class ZelefinGlassHost {
    var content by mutableStateOf<(@Composable () -> Unit)?>(null)
    var foreground by mutableStateOf<(@Composable () -> Unit)?>(null)
    var discs by mutableStateOf(emptyList<GlassDisc>())
}

class GlassDisc(
    val key: Any,
    val description: String,
    val icon: ImageVector,
    onClick: () -> Unit,
    val secondaryIcon: ImageVector? = null,
    val secondaryDescription: String = "",
    onSecondaryClick: () -> Unit = {},
    val shape: Shape = CircleShape,
    /** Drawn instead of [icon], e.g. the account photo. */
    val face: (@Composable () -> Unit)? = null,
    /** The page that owns the disc, so a page draws only its own discs while it animates. */
    val page: Any? = null,
) {
    var bounds by mutableStateOf(Rect.Zero)
    var onClick: () -> Unit = onClick
    var onSecondaryClick: () -> Unit = onSecondaryClick
    var badge by mutableIntStateOf(0)
}

val LocalZelefinHaze = staticCompositionLocalOf<ZelefinHazeState?> { null }

/** Set per page in the page transition; discs registered under it belong to that page. */
val LocalGlassDiscPage = staticCompositionLocalOf<Any?> { null }

/** True under a sheet: discs are drawn above everything, so a covered page's discs step aside. */
val LocalGlassDiscsCovered = compositionLocalOf { false }
val LocalZelefinGlassHost = staticCompositionLocalOf<ZelefinGlassHost?> { null }

/** Corner radius for alerts and confirms. Action menus use [ZelefinMenuShape]. */
val ZelefinOverlayShape = RoundedCornerShape(28.dp)

/** iOS context menu and `.pickerStyle(.menu)` corner. */
val ZelefinMenuShape: RoundedCornerShape
    get() = if (ZelefinThemes.current.usesGlass) RoundedCornerShape(32.dp) else RoundedCornerShape(16.dp)

/** Floor for a content-sized menu so a short label still has side room. */
val ZelefinMenuMinWidth = 250.dp

/** Hug the longest label, but never narrower than [ZelefinMenuMinWidth]. */
fun Modifier.zelefinMenuWidth(): Modifier =
    widthIn(min = ZelefinMenuMinWidth).width(IntrinsicSize.Max)

/**
 * Puts a content-sized menu next to [anchor]. Trailing alignment lines the menu's right edge
 * up with the button, the way an iOS context menu does. The menu flips above the anchor when
 * it would cross [clearBottom].
 */
@Composable
fun PlaceAnchoredMenu(
    anchor: Rect,
    alignTrailing: Boolean,
    clearBottom: Dp = 16.dp,
    scale: Float = 1f,
    alpha: Float = 1f,
    content: @Composable () -> Unit,
) {
    SubcomposeLayout { constraints ->
        val margin = 16.dp.roundToPx()
        val gap = 6.dp.roundToPx()
        val cap = (constraints.maxWidth - margin * 2).coerceAtLeast(0)
        val maxHeight = (constraints.maxHeight - margin * 2).coerceAtLeast(0)
        val placeable = subcompose("menu", content).first().measure(
            constraints.copy(minWidth = 0, minHeight = 0, maxWidth = cap, maxHeight = maxHeight),
        )
        val clear = (constraints.maxHeight - clearBottom.roundToPx()).coerceAtLeast(margin)
        val below = anchor.bottom.roundToInt() + gap
        val above = anchor.top.roundToInt() - gap - placeable.height
        val placedBelow = below + placeable.height <= clear
        val y = if (placedBelow) below else above
        val yClamped = y.coerceIn(margin, (constraints.maxHeight - placeable.height - margin).coerceAtLeast(margin))
        val rawX = if (alignTrailing) anchor.right.roundToInt() - placeable.width else anchor.left.roundToInt()
        val maxX = (constraints.maxWidth - placeable.width - margin).coerceAtLeast(margin)
        val x = rawX.coerceIn(margin, maxX)
        val origin = TransformOrigin(if (alignTrailing) 1f else 0f, if (placedBelow) 0f else 1f)
        layout(constraints.maxWidth, constraints.maxHeight) {
            placeable.placeWithLayer(x, yClamped) {
                scaleX = scale
                scaleY = scale
                this.alpha = alpha
                transformOrigin = origin
            }
        }
    }
}

/**
 * Runs a menu action after the iOS-style close, so a tap can scale the menu away
 * before the overlay leaves the screen.
 */
val LocalMenuAction = staticCompositionLocalOf<(action: () -> Unit) -> Unit> { { action -> action() } }

private class MenuPopState {
    var open by mutableStateOf(false)
    var closing by mutableStateOf(false)
    var pending: (() -> Unit)? = null
    var delivered = false

    fun run(action: () -> Unit) {
        if (closing) return
        pending = action
        closing = true
    }
}

@Composable
private fun rememberMenuPop(): Triple<Float, Float, (action: () -> Unit) -> Unit> {
    val state = remember { MenuPopState() }
    LaunchedEffect(Unit) { state.open = true }
    val shown = state.open && !state.closing
    val scale by animateFloatAsState(
        targetValue = if (shown) 1f else 0.75f,
        animationSpec = if (shown) {
            spring(dampingRatio = 0.72f, stiffness = 420f)
        } else {
            tween(durationMillis = 180, easing = FastOutSlowInEasing)
        },
        label = "menuScale",
    )
    val alpha by animateFloatAsState(
        targetValue = if (shown) 1f else 0f,
        animationSpec = tween(durationMillis = if (shown) 160 else 180, easing = FastOutSlowInEasing),
        label = "menuAlpha",
        finishedListener = { value ->
            if (value == 0f && state.closing && !state.delivered) {
                state.delivered = true
                val action = state.pending
                state.pending = null
                action?.invoke()
            }
        },
    )
    return Triple(scale, alpha, state::run)
}

/**
 * Card and settings menus. Scales from the anchor the way an iOS menu does, then
 * scales back into it before [onDismiss] or a row action runs.
 */
@Composable
fun AnchoredMenuFrame(
    anchor: Rect,
    alignTrailing: Boolean,
    onDismiss: () -> Unit,
    clearBottom: Dp = 16.dp,
    content: @Composable () -> Unit,
) {
    val (scale, alpha, run) = rememberMenuPop()
    CompositionLocalProvider(LocalMenuAction provides run) {
        Box(Modifier.fillMaxSize()) {
            Box(
                Modifier
                    .fillMaxSize()
                    .clickable(
                        indication = null,
                        interactionSource = remember { MutableInteractionSource() },
                        onClick = { run(onDismiss) },
                    ),
            )
            PlaceAnchoredMenu(anchor, alignTrailing, clearBottom, scale, alpha, content)
        }
    }
}

/** Same open and close as [AnchoredMenuFrame], for a menu that sits in the middle of the screen. */
@Composable
fun CenteredMenuFrame(
    onDismiss: () -> Unit,
    content: @Composable () -> Unit,
) {
    val (scale, alpha, run) = rememberMenuPop()
    CompositionLocalProvider(LocalMenuAction provides run) {
        Box(Modifier.fillMaxSize()) {
            Box(
                Modifier
                    .fillMaxSize()
                    .clickable(
                        indication = null,
                        interactionSource = remember { MutableInteractionSource() },
                        onClick = { run(onDismiss) },
                    ),
            )
            Box(
                Modifier
                    .align(Alignment.Center)
                    .graphicsLayer {
                        scaleX = scale
                        scaleY = scale
                        this.alpha = alpha
                        transformOrigin = TransformOrigin.Center
                    },
            ) {
                content()
            }
        }
    }
}

/**
 * Shows one overlay in the same window as the dock.
 * Only one overlay can be up at a time.
 */
@Composable
fun PresentZelefinOverlay(visible: Boolean, content: @Composable () -> Unit) {
    val host = LocalZelefinGlassHost.current
    val current = rememberUpdatedState(content)
    DisposableEffect(host) {
        onDispose { host?.content = null }
    }
    LaunchedEffect(visible, host) {
        host?.content = if (visible) {
            { current.value.invoke() }
        } else {
            null
        }
    }
}

@Composable
fun rememberZelefinHazeState(): ZelefinHazeState = remember { ZelefinHazeState() }

/**
 * Keeps a circular control in the layout, and draws its face above the page
 * so it stays over scrolling content the same way the dock does.
 */
@Composable
fun Modifier.zelefinGlassDisc(
    key: Any,
    description: String,
    icon: ImageVector,
    onClick: () -> Unit,
): Modifier = glassDisc(key, description, icon, onClick, face = null)

/** A [zelefinGlassDisc] that draws [face] (e.g. the account photo) instead of an icon. */
@Composable
fun Modifier.zelefinGlassFaceDisc(
    key: Any,
    description: String,
    onClick: () -> Unit,
    face: @Composable () -> Unit,
): Modifier = glassDisc(key, description, Icons.Filled.Favorite, onClick, face)

@Composable
private fun Modifier.glassDisc(
    key: Any,
    description: String,
    icon: ImageVector,
    onClick: () -> Unit,
    face: (@Composable () -> Unit)?,
): Modifier {
    val host = LocalZelefinGlassHost.current ?: return this.clickable(onClick = onClick)
    val click = rememberUpdatedState(onClick)
    val latestFace = rememberUpdatedState(face)
    val page = LocalGlassDiscPage.current
    val covered = LocalGlassDiscsCovered.current
    val owned = remember { mutableStateOf<GlassDisc?>(null) }
    DisposableEffect(host, key, description, icon, face != null, page, covered) {
        if (covered) {
            owned.value = null
            return@DisposableEffect onDispose {}
        }
        val disc = GlassDisc(
            key,
            description,
            icon,
            onClick = { click.value() },
            face = if (face != null) ({ latestFace.value?.invoke() }) else null,
            page = page,
        )
        owned.value = disc
        host.discs = host.discs + disc
        onDispose { host.discs = host.discs.filter { it !== disc } }
    }
    SideEffect {
        owned.value?.onClick = { click.value() }
    }
    return this.onGloballyPositioned { coords ->
        val disc = owned.value?.takeIf { mine -> host.discs.any { it === mine } } ?: return@onGloballyPositioned
        val next = coords.boundsInRoot()
        if (disc.bounds != next) disc.bounds = next
    }
}

/**
 * A two-part capsule, drawn above the page the same way a disc is.
 */
@Composable
fun Modifier.zelefinGlassSplit(
    key: Any,
    leadingDescription: String,
    leadingIcon: ImageVector,
    trailingDescription: String,
    trailingIcon: ImageVector,
    onLeading: () -> Unit,
    onTrailing: () -> Unit,
    badge: Int = 0,
): Modifier {
    val host = LocalZelefinGlassHost.current ?: return this
    val leading = rememberUpdatedState(onLeading)
    val trailing = rememberUpdatedState(onTrailing)
    val page = LocalGlassDiscPage.current
    val covered = LocalGlassDiscsCovered.current
    val owned = remember { mutableStateOf<GlassDisc?>(null) }
    DisposableEffect(host, key, leadingIcon, trailingIcon, page, covered) {
        if (covered) {
            owned.value = null
            return@DisposableEffect onDispose {}
        }
        val disc = GlassDisc(
            key = key,
            description = leadingDescription,
            icon = leadingIcon,
            onClick = { leading.value() },
            secondaryIcon = trailingIcon,
            secondaryDescription = trailingDescription,
            onSecondaryClick = { trailing.value() },
            shape = RoundedCornerShape(percent = 50),
            page = page,
        )
        owned.value = disc
        host.discs = host.discs + disc
        onDispose { host.discs = host.discs.filter { it !== disc } }
    }
    SideEffect {
        owned.value?.let { disc ->
            disc.onClick = { leading.value() }
            disc.onSecondaryClick = { trailing.value() }
            disc.badge = badge
        }
    }
    return this.onGloballyPositioned { coords ->
        val disc = owned.value?.takeIf { mine -> host.discs.any { it === mine } } ?: return@onGloballyPositioned
        val next = coords.boundsInRoot()
        if (disc.bounds != next) disc.bounds = next
    }
}

@Composable
fun ZelefinForeground(host: ZelefinGlassHost) {
    Box(Modifier.fillMaxSize()) {
        host.foreground?.invoke()
    }
}

/**
 * Draws the discs. Above the page, [page] is null and every disc is drawn. Inside a page during
 * a transition, only that page's discs are drawn, placed relative to the page so they slide with it.
 */
@Composable
fun ZelefinGlassDiscs(hazeState: ZelefinHazeState, host: ZelefinGlassHost, page: Any? = null) {
    // A key can be registered twice for a moment (a page drawn again under a closing sheet); the
    // newest draws, and when it leaves the earlier one shows again instead of vanishing.
    val discs = host.discs.filter { page == null || it.page == page }.asReversed().distinctBy { it.key }
    val density = LocalDensity.current
    if (discs.isEmpty()) return
    var origin by remember { mutableStateOf(Offset.Zero) }
    Box(Modifier.fillMaxSize().onGloballyPositioned { origin = it.positionInRoot() }) {
        discs.forEach { disc ->
            val bounds = disc.bounds.translate(-origin)
            if (bounds.width <= 1f || bounds.height <= 1f) return@forEach
            val width = with(density) { bounds.width.toDp() }
            val height = with(density) { bounds.height.toDp() }
            val split = disc.secondaryIcon
            Box(
                Modifier
                    .offset { IntOffset(bounds.left.roundToInt(), bounds.top.roundToInt()) }
                    .size(width, height)
                    .then(if (split == null) Modifier.clickable(onClickLabel = disc.description) { disc.onClick() } else Modifier),
                contentAlignment = Alignment.Center,
            ) {
                // Same live liquid glass the dock uses, drawn behind the control's icon.
                // iOS's .regular glass on a floating control: frosted and lighter than the page behind it, not dark like the dock.
                LiquidGlassPane(minOf(width, height) / 2, Modifier.matchParentSize(), style = regularGlassStyle())
                val iconTint = if (ZelefinThemes.current.usesGlass) MaterialTheme.colorScheme.onSurface else MaterialTheme.colorScheme.onSecondaryContainer
                val face = disc.face
                if (face != null) {
                    face()
                } else if (split == null) {
                    Icon(disc.icon, contentDescription = disc.description, tint = iconTint)
                } else {
                    Row(Modifier.fillMaxSize().clip(disc.shape), verticalAlignment = Alignment.CenterVertically) {
                        Box(
                            Modifier
                                .weight(1f)
                                .fillMaxHeight()
                                .clickable { disc.onClick() },
                            contentAlignment = Alignment.Center,
                        ) {
                            Icon(disc.icon, contentDescription = disc.description, tint = iconTint, modifier = Modifier.size(22.dp))
                        }
                        Box(
                            Modifier
                                .size(width = 1.dp, height = 20.dp)
                                .background(MaterialTheme.colorScheme.outline),
                        )
                        Box(
                            Modifier
                                .weight(1f)
                                .fillMaxHeight()
                                .clickable { disc.onSecondaryClick() },
                            contentAlignment = Alignment.Center,
                        ) {
                            Icon(split, contentDescription = disc.secondaryDescription, tint = iconTint, modifier = Modifier.size(22.dp))
                            if (disc.badge > 0) {
                                Text(
                                    disc.badge.toString(),
                                    color = MaterialTheme.colorScheme.onPrimary,
                                    fontSize = 10.sp,
                                    fontWeight = FontWeight.Bold,
                                    modifier = Modifier
                                        .align(Alignment.TopEnd)
                                        .padding(top = 4.dp, end = 2.dp)
                                        .clip(CircleShape)
                                        .background(MaterialTheme.colorScheme.primary)
                                        .padding(horizontal = 5.dp, vertical = 1.dp),
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
fun Modifier.zelefinHazeSource(state: ZelefinHazeState): Modifier = this

/** Dock and Interface settings share these glyphs (iOS `TabBarIcon`). A pinned library passes its `room` for its own icon. */
@Composable
internal fun DockTabIcon(
    tab: AppTab,
    selected: Boolean,
    description: String?,
    tint: Color,
    modifier: Modifier = Modifier,
    room: LibraryRoom? = null,
) {
    if (!ZelefinThemes.current.usesGlass) {
        Icon(materialDockIcon(tab, selected, room), contentDescription = description, tint = tint, modifier = modifier)
        return
    }
    if (tab == AppTab.Room && room != null) {
        Icon(painter = painterResource(LibraryIcons.icon(room, selected)), contentDescription = description, tint = tint, modifier = modifier)
    } else if (tab == AppTab.Favorites) {
        Icon(
            if (selected) Icons.Filled.Favorite else Icons.Outlined.FavoriteBorder,
            contentDescription = description,
            tint = tint,
            modifier = modifier,
        )
    } else {
        Icon(painter = painterResource(dockIcon(tab, selected)), contentDescription = description, tint = tint, modifier = modifier)
    }
}

@Composable
fun Modifier.zelefinGlassChrome(hazeState: ZelefinHazeState, shape: Shape): Modifier {
    return this.zelefinGlassChrome(shape)
}

/**
 * Menus, alerts, and other overlay surfaces. Over the page they sit on the dock's liquid glass
 * (frosted heavier so rows stay readable); inside the page they keep the solid fill.
 */
@Composable
fun Modifier.zelefinGlassChrome(shape: Shape): Modifier {
    return this
        .shadow(
            elevation = 6.dp,
            shape = shape,
            clip = false,
            ambientColor = Color.Black.copy(alpha = 0.18f),
            spotColor = Color.Black.copy(alpha = 0.24f),
        )
        .clip(shape)
        .then(
            if (shape == ZelefinMenuShape) {
                // iOS menus: neutral glass, clearer than alerts, never tinted by the accent.
                Modifier.zelefinLiquidGlassBackground(
                    shape,
                    fallback = Color(0xF21C1C1E),
                    style = GlassPreferences.style.let { it.copy(blur = maxOf(it.blur, 9.dp), tintAlpha = maxOf(it.tintAlpha, 0.42f)) },
                    rimOnFallback = true,
                )
            } else {
                Modifier.zelefinLiquidGlassBackground(shape, fallback = MaterialTheme.colorScheme.surfaceContainerHigh)
            },
        )
}

private fun dockIcon(tab: AppTab, selected: Boolean): Int = when (tab) {
    AppTab.Home -> if (selected) R.drawable.iconsax_home_filled else R.drawable.iconsax_home
    AppTab.Movies -> if (selected) R.drawable.iconsax_movies_filled else R.drawable.iconsax_movies
    AppTab.Shows -> if (selected) R.drawable.iconsax_shows_filled else R.drawable.iconsax_shows
    AppTab.Library, AppTab.Room, AppTab.Favorites -> if (selected) R.drawable.iconsax_library_filled else R.drawable.iconsax_library
    AppTab.Search -> if (selected) R.drawable.iconsax_search_filled else R.drawable.iconsax_search
    AppTab.Collections -> if (selected) R.drawable.iconsax_collections_filled else R.drawable.iconsax_collections
}


/** The Material 3 theme's dock glyphs: stock Material icons, filled when selected. */
internal fun materialDockIcon(tab: AppTab, selected: Boolean, room: LibraryRoom? = null): ImageVector {
    if (room != null) {
        return when {
            room.looksLikeRecordings -> if (selected) Icons.Filled.Videocam else Icons.Outlined.Videocam
            room.kind == app.zelefin.client.LibraryKind.YouTube -> if (selected) Icons.Filled.SmartDisplay else Icons.Outlined.SmartDisplay
            else -> if (selected) Icons.Filled.VideoLibrary else Icons.Outlined.VideoLibrary
        }
    }
    return when (tab) {
        AppTab.Home -> if (selected) Icons.Filled.Home else Icons.Outlined.Home
        AppTab.Movies -> if (selected) Icons.Filled.Movie else Icons.Outlined.Movie
        AppTab.Shows -> if (selected) Icons.Filled.Tv else Icons.Outlined.Tv
        AppTab.Library, AppTab.Room -> if (selected) Icons.Filled.VideoLibrary else Icons.Outlined.VideoLibrary
        AppTab.Search -> Icons.Filled.Search
        AppTab.Collections -> if (selected) Icons.Filled.CollectionsBookmark else Icons.Outlined.CollectionsBookmark
        AppTab.Favorites -> if (selected) Icons.Filled.Favorite else Icons.Outlined.FavoriteBorder
    }
}
