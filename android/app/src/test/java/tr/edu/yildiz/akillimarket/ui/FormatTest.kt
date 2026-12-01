package tr.edu.yildiz.akillimarket.ui

import org.junit.Assert.assertEquals
import org.junit.Test

class FormatTest {
    @Test
    fun metresBelowOneKilometre() {
        assertEquals(DistanceText("850", km = false), formatDistance(846.0))
        assertEquals(DistanceText("0", km = false), formatDistance(4.0))
        assertEquals(DistanceText("990", km = false), formatDistance(994.0))
        assertEquals(DistanceText("1,0", km = true), formatDistance(999.0))
    }

    @Test
    fun kilometresUseTurkishDecimalComma() {
        assertEquals(DistanceText("1,3", km = true), formatDistance(1261.7))
        assertEquals(DistanceText("12,0", km = true), formatDistance(12_000.0))
    }

    @Test
    fun minutesRoundUpAndAreAtLeastOne() {
        assertEquals(1, durationMinutes(0.0))
        assertEquals(1, durationMinutes(60.0))
        assertEquals(2, durationMinutes(61.0))
        assertEquals(16, durationMinutes(946.0))
    }
}
