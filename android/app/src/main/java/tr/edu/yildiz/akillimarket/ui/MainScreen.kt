package tr.edu.yildiz.akillimarket.ui

import android.Manifest
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.material3.Button
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.ListItem
import androidx.compose.material3.ListItemDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import kotlinx.coroutines.launch
import tr.edu.yildiz.akillimarket.R
import tr.edu.yildiz.akillimarket.data.MarketFilter
import tr.edu.yildiz.akillimarket.data.NearestMarket
import tr.edu.yildiz.akillimarket.data.RouteStep
import tr.edu.yildiz.akillimarket.data.StepKind
import tr.edu.yildiz.akillimarket.data.TravelMode
import tr.edu.yildiz.akillimarket.location.CurrentLocation

@Composable
fun MainScreen(vm: MainViewModel = viewModel()) {
    val state by vm.state.collectAsStateWithLifecycle()
    val context = LocalContext.current
    val scope = rememberCoroutineScope()

    fun locate() {
        vm.locating(true)
        scope.launch {
            val p = CurrentLocation.get(context)
            if (p != null) vm.selectPoint(p) else vm.locationUnavailable()
        }
    }

    val permission = rememberLauncherForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) { granted ->
        if (granted.values.any { it }) locate() else vm.locationUnavailable()
    }

    Scaffold(modifier = Modifier.fillMaxSize()) { padding ->
        Column(Modifier.fillMaxSize().padding(padding)) {
            MarketMap(
                state = state,
                onTap = vm::selectPoint,
                onMarketTap = vm::select,
                modifier = Modifier.weight(1f).fillMaxWidth(),
            )
            Panel(
                state = state,
                onMode = vm::setMode,
                onFilter = vm::setFilter,
                onSelect = vm::select,
                onLocate = {
                    if (CurrentLocation.hasPermission(context)) locate()
                    else permission.launch(
                        arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION)
                    )
                },
                modifier = Modifier.fillMaxWidth()
                    .heightIn(max = (LocalConfiguration.current.screenHeightDp * 0.45f).dp),
            )
        }
    }
}

@Composable
private fun Panel(
    state: UiState,
    onMode: (TravelMode) -> Unit,
    onFilter: (MarketFilter) -> Unit,
    onSelect: (Int) -> Unit,
    onLocate: () -> Unit,
    modifier: Modifier = Modifier,
) {
    LazyColumn(modifier.padding(horizontal = 12.dp, vertical = 8.dp)) {
        item {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
                    TravelMode.entries.forEachIndexed { i, mode ->
                        SegmentedButton(
                            selected = state.mode == mode,
                            onClick = { onMode(mode) },
                            shape = SegmentedButtonDefaults.itemShape(i, TravelMode.entries.size),
                        ) { Text(stringResource(if (mode == TravelMode.WALK) R.string.mode_walk else R.string.mode_drive)) }
                    }
                }
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    FilterChip(
                        selected = state.filter == MarketFilter.ANY,
                        onClick = { onFilter(MarketFilter.ANY) },
                        label = { Text(stringResource(R.string.filter_any)) },
                    )
                    FilterChip(
                        selected = state.filter == MarketFilter.SUPER,
                        onClick = { onFilter(MarketFilter.SUPER) },
                        label = { Text(stringResource(R.string.filter_super)) },
                    )
                }
                Button(onClick = onLocate, enabled = !state.locating, modifier = Modifier.fillMaxWidth()) {
                    Text(stringResource(if (state.locating) R.string.locating else R.string.use_my_location))
                }
                if (state.loading || state.locating) LinearProgressIndicator(Modifier.fillMaxWidth())
                state.error?.let {
                    Text(stringResource(errorText(it)), color = MaterialTheme.colorScheme.error)
                }
                if (state.point == null && state.error == null) {
                    Text(stringResource(R.string.hint_choose_point), style = MaterialTheme.typography.bodyMedium)
                }
            }
        }

        itemsIndexed(state.markets) { i, m ->
            MarketRow(m, state.mode, selected = i == state.selected, onClick = { onSelect(i) })
        }

        val route = state.route
        if (route != null) {
            item {
                HorizontalDivider(Modifier.padding(vertical = 4.dp))
                Text(stringResource(R.string.route_steps), style = MaterialTheme.typography.titleSmall)
            }
            itemsIndexed(route.steps) { i, s -> StepRow(s, last = i == route.steps.lastIndex) }
        }
    }
}

@Composable
private fun MarketRow(m: NearestMarket, mode: TravelMode, selected: Boolean, onClick: () -> Unit) {
    ListItem(
        modifier = Modifier.clickable(onClick = onClick),
        colors = if (selected) ListItemDefaults.colors(containerColor = MaterialTheme.colorScheme.secondaryContainer)
        else ListItemDefaults.colors(),
        headlineContent = { Text("${m.rank}. ${m.name ?: m.brand ?: stringResource(R.string.unnamed_market)}") },
        supportingContent = {
            Text(
                stringResource(
                    R.string.market_summary,
                    stringResource(if (m.type == "super") R.string.type_super else R.string.type_mini),
                    distanceText(m.distanceM),
                    stringResource(
                        if (mode == TravelMode.WALK) R.string.duration_walk else R.string.duration_drive,
                        durationMinutes(m.durationS),
                    ),
                )
            )
        },
    )
}

@Composable
private fun StepRow(s: RouteStep, last: Boolean) {
    // ilk bağlantı noktayı yola, son bağlantı markete bağlar
    val name = when {
        s.kind == StepKind.CONNECTOR && last -> stringResource(R.string.step_connector_market)
        s.kind == StepKind.CONNECTOR -> stringResource(R.string.step_connector)
        s.roadName == null -> stringResource(R.string.step_unnamed_road)
        else -> s.roadName
    }
    Text("${s.step}. $name · ${distanceText(s.distanceM)}", style = MaterialTheme.typography.bodyMedium,
        modifier = Modifier.padding(vertical = 2.dp))
}

@Composable
private fun distanceText(metres: Double): String {
    val d = formatDistance(metres)
    return stringResource(if (d.km) R.string.distance_km else R.string.distance_m, d.number)
}

private fun errorText(e: ErrorKind): Int = when (e) {
    ErrorKind.NETWORK -> R.string.error_network
    ErrorKind.TOO_FAR -> R.string.error_too_far
    ErrorKind.NOT_FOUND -> R.string.error_not_found
    ErrorKind.SERVER -> R.string.error_server
    ErrorKind.LOCATION_UNAVAILABLE -> R.string.error_location
}
