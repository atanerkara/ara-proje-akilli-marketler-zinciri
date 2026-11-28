package tr.edu.yildiz.akillimarket.ui

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import tr.edu.yildiz.akillimarket.BuildConfig
import tr.edu.yildiz.akillimarket.data.ApiClient
import tr.edu.yildiz.akillimarket.data.ApiException
import tr.edu.yildiz.akillimarket.data.LatLon
import tr.edu.yildiz.akillimarket.data.MarketFilter
import tr.edu.yildiz.akillimarket.data.NearestMarket
import tr.edu.yildiz.akillimarket.data.Region
import tr.edu.yildiz.akillimarket.data.Route
import tr.edu.yildiz.akillimarket.data.TravelMode
import java.io.IOException

enum class ErrorKind { NETWORK, TOO_FAR, NOT_FOUND, SERVER, LOCATION_UNAVAILABLE }

data class UiState(
    val region: Region? = null,
    val point: LatLon? = null,
    val mode: TravelMode = TravelMode.WALK,
    val filter: MarketFilter = MarketFilter.ANY,
    val markets: List<NearestMarket> = emptyList(),
    val selected: Int? = null,
    val route: Route? = null,
    val loading: Boolean = false,
    val locating: Boolean = false,
    val error: ErrorKind? = null,
)

class MainViewModel(private val api: ApiClient = ApiClient(BuildConfig.API_URL)) : ViewModel() {

    private val _state = MutableStateFlow(UiState())
    val state: StateFlow<UiState> = _state.asStateFlow()

    private var searchJob: Job? = null
    private var routeJob: Job? = null

    init {
        loadRegion()
    }

    fun loadRegion() {
        viewModelScope.launch {
            try {
                val region = api.region()
                _state.update { it.copy(region = region) }
            } catch (e: IOException) {
                _state.update { it.copy(error = errorKind(e)) }
            }
        }
    }

    fun selectPoint(point: LatLon) {
        _state.update { it.copy(point = point, locating = false) }
        search()
    }

    fun setMode(mode: TravelMode) {
        _state.update { it.copy(mode = mode) }
        search()
    }

    fun setFilter(filter: MarketFilter) {
        _state.update { it.copy(filter = filter) }
        search()
    }

    fun locating(on: Boolean) = _state.update { it.copy(locating = on) }

    fun locationUnavailable() = _state.update { it.copy(locating = false, error = ErrorKind.LOCATION_UNAVAILABLE) }

    private fun search() {
        val s = _state.value
        val point = s.point ?: return
        if (s.region == null) loadRegion()
        searchJob?.cancel()
        routeJob?.cancel()
        _state.update { it.copy(loading = true, error = null, markets = emptyList(), selected = null, route = null) }
        searchJob = viewModelScope.launch {
            try {
                val markets = api.nearest(point, s.mode, s.filter, RESULT_COUNT)
                _state.update { it.copy(markets = markets, loading = false) }
                if (markets.isNotEmpty()) select(0)
            } catch (e: CancellationException) {
                throw e
            } catch (e: IOException) {
                _state.update { it.copy(loading = false, error = errorKind(e)) }
            }
        }
    }

    fun select(index: Int) {
        val s = _state.value
        val point = s.point ?: return
        val market = s.markets.getOrNull(index) ?: return
        routeJob?.cancel()
        _state.update { it.copy(selected = index, route = null) }
        routeJob = viewModelScope.launch {
            try {
                val route = api.route(point, market.marketId, s.mode)
                _state.update { it.copy(route = route) }
            } catch (e: CancellationException) {
                throw e
            } catch (e: IOException) {
                _state.update { it.copy(error = errorKind(e)) }
            }
        }
    }

    private fun errorKind(e: IOException): ErrorKind = when {
        e !is ApiException -> ErrorKind.NETWORK
        e.status == 422 -> ErrorKind.TOO_FAR
        e.status == 404 -> ErrorKind.NOT_FOUND
        else -> ErrorKind.SERVER
    }

    companion object {
        const val RESULT_COUNT = 3
    }
}
