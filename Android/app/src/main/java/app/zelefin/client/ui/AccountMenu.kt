package app.zelefin.client.ui

import androidx.compose.material.icons.automirrored.outlined.KeyboardArrowRight
import androidx.compose.material.icons.outlined.KeyboardArrowDown
import androidx.compose.material.icons.outlined.SwitchAccount
import androidx.compose.material.icons.outlined.People
import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.material.icons.outlined.LocationOn
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.Logout
import androidx.compose.material.icons.outlined.AccountCircle
import androidx.compose.material.icons.outlined.Groups
import androidx.compose.material.icons.outlined.LiveTv
import androidx.compose.material.icons.outlined.Link
import androidx.compose.material.icons.outlined.Lock
import androidx.compose.material.icons.outlined.PersonAdd
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import app.zelefin.client.R
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.viewmodel.compose.viewModel
import app.zelefin.client.ZelefinModel
import app.zelefin.client.session.ArtworkKindIndex
import app.zelefin.core.ArtworkDiskKey
import app.zelefin.core.SavedSession
import app.zelefin.core.ServerUrl
import app.zelefin.core.SiloAvatarUrl
import app.zelefin.core.SiloProfile
import coil.compose.AsyncImage
import coil.imageLoader
import coil.memory.MemoryCache
import coil.request.ImageRequest
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map

const val DeviceAccountsTopicId = "device-accounts"

private val Destructive = Color(0xFFFF453A)

