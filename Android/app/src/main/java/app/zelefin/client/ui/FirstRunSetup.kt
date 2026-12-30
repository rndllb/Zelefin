package app.zelefin.client.ui

import android.content.Context
import android.os.Build
import android.view.WindowManager
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.compose.ui.window.DialogWindowProvider
import app.zelefin.client.PlaybackPreferences
import app.zelefin.client.PluginsController
import app.zelefin.client.R
import app.zelefin.client.Screen
import app.zelefin.client.ZelefinUiState

private const val PREFERENCES = "zelefin.setup"
private const val OFFERED = "setupOffered"

/** Settings opens setup again through this. */
internal object FirstRunSetup {
    var showing by mutableStateOf(false)
}

private enum class SetupPage(val title: String, val help: String) {
    Look(
        "Look and feel",
        "Pick the color for buttons and highlights, and what sits behind your pages. You can change these any time in Settings → Interface.",
    ),
    Watching(
        "While you watch",
        "Skipping works when skip times are known for a title. You can change all of this later in Settings.",
    ),
    Subtitles(
        "Subtitle sources",
        "When a title has no subtitles you like, choose Add Subtitles on its page. Zelefin searches every source you turn on here " +
            "and lists the best matches together. Your server needs no subtitle plugin, and the files stay on this device. " +
            "Use one, some, or all of them.\n\nYou can also import a subtitle file of your own from the same menu, no account needed.",
    ),
}

/**
 * A short optional setup, offered once per device right after someone signs in to a server.
 * Opening the app with a saved account doesn't count.
 */
@Composable
fun FirstRunSetupPrompt(state: ZelefinUiState, plugins: PluginsController) {
    val context = LocalContext.current
    val preferences = remember { context.getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE) }
    var signingIn by rememberSaveable { mutableStateOf(false) }

    LaunchedEffect(state.screen, state.busy, state.quickConnect) {
        if (state.screen == Screen.Connect) {
            if (state.busy || state.quickConnect != null) signingIn = true
        } else if (signingIn && state.screen == Screen.Library && state.session != null) {
            signingIn = false
            if (!preferences.getBoolean(OFFERED, false)) FirstRunSetup.showing = true
        }
    }
    if (!FirstRunSetup.showing) return

    var index by rememberSaveable { mutableStateOf(0) }
    val page = SetupPage.entries[index]
    val isLast = index == SetupPage.entries.lastIndex
    val close = {
        preferences.edit().putBoolean(OFFERED, true).apply()
        FirstRunSetup.showing = false
    }
    val next = { if (isLast) close() else index += 1 }
    Dialog(
        onDismissRequest = { if (index > 0) index -= 1 else close() },
        properties = DialogProperties(usePlatformDefaultWidth = false, dismissOnClickOutside = false, decorFitsSystemWindows = false),
    ) {
        FillScreen()
        val configuration = LocalConfiguration.current
        // Tablets in landscape use the Apple TV layout: what the page is about on the left, choices on the right.
        val wide = configuration.isLargeScreen() && configuration.screenWidthDp > configuration.screenHeightDp
        val buttons: @Composable () -> Unit = {
            SetupButtons(
                showsBack = index > 0,
                isLast = isLast,
                onBack = { index -= 1 },
                onSkip = close,
                onNext = next,
            )
        }
        // The app's own background, so a color or the Accent Background switch shows here as it will look later.
        Box(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background)) { PageBackdropLayer() }
        val root = Modifier
            .fillMaxSize()
            .safeDrawingPadding()
        if (wide) {
            Row(
                root.padding(horizontal = 32.dp, vertical = 24.dp),
                horizontalArrangement = Arrangement.spacedBy(36.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Box(Modifier.weight(1f), contentAlignment = Alignment.CenterEnd) {
                    Column(
                        Modifier.widthIn(max = 420.dp).fillMaxWidth().verticalScroll(rememberScrollState()),
                    ) { WideSetupIntro(page, index) }
                }
                Box(Modifier.width(1.dp).height(420.dp).background(MaterialTheme.colorScheme.outlineVariant))
                Box(Modifier.weight(1f), contentAlignment = Alignment.CenterStart) {
                    Column(Modifier.widthIn(max = 560.dp).fillMaxWidth()) {
                        key(page) {
                            Column(Modifier.weight(1f, fill = false).verticalScroll(rememberScrollState())) {
                                SetupChoices(page, plugins)
                            }
                        }
                        buttons()
                    }
                }
            }
        } else {
            Column(root, horizontalAlignment = Alignment.CenterHorizontally) {
                key(page) {
                    Column(
                        Modifier
                            .weight(1f)
                            .fillMaxWidth()
                            .verticalScroll(rememberScrollState())
                            .padding(vertical = 24.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                    ) {
                        Column(Modifier.widthIn(max = 560.dp).fillMaxWidth()) {
                            SetupIntro(page, index)
                            SetupChoices(page, plugins)
                        }
                    }
                }
                Box(Modifier.widthIn(max = 560.dp)) { buttons() }
            }
        }
    }
}

/** A dialog window starts below the status bar yet keeps the full height, which pushes its bottom off screen. */
@Composable
private fun FillScreen() {
    val window = (LocalView.current.parent as? DialogWindowProvider)?.window ?: return
    SideEffect {
        window.setLayout(WindowManager.LayoutParams.MATCH_PARENT, WindowManager.LayoutParams.MATCH_PARENT)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            window.attributes = window.attributes.apply {
                fitInsetsTypes = 0
                layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
            }
        }
    }
}

