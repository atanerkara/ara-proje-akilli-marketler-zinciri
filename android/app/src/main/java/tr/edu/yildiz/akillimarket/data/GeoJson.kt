package tr.edu.yildiz.akillimarket.data

import org.json.JSONArray
import org.json.JSONObject

fun parseNearest(json: String): List<NearestMarket> {
    val features = JSONObject(json).getJSONArray("features")
    return (0 until features.length()).map { i ->
        val f = features.getJSONObject(i)
        val p = f.getJSONObject("properties")
        NearestMarket(
            rank = p.getInt("rank"),
            marketId = p.getInt("market_id"),
            name = p.stringOrNull("name"),
            brand = p.stringOrNull("brand"),
            type = p.getString("type"),
            distanceM = p.getDouble("distance_m"),
            durationS = p.getDouble("duration_s"),
            location = point(f.getJSONObject("geometry")),
            route = if (p.isNull("route")) emptyList() else line(p.getJSONObject("route")),
        )
    }
}

fun parseRoute(json: String): Route {
    val f = JSONObject(json)
    val p = f.getJSONObject("properties")
    val steps = p.getJSONArray("steps")
    return Route(
        marketId = p.getInt("market_id"),
        distanceM = p.getDouble("distance_m"),
        durationS = p.getDouble("duration_s"),
        line = line(f.getJSONObject("geometry")),
        steps = (0 until steps.length()).map { i ->
            val s = steps.getJSONObject(i)
            RouteStep(
                step = s.getInt("step"),
                kind = if (s.getString("kind") == "connector") StepKind.CONNECTOR else StepKind.ROAD,
                roadName = s.stringOrNull("road_name"),
                distanceM = s.getDouble("distance_m"),
                durationS = s.getDouble("duration_s"),
            )
        },
    )
}

fun parseRegion(json: String): Region? {
    val features = JSONObject(json).getJSONArray("features")
    if (features.length() == 0) return null
    val f = features.getJSONObject(0)
    val g = f.getJSONObject("geometry")
    val c = g.getJSONArray("coordinates")
    val polygons = when (g.getString("type")) {
        "Polygon" -> listOf(c)
        "MultiPolygon" -> (0 until c.length()).map { c.getJSONArray(it) }
        else -> emptyList()
    }
    return Region(
        name = f.getJSONObject("properties").stringOrNull("name") ?: "",
        rings = polygons.map { positions(it.getJSONArray(0)) },
    )
}

fun parseError(json: String): String? =
    runCatching { JSONObject(json).stringOrNull("error") }.getOrNull()

private fun point(g: JSONObject): LatLon = position(g.getJSONArray("coordinates"))

private fun line(g: JSONObject): List<LatLon> {
    val c = g.getJSONArray("coordinates")
    return when (g.getString("type")) {
        "LineString" -> positions(c)
        "MultiLineString" -> (0 until c.length()).flatMap { positions(c.getJSONArray(it)) }
        else -> emptyList()
    }
}

private fun positions(a: JSONArray): List<LatLon> =
    (0 until a.length()).map { position(a.getJSONArray(it)) }

private fun position(a: JSONArray) = LatLon(lat = a.getDouble(1), lon = a.getDouble(0))

private fun JSONObject.stringOrNull(key: String): String? =
    if (!has(key) || isNull(key)) null else getString(key)
