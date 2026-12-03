package app.stickler.android

import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.padding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.StickyNote2
import androidx.compose.material.icons.outlined.Archive
import androidx.compose.material.icons.outlined.Delete
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material3.DrawerValue
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalDrawerSheet
import androidx.compose.material3.ModalNavigationDrawer
import androidx.compose.material3.NavigationDrawerItem
import androidx.compose.material3.NavigationDrawerItemDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.rememberDrawerState
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.dynamicDarkColorScheme
import androidx.compose.material3.dynamicLightColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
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

/**
 * The screens, as a back stack: one of the drawer's sections (`home`, `archive`, `trash`) at the bottom, then
 * `settings` or `note:<id>` on top.
 */
@Composable
fun App() {
    var stack by rememberSaveable { mutableStateOf(listOf("home")) }
    fun push(screen: String) { stack = stack + screen }
    fun pop() { if (stack.size > 1) stack = stack.dropLast(1) }
    val drawer = rememberDrawerState(DrawerValue.Closed)
    val scope = rememberCoroutineScope()
    BackHandler(stack.size > 1 && drawer.isClosed) { pop() }
    val top = stack.last()
    val openDrawer: () -> Unit = { scope.launch { drawer.open() } }

    ModalNavigationDrawer(gesturesEnabled = stack.size == 1, drawerState = drawer, drawerContent = {
        ModalDrawerSheet(drawer) {
            Text("Stickler", style = MaterialTheme.typography.titleMedium, modifier = Modifier.padding(28.dp, 24.dp))
            @Composable fun item(label: String, icon: ImageVector, section: String) = NavigationDrawerItem(
                label = { Text(label) }, icon = { Icon(icon, null) }, selected = stack.first() == section,
                onClick = { stack = listOf(section); scope.launch { drawer.close() } },
                modifier = Modifier.padding(NavigationDrawerItemDefaults.ItemPadding))
            item("Active notes", Icons.AutoMirrored.Outlined.StickyNote2, "home")
            item("Archive", Icons.Outlined.Archive, "archive")
            item("Trash", Icons.Outlined.Delete, "trash")
            Spacer(Modifier.weight(1f))
            NavigationDrawerItem(label = { Text("Settings") }, icon = { Icon(Icons.Outlined.Settings, null) }, selected = false,
                onClick = { push("settings"); scope.launch { drawer.close() } },
                modifier = Modifier.padding(NavigationDrawerItemDefaults.ItemPadding).padding(bottom = 12.dp))
        }
    }) {
        when {
            top == "home" -> HomeScreen(open = { push("note:$it") }, openDrawer = openDrawer)
            top == "archive" || top == "trash" -> key(top) { ArchiveScreen(trash = top == "trash", open = { push("note:$it") }, openDrawer = openDrawer) }
            top == "settings" -> SettingsScreen(back = ::pop)
            top.startsWith("note:") -> EditorScreen(id = top.removePrefix("note:"), back = ::pop, open = { push("note:$it") })
        }
    }
}
