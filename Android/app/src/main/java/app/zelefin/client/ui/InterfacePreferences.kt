package app.zelefin.client.ui

import android.content.Context
import android.content.SharedPreferences
import androidx.annotation.StringRes
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.Color
import app.zelefin.client.AppTab
import app.zelefin.client.CustomHomeRows
import app.zelefin.client.HomeRowSlot
import app.zelefin.client.LibraryKind
import app.zelefin.client.LibraryRoom
import app.zelefin.client.R
import app.zelefin.core.FeaturedHero
import app.zelefin.core.MediaItem
import kotlin.math.roundToInt

data class AccentPreset(val id: String, val name: String, val hex: String) {
    val color: Color get() = AccentPreferences.colorFromHex(hex) ?: AccentPreferences.DefaultColor
}

/** Mirrors iOS `AccentPreferences`. [ZelefinCyan] reads [color], so Compose redraws when it changes. */
object AccentPreferences {
    /** The new icon's navy ground, lifted to a tone that reads on dark pages. */
    const val DEFAULT_ID = "midnight"
    const val CUSTOM_ID = "custom"
    const val DEFAULT_CUSTOM_HEX = "#4C7DD9"
    internal val DefaultColor = Color(0xFF4C7DD9)

    val presets = listOf(
        AccentPreset("midnight", "Midnight", "#4C7DD9"),
        AccentPreset("periwinkle", "Periwinkle", "#9996D1"),
        AccentPreset("cyan", "Cyan", "#2AD4FC"),
        AccentPreset("red", "Red", "#FA2D48"),
        AccentPreset("pink", "Pink", "#FF3778"),
        AccentPreset("orange", "Orange", "#FF9500"),
        AccentPreset("yellow", "Yellow", "#FFD60A"),
        AccentPreset("green", "Green", "#34C759"),
        AccentPreset("teal", "Teal", "#30B0C7"),
        AccentPreset("blue", "Blue", "#0A84FF"),
        AccentPreset("indigo", "Indigo", "#5E5CE6"),
        AccentPreset("purple", "Purple", "#BF5AF2"),
        AccentPreset("lightgray", "Light Gray", "#ACACB0"),
    )

    var presetId by mutableStateOf(DEFAULT_ID)
        private set
    var customHex by mutableStateOf(DEFAULT_CUSTOM_HEX)
        private set

    val color: Color get() = preset(presetId, customHex).color

    val customColor: Color get() = colorFromHex(customHex) ?: DefaultColor

    fun preset(id: String, custom: String = DEFAULT_CUSTOM_HEX): AccentPreset {
        if (id == CUSTOM_ID) return AccentPreset(CUSTOM_ID, "Custom", normalizedHex(custom) ?: DEFAULT_CUSTOM_HEX)
        return presets.firstOrNull { it.id == id } ?: presets.first()
    }

    fun load(context: Context) {
        val prefs = prefs(context)
        if (!prefs.getBoolean(MOVED_TO_MIDNIGHT_KEY, false)) {
            val edit = prefs.edit().putBoolean(MOVED_TO_MIDNIGHT_KEY, true)
            keysHoldingOldDefault(prefs.all).forEach { edit.putString(it, DEFAULT_ID) }
            edit.apply()
        }
        presetId = prefs.getString(PRESET_KEY, null) ?: prefs.getString(LEGACY_PRESET_KEY, null) ?: DEFAULT_ID
        customHex = normalizedHex(prefs.getString(CUSTOM_KEY, null).orEmpty()) ?: DEFAULT_CUSTOM_HEX
    }

