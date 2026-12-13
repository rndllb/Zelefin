package app.zelefin.client.ui

import android.content.Context
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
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
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.KeyboardArrowUp
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.Person
import androidx.compose.material.icons.outlined.Link
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.unit.Dp
import app.zelefin.client.R
import app.zelefin.client.SignInServerType
import app.zelefin.client.ZelefinUiState

private val Caption = Color.White.copy(alpha = 0.55f)
private val Secondary = Color.White.copy(alpha = 0.72f)
private val Divider = Color.White.copy(alpha = 0.12f)
private val Failure = Color(1f, 0.38f, 0.38f)
/** Sign-in colours, taken from the Zelefin icon: its navy ground and the iridescent faces of the mark. Matches iOS `LoginPalette`. */
internal object LoginPalette {
    val Canvas = Color(0.034f, 0.036f, 0.181f)
    val Lavender = Color(0.70f, 0.55f, 0.78f)
    val Sky = Color(0.57f, 0.70f, 0.91f)
    val Periwinkle = Color(0.60f, 0.59f, 0.82f)
    val Action = Brush.horizontalGradient(listOf(Lavender, Sky))
}
private val CardShape = ZelefinPosterShape

@Composable
fun ConnectScreen(
    state: ZelefinUiState,
    onTest: (String) -> Unit,
    onSignIn: (String, String, String, SignInServerType) -> Unit,
    onQuickConnect: (String) -> Unit,
    onCancelQuickConnect: () -> Unit,
    onGateway: (String, String) -> Unit,
) {
    val context = LocalContext.current
    val prefs = context.getSharedPreferences("zelefin.connect", Context.MODE_PRIVATE)
    var url by rememberSaveable { mutableStateOf(prefs.getString("last-server", "").orEmpty()) }
    var username by rememberSaveable { mutableStateOf(prefs.getString("last-username", "").orEmpty()) }
    var serverType by rememberSaveable {
        mutableStateOf(SignInServerType.entries.firstOrNull { it.name == prefs.getString("last-server-type", null) } ?: SignInServerType.Jellyfin)
    }
    val silo = serverType == SignInServerType.Silo
    val quickConnect = serverType == SignInServerType.Jellyfin || serverType == SignInServerType.Evey
    var password by rememberSaveable { mutableStateOf("") }
    var advanced by rememberSaveable { mutableStateOf(state.gatewayId.isNotBlank() || state.gatewaySecret.isNotBlank()) }
    var gatewayId by rememberSaveable { mutableStateOf(state.gatewayId) }
    var gatewaySecret by rememberSaveable { mutableStateOf(state.gatewaySecret) }
    var passwordHelp by rememberSaveable { mutableStateOf(false) }
    val serverFocus = androidx.compose.runtime.remember { FocusRequester() }
    val usernameFocus = androidx.compose.runtime.remember { FocusRequester() }
    val passwordFocus = androidx.compose.runtime.remember { FocusRequester() }
    val focusManager = LocalFocusManager.current
    val wide = context.resources.configuration.isLargeScreen()
    val markSize = if (wide) 196.dp else 168.dp
    val tileSize = if (wide) 96.dp else 80.dp
    val chooseType = { type: SignInServerType ->
        if (type != serverType) {
            password = ""
            if (type != SignInServerType.Jellyfin && type != SignInServerType.Evey && state.quickConnect != null) onCancelQuickConnect()
            serverType = type
        }
    }

    LaunchedEffect(url) { prefs.edit().putString("last-server", url).apply() }
    LaunchedEffect(username) { prefs.edit().putString("last-username", username).apply() }
    LaunchedEffect(serverType) { prefs.edit().putString("last-server-type", serverType.name).apply() }
    LaunchedEffect(gatewayId, gatewaySecret) { onGateway(gatewayId, gatewaySecret) }

    Box(
        Modifier
            .fillMaxSize()
            .background(LoginPalette.Canvas)
            .drawBehind {
                val radius = if (wide) {
                    kotlin.math.hypot((size.width / 2f).toDouble(), size.height.toDouble()).toFloat()
                } else {
                    maxOf(size.width * 0.72f, 220.dp.toPx())
                }
                drawRect(
                    brush = Brush.radialGradient(
                        colors = listOf(LoginPalette.Lavender.copy(alpha = 0.30f), LoginPalette.Sky.copy(alpha = 0.14f), LoginPalette.Canvas),
                        center = Offset(size.width / 2f, 0f),
                        radius = radius,
                    ),
                )
            },
    ) {
        Column(
            Modifier
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 26.dp, vertical = 28.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Column(Modifier.widthIn(max = 440.dp).fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
                Spacer(Modifier.height(12.dp))
                Image(
                    painter = painterResource(R.drawable.zelefin_mark),
                    contentDescription = null,
                    modifier = Modifier.size(markSize),
                    contentScale = ContentScale.Fit,
                )
                Text(
                    stringResource(R.string.settings_zelefin_section),
                    fontFamily = ZelefinFont,
                    fontWeight = FontWeight.Bold,
                    fontSize = 34.sp,
                    color = Color.White,
                )
                Spacer(Modifier.height(22.dp))
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.Center) {
                    SignInServerType.entries.forEachIndexed { index, type ->
                        if (index > 0) Spacer(Modifier.width(18.dp))
                        ServerTypeTile(type, serverType == type, tileSize) { chooseType(type) }
                    }
                }
                Spacer(Modifier.height(22.dp))
                Column(
                    Modifier
                        .fillMaxWidth()
                        .clip(CardShape)
                        .background(Color.White.copy(alpha = 0.08f))
                        .border(1.dp, Divider, CardShape)
                        .padding(horizontal = 16.dp, vertical = 14.dp),
                ) {
                    LoginField(
                        label = stringResource(R.string.connect_server_url).uppercase(),
                        value = url,
                        icon = Icons.Outlined.Link,
                        placeholder = "https://media.example.com",
                        keyboard = KeyboardType.Uri,
                        ime = ImeAction.Next,
                        focusRequester = serverFocus,
                        onIme = { usernameFocus.requestFocus() },
                        onChange = { url = it },
                    )
                    LoginDivider(inset = true)
                    LoginField(
                        label = stringResource(R.string.connect_username).uppercase(),
                        value = username,
                        icon = Icons.Filled.Person,
                        placeholder = if (silo) "username or you@example.com" else "username",
                        keyboard = if (silo) KeyboardType.Email else KeyboardType.Text,
                        ime = ImeAction.Next,
                        focusRequester = usernameFocus,
                        onIme = { passwordFocus.requestFocus() },
                        onChange = { username = it },
                    )
                    LoginDivider(inset = true)
                    LoginField(
                        label = stringResource(R.string.connect_password).uppercase(),
                        value = password,
                        icon = Icons.Filled.Lock,
                        placeholder = stringResource(R.string.connect_password),
                        password = true,
                        forgot = { passwordHelp = true },
                        keyboard = KeyboardType.Password,
                        ime = ImeAction.Go,
                        focusRequester = passwordFocus,
                        onIme = {
                            focusManager.clearFocus()
                            if (url.isNotBlank() && username.isNotBlank() && !state.busy) onSignIn(url, username, password, serverType)
                        },
                        underline = true,
                        onChange = { password = it },
                    )
                    Row(
                        Modifier
                            .fillMaxWidth()
                            .padding(top = 8.dp)
                            .clickable { advanced = !advanced },
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(
                            "Advanced: access gateway",
                            color = Caption,
                            fontFamily = ZelefinFont,
                            fontWeight = FontWeight.SemiBold,
                            fontSize = 15.sp,
                            modifier = Modifier.weight(1f),
                        )
                        Icon(
                            if (advanced) Icons.Filled.KeyboardArrowUp else Icons.Filled.KeyboardArrowDown,
                            contentDescription = null,
                            tint = Caption,
                            modifier = Modifier.size(18.dp),
                        )
                    }
                    if (advanced) {
                        Spacer(Modifier.height(8.dp))
                        LoginField(
                            label = "CLIENT ID",
                            value = gatewayId,
                            icon = Icons.Filled.Lock,
                            placeholder = "Client ID or token ID",
                            onChange = { gatewayId = it },
                        )
                        LoginDivider(inset = true)
                        LoginField(
                            label = "CLIENT SECRET",
                            value = gatewaySecret,
                            icon = Icons.Filled.Lock,
                            placeholder = "Client secret or access token",
                            password = true,
                            onChange = { gatewaySecret = it },
                        )
                        Text(
                            stringResource(R.string.connect_gateway_needed),
                            color = Caption,
                            fontFamily = ZelefinFont,
                            fontSize = 12.sp,
                            modifier = Modifier.padding(top = 8.dp, bottom = 4.dp),
                        )
                    }
                }
                if (!state.busy) state.message?.let { message ->
                    Spacer(Modifier.height(14.dp))
                    Text(
                        message,
                        color = if (message.contains("reachable", ignoreCase = true)) Secondary else Failure,
                        fontFamily = ZelefinFont,
                        fontWeight = FontWeight.SemiBold,
                        fontSize = 13.sp,
                        textAlign = TextAlign.Center,
                        modifier = Modifier.fillMaxWidth(),
                    )
                }
                Spacer(Modifier.height(18.dp))
                val handshake = state.quickConnect
                if (handshake != null && quickConnect) {
                    Column(
                        Modifier
                            .fillMaxWidth()
                            .clip(CardShape)
                            .background(Color.White.copy(alpha = 0.08f))
                            .border(1.dp, Divider, CardShape)
                            .padding(20.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                    ) {
                        Text(
                            handshake.groupedCode,
                            color = LoginPalette.Sky,
                            fontFamily = ZelefinFont,
                            fontWeight = FontWeight.Bold,
                            fontSize = 40.sp,
                            letterSpacing = 4.sp,
                            textAlign = TextAlign.Center,
                        )
                        Spacer(Modifier.height(8.dp))
                        Text(
                            "Enter this code on a device that is already signed in.",
                            color = Secondary,
                            fontFamily = ZelefinFont,
                            fontWeight = FontWeight.SemiBold,
                            fontSize = 13.sp,
                            textAlign = TextAlign.Center,
                        )
                    }
                    Spacer(Modifier.height(12.dp))
                    LoginButton(
                        stringResource(R.string.common_cancel).uppercase(),
                        filled = false,
                        enabled = true,
                        onClick = onCancelQuickConnect,
                    )
                } else {
                    val canSignIn = !state.busy && url.isNotBlank() && username.isNotBlank()
                    LoginButton(
                        title = if (state.busy) "" else stringResource(R.string.connect_sign_in).uppercase(),
                        filled = true,
                        enabled = canSignIn,
                        busy = state.busy,
                        onClick = { onSignIn(url, username, password, serverType) },
                    )
                    Spacer(Modifier.height(10.dp))
                    LoginButton(
                        title = stringResource(R.string.connect_test_connection).uppercase(),
                        filled = false,
                        enabled = url.isNotBlank() && !state.busy,
                        onClick = { onTest(url) },
                    )
                    if (quickConnect) {
                        Spacer(Modifier.height(10.dp))
                        LoginButton(
                            title = "${serverType.name.uppercase()} QUICK CONNECT",
                            filled = false,
                            enabled = url.isNotBlank() && !state.busy,
                            onClick = { onQuickConnect(url) },
                        )
                    }
                }
                if (silo) {
                    Text(
                        stringResource(R.string.connect_silo_help),
                        color = Caption,
                        fontFamily = ZelefinFont,
                        fontSize = 12.sp,
                        textAlign = TextAlign.Center,
                        modifier = Modifier.fillMaxWidth().padding(top = 14.dp),
                    )
                }
                Spacer(Modifier.height(28.dp))
            }
        }
    }

    val haze = LocalZelefinHaze.current
    PresentZelefinOverlay(visible = passwordHelp && haze != null) {
        val hazeState = haze ?: return@PresentZelefinOverlay
        ZelefinGlassAlert(
            hazeState = hazeState,
            title = "Password",
            message = "Reset your password on the server, or ask the person who runs it.",
            onDismiss = { passwordHelp = false },
        )
    }
}

