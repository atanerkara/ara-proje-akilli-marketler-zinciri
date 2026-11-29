package tr.edu.yildiz.akillimarket.ui

import java.text.NumberFormat
import java.util.Locale
import kotlin.math.ceil
import kotlin.math.roundToInt

data class DistanceText(val number: String, val km: Boolean)

// 1 km altını 10 m'ye yuvarlayıp metre, üstünü Türkçe biçimde ondalıklı kilometre gösterir
fun formatDistance(metres: Double): DistanceText =
    if (metres < 1000) {
        DistanceText(((metres / 10).roundToInt() * 10).toString(), km = false)
    } else {
        val f = NumberFormat.getNumberInstance(Locale.forLanguageTag("tr-TR")).apply {
            minimumFractionDigits = 1
            maximumFractionDigits = 1
        }
        DistanceText(f.format(metres / 1000), km = true)
    }

fun durationMinutes(seconds: Double): Int = maxOf(1, ceil(seconds / 60).toInt())
