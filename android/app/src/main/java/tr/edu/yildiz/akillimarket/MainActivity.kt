package tr.edu.yildiz.akillimarket

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import org.osmdroid.config.Configuration
import tr.edu.yildiz.akillimarket.ui.MainScreen
import tr.edu.yildiz.akillimarket.ui.theme.AkilliMarketTheme
import java.io.File

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        // osmdroid için uygulama adı ve önbellek klasörleri (depolama izni gerekmesin)
        Configuration.getInstance().apply {
            userAgentValue = BuildConfig.APPLICATION_ID
            osmdroidBasePath = File(filesDir, "osmdroid")
            osmdroidTileCache = File(cacheDir, "osmdroid/tiles")
        }
        enableEdgeToEdge()
        setContent {
            AkilliMarketTheme {
                MainScreen()
            }
        }
    }
}
