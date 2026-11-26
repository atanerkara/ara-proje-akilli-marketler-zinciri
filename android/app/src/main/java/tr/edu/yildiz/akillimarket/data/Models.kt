package tr.edu.yildiz.akillimarket.data

data class LatLon(val lat: Double, val lon: Double)

enum class TravelMode(val apiValue: String) { WALK("walk"), DRIVE("drive") }

enum class MarketFilter(val apiValue: String?) { ANY(null), SUPER("super") }

data class NearestMarket(
    val rank: Int,
    val marketId: Int,
    val name: String?,
    val brand: String?,
    val type: String,
    val distanceM: Double,
    val durationS: Double,
    val location: LatLon,
    val route: List<LatLon>,
)

enum class StepKind { CONNECTOR, ROAD }

data class RouteStep(
    val step: Int,
    val kind: StepKind,
    val roadName: String?,
    val distanceM: Double,
    val durationS: Double,
)

data class Route(
    val marketId: Int,
    val distanceM: Double,
    val durationS: Double,
    val line: List<LatLon>,
    val steps: List<RouteStep>,
)

data class Region(val name: String, val rings: List<List<LatLon>>)