    /**
     * Gives each signed-in user their own accent. The live accent stays in the two keys the UI reads; this
     * saves the leaving user's choice and loads the arriving user's. A user seen for the first time gets the
     * default, unless nobody had been active yet, in which case they keep the accent already chosen.
     */
    fun activate(context: Context, userId: String?) {
        if (userId.isNullOrEmpty()) return
        val prefs = prefs(context)
        val active = prefs.getString(ACTIVE_USER_KEY, null)
        if (active == userId) return
        val edit = prefs.edit()
        if (active != null) {
            edit.putString("$USER_PRESET_PREFIX$active", presetId)
            edit.putString("$USER_HEX_PREFIX$active", customHex)
        }
        val savedPreset = prefs.getString("$USER_PRESET_PREFIX$userId", null)
        val savedHex = prefs.getString("$USER_HEX_PREFIX$userId", null)
        if (savedPreset != null && savedHex != null) {
            presetId = savedPreset
            customHex = normalizedHex(savedHex) ?: DEFAULT_CUSTOM_HEX
        } else if (active != null) {
            presetId = DEFAULT_ID
            customHex = DEFAULT_CUSTOM_HEX
        }
        edit.putString(PRESET_KEY, presetId)
        edit.putString(CUSTOM_KEY, customHex)
        edit.putString("$USER_PRESET_PREFIX$userId", presetId)
        edit.putString("$USER_HEX_PREFIX$userId", customHex)
        edit.putString(ACTIVE_USER_KEY, userId)
        edit.apply()
    }

    fun select(context: Context, id: String) {
        presetId = id
        prefs(context).edit().putString(PRESET_KEY, id).apply()
    }

    /** The Custom swatch starts from the current preset, like iOS. */
    fun selectCustom(context: Context) {
        if (presetId != CUSTOM_ID) setCustomHex(context, preset(presetId).hex, select = false)
        select(context, CUSTOM_ID)
    }

    fun setCustomHex(context: Context, hex: String, select: Boolean = true) {
        val normalized = normalizedHex(hex) ?: return
        customHex = normalized
        prefs(context).edit().putString(CUSTOM_KEY, normalized).apply()
        if (select && presetId != CUSTOM_ID) select(context, CUSTOM_ID)
    }

    fun normalizedHex(raw: String): String? {
        var value = raw.trim().uppercase()
        if (value.startsWith("#")) value = value.drop(1)
        if (value.length != 6 || !value.all { it in '0'..'9' || it in 'A'..'F' }) return null
        return "#$value"
    }

    fun colorFromHex(hex: String): Color? {
        val normalized = normalizedHex(hex) ?: return null
        val value = normalized.drop(1).toLong(16)
        return Color(0xFF000000 or value)
    }

    fun hexFrom(color: Color): String {
        fun channel(value: Float) = (value.coerceIn(0f, 1f) * 255f).roundToInt()
        return "#%02X%02X%02X".format(channel(color.red), channel(color.green), channel(color.blue))
    }

    private const val PRESET_KEY = "zelefin.accent-preset-id"
    private const val CUSTOM_KEY = "zelefin.custom-accent-hex"
    private const val LEGACY_PRESET_KEY = "accent-preset"
    private const val MOVED_TO_MIDNIGHT_KEY = "zelefin.accent.moved-to-midnight"

    /**
     * Periwinkle was the default until Midnight replaced it, and it was saved as if it had been picked. These are the
     * accents, the live one and each user's, to move once. Picking Periwinkle afterwards sticks.
     */
    internal fun keysHoldingOldDefault(saved: Map<String, *>): List<String> = saved.filter { (key, value) ->
        value == "periwinkle" && (key == PRESET_KEY || key == LEGACY_PRESET_KEY || key.startsWith(USER_PRESET_PREFIX))
    }.keys.toList()

    private const val ACTIVE_USER_KEY = "zelefin.accent.active-user"
    private const val USER_PRESET_PREFIX = "zelefin.accent.preset."
    private const val USER_HEX_PREFIX = "zelefin.accent.hex."
}