/** Same order as Apple TV and iPad: logo, title, what it's for, then how far along you are. */
@Composable
private fun WideSetupIntro(page: SetupPage, index: Int) {
    Image(
        painter = painterResource(R.drawable.zelefin_mark),
        contentDescription = null,
        modifier = Modifier.padding(horizontal = 12.dp).size(76.dp),
        contentScale = ContentScale.Fit,
    )
    SetupTitle(page)
    Row(
        Modifier.padding(horizontal = 24.dp, vertical = 6.dp),
        horizontalArrangement = Arrangement.spacedBy(7.dp),
    ) {
        SetupPage.entries.indices.forEach { step ->
            Box(
                Modifier
                    .size(width = if (step == index) 24.dp else 8.dp, height = 8.dp)
                    .background(if (step == index) AccentPreferences.color else Color.White.copy(alpha = 0.22f), CircleShape),
            )
        }
    }
    SetupStep(index)
}

@Composable
private fun SetupIntro(page: SetupPage, index: Int) {
    SetupStep(index)
    SetupTitle(page)
}

@Composable
private fun SetupStep(index: Int) {
    Text(
        "Step ${index + 1} of ${SetupPage.entries.size}",
        style = MaterialTheme.typography.labelLarge,
        color = AccentPreferences.color,
        modifier = Modifier.padding(horizontal = 24.dp),
    )
}

@Composable
private fun SetupTitle(page: SetupPage) {
    Text(
        page.title,
        style = MaterialTheme.typography.headlineMedium,
        color = MaterialTheme.colorScheme.onBackground,
        modifier = Modifier.padding(horizontal = 24.dp, vertical = 8.dp),
    )
    Text(
        page.help,
        style = MaterialTheme.typography.bodyLarge,
        color = MaterialTheme.colorScheme.onSurfaceVariant,
        modifier = Modifier.padding(horizontal = 24.dp).padding(bottom = 12.dp),
    )
}

@Composable
private fun SetupChoices(page: SetupPage, plugins: PluginsController) {
    Column {
        when (page) {
            SetupPage.Look -> LookPage()
            SetupPage.Watching -> WatchingPage(plugins)
            SetupPage.Subtitles -> OpenSubtitlesAccountSection()
        }
    }
}

@Composable
private fun SetupButtons(showsBack: Boolean, isLast: Boolean, onBack: () -> Unit, onSkip: () -> Unit, onNext: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().padding(horizontal = 24.dp, vertical = 12.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (showsBack) TextButton(onClick = onBack) { Text("Back") }
        Spacer(Modifier.weight(1f))
        if (!isLast) TextButton(onClick = onSkip) { Text("Skip Setup") }
        val accent = AccentPreferences.color
        val onAccent = if (accent.luminance() > 0.6f) Color.Black else Color.White
        Button(onClick = onNext, colors = ButtonDefaults.buttonColors(containerColor = accent)) {
            Text(if (isLast) "Done" else "Continue", color = onAccent)
        }
    }
}

@Composable
private fun LookPage() {
    val context = LocalContext.current
    AccentSection()
    SettingsSectionLabel("Backgrounds")
    SettingsCard {
        SettingsToggleRow(
            stringResource(R.string.settings_page_backdrops),
            PageBackdropPreferences.enabled,
            { PageBackdropPreferences.setEnabled(context, it) },
            summary = "A soft glow of your accent color behind Library, Movies, Shows and other main pages. Off is a plain background.",
        )
        SettingsCardDivider()
        SettingsToggleRow(
            stringResource(R.string.settings_title_page_backdrop),
            TitlePageBackdropPreferences.enabled,
            { TitlePageBackdropPreferences.setEnabled(context, it) },
            summary = "A blurred copy of the movie or show’s own artwork behind its page. Off is a plain background.",
        )
        SettingsCardDivider()
        SettingsToggleRow(
            stringResource(R.string.settings_home_artwork_backdrop),
            HomeArtworkBackdropPreferences.enabled,
            { HomeArtworkBackdropPreferences.setEnabled(context, it) },
            summary = "A blurred copy of the featured title behind Home. Off is a plain background.",
        )
    }
}

@Composable
private fun WatchingPage(plugins: PluginsController) {
    val context = LocalContext.current
    val skipping by plugins.state.collectAsState()
    var autoplay by remember { mutableStateOf(PlaybackPreferences.autoplayNext(context)) }
    SettingsCard {
        SettingsToggleRow(
            "Hide Spoilers",
            PosterBadgePreferences.hidesSpoilers,
            { PosterBadgePreferences.setHidesSpoilers(context, it) },
            summary = "Covers the picture and description of episodes you haven’t watched. Reveal any one of them when you want to.",
        )
        SettingsCardDivider()
        SettingsToggleRow(
            "Skip Intros Automatically",
            skipping.autoSkipIntro,
            plugins::setAutoSkipIntro,
            summary = "Off shows a Skip button instead.",
        )
        SettingsCardDivider()
        SettingsToggleRow(
            "Skip Recaps Automatically",
            skipping.autoSkipRecap,
            plugins::setAutoSkipRecap,
            summary = "Jumps past “previously on”.",
        )
        SettingsCardDivider()
        SettingsToggleRow(
            "Skip Credits Automatically",
            skipping.autoSkipCredits,
            plugins::setAutoSkipCredits,
            summary = "Jumps past the end credits.",
        )
        SettingsCardDivider()
        SettingsToggleRow(
            "Play the Next Episode",
            autoplay,
            {
                autoplay = it
                PlaybackPreferences.setAutoplayNext(context, it)
            },
            summary = "Starts the next episode when one ends.",
        )
    }
}