@Composable
private fun ServerTypeTile(type: SignInServerType, selected: Boolean, size: Dp, onClick: () -> Unit) {
    val logo = when (type) {
        SignInServerType.Jellyfin -> R.drawable.jellyfin_logo
        SignInServerType.Silo -> R.drawable.silo_logo
        SignInServerType.Emby -> R.drawable.emby_logo
        SignInServerType.Evey -> R.drawable.evey_logo
    }
    val inset = when (type) {
        SignInServerType.Jellyfin -> 0.22f
        SignInServerType.Silo -> 0.18f
        SignInServerType.Emby -> 0.24f
        SignInServerType.Evey -> 0.2f
    }
    Column(horizontalAlignment = Alignment.CenterHorizontally, modifier = Modifier.clickable(onClick = onClick)) {
        Box(
            Modifier
                .size(size)
                .clip(RoundedCornerShape(size * 0.24f))
                .background(Color.White.copy(alpha = if (selected) 0.16f else 0.08f))
                .border(
                    width = if (selected) 1.5.dp else 1.dp,
                    color = Color.White.copy(alpha = if (selected) 0.9f else 0.22f),
                    shape = RoundedCornerShape(size * 0.24f),
                ),
            contentAlignment = Alignment.Center,
        ) {
            Image(
                painter = painterResource(logo),
                contentDescription = type.name,
                colorFilter = ColorFilter.tint(Color.White.copy(alpha = if (type == SignInServerType.Silo) 1f else 0.72f)),
                modifier = Modifier
                    .fillMaxSize()
                    .padding(size * inset),
                contentScale = ContentScale.Fit,
            )
        }
        Spacer(Modifier.height(10.dp))
        Text(
            type.name.uppercase(),
            color = if (selected) Color.White else Caption,
            fontFamily = ZelefinFont,
            fontWeight = FontWeight.Bold,
            fontSize = 11.sp,
            letterSpacing = 1.sp,
        )
    }
}