/** Same raw values and order as iOS `HomeRowKind`. */
enum class HomeRowKind(val raw: String, @StringRes val titleRes: Int) {
    Featured("featured", R.string.home_featured),
    ContinueWatching("continueWatching", R.string.home_continue_watching),
    NextUp("nextUp", R.string.home_next_up),
    Upcoming("upcoming", R.string.home_upcoming),
    Recommendations("recommendations", R.string.home_recommendations),
    RecentlyAddedMovies("recentlyAddedMovies", R.string.home_recently_added_movies),
    RecentlyAddedShows("recentlyAddedShows", R.string.home_recently_added_shows),
    Collections("collections", R.string.library_collections),
    Genres("genres", R.string.library_genres),
    RecentlyWatched("recentlyWatched", R.string.home_recently_watched);

    fun title(context: Context): String = context.getString(titleRes)

    companion object {
        val defaultOrderRaw: String = entries.joinToString(",") { it.raw }

        /** Rows a fresh install keeps off Home until the user turns them on. Matches iOS. */
        val defaultHiddenRaw: String = Recommendations.raw

        fun ordered(raw: String): List<HomeRowKind> {
            val seen = LinkedHashSet<HomeRowKind>()
            raw.split(',').forEach { token -> entries.firstOrNull { it.raw == token.trim() }?.let(seen::add) }
            entries.forEach(seen::add)
            return seen.toList()
        }

        fun rawOrder(order: List<HomeRowKind>): String = order.distinct().joinToString(",") { it.raw }

        fun hidden(raw: String): Set<HomeRowKind> =
            raw.split(',').mapNotNull { token -> entries.firstOrNull { it.raw == token.trim() } }.toSet()

        fun rawHidden(hidden: Set<HomeRowKind>): String = hidden.map { it.raw }.sorted().joinToString(",")
    }
}

/** Same raw values as iOS `FeaturedHeroContent`. */
enum class FeaturedHeroContent(val raw: String, @StringRes val titleRes: Int) {
    RecentlyAdded("recentlyAdded", R.string.home_recently_added),
    Random("random", R.string.hero_random),
    ContinueWatching("continueWatching", R.string.home_continue_watching),
    NextUp("nextUp", R.string.home_next_up),
    Recommendations("recommendations", R.string.home_recommendations),
    RecentlyWatched("recentlyWatched", R.string.home_recently_watched),
    Favorites("favorites", R.string.library_favorites);

    fun title(context: Context): String = context.getString(titleRes)

    companion object {
        fun from(raw: String?): FeaturedHeroContent = entries.firstOrNull { it.raw == raw } ?: RecentlyAdded
    }
}

/** Same raw values as iOS `HeroSizePreferences`. Compact shows more of a landscape backdrop. */
enum class HeroSizePreference(val raw: String, @StringRes val titleRes: Int, val heightFactor: Float, val minimumDp: Float) {
    Compact("compact", R.string.hero_compact, 0.58f, 480f),
    Tall("tall", R.string.hero_tall, 0.82f, 560f);

    fun title(context: Context): String = context.getString(titleRes)

    companion object {
        fun from(raw: String?): HeroSizePreference = entries.firstOrNull { it.raw == raw } ?: Compact
    }
}

/** Which marks appear on posters. Matches iOS `PosterBadgePreferences`. */
object PosterBadgePreferences {
    private const val RATING = "poster-badge-rating"
    private const val QUALITY = "poster-badge-quality"
    private const val WATCHED = "poster-badge-watched"

    var showsRating by mutableStateOf(true)
        private set
    var showsQuality by mutableStateOf(true)
        private set
    var showsWatched by mutableStateOf(true)
        private set
    var hidesSpoilers by mutableStateOf(false)
        private set

    fun load(context: Context) {
        val prefs = prefs(context)
        showsRating = prefs.getBoolean(RATING, true)
        showsQuality = prefs.getBoolean(QUALITY, true)
        showsWatched = prefs.getBoolean(WATCHED, true)
        hidesSpoilers = prefs.getBoolean("zelefin.hide-spoilers", false)
    }

