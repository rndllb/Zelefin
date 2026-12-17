package app.zelefin.client.ui

import android.content.Context
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.outlined.AutoAwesome
import androidx.compose.material.icons.outlined.Palette
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.zelefin.client.ZelefinUiState

/**
 * A look for the whole app. To add one: write an object that implements this, then list it in
 * [ZelefinThemes.all]. The Theme page picks it up on its own, shows its [preview] and its
 * [Options], and saves the choice by [id].
 *
 * A theme that draws its own surfaces sets [usesGlass] to false, and chrome that would be glass
 * (the dock, round buttons, menus, shortcut tiles) draws the Material surface from the accent
 * color scheme instead.
 */
interface ZelefinTheme {
    /** Stable key saved in preferences. Never change it once a theme has shipped. */
    val id: String
    val title: String
    val summary: String
    val icon: ImageVector

    /** True when floating chrome refracts the page; false when it draws plain Material surfaces. */
    val usesGlass: Boolean

    /** A small picture of the look, shown in the theme list. */
    @Composable
    fun preview(modifier: Modifier)

    /** Settings that only apply to this theme, shown under the list while it is selected. */
    @Composable
    fun Options(state: ZelefinUiState) {}
}

object LiquidGlassTheme : ZelefinTheme {
    override val id = "liquid-glass"
    override val title = "Liquid Glass"
    override val summary = "Frosted, refracting glass like iOS 26. Adjustable."
    override val icon = Icons.Outlined.AutoAwesome
    override val usesGlass = true

    @Composable
    override fun preview(modifier: Modifier) {
        Box(
            modifier.background(Brush.linearGradient(listOf(Color(0xFF2AD4FC), Color(0xFF7B5CFF), Color(0xFFFF8A3D)))),
            contentAlignment = Alignment.Center,
        ) {
            Box(
                Modifier
                    .width(54.dp)
                    .height(22.dp)
                    .clip(RoundedCornerShape(50))
                    .background(Color(0xFFDDE0F2).copy(alpha = 0.35f)),
            )
        }
    }

    @Composable
    override fun Options(state: ZelefinUiState) = LiquidGlassSettings(state)
}

object Material3Theme : ZelefinTheme {
    override val id = "material-3"
    override val title = "Material 3"
    override val summary = "Solid Material surfaces tinted with your accent color. No glass."
    override val icon = Icons.Outlined.Palette
    override val usesGlass = false

    @Composable
    override fun preview(modifier: Modifier) {
        val scheme = MaterialTheme.colorScheme
        Box(modifier.background(scheme.surface), contentAlignment = Alignment.Center) {
            Box(
                Modifier
                    .width(54.dp)
                    .height(22.dp)
                    .clip(RoundedCornerShape(50))
                    .background(scheme.secondaryContainer),
            )
        }
    }

    @Composable
    override fun Options(state: ZelefinUiState) {
        SettingsFooter("Menus, the dock, round buttons and tiles use tonal surfaces from your accent color. Change the accent color in Interface.")
    }
}

object ZelefinThemes {
    /** Every theme the Theme page offers, in order. Add new ones here. */
    val all: List<ZelefinTheme> = listOf(LiquidGlassTheme, Material3Theme)

    var currentId by mutableStateOf(LiquidGlassTheme.id)
        private set

    val current: ZelefinTheme get() = all.firstOrNull { it.id == currentId } ?: LiquidGlassTheme

    fun load(context: Context) {
        currentId = prefs(context).getString(KEY, null) ?: LiquidGlassTheme.id
    }

    fun select(context: Context, theme: ZelefinTheme) {
        currentId = theme.id
        prefs(context).edit().putString(KEY, theme.id).apply()
    }

    private fun prefs(context: Context) = context.getSharedPreferences("zelefin.interface", Context.MODE_PRIVATE)

    private const val KEY = "zelefin.theme"
}

/** The Theme page: pick a look, then adjust whatever that look offers. */
@Composable
fun ThemeSettings(state: ZelefinUiState) {
    val context = LocalContext.current
    val current = ZelefinThemes.current
    SettingsHeader("Theme")
    SettingsGroup {
        ZelefinThemes.all.forEachIndexed { index, theme ->
            if (index > 0) SettingsGroupDivider()
            Row(
                Modifier
                    .fillMaxWidth()
                    .clickable { ZelefinThemes.select(context, theme) }
                    .heightIn(min = SettingsRowHeight)
                    .padding(horizontal = SettingsContentInset, vertical = 12.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(14.dp),
            ) {
                theme.preview(Modifier.size(width = 84.dp, height = 56.dp).clip(RoundedCornerShape(12.dp)))
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(theme.title, style = SettingsRowText)
                    Text(theme.summary, color = IOSColors.secondaryLabel, fontFamily = ZelefinFont, fontSize = 13.sp)
                }
                if (theme.id == current.id) {
                    Icon(Icons.Filled.Check, contentDescription = "Selected", tint = MaterialTheme.colorScheme.primary, modifier = Modifier.size(22.dp))
                }
            }
        }
    }
    Spacer(Modifier.height(4.dp))
    current.Options(state)
}