@Composable
internal fun LoginField(
    label: String,
    value: String,
    icon: ImageVector,
    onChange: (String) -> Unit,
    placeholder: String = "",
    password: Boolean = false,
    forgot: (() -> Unit)? = null,
    keyboard: KeyboardType = KeyboardType.Text,
    ime: ImeAction = ImeAction.Default,
    focusRequester: FocusRequester? = null,
    onIme: () -> Unit = {},
    underline: Boolean = false,
) {
    val fieldStyle = TextStyle(
        color = Color.White,
        fontFamily = ZelefinFont,
        fontWeight = FontWeight.SemiBold,
        fontSize = 16.sp,
    )
    Column(Modifier.fillMaxWidth().padding(vertical = 12.dp)) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Text(
                label,
                color = Caption,
                fontFamily = ZelefinFont,
                fontWeight = FontWeight.SemiBold,
                fontSize = 12.sp,
                letterSpacing = 0.6.sp,
            )
            if (forgot != null) {
                Spacer(Modifier.weight(1f))
                Text(
                    stringResource(R.string.connect_forgot).uppercase(),
                    color = LoginPalette.Periwinkle,
                    fontFamily = ZelefinFont,
                    fontWeight = FontWeight.Bold,
                    fontSize = 12.sp,
                    letterSpacing = 0.8.sp,
                    modifier = Modifier.clickable(onClick = forgot),
                )
            }
        }
        Spacer(Modifier.height(10.dp))
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.width(22.dp), contentAlignment = Alignment.Center) {
                Icon(icon, contentDescription = null, tint = Caption, modifier = Modifier.size(15.dp))
            }
            Spacer(Modifier.width(12.dp))
            BasicTextField(
                value = value,
                onValueChange = onChange,
                singleLine = true,
                textStyle = fieldStyle,
                cursorBrush = SolidColor(LoginPalette.Periwinkle),
                visualTransformation = if (password) PasswordVisualTransformation() else VisualTransformation.None,
                keyboardOptions = KeyboardOptions(
                    capitalization = KeyboardCapitalization.None,
                    autoCorrectEnabled = false,
                    keyboardType = keyboard,
                    imeAction = ime,
                ),
                keyboardActions = KeyboardActions(onNext = { onIme() }, onGo = { onIme() }, onDone = { onIme() }),
                modifier = Modifier
                    .weight(1f)
                    .then(if (focusRequester != null) Modifier.focusRequester(focusRequester) else Modifier),
                decorationBox = { inner ->
                    Box(Modifier.fillMaxWidth().defaultMinSize(minHeight = 24.dp), contentAlignment = Alignment.CenterStart) {
                        if (value.isEmpty() && placeholder.isNotEmpty()) {
                            Text(placeholder, style = fieldStyle, color = Caption, maxLines = 1)
                        }
                        inner()
                    }
                },
            )
        }
        if (underline) {
            Spacer(Modifier.height(12.dp))
            Box(Modifier.fillMaxWidth().height(1.dp).background(Divider))
        }
    }
}