    fun setShowsRating(context: Context, on: Boolean) {
        showsRating = on
        prefs(context).edit().putBoolean(RATING, on).apply()
    }

    fun setShowsQuality(context: Context, on: Boolean) {
        showsQuality = on
        prefs(context).edit().putBoolean(QUALITY, on).apply()
    }

    fun setHidesSpoilers(context: Context, on: Boolean) {
        hidesSpoilers = on
        prefs(context).edit().putBoolean("zelefin.hide-spoilers", on).apply()
    }

    fun setShowsWatched(context: Context, on: Boolean) {
        showsWatched = on
        prefs(context).edit().putBoolean(WATCHED, on).apply()
    }
}

object HeroSizePreferences {
    private const val KEY = "hero-size"

    var size by mutableStateOf(HeroSizePreference.Compact)
        private set

    fun load(context: Context) {
        size = HeroSizePreference.from(prefs(context).getString(KEY, null))
    }

    fun setSize(context: Context, next: HeroSizePreference) {
        size = next
        prefs(context).edit().putString(KEY, next.raw).apply()
    }

    /** Featured and title-page backdrop height for the current preference. */
    fun heightDp(screenHeightDp: Float): Float =
        (screenHeightDp * size.heightFactor).coerceAtLeast(size.minimumDp).coerceAtMost(screenHeightDp)
}

/** Home layout choices from Interface settings. Home reads these directly, so changes show right away. */
object HomeLayoutPreferences {
    /** Interleaved built-in + `custom:<id>` slots. */
    var slots by mutableStateOf<List<HomeRowSlot>>(HomeRowKind.entries.map { HomeRowSlot.BuiltIn(it) })
        private set
    /** Built-in kinds only — kept for callers that still list system rows. */
    val order: List<HomeRowKind>
        get() = slots.mapNotNull { (it as? HomeRowSlot.BuiltIn)?.kind }
    var hidden by mutableStateOf(emptySet<HomeRowKind>())
        private set
    var mergeContinueAndNextUp by mutableStateOf(false)
        private set
    var heroContent by mutableStateOf(FeaturedHeroContent.RecentlyAdded)
        private set

    fun isVisible(row: HomeRowKind): Boolean =
        row !in hidden && !(mergeContinueAndNextUp && row == HomeRowKind.NextUp)

    fun isVisible(slot: HomeRowSlot): Boolean = when (slot) {
        is HomeRowSlot.BuiltIn -> isVisible(slot.kind)
        is HomeRowSlot.Custom -> CustomHomeRows.row(slot.id)?.enabled == true
    }

    fun load(context: Context) {
        val prefs = prefs(context)
        migrateLegacy(prefs)
        CustomHomeRows.load(context)
        val customIds = CustomHomeRows.rows.map { it.id }.toSet()
        slots = HomeRowSlot.ordered(
            prefs.getString(ORDER, null) ?: HomeRowKind.defaultOrderRaw,
            customIds,
        )
        hidden = HomeRowKind.hidden(prefs.getString(HIDDEN, null) ?: HomeRowKind.defaultHiddenRaw)
        mergeContinueAndNextUp = prefs.getBoolean(MERGE, false)
        nextUpRecentOnly = prefs.getBoolean("zelefin.next-up.recent-only", false)
        heroContent = FeaturedHeroContent.from(prefs.getString(HERO, null))
        HeroSizePreferences.load(context)
        PosterBadgePreferences.load(context)
    }

    fun setOrder(context: Context, next: List<HomeRowKind>) {
        val custom = slots.filterIsInstance<HomeRowSlot.Custom>()
        val rebuilt = next.map { HomeRowSlot.BuiltIn(it) as HomeRowSlot }.toMutableList()
        // Keep custom slots after Recently Added Movies when only built-ins were reordered.
        val insertAt = rebuilt.indexOfFirst {
            it is HomeRowSlot.BuiltIn && it.kind == HomeRowKind.RecentlyAddedMovies
        }.let { if (it >= 0) it + 1 else rebuilt.size }
        rebuilt.addAll(insertAt, custom)
        setSlots(context, rebuilt)
    }

