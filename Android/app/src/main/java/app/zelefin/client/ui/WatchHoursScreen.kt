package app.zelefin.client.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Lock
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.viewmodel.compose.viewModel
import app.zelefin.client.ZelefinModel
import app.zelefin.client.evey.EveyHours
import app.zelefin.client.evey.EveyProfile
import app.zelefin.client.evey.EveyScheduleState
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.launch

/** Evey's opening hours for kids profiles. */
@Composable
internal fun WatchHoursTopic() {
    val model: ZelefinModel = viewModel()
    var profiles by remember { mutableStateOf<List<EveyProfile>?>(null) }
    var picked by remember { mutableStateOf<EveyProfile?>(null) }
    var error by remember { mutableStateOf<String?>(null) }

    LaunchedEffect(Unit) {
        runCatching { model.kidsProfiles() }
            .onSuccess { profiles = it }
            .onFailure { if (it is CancellationException) throw it else error = it.message }
    }

    val profile = picked
    if (profile != null) {
        ProfileHours(model, profile) { picked = null }
        return
    }
    SettingsHeader("Kids Profiles")
    SettingsCard {
        val list = profiles
        when {
            error != null -> Note(error.orEmpty())
            list == null -> Note("Loading…")
            list.isEmpty() -> Note("No kids profiles. Add one in Evey to set when it can watch.")
            else -> list.forEachIndexed { index, entry ->
                if (index > 0) SettingsCardDivider()
                Text(entry.name, style = SettingsRowText, modifier = Modifier.fillMaxWidth().clickable { picked = entry }.padding(vertical = 14.dp))
            }
        }
    }
}

@Composable
private fun Note(text: String) {
    Text(text, color = AdminSecondary, fontFamily = ZelefinFont, fontSize = 15.sp, modifier = Modifier.padding(vertical = 14.dp))
}

@Composable
private fun ProfileHours(model: ZelefinModel, profile: EveyProfile, onClose: () -> Unit) {
    var state by remember(profile.id) { mutableStateOf<EveyScheduleState?>(null) }
    var status by remember(profile.id) { mutableStateOf<String?>(null) }
    var pin by remember(profile.id) { mutableStateOf("") }
    var busy by remember(profile.id) { mutableStateOf(false) }
    val scope = rememberCoroutineScope()

    suspend fun load() {
        runCatching { model.scheduleState(profile.id) }
            .onSuccess { state = it }
            .onFailure { if (it is CancellationException) throw it else status = it.message }
    }
    LaunchedEffect(profile.id) { load() }

    fun run(done: String, work: suspend () -> Unit) {
        if (busy) return
        busy = true
        scope.launch {
            runCatching { work() }
                .onSuccess {
                    load()
                    status = done
                }
                .onFailure { if (it is CancellationException) throw it else status = it.message }
            busy = false
        }
    }

    SettingsSecondaryButton("Back to Profiles", enabled = true, onClick = onClose)
    SettingsHeader(profile.name)
    status?.let { SettingsCard { Note(it) } }
    val current = state ?: return
    if (!current.isOpen) {
        SettingsHeader("Locked Right Now")
        SettingsCard {
            SettingsTextField(label = "PARENTAL PIN", value = pin, icon = Icons.Outlined.Lock, onChange = { pin = it.filter(Char::isDigit) }, placeholder = "PIN", ime = ImeAction.Done, onIme = {})
            SettingsCardDivider()
            SettingsPrimaryButton("Unlock Now", busy = busy, enabled = pin.length >= 4 && !busy) {
                run("Unlocked.") {
                    model.unlockSchedule(profile.id, pin)
                    pin = ""
                }
            }
        }
    }

    val schedule = current.schedule
    fun setRanges(index: Int, ranges: List<EveyHours>) {
        val rules = schedule.rules.mapIndexed { at, rule -> if (at == index) rule.copy(ranges = ranges) else rule }
        state = current.copy(schedule = schedule.copy(rules = rules))
    }

    SettingsCard {
        SettingsSecondaryButton(if (schedule.enabled) "Limit: On" else "Limit: Off", enabled = !busy) {
            state = current.copy(schedule = schedule.copy(enabled = !schedule.enabled))
        }
    }
    val zone = current.timezone.takeIf { it.isNotEmpty() }?.let { " ($it)" }.orEmpty()
    SettingsFooter("Outside these hours the profile locks on every device, playback included. Times follow the server's time zone$zone.")
    if (schedule.enabled) {
        schedule.rules.forEachIndexed { index, rule ->
            SettingsHeader(dayNames(rule.days))
            SettingsCard {
                rule.ranges.forEachIndexed { at, range ->
                    Row(Modifier.fillMaxWidth().padding(vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                        TimeMenu(range.start, 0..1410) { setRanges(index, rule.ranges.mapIndexed { i, r -> if (i == at) r.copy(start = it) else r }) }
                        Text("  to  ", color = AdminSecondary, fontFamily = ZelefinFont, fontSize = 15.sp)
                        TimeMenu(range.end, 30..1440) { setRanges(index, rule.ranges.mapIndexed { i, r -> if (i == at) r.copy(end = it) else r }) }
                        Spacer(Modifier.weight(1f))
                        Text(
                            "Remove",
                            color = AdminError,
                            fontFamily = ZelefinFont,
                            fontSize = 15.sp,
                            modifier = Modifier.clickable { setRanges(index, rule.ranges.filterIndexed { i, _ -> i != at }) },
                        )
                    }
                    SettingsCardDivider()
                }
                SettingsSecondaryButton("Add Hours", enabled = !busy) { setRanges(index, rule.ranges + EveyHours(16 * 60, 20 * 60)) }
            }
        }
    }
    Spacer(Modifier.height(16.dp))
    SettingsPrimaryButton("Save", busy = busy, enabled = !busy) {
        if (schedule.enabled && schedule.rules.any { rule -> rule.ranges.any { it.start == it.end } }) {
            status = "A time range can't start and end at the same time."
        } else {
            run("Watch hours saved.") { model.saveSchedule(profile.id, schedule) }
        }
    }
}

/** Half-hour steps. */
@Composable
private fun TimeMenu(minutes: Int, choices: IntRange, onPick: (Int) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Box {
        Text(clock(minutes), color = Color.White, fontFamily = ZelefinFont, fontSize = 16.sp, modifier = Modifier.clickable { open = true }.padding(vertical = 4.dp))
        DropdownMenu(expanded = open, onDismissRequest = { open = false }, modifier = Modifier.height(320.dp)) {
            (choices step 30).forEach { value ->
                DropdownMenuItem(
                    text = { Text(clock(value)) },
                    onClick = {
                        open = false
                        onPick(value)
                    },
                )
            }
        }
    }
}

private fun clock(minutes: Int): String =
    if (minutes >= 1440) "Midnight" else "%02d:%02d".format(minutes / 60, minutes % 60)

private fun dayNames(days: List<Int>): String = when (days.toSet()) {
    setOf(1, 2, 3, 4, 5) -> "Monday to Friday"
    setOf(6, 0) -> "Saturday and Sunday"
    else -> {
        val names = listOf("Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday")
        days.mapNotNull(names::getOrNull).joinToString(", ")
    }
}
