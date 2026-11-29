package tr.edu.yildiz.akillimarket.data

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONException
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder

class ApiException(val status: Int, message: String?) : IOException(message)

class ApiClient(private val baseUrl: String) {

    companion object {
        const val INVALID_RESPONSE = -1
    }

    suspend fun region(): Region? = parsed { parseRegion(get("/api/region", emptyMap())) }

    suspend fun nearest(point: LatLon, mode: TravelMode, filter: MarketFilter, limit: Int): List<NearestMarket> = parsed {
        parseNearest(
            get(
                "/api/markets/nearest",
                mapOf(
                    "lon" to point.lon.toString(),
                    "lat" to point.lat.toString(),
                    "mode" to mode.apiValue,
                    "type" to filter.apiValue,
                    "limit" to limit.toString(),
                ),
            )
        )
    }

    suspend fun route(point: LatLon, marketId: Int, mode: TravelMode): Route = parsed {
        parseRoute(
            get(
                "/api/route",
                mapOf(
                    "lon" to point.lon.toString(),
                    "lat" to point.lat.toString(),
                    "market_id" to marketId.toString(),
                    "mode" to mode.apiValue,
                ),
            )
        )
    }

    private inline fun <T> parsed(block: () -> T): T =
        try {
            block()
        } catch (e: JSONException) {
            throw ApiException(INVALID_RESPONSE, e.message)
        }

    private suspend fun get(path: String, params: Map<String, String?>): String = withContext(Dispatchers.IO) {
        val query = params.filterValues { it != null }
            .map { (k, v) -> "$k=${URLEncoder.encode(v, "UTF-8")}" }
            .joinToString("&")
        val url = URL(baseUrl.trimEnd('/') + path + if (query.isEmpty()) "" else "?$query")
        val conn = url.openConnection() as HttpURLConnection
        try {
            conn.connectTimeout = 10_000
            conn.readTimeout = 40_000
            conn.setRequestProperty("Accept", "application/geo+json, application/json")
            val status = conn.responseCode
            val stream = if (status in 200..299) conn.inputStream else conn.errorStream
            val body = stream?.bufferedReader(Charsets.UTF_8)?.use { it.readText() } ?: ""
            if (status !in 200..299) throw ApiException(status, parseError(body))
            body
        } finally {
            conn.disconnect()
        }
    }
}