    fun setSlots(context: Context, next: List<HomeRowSlot>) {
        val customIds = CustomHomeRows.rows.map { it.id }.toSet()
        slots = HomeRowSlot.ordered(HomeRowSlot.rawOrder(next), customIds)
        prefs(context).edit().putString(ORDER, HomeRowSlot.rawOrder(slots)).apply()
    }

    /** Inserts a new custom row after Recently Added Movies (or at the end). */
    fun insertCustomSlot(context: Context, id: String) {
        if (slots.any { it is HomeRowSlot.Custom && it.id == id }) return
        val next = slots.toMutableList()
        val insertAt = next.indexOfFirst {
            it is HomeRowSlot.BuiltIn && it.kind == HomeRowKind.RecentlyAddedMovies
        }.let { if (it >= 0) it + 1 else next.size }
        next.add(insertAt, HomeRowSlot.Custom(id))
        setSlots(context, next)
    }

    fun removeCustomSlot(context: Context, id: String) {
        setSlots(context, slots.filterNot { it is HomeRowSlot.Custom && it.id == id })
    }

    fun setVisible(context: Context, row: HomeRowKind, visible: Boolean) {
        hidden = if (visible) hidden - row else hidden + row
        prefs(context).edit().putString(HIDDEN, HomeRowKind.rawHidden(hidden)).apply()
    }

    /** Leaves shows nobody has watched for three months out of Next Up. Jellyfin filters these itself. */
    var nextUpRecentOnly by mutableStateOf(false)
        private set

    fun nextUpCutoff(): java.time.LocalDateTime? =
        if (nextUpRecentOnly) java.time.LocalDateTime.now().minusDays(90) else null

    fun setNextUpRecentOnly(context: Context, on: Boolean) {
        nextUpRecentOnly = on
        prefs(context).edit().putBoolean("zelefin.next-up.recent-only", on).apply()
    }

    fun setMergeContinueAndNextUp(context: Context, on: Boolean) {
        mergeContinueAndNextUp = on
        prefs(context).edit().putBoolean(MERGE, on).apply()
    }

    fun setHeroContent(context: Context, content: FeaturedHeroContent) {
        heroContent = content
        prefs(context).edit().putString(HERO, content.raw).apply()
    }

    /** iOS "Reset Home Rows": default order, default hidden rows, Recently Added hero. Keeps custom rows. */
    fun reset(context: Context) {
        prefs(context).edit().remove(ORDER).remove(HIDDEN).remove(HERO).apply()
        load(context)
    }

    internal fun applySynced(context: Context, orderRaw: String?, hiddenRaw: String?, merge: Boolean?, hero: String?) {
        val edit = prefs(context).edit()
        orderRaw?.trim()?.takeIf { it.isNotEmpty() }?.let {
            val customIds = CustomHomeRows.rows.map { row -> row.id }.toSet()
            slots = HomeRowSlot.ordered(it, customIds)
            edit.putString(ORDER, HomeRowSlot.rawOrder(slots))
        }
        hiddenRaw?.let {
            hidden = HomeRowKind.hidden(it)
            edit.putString(HIDDEN, HomeRowKind.rawHidden(hidden))
        }
        merge?.let {
            mergeContinueAndNextUp = it
            edit.putBoolean(MERGE, it)
        }
        hero?.let { raw ->
            FeaturedHeroContent.entries.firstOrNull { it.raw == raw }?.let {
                heroContent = it
                edit.putString(HERO, it.raw)
            }
        }
        edit.apply()
    }

