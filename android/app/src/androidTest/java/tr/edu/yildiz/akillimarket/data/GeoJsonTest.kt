package tr.edu.yildiz.akillimarket.data

import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import org.junit.runner.RunWith

// org.json JVM testlerinde yok, cihazda/emülatörde çalışır
@RunWith(AndroidJUnit4::class)
class GeoJsonTest {

    @Test
    fun nearest() {
        val json = """
            {"type": "FeatureCollection", "features": [{"type": "Feature", "id": 1,
              "geometry": {"type": "Point", "coordinates": [29.1, 41.05]},
              "properties": {"rank": 1, "market_id": 92, "name": null, "brand": "A101", "type": "super",
                "distance_m": 1261.7, "duration_s": 946, "straight_line_m": 1087.6,
                "route": {"type": "LineString", "coordinates": [[29.10, 41.06], [29.11, 41.05]]}}}]}
        """
        val m = parseNearest(json).single()
        assertEquals(92, m.marketId)
        assertNull(m.name)
        assertEquals("A101", m.brand)
        assertEquals(LatLon(41.05, 29.1), m.location)
        assertEquals(2, m.route.size)
        assertEquals(946.0, m.durationS, 0.0)
    }

    @Test
    fun emptyCollection() {
        assertEquals(0, parseNearest("""{"type": "FeatureCollection", "features": []}""").size)
        assertNull(parseRegion("""{"type": "FeatureCollection", "features": []}"""))
    }

    @Test
    fun route() {
        val json = """
            {"type": "Feature", "geometry": {"type": "LineString", "coordinates": [[29.1, 41.0], [29.2, 41.1]]},
             "properties": {"market_id": 92, "mode": "walk", "distance_m": 1261.7, "duration_s": 946, "snap_m": 47.5,
               "steps": [{"step": 1, "kind": "connector", "road_name": null, "distance_m": 10.2, "duration_s": 8},
                         {"step": 2, "kind": "road", "road_name": null, "distance_m": 103.3, "duration_s": 77},
                         {"step": 3, "kind": "road", "road_name": "Doktor Ömer Besim Paşa Caddesi",
                          "distance_m": 1148.2, "duration_s": 861}]}}
        """
        val r = parseRoute(json)
        assertEquals(3, r.steps.size)
        assertEquals(StepKind.CONNECTOR, r.steps[0].kind)
        assertNull(r.steps[1].roadName)
        assertEquals("Doktor Ömer Besim Paşa Caddesi", r.steps[2].roadName)
        assertEquals(LatLon(41.1, 29.2), r.line.last())
    }

    @Test
    fun regionMultiPolygonOuterRings() {
        val json = """
            {"type": "FeatureCollection", "features": [{"type": "Feature", "id": 1,
              "geometry": {"type": "MultiPolygon", "coordinates": [
                [[[29.0, 41.0], [29.1, 41.0], [29.1, 41.1], [29.0, 41.0]],
                 [[29.02, 41.02], [29.03, 41.02], [29.03, 41.03], [29.02, 41.02]]],
                [[[29.2, 41.0], [29.3, 41.0], [29.3, 41.1], [29.2, 41.0]]]]},
              "properties": {"name": "Bölge", "area_km2": 1.0}}]}
        """
        val region = parseRegion(json)!!
        assertEquals("Bölge", region.name)
        assertEquals(2, region.rings.size)
        assertEquals(4, region.rings[0].size)
    }

    @Test
    fun errorMessage() {
        assertEquals("point is too far from the road network",
            parseError("""{"error": "point is too far from the road network"}"""))
        assertNull(parseError("404 page not found"))
    }
}