@Composable
private fun LoginDivider(inset: Boolean) {
    Box(
        Modifier
            .fillMaxWidth()
            .padding(start = if (inset) 34.dp else 0.dp)
            .height(1.dp)
            .background(Divider),
    )
}

@Composable
private fun LoginButton(
    title: String,
    filled: Boolean,
    enabled: Boolean,
    busy: Boolean = false,
    onClick: () -> Unit,
) {
    val shape = RoundedCornerShape(18.dp)
    val active = enabled && !busy
    Box(
        Modifier
            .fillMaxWidth()
            .alpha(if (active) 1f else 0.42f)
            .clip(shape)
            .then(if (filled) Modifier.background(LoginPalette.Action) else Modifier)
            .border(if (filled) 0.dp else 1.5.dp, Color.White.copy(alpha = 0.55f), shape)
            .clickable(enabled = active, onClick = onClick)
            .padding(vertical = 16.dp),
        contentAlignment = Alignment.Center,
    ) {
        if (busy && filled) {
            CircularProgressIndicator(color = LoginPalette.Canvas, modifier = Modifier.size(18.dp), strokeWidth = 2.dp)
        } else {
            Text(
                title,
                color = if (filled) LoginPalette.Canvas else Color.White,
                fontFamily = ZelefinFont,
                fontWeight = FontWeight.Bold,
                fontSize = 12.sp,
                letterSpacing = 0.8.sp,
            )
        }
    }
}