    /** Carries choices over from the first Android Interface screen (four rows plus a featured switch). */
    private fun migrateLegacy(prefs: SharedPreferences) {
        if (prefs.contains(ORDER) || prefs.contains(HIDDEN) || prefs.contains(MERGE)) return
        val legacy = mapOf(
            "ContinueWatching" to HomeRowKind.ContinueWatching,
            "NextUp" to HomeRowKind.NextUp,
            "RecentMovies" to HomeRowKind.RecentlyAddedMovies,
            "RecentShows" to HomeRowKind.RecentlyAddedShows,
        )
        val hasLegacy = listOf(LEGACY_ORDER, LEGACY_HIDDEN, LEGACY_FEATURED, LEGACY_MERGE).any(prefs::contains)
        if (!hasLegacy) return
        val edit = prefs.edit()
        prefs.getString(LEGACY_ORDER, null)?.split(',')?.mapNotNull { legacy[it] }?.distinct()?.let { legacyOrder ->
            val defaults = HomeRowKind.entries.toMutableList()
            val slots = defaults.indices.filter { defaults[it] in legacyOrder }
            slots.zip(legacyOrder).forEach { (slot, kind) -> defaults[slot] = kind }
            edit.putString(ORDER, HomeRowKind.rawOrder(defaults))
        }
        val legacyHidden = prefs.getString(LEGACY_HIDDEN, "").orEmpty().split(',').mapNotNull { legacy[it] }.toMutableSet()
        if (!prefs.getBoolean(LEGACY_FEATURED, true)) legacyHidden += HomeRowKind.Featured
        edit.putString(HIDDEN, HomeRowKind.rawHidden(legacyHidden))
        edit.putBoolean(MERGE, prefs.getBoolean(LEGACY_MERGE, false))
        edit.remove(LEGACY_ORDER).remove(LEGACY_HIDDEN).remove(LEGACY_FEATURED).remove(LEGACY_MERGE).apply()
    }

    private const val ORDER = "zelefin.home-row-order"
    private const val HIDDEN = "zelefin.home-row-hidden"
    private const val MERGE = "zelefin.merge-continue-next-up"
    private const val HERO = "zelefin.home-hero-content"
    private const val LEGACY_ORDER = "home-row-order"
    private const val LEGACY_HIDDEN = "home-row-hidden"
    private const val LEGACY_FEATURED = "home-featured"
    private const val LEGACY_MERGE = "home-merge-continue-next-up"
}

/** Same raw values and default order as iOS `AppTab`. Live TV stays in the order so it syncs with iOS. */
enum class DockTab(val raw: String, @StringRes val titleRes: Int, val appTab: AppTab?) {
    Home("home", R.string.tab_home, AppTab.Home),
    Movies("movies", R.string.tab_movies, AppTab.Movies),
    Shows("shows", R.string.tab_shows, AppTab.Shows),
    LiveTV("liveTV", R.string.tab_live_tv, null),
    Collections("collections", R.string.tab_collections, AppTab.Collections),
    Library("library", R.string.tab_library, AppTab.Library),
    Favorites("favorites", R.string.tab_favorites, AppTab.Favorites);

    fun title(context: Context): String = context.getString(titleRes)

    val canHide: Boolean get() = this != Home

    /** Android has no Live TV guide yet. */
    val availableOnAndroid: Boolean get() = appTab != null

    companion object {
        const val defaultOrderRaw = "home,movies,shows,liveTV,collections,library,favorites"
        val hiddenByDefault = setOf(LiveTV, Collections, Favorites)

        fun ordered(raw: String): List<DockTab> {
            val seen = LinkedHashSet<DockTab>()
            raw.split(',').forEach { token -> entries.firstOrNull { it.raw == token.trim() }?.let(seen::add) }
            entries.forEach(seen::add)
            return seen.toList()
        }

        fun rawOrder(order: List<DockTab>): String = order.distinct().joinToString(",") { it.raw }
    }
}

/** One slot in the floating dock: a tab, a pinned custom library, or Search. */
data class DockEntry(val tab: AppTab, val title: String, val room: LibraryRoom? = null)

/** Mirrors iOS `PhoneDockLimit`: five slots in one bar. Search always takes the last one. */
object PhoneDockLimit {
    const val CAPACITY = 5

