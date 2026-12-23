package app.zelefin.client.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.lifecycle.viewmodel.compose.viewModel
import app.zelefin.client.ZelefinModel

/**
 * Add User as a pop-up over the current page, in whichever theme is chosen: a glass card under Liquid Glass, a
 * Material 3 dialog under Material 3.
 */
@Composable
internal fun AddUserDialog(onDismiss: () -> Unit) {
    val model: ZelefinModel = viewModel()
    val state by model.state.collectAsState()
    val add = state.addAccount
    var username by remember { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    var offersQuickConnect by remember { mutableStateOf(false) }
    val silo = state.isSiloServer
    val title = if (silo) "Add Account" else "Add User"
    val server = state.session?.displayServer?.takeIf { it.isNotBlank() } ?: "Jellyfin"
    val serverUrl = state.session?.serverUrl.orEmpty()
    val app = when {
        state.isEveyServer -> "Evey"
        state.isEmbyServer -> "Emby"
        else -> "Jellyfin"
    }
    val showsCode = add.quickConnect
    val canSubmit = serverUrl.isNotBlank() && username.isNotBlank() && password.isNotEmpty() && !add.busy
    val message = when {
        showsCode && add.code == null -> "Getting a code…"
        showsCode -> "Have the new user open $app where they are already signed in and enter this code under Quick Connect."
        silo -> "Sign in as username#profile to add another household profile."
        else -> server
    }
    fun submit() {
        if (canSubmit) model.addAccount(serverUrl, username, password)
    }
    fun close() {
        model.resetAddAccount()
        onDismiss()
    }

    // Clear what an earlier attempt left behind before this one can act on it.
    var ready by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) {
        model.resetAddAccount()
        ready = true
        offersQuickConnect = model.canAddUserWithQuickConnect()
    }
    LaunchedEffect(ready, add.added) { if (ready && add.added) close() }

    val usernameHint = if (silo) "username#profile" else "Username"
    val userOptions = KeyboardOptions(keyboardType = KeyboardType.Text, imeAction = ImeAction.Next, autoCorrectEnabled = false)
    val passwordOptions = KeyboardOptions(keyboardType = KeyboardType.Password, imeAction = ImeAction.Go)

    if (!ZelefinThemes.current.usesGlass) {
        val scheme = MaterialTheme.colorScheme
        AlertDialog(
            onDismissRequest = ::close,
            containerColor = scheme.surfaceContainerHigh,
            title = { Text(if (showsCode) "Quick Connect" else title) },
            text = {
                Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    Text(message)
                    if (showsCode) {
                        add.code?.let { Text(it, style = MaterialTheme.typography.displaySmall, color = scheme.primary) }
                    } else {
                        OutlinedTextField(username, { username = it }, label = { Text(usernameHint) }, singleLine = true, keyboardOptions = userOptions)
                        OutlinedTextField(
                            password,
                            { password = it },
                            label = { Text("Password") },
                            singleLine = true,
                            visualTransformation = PasswordVisualTransformation(),
                            keyboardOptions = passwordOptions,
                            keyboardActions = KeyboardActions(onGo = { submit() }),
                        )
                        if (offersQuickConnect) {
                            TextButton(onClick = model::addAccountWithQuickConnect, enabled = !add.busy) { Text("Use Quick Connect Code") }
                        }
                    }
                    add.message?.let { Text(it, color = scheme.error) }
                }
            },
            confirmButton = {
                if (showsCode) {
                    TextButton(onClick = model::resetAddAccount) { Text("Use Password") }
                } else {
                    TextButton(onClick = ::submit, enabled = canSubmit) { Text(if (add.busy) "Signing In…" else title) }
                }
            },
            dismissButton = { TextButton(onClick = ::close) { Text("Cancel") } },
        )
        return
    }

    Dialog(onDismissRequest = ::close) {
        Column(
            Modifier
                .widthIn(max = 320.dp)
                .fillMaxWidth()
                .clip(RoundedCornerShape(34.dp))
                .background(IOSColors.alert)
                .verticalScroll(rememberScrollState())
                .padding(start = 22.dp, end = 22.dp, top = 22.dp, bottom = 18.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Text(if (showsCode) "Quick Connect" else title, color = Color.White, fontFamily = ZelefinFont, fontWeight = FontWeight.SemiBold, fontSize = 17.sp)
            Text(message, color = Color.White.copy(alpha = 0.82f), fontFamily = ZelefinFont, fontSize = 15.sp)
            Spacer(Modifier.height(2.dp))
            val field = Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(50))
                .background(Color.White.copy(alpha = 0.1f))
                .padding(horizontal = 16.dp, vertical = 12.dp)
            if (showsCode) {
                add.code?.let {
                    Text(
                        it,
                        color = Color.White,
                        fontFamily = ZelefinFont,
                        fontWeight = FontWeight.SemiBold,
                        fontSize = 36.sp,
                        textAlign = TextAlign.Center,
                        modifier = Modifier.align(Alignment.CenterHorizontally),
                    )
                }
            } else {
                IOSTextField(username, { username = it }, usernameHint, modifier = field, keyboardOptions = userOptions)
                IOSTextField(
                    password,
                    { password = it },
                    "Password",
                    modifier = field,
                    visualTransformation = PasswordVisualTransformation(),
                    keyboardOptions = passwordOptions,
                    keyboardActions = KeyboardActions(onGo = { submit() }),
                )
            }
            add.message?.let { Text(it, color = IOSColors.red, fontFamily = ZelefinFont, fontSize = 13.sp) }
            Spacer(Modifier.height(4.dp))
            val wide = Modifier.fillMaxWidth()
            if (showsCode) {
                IOSCapsuleButton("Use Password Instead", model::resetAddAccount, wide)
            } else {
                IOSCapsuleButton(if (add.busy) "Signing In…" else title, ::submit, wide, prominent = true, enabled = canSubmit)
                if (offersQuickConnect) {
                    IOSCapsuleButton("Use Quick Connect Code", model::addAccountWithQuickConnect, wide, enabled = !add.busy)
                }
            }
            IOSCapsuleButton("Cancel", ::close, wide)
        }
    }
}