@Composable
fun AccountAvatarMenu(
    session: SavedSession?,
    onProfile: () -> Unit,
    onSessions: () -> Unit,
    onSettings: () -> Unit,
    onSignOut: () -> Unit,
    floating: Boolean = true,
    diameter: androidx.compose.ui.unit.Dp = 45.dp,
) {
    // Page headers float the avatar; while the tablet sidebar is open the account lives there.
    if (floating && LocalTabletSidebarShown.current) return
    val model: ZelefinModel = viewModel()
    val appState by model.state.collectAsState()
    var open by remember { mutableStateOf(false) }
    var quickConnect by remember { mutableStateOf(false) }
    var adding by remember { mutableStateOf(false) }
    if (adding) AddUserDialog { adding = false }
    if (quickConnect && session != null) {
        QuickConnectDialog(session.userName, text = appState.isEveyServer) { quickConnect = false }
    }
    val anchor = remember { mutableStateOf(Rect.Zero) }
    val haze = LocalZelefinHaze.current
    val showSessions = session?.hasServerTools == true || session?.isEveyServer == true
    val showSyncPlay = session?.hasJellyfinExtras == true
    val others = appState.accounts.filter { it.accountId != session?.accountId }
    val currentProfileId = session?.siloLink?.profileId
    val profiles = if (currentProfileId == null) emptyList() else appState.household.profiles.filter { it.id != currentProfileId }

    LaunchedEffect(open) {
        if (open && currentProfileId != null) model.refreshHousehold()
    }

    // With Evey's Weather plugin the button is a pill carrying the weather.
    val weather = rememberEveyWeather(session?.accountId)

    PresentZelefinOverlay(visible = haze != null && open) {
        val hazeState = haze ?: return@PresentZelefinOverlay
        DockGlassMenu(
                hazeState = hazeState,
                anchor = anchor.value,
                showSessions = showSessions,
                showSyncPlay = showSyncPlay,
                silo = session?.isSiloServer == true,
                evey = session?.isEveyServer == true,
                onWeather = weather.pluginId?.let {
                    {
                        open = false
                        weather.chooseCity()
                    }
                },
                profiles = profiles,
                onSwitchProfile = { profile ->
                    open = false
                    model.switchSiloProfile(profile)
                },
                others = others,
                onDismiss = { open = false },
                onProfile = {
                    open = false
                    onProfile()
                },
                onSessions = {
                    open = false
                    onSessions()
                },
                onSyncPlay = {
                    open = false
                    model.openSettingsTopic("syncplay")
                },
                onQuickConnect = if (session == null || appState.isEmbyServer) null else {
                    {
                        open = false
                        quickConnect = true
                    }
                },
                onSwitch = { account ->
                    open = false
                    model.switchAccount(account)
                },
                onAdd = {
                    open = false
                    adding = true
                },
                onSettings = {
                    open = false
                    onSettings()
                },
                onSignOut = {
                    open = false
                    onSignOut()
                },
            )
    }

    if (weather.pluginId != null) {
        val pill: @Composable () -> Unit = {
            Row(
                Modifier
                    .height(diameter)
                    .padding(start = 14.dp, end = 3.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Icon(weather.icon, contentDescription = null, tint = Color.White, modifier = Modifier.size(18.dp))
                Text(weather.temperature ?: "Weather", color = Color.White, fontFamily = ZelefinFont, fontWeight = FontWeight.SemiBold, fontSize = 15.sp)
                AvatarPhoto(session, diameter - 6.dp)
            }
        }
        if (floating && LocalZelefinGlassHost.current != null) {
            // Like the plain avatar: the pill's glass is drawn above the page with the dock's liquid glass, and
            // an invisible copy here gives it its size and place.
            val revision = appState.avatarRevision
            Box(
                Modifier
                    .onGloballyPositioned { anchor.value = it.boundsInRoot() }
                    .zelefinGlassFaceDisc(
                        key = "account-pill-${session?.accountId.orEmpty()}-$revision",
                        description = "Account",
                        onClick = { open = !open },
                        face = pill,
                    ),
            ) {
                Box(Modifier.alpha(0f)) { pill() }
            }
        } else {
            Box(
                Modifier
                    .onGloballyPositioned { anchor.value = it.boundsInRoot() }
                    .zelefinGlassChrome(CircleShape)
                    .clickable { open = !open },
            ) { pill() }
        }
        return
    }
    AccountAvatar(
        session,
        onClick = { open = !open },
        diameter = diameter,
        modifier = Modifier.onGloballyPositioned { anchor.value = it.boundsInRoot() },
        floating = floating,
    )
}

@Composable
private fun DockGlassMenu(
    hazeState: ZelefinHazeState,
    anchor: Rect,
    showSessions: Boolean,
    showSyncPlay: Boolean,
    silo: Boolean,
    evey: Boolean,
    onWeather: (() -> Unit)?,
    profiles: List<SiloProfile>,
    onSwitchProfile: (SiloProfile) -> Unit,
    others: List<SavedSession>,
    onDismiss: () -> Unit,
    onProfile: () -> Unit,
    onSessions: () -> Unit,
    onSyncPlay: () -> Unit,
    onQuickConnect: (() -> Unit)?,
    onSwitch: (SavedSession) -> Unit,
    onAdd: () -> Unit,
    onSettings: () -> Unit,
    onSignOut: () -> Unit,
) {
    AnchoredMenuFrame(anchor, alignTrailing = true, onDismiss = onDismiss) {
        // Which submenu is open, as in the iOS menu: Switch Profile, Switch User, or neither.
        var submenu by remember { mutableStateOf<AccountSubmenu?>(null) }
        Column(
            Modifier
                .zelefinGlassChrome(hazeState, ZelefinMenuShape)
                .clickable(indication = null, interactionSource = remember { MutableInteractionSource() }) {}
                .zelefinMenuWidth()
                .animateContentSize()
                .padding(vertical = 10.dp),
        ) {
            val profilesTitle = stringResource(R.string.account_switch_profile)
            val usersTitle = if (silo) stringResource(R.string.account_switch_account) else stringResource(R.string.account_switch_user)
            when (submenu) {
                AccountSubmenu.Profiles -> {
                    GlassMenuRow(profilesTitle, Icons.Outlined.SwitchAccount, { submenu = null }, trailing = Icons.Outlined.KeyboardArrowDown, dismisses = false)
                    GlassMenuDivider()
                    profiles.forEach { profile ->
                        GlassSubmenuRow(profile.name, siloProfileCaption(profile), locked = profile.hasPin) { onSwitchProfile(profile) }
                    }
                }
                AccountSubmenu.Users -> {
                    GlassMenuRow(usersTitle, Icons.Outlined.People, { submenu = null }, trailing = Icons.Outlined.KeyboardArrowDown, dismisses = false)
                    GlassMenuDivider()
                    val model: ZelefinModel = viewModel()
                    others.forEach { account ->
                        GlassSubmenuRow(account.userName, account.displayServer, locked = model.accountHasPin(account.accountId)) { onSwitch(account) }
                    }
                }
                null -> {
                    GlassMenuRow(stringResource(R.string.account_profile), Icons.Outlined.AccountCircle, onProfile)
                    if (onWeather != null) GlassMenuRow("Weather Location", Icons.Outlined.LocationOn, onWeather)
                    if (profiles.isNotEmpty()) {
                        GlassMenuRow(profilesTitle, Icons.Outlined.SwitchAccount, { submenu = AccountSubmenu.Profiles }, trailing = Icons.AutoMirrored.Outlined.KeyboardArrowRight, dismisses = false)
                    }
                    if (showSessions) GlassMenuRow(stringResource(R.string.account_sessions), Icons.Outlined.LiveTv, onSessions)
                    if (showSyncPlay) GlassMenuRow(if (evey) "Watch Together" else stringResource(R.string.account_syncplay), Icons.Outlined.Groups, onSyncPlay)
                    if (onQuickConnect != null) GlassMenuRow(stringResource(R.string.connect_quick_connect), Icons.Outlined.Link, onQuickConnect)
                    if (others.isNotEmpty()) {
                        GlassMenuRow(usersTitle, Icons.Outlined.People, { submenu = AccountSubmenu.Users }, trailing = Icons.AutoMirrored.Outlined.KeyboardArrowRight, dismisses = false)
                    }
                    GlassMenuRow(
                        if (silo) stringResource(R.string.account_add_account) else stringResource(R.string.account_add_user),
                        Icons.Outlined.PersonAdd,
                        onAdd,
                    )
                    GlassMenuRow(stringResource(R.string.common_settings), Icons.Outlined.Settings, onSettings)
                    GlassMenuDivider()
                    GlassMenuRow(stringResource(R.string.common_sign_out), Icons.AutoMirrored.Outlined.Logout, onSignOut, destructive = true)
                }
            }
        }
    }
}

private enum class AccountSubmenu { Profiles, Users }

@Composable
private fun GlassMenuDivider() {
    Box(
        Modifier
            .padding(horizontal = 16.dp, vertical = 4.dp)
            .fillMaxWidth()
            .height(0.5.dp)
            .background(DockBorder),
    )
}

@Composable
private fun GlassSubmenuRow(title: String, subtitle: String, locked: Boolean, onClick: () -> Unit) {
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    val run = LocalMenuAction.current
    Row(
        Modifier
            .fillMaxWidth()
            .height(52.dp)
            .padding(horizontal = 4.dp)
            .clip(RoundedCornerShape(22.dp))
            .background(if (pressed) DockSelectedFill else Color.Transparent)
            .clickable(interactionSource = interaction, indication = null) { run(onClick) }
            .padding(start = 44.dp, end = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f)) {
            Text(title, color = Color.White, fontFamily = ZelefinFont, fontSize = 17.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
            if (subtitle.isNotBlank()) {
                Text(subtitle, color = Color.White.copy(alpha = 0.6f), fontFamily = ZelefinFont, fontSize = 12.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        }
        if (locked) {
            Icon(Icons.Outlined.Lock, contentDescription = stringResource(R.string.connect_pin), tint = Color.White.copy(alpha = 0.6f), modifier = Modifier.size(16.dp))
        }
    }
}

/** Plain round avatar for lists; the photo when the server has one, otherwise the initial. */
@Composable
fun AccountAvatarImage(account: SavedSession, diameter: androidx.compose.ui.unit.Dp) {
    val initial = account.userName.trim().firstOrNull()?.uppercaseChar()?.toString() ?: "Z"
    Box(
        Modifier
            .size(diameter)
            .clip(CircleShape)
            .background(Color.White.copy(alpha = 0.12f)),
        contentAlignment = Alignment.Center,
    ) {
        Text(initial, color = Color.White, fontFamily = ZelefinFont, fontWeight = FontWeight.Bold, fontSize = (diameter.value * 0.4f).sp)
        AccountAvatarBitmap(account, diameter)
    }
}

/** Two-button confirm (Cancel + action). */
@Composable
fun ZelefinGlassConfirm(
    hazeState: ZelefinHazeState,
    title: String,
    message: String,
    confirmLabel: String,
    destructive: Boolean,
    onConfirm: () -> Unit,
    onDismiss: () -> Unit,
) {
    SettingsAlertDialog(
        title = title,
        message = message,
        confirmLabel = confirmLabel,
        onConfirm = onConfirm,
        onDismiss = onDismiss,
        destructive = destructive,
    )
}

@Composable
private fun GlassMenuRow(
    title: String,
    icon: ImageVector,
    onClick: () -> Unit,
    destructive: Boolean = false,
    trailing: ImageVector? = null,
    /** Rows that open or close a submenu keep the menu up. */
    dismisses: Boolean = true,
) {
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    val run = LocalMenuAction.current
    val textTint = if (destructive) IOSColors.red else Color.White
    val iconTint = textTint
    Row(
        Modifier
            .fillMaxWidth()
            .height(44.dp)
            .padding(horizontal = 4.dp)
            .clip(RoundedCornerShape(22.dp))
            .background(if (pressed) DockSelectedFill else Color.Transparent)
            .clickable(interactionSource = interaction, indication = null) { if (dismisses) run(onClick) else onClick() }
            .padding(horizontal = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(icon, contentDescription = null, tint = iconTint, modifier = Modifier.size(20.dp))
        Spacer(Modifier.width(12.dp))
        Text(
            title,
            color = textTint,
            fontFamily = ZelefinFont,
            fontSize = 17.sp,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f),
        )
        if (trailing != null) {
            Icon(trailing, contentDescription = null, tint = Color.White.copy(alpha = 0.6f), modifier = Modifier.size(20.dp))
        }
    }
}

@Composable
fun AccountAvatar(
    session: SavedSession?,
    onClick: () -> Unit,
    diameter: androidx.compose.ui.unit.Dp = 45.dp,
    modifier: Modifier = Modifier,
    /** Page headers float the avatar on the dock's liquid glass, drawn above the page. */
    floating: Boolean = false,
) {
    val inset = maxOf(2.dp, diameter * 0.07f)
    val photo = diameter - inset * 2
    val model: ZelefinModel = viewModel()
    val revision by remember(model) { model.state.map { it.avatarRevision }.distinctUntilChanged() }
        .collectAsState(initial = model.state.value.avatarRevision)
    if (floating && LocalZelefinGlassHost.current != null) {
        Box(
            modifier
                .size(diameter)
                .zelefinGlassFaceDisc(
                    key = "account-avatar-${session?.accountId.orEmpty()}-$revision",
                    description = "Account",
                    onClick = onClick,
                    face = { AvatarPhoto(session, photo) },
                ),
        )
        return
    }
    Box(
        modifier
            .size(diameter)
            .zelefinGlassChrome(CircleShape)
            .clickable(onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        AvatarPhoto(session, photo)
    }
}

@Composable
private fun AvatarPhoto(session: SavedSession?, photo: androidx.compose.ui.unit.Dp) {
    val initial = session?.userName?.trim()?.firstOrNull()?.uppercaseChar()?.toString() ?: "Z"
    Box(
        Modifier
            .size(photo)
            .clip(CircleShape)
            .background(Color.White.copy(alpha = 0.12f)),
        contentAlignment = Alignment.Center,
    ) {
        Text(initial, color = Color.White, fontFamily = ZelefinFont, fontWeight = FontWeight.Bold, fontSize = 16.sp, textAlign = TextAlign.Center)
        if (session != null) AccountAvatarBitmap(session, photo)
    }
}

/** Loads the account photo with a revisioned Coil key so a switch cannot keep the previous face. */
@Composable
private fun AccountAvatarBitmap(session: SavedSession, diameter: androidx.compose.ui.unit.Dp) {
    val model: ZelefinModel = viewModel()
    val revision by remember(model) { model.state.map { it.avatarRevision }.distinctUntilChanged() }
        .collectAsState(initial = model.state.value.avatarRevision)
    val context = LocalContext.current
    val url = avatarImageUrl(session) ?: return
    LaunchedEffect(url) { ArtworkKindIndex.note(context, ArtworkDiskKey.key(url)) }
    LaunchedEffect(url, revision) {
        if (revision <= 0) return@LaunchedEffect
        val disk = ArtworkDiskKey.key(url)
        context.imageLoader.memoryCache?.remove(MemoryCache.Key(disk))
        context.imageLoader.memoryCache?.remove(MemoryCache.Key("$disk#${revision - 1}"))
    }
    val request = remember(url, revision) {
        val disk = ArtworkDiskKey.key(url)
        ImageRequest.Builder(context)
            .data(if (revision > 0) url.withAvatarRevision(revision) else url)
            .diskCacheKey(disk)
            .memoryCacheKey("$disk#$revision")
            // Shows the cached face on the first frame when a page makes a new avatar.
            .placeholderMemoryCacheKey("$disk#$revision")
            .build()
    }
    var loading by remember(url, revision) { mutableStateOf(true) }
    AsyncImage(
        model = request,
        contentDescription = session.userName,
        contentScale = ContentScale.Crop,
        modifier = Modifier.size(diameter).clip(CircleShape).skeleton(loading),
        onSuccess = { loading = false },
        onError = { loading = false },
    )
}

private fun String.withAvatarRevision(revision: Int): String =
    if ('?' in this) "$this&v=$revision" else "$this?v=$revision"

fun avatarImageUrl(session: SavedSession): String? =
    if (session.isEveyServer) {
        // An Evey profile's picture; a profile without one answers 404 and the initial shows instead.
        ServerUrl.join(session.serverUrl, "/api/v1/profiles/${session.userId}/avatar")
    } else {
        session.siloLink?.profileAvatarUrl?.let(SiloAvatarUrl::displayable) ?: userAvatarUrl(session, session.userId, session.userImageTag)
    }

fun userAvatarUrl(session: SavedSession, userId: String, tag: String?): String? {
    val stamped = tag?.takeIf { it.isNotBlank() }?.let { "&tag=$it" }.orEmpty()
    return ServerUrl.resolve(
        session.serverUrl,
        "/Users/$userId/Images/Primary?quality=90&maxHeight=180$stamped",
        session.accessToken,
    )
}