    fun canEnableAnother(enabledTabs: Int, enabledLibraries: Int): Boolean = enabledTabs + enabledLibraries + 1 < CAPACITY
}

/** Tab order, visibility, names, and pinned libraries from Interface settings. The dock reads these directly. */
object TabPreferences {
    var order by mutableStateOf(DockTab.ordered(DockTab.defaultOrderRaw))
        private set
    var hidden by mutableStateOf(DockTab.hiddenByDefault)
        private set
    var showsNames by mutableStateOf(true)
        private set
    var dockLibraryIds by mutableStateOf(emptySet<String>())
        private set

    fun isShown(tab: DockTab): Boolean = !tab.canHide || tab !in hidden

    fun load(context: Context) {
        val prefs = prefs(context)
        order = DockTab.ordered(prefs.getString(ORDER, null) ?: DockTab.defaultOrderRaw)
        hidden = prefs.getString(HIDDEN, null)?.let { raw ->
            raw.split(',').mapNotNull { token -> DockTab.entries.firstOrNull { it.raw == token } }.toSet()
        } ?: DockTab.hiddenByDefault
        showsNames = prefs.getBoolean(NAMES, true)
        dockLibraryIds = prefs.getString(LIBRARIES, "").orEmpty().split(',').filter { it.isNotEmpty() }.toSet()
    }

    fun setOrder(context: Context, next: List<DockTab>) {
        order = DockTab.ordered(DockTab.rawOrder(next))
        prefs(context).edit().putString(ORDER, DockTab.rawOrder(order)).apply()
    }

    /** Reorders the tabs Android shows, leaving the rest (Live TV) in place so the order still syncs with iOS. */
    fun setShownOrder(context: Context, next: List<DockTab>) {
        val result = next.toMutableList()
        order.filterNot { it.availableOnAndroid }.forEach { missing ->
            result.add(order.indexOf(missing).coerceAtMost(result.size), missing)
        }
        setOrder(context, result)
    }

    fun setShown(context: Context, tab: DockTab, shown: Boolean) {
        if (!tab.canHide) return
        hidden = if (shown) hidden - tab else hidden + tab
        prefs(context).edit().putString(HIDDEN, hidden.map { it.raw }.sorted().joinToString(",")).apply()
    }

    fun setShowsNames(context: Context, on: Boolean) {
        showsNames = on
        prefs(context).edit().putBoolean(NAMES, on).apply()
    }

    fun setLibraryPinned(context: Context, id: String, pinned: Boolean) {
        dockLibraryIds = if (pinned) dockLibraryIds + id else dockLibraryIds - id
        prefs(context).edit().putString(LIBRARIES, dockLibraryIds.sorted().joinToString(",")).apply()
    }

    /** iOS "Reset Tabs": default order and default visibility. */
    fun reset(context: Context) {
        prefs(context).edit().remove(ORDER).remove(HIDDEN).apply()
        load(context)
    }

    internal fun applySyncedOrder(context: Context, raw: String?) {
        val value = raw?.trim()?.takeIf { it.isNotEmpty() } ?: return
        order = DockTab.ordered(value)
        prefs(context).edit().putString(ORDER, DockTab.rawOrder(order)).apply()
    }

    fun pinnable(rooms: List<LibraryRoom>): List<LibraryRoom> =
        rooms.filter { it.kind in setOf(LibraryKind.Other, LibraryKind.YouTube, LibraryKind.HomeVideos, LibraryKind.Photos) }

    fun enabledTabCount(isSiloServer: Boolean): Int = order.count { tab -> tab.availableOnAndroid && isShown(tab) && !(isSiloServer && tab == DockTab.LiveTV) }

    fun enabledLibraryCount(rooms: List<LibraryRoom>): Int = pinnable(rooms).count { it.id in dockLibraryIds }

