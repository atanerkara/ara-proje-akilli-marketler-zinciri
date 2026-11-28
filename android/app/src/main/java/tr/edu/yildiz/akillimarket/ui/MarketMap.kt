package tr.edu.yildiz.akillimarket.ui

import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.viewinterop.AndroidView
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import org.osmdroid.events.MapEventsReceiver
import org.osmdroid.tileprovider.tilesource.TileSourceFactory
import org.osmdroid.util.BoundingBox
import org.osmdroid.util.GeoPoint
import org.osmdroid.views.CustomZoomButtonsController
import org.osmdroid.views.MapView
import org.osmdroid.views.overlay.CopyrightOverlay
import org.osmdroid.views.overlay.MapEventsOverlay
import org.osmdroid.views.overlay.Marker
import org.osmdroid.views.overlay.Overlay
import org.osmdroid.views.overlay.Polyline
import tr.edu.yildiz.akillimarket.data.LatLon
import tr.edu.yildiz.akillimarket.data.TravelMode

private const val ROUTE_COLOR = 0xFF1B9E77.toInt()
private const val ROUTE_COLOR_DRIVE = 0xFFD95F02.toInt()
private const val REGION_COLOR = 0xFF555555.toInt()
private const val POINT_COLOR = 0xFF2C7BB6.toInt()

@Composable
fun MarketMap(
    state: UiState,
    onTap: (LatLon) -> Unit,
    onMarketTap: (Int) -> Unit,
    modifier: Modifier = Modifier,
) {
    val context = LocalContext.current
    val currentOnTap = rememberUpdatedState(onTap)
    val currentOnMarketTap = rememberUpdatedState(onMarketTap)

    val drawn = remember { mutableListOf<Overlay>() }

    val fitted = remember { arrayOfNulls<Any>(1) }

    val map = remember {
        MapView(context).apply {
            setTileSource(TileSourceFactory.MAPNIK)
            setMultiTouchControls(true)
            zoomController.setVisibility(CustomZoomButtonsController.Visibility.SHOW_AND_FADEOUT)
            controller.setZoom(3.0)
            overlays.add(MapEventsOverlay(object : MapEventsReceiver {
                override fun singleTapConfirmedHelper(p: GeoPoint): Boolean {
                    currentOnTap.value(LatLon(p.latitude, p.longitude))
                    return true
                }

                override fun longPressHelper(p: GeoPoint) = false
            }))

            overlays.add(CopyrightOverlay(context))
        }
    }

    val lifecycle = LocalLifecycleOwner.current.lifecycle
    DisposableEffect(lifecycle) {
        val observer = LifecycleEventObserver { _, event ->
            when (event) {
                Lifecycle.Event.ON_RESUME -> map.onResume()
                Lifecycle.Event.ON_PAUSE -> map.onPause()
                else -> Unit
            }
        }
        lifecycle.addObserver(observer)
        onDispose {
            lifecycle.removeObserver(observer)
            map.onDetach()
        }
    }

    AndroidView(factory = { map }, modifier = modifier.clipToBounds(), update = { view ->
        view.overlays.removeAll(drawn)
        drawn.clear()

        state.region?.rings?.forEach { ring ->
            drawn += Polyline(view).apply {
                setPoints(ring.map { it.geo() })
                outlinePaint.color = REGION_COLOR
                outlinePaint.strokeWidth = 4f
                infoWindow = null
            }
        }

        val selected = state.selected?.let { state.markets.getOrNull(it) }

        val line = state.route?.line ?: selected?.route
        if (!line.isNullOrEmpty()) {
            drawn += Polyline(view).apply {
                setPoints(line.map { it.geo() })
                outlinePaint.color = if (state.mode == TravelMode.WALK) ROUTE_COLOR else ROUTE_COLOR_DRIVE
                outlinePaint.strokeWidth = 10f
                infoWindow = null
            }
        }

        state.markets.forEachIndexed { i, m ->
            drawn += Marker(view).apply {
                position = m.location.geo()
                setAnchor(Marker.ANCHOR_CENTER, Marker.ANCHOR_BOTTOM)
                title = m.name ?: m.brand
                alpha = if (i == state.selected) 1f else 0.55f
                setOnMarkerClickListener { _, _ ->
                    currentOnMarketTap.value(i)
                    true
                }
            }
        }

        state.point?.let { p ->
            drawn += Marker(view).apply {
                position = p.geo()
                setAnchor(Marker.ANCHOR_CENTER, Marker.ANCHOR_CENTER)
                icon = dot(POINT_COLOR)

                setOnMarkerClickListener { _, _ -> false }
            }
        }

        view.overlays.addAll(0, drawn.filterIsInstance<Polyline>())
        view.overlays.addAll(drawn.filterIsInstance<Marker>())
        view.invalidate()

        val target: Any? = if (state.markets.isNotEmpty()) state.markets else state.region
        if (target != null && target !== fitted[0]) {
            val points = if (state.markets.isNotEmpty()) {
                state.markets.map { it.location } + listOfNotNull(state.point) + (selected?.route ?: emptyList())
            } else {
                state.region!!.rings.flatten()
            }
            if (points.size >= 2) {
                fitted[0] = target
                view.post { view.zoomToBoundingBox(BoundingBox.fromGeoPoints(points.map { it.geo() }), true, 80) }
            }
        }
    })
}

private fun LatLon.geo() = GeoPoint(lat, lon)

private fun dot(color: Int) = GradientDrawable().apply {
    shape = GradientDrawable.OVAL
    setColor(color)
    setStroke(4, Color.WHITE)
    setSize(40, 40)
}
