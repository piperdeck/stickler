package app.stickler.android

import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.dynamicDarkColorScheme
import androidx.compose.material3.dynamicLightColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import app.stickler.android.ui.ArchiveScreen
import app.stickler.android.ui.EditorScreen
import app.stickler.android.ui.HomeScreen
import app.stickler.android.ui.SettingsScreen

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
        Library.init(applicationContext)
        setContent { SticklerTheme { App() } }
    }
}

@Composable
fun SticklerTheme(content: @Composable () -> Unit) {
    val dark = isSystemInDarkTheme()
    val context = LocalContext.current
    val scheme = when {
        Build.VERSION.SDK_INT >= 31 -> if (dark) dynamicDarkColorScheme(context) else dynamicLightColorScheme(context)
        dark -> darkColorScheme()
        else -> lightColorScheme()
    }
    MaterialTheme(colorScheme = scheme, content = content)
}

/** The screens, as a back stack: `home`, `archive`, `settings` and `note:<id>`. */
@Composable
fun App() {
    var stack by rememberSaveable { mutableStateOf(listOf("home")) }
    fun push(screen: String) { stack = stack + screen }
    fun pop() { if (stack.size > 1) stack = stack.dropLast(1) }
    BackHandler(stack.size > 1) { pop() }
    val top = stack.last()
    when {
        top == "home" -> HomeScreen(open = { push("note:$it") }, archive = { push("archive") }, settings = { push("settings") })
        top == "archive" -> ArchiveScreen(open = { push("note:$it") }, back = ::pop)
        top == "settings" -> SettingsScreen(back = ::pop)
        top.startsWith("note:") -> EditorScreen(id = top.removePrefix("note:"), back = ::pop, open = { push("note:$it") })
    }
}