    /** Enabled tabs in order, then pinned libraries, trimmed to the phone dock. */
    fun dockEntries(context: Context, rooms: List<LibraryRoom>): List<DockEntry> {
        var room = PhoneDockLimit.CAPACITY - 1
        val result = mutableListOf<DockEntry>()
        order.filter { it.availableOnAndroid && isShown(it) }.forEach { tab ->
            if (room <= 0) return@forEach
            result += DockEntry(tab.appTab ?: return@forEach, tab.title(context))
            room -= 1
        }
        pinnable(rooms).filter { it.id in dockLibraryIds }.forEach { library ->
            if (room <= 0) return@forEach
            result += DockEntry(AppTab.Room, library.name, library)
            room -= 1
        }
        result += DockEntry(AppTab.Search, context.getString(R.string.tab_search))
        return result
    }

    /** Like iPad: every enabled tab and pinned library, with no phone dock limit. */
    fun tabletEntries(context: Context, rooms: List<LibraryRoom>): List<DockEntry> =
        order.filter { it.availableOnAndroid && isShown(it) }.mapNotNull { tab ->
            tab.appTab?.let { DockEntry(it, tab.title(context)) }
        } +
            pinnable(rooms).filter { it.id in dockLibraryIds }.map { DockEntry(AppTab.Room, it.name, it) } +
            DockEntry(AppTab.Search, context.getString(R.string.tab_search))

    private const val ORDER = "zelefin.tab-order"
    private const val HIDDEN = "zelefin.tab-hidden"
    private const val NAMES = "zelefin.tab-bar-shows-titles"
    private const val LIBRARIES = "zelefin.dock-library-ids"
}

/** Which of the four main pages Zelefin opens to on launch. Local to this device; mirrors iOS `AppTab.startTab`. */
object StartPagePreferences {
    /** The always-available content pages a user can choose as the launch destination. */
    val choices = listOf(DockTab.Home, DockTab.Movies, DockTab.Shows, DockTab.Library)

    var tab by mutableStateOf(DockTab.Home)
        private set

    fun load(context: Context) {
        val raw = prefs(context).getString(KEY, null)
        tab = choices.firstOrNull { it.raw == raw } ?: DockTab.Home
    }

    fun setTab(context: Context, value: DockTab) {
        val next = if (value in choices) value else DockTab.Home
        tab = next
        prefs(context).edit().putString(KEY, next.raw).apply()
    }

    private const val KEY = "zelefin.start-tab"
}

/** Picks the Home hero the same way iOS `HomeLayoutPreferences.hero` does. */
object HomeHero {
    const val LIMIT = 8

    fun ranked(items: List<MediaItem>): List<MediaItem> {
        val withArt = items.filter { it.hasHeroBackdrop }
        val source = withArt.ifEmpty { items }
        return source.filter { !it.isWatched } + source.filter { it.isWatched }
    }

    fun recentlyAdded(movies: List<MediaItem>, shows: List<MediaItem>): List<MediaItem> =
        FeaturedHero.interleave(ranked(movies), ranked(shows), LIMIT)

    fun fromPool(pool: List<MediaItem>): List<MediaItem> = ranked(pool.distinctBy { it.id }).take(LIMIT)
}

fun loadInterfacePreferences(context: Context) {
    AccentPreferences.load(context)
    HomeLayoutPreferences.load(context)
    PosterBadgePreferences.load(context)
    HeroSizePreferences.load(context)
    PageBackdropPreferences.load(context)
    applyArtworkBackdropDefaults(context)
    TitlePageBackdropPreferences.load(context)
    HomeArtworkBackdropPreferences.load(context)
    TabPreferences.load(context)
    LibraryIcons.load(context)
    StartPagePreferences.load(context)
    GlassPreferences.load(context)
    ZelefinThemes.load(context)
    AppLanguage.load(context)
}

internal fun prefs(context: Context) = context.getSharedPreferences("zelefin.interface", Context.MODE_PRIVATE)
