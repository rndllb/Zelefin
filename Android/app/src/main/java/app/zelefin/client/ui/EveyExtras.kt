package app.zelefin.client.ui

import androidx.compose.material3.Icon
import androidx.compose.material.icons.filled.WbSunny
import androidx.compose.material.icons.filled.WaterDrop
import androidx.compose.material.icons.filled.Thunderstorm
import androidx.compose.material.icons.filled.NightsStay
import androidx.compose.material.icons.filled.Cloud
import androidx.compose.material.icons.filled.AcUnit
import androidx.compose.material.icons.Icons
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.lifecycle.viewmodel.compose.viewModel
import app.zelefin.client.ZelefinModel
import app.zelefin.client.evey.EveyCity
import app.zelefin.client.evey.EveyForecast
import app.zelefin.client.evey.EveyPlace
import app.zelefin.client.evey.EveyWeatherService
import app.zelefin.client.evey.installedPlugins
import app.zelefin.client.evey.mediaItem
import app.zelefin.client.evey.publicItems
import app.zelefin.client.evey.saveWeatherPlace
import app.zelefin.client.evey.weatherPlace
import app.zelefin.core.MediaItem
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

private fun weatherIcon(code: Int, isDay: Boolean) = when (code) {
    0 -> if (isDay) Icons.Filled.WbSunny else Icons.Filled.NightsStay
    in 51..67, in 80..82 -> Icons.Filled.WaterDrop
    in 71..77, 85, 86 -> Icons.Filled.AcUnit
    in 95..99 -> Icons.Filled.Thunderstorm
    else -> Icons.Filled.Cloud
}

/** What a weather button shows. `pluginId` is null until the plugin is found. */
internal class EveyWeatherState(val pluginId: String?, val forecast: EveyForecast?, val chooseCity: () -> Unit) {
    val temperature: String? get() = forecast?.let { "${it.temperature.toInt()}°${if (it.fahrenheit) "F" else "C"}" }
    val icon get() = forecast?.let { weatherIcon(it.code, it.isDay) } ?: Icons.Filled.Cloud
}

/** Every page has an account button, so an answer is kept for a while. */
private object EveyWeatherCache {
    var account: String? = null
    var pluginId: String? = null
    var forecast: EveyForecast? = null
    var loadedAt = 0L
}

/** Loads the weather and owns the city dialog it can open. */
@Composable
internal fun rememberEveyWeather(account: String?): EveyWeatherState {
    val model: ZelefinModel = viewModel()
    val cached = EveyWeatherCache.account == account
    var pluginId by remember(account) { mutableStateOf(EveyWeatherCache.pluginId.takeIf { cached }) }
    var forecast by remember(account) { mutableStateOf(EveyWeatherCache.forecast.takeIf { cached }) }
    var choosingCity by remember { mutableStateOf(false) }
    var reload by remember { mutableIntStateOf(0) }

    LaunchedEffect(account, reload) {
        val library = model.eveyOrNull() ?: return@LaunchedEffect
        val fresh = EveyWeatherCache.account == account && System.currentTimeMillis() - EveyWeatherCache.loadedAt < 600_000
        if (fresh && reload == 0) return@LaunchedEffect
        pluginId = library.installedPlugins().weatherId
        forecast = pluginId?.let { id -> runCatching { EveyWeatherService.forecast(library.weatherPlace(id)) }.getOrNull() }
        EveyWeatherCache.account = account
        EveyWeatherCache.pluginId = pluginId
        EveyWeatherCache.forecast = forecast
        EveyWeatherCache.loadedAt = System.currentTimeMillis()
    }

    val id = pluginId
    if (id != null && choosingCity) {
        WeatherCityDialog(model, id) {
            choosingCity = false
            reload++
        }
    }
    return EveyWeatherState(id, forecast) { choosingCity = true }
}

@Composable
private fun WeatherCityDialog(model: ZelefinModel, pluginId: String, onDismiss: () -> Unit) {
    var place by remember { mutableStateOf(EveyPlace("")) }
    var search by remember { mutableStateOf("") }
    var cities by remember { mutableStateOf(emptyList<EveyCity>()) }
    var error by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()

    LaunchedEffect(Unit) { runCatching { model.eveyOrNull()?.weatherPlace(pluginId) }.getOrNull()?.let { place = it } }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Weather") },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                error?.let { Text(it) }
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("Fahrenheit", Modifier.weight(1f))
                    Switch(checked = place.fahrenheit, onCheckedChange = { place = place.copy(fahrenheit = it) })
                }
                Text("City: ${place.city}")
                OutlinedTextField(value = search, onValueChange = { search = it }, label = { Text("Search for a city") }, singleLine = true)
                TextButton(
                    enabled = search.length >= 2,
                    onClick = { scope.launch { cities = runCatching { EveyWeatherService.cities(search) }.getOrDefault(emptyList()) } },
                ) { Text("Search") }
                cities.forEach { city ->
                    Column(
                        Modifier.fillMaxWidth().clickable {
                            place = EveyPlace(city.name, city.latitude, city.longitude, place.fahrenheit, city.admin1, city.country)
                            cities = emptyList()
                        }.padding(vertical = 8.dp),
                    ) {
                        Text(city.name)
                        Text(city.region, fontSize = 12.sp)
                    }
                }
            }
        },
        confirmButton = {
            TextButton(
                enabled = place.city.isNotEmpty(),
                onClick = {
                    scope.launch {
                        runCatching { model.eveyOrNull()?.saveWeatherPlace(place, pluginId) }
                            .onSuccess { onDismiss() }
                            .onFailure { error = it.message }
                    }
                },
            ) { Text("Save") }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Cancel") } },
    )
}
