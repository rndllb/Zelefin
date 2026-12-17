package app.zelefin.client.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.lifecycle.viewmodel.compose.viewModel
import app.zelefin.client.ZelefinModel
import kotlinx.coroutines.launch

/** Quick Connect code entry as an alert, opened from the avatar menu. */
@Composable
internal fun QuickConnectDialog(userName: String, text: Boolean, onDismiss: () -> Unit) {
    val model: ZelefinModel = viewModel()
    val scope = rememberCoroutineScope()
    var code by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var done by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val submitted = if (text) code.trim() else code.filter(Char::isDigit)
    val canAuthorize = (if (text) submitted.isNotEmpty() else submitted.length >= 4) && !busy
    fun authorize() {
        if (!canAuthorize) return
        busy = true
        error = null
        scope.launch {
            runCatching { model.authorizeQuickConnect(submitted) }
                .onSuccess { done = true }
                .onFailure { error = it.message ?: "Quick Connect could not be authorized." }
            busy = false
        }
    }
    Dialog(onDismissRequest = { if (!busy) onDismiss() }) {
        Column(
            Modifier
                .widthIn(max = 320.dp)
                .fillMaxWidth()
                .clip(RoundedCornerShape(34.dp))
                .background(IOSColors.alert)
                .padding(start = 22.dp, end = 22.dp, top = 22.dp, bottom = 18.dp),
        ) {
            Text("Quick Connect", color = Color.White, fontFamily = ZelefinFont, fontWeight = FontWeight.SemiBold, fontSize = 17.sp)
            Spacer(Modifier.height(6.dp))
            Text(
                if (done) "Authorized. The other device can finish signing in." else "Enter the code shown on another device to sign it in as $userName.",
                color = Color.White.copy(alpha = 0.82f), fontFamily = ZelefinFont, fontSize = 15.sp,
            )
            if (!done) {
                val focus = remember { FocusRequester() }
                LaunchedEffect(Unit) { runCatching { focus.requestFocus() } }
                Spacer(Modifier.height(16.dp))
                IOSTextField(
                    value = code,
                    onChange = { if (!busy) code = if (text) it.take(80) else it.filter(Char::isDigit).take(12) },
                    placeholder = "Code",
                    textAlign = TextAlign.Start,
                    keyboardOptions = KeyboardOptions(keyboardType = if (text) KeyboardType.Ascii else KeyboardType.Number, imeAction = ImeAction.Go),
                    keyboardActions = KeyboardActions(onGo = { authorize() }),
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(50))
                        .background(Color.White.copy(alpha = 0.1f))
                        .padding(horizontal = 16.dp, vertical = 12.dp)
                        .focusRequester(focus),
                )
            }
            error?.let {
                Spacer(Modifier.height(10.dp))
                Text(it, color = IOSColors.red, fontFamily = ZelefinFont, fontSize = 13.sp)
            }
            Spacer(Modifier.height(20.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                if (done) {
                    IOSCapsuleButton("Done", onDismiss, Modifier.weight(1f), prominent = true)
                } else {
                    IOSCapsuleButton("Cancel", onDismiss, Modifier.weight(1f), enabled = !busy)
                    IOSCapsuleButton(if (busy) "Authorizing…" else "Authorize", { authorize() }, Modifier.weight(1f), prominent = true, enabled = canAuthorize)
                }
            }
        }
    }
}
