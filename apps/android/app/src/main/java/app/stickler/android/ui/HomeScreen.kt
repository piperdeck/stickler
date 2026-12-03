package app.stickler.android.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.staggeredgrid.LazyVerticalStaggeredGrid
import androidx.compose.foundation.lazy.staggeredgrid.StaggeredGridCells
import androidx.compose.foundation.lazy.staggeredgrid.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.outlined.Archive
import androidx.compose.material.icons.outlined.Delete
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material.icons.outlined.StarBorder
import androidx.compose.material.icons.outlined.Tag
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FloatingActionButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarDuration
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.SnackbarResult
import androidx.compose.material3.SwipeToDismissBox
import androidx.compose.material3.SwipeToDismissBoxValue
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.rememberSwipeToDismissBoxState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import app.stickler.android.Library
import app.stickler.android.Prefs
import app.stickler.android.format.Note
import app.stickler.android.format.TagParser
import app.stickler.android.format.json
import app.stickler.android.format.matches
import app.stickler.android.format.tags
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch

/** All Notes: the open notes as cards, starred first, then the rest, each most recently changed first. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun HomeScreen(open: (String) -> Unit, archive: () -> Unit, settings: () -> Unit) {
    val library = Library.shared
    val all by library.notes.collectAsState()
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val snackbar = remember { SnackbarHostState() }
    var searching by rememberSaveable { mutableStateOf(false) }
    var query by rememberSaveable { mutableStateOf("") }
    var tag by rememberSaveable { mutableStateOf<String?>(null) }
    var tagMenu by remember { mutableStateOf(false) }
    var sheetFor by remember { mutableStateOf<String?>(null) }

    val terms = query.split(Regex("\\s+")).filter { it.isNotEmpty() }
    val notes = library.sorted(all.values.filter { it.isActive }).filter { note ->
        (terms.isEmpty() || note.matches(terms)) && (tag == null || note.tags().any { TagParser.key(it) == TagParser.key(tag!!) })
    }

    /** Saves a change made from here, with Undo. */
    fun change(note: Note, changed: Note, message: String?) {
        library.save(changed)
        if (message != null) scope.launch {
            if (snackbar.showSnackbar(message, "Undo", duration = SnackbarDuration.Short) == SnackbarResult.ActionPerformed) library.save(note)
        }
    }

    Scaffold(
        topBar = {
            Column {
                TopAppBar(
                    title = { Text(tag?.let { "#$it" } ?: "Stickler") },
                    actions = {
                        IconButton({ searching = !searching; if (!searching) query = "" }) { Icon(if (searching) Icons.Filled.Close else Icons.Outlined.Search, "Search") }
                        Box {
                            IconButton({ tagMenu = true }) { Icon(Icons.Outlined.Tag, "Filter by tag") }
                            TagMenu(tagMenu, { tagMenu = false }) { tag = it }
                        }
                        IconButton(archive) { Icon(Icons.Outlined.Archive, "Archive") }
                        IconButton(settings) { Icon(Icons.Outlined.Settings, "Settings") }
                    },
                )
                if (searching) SearchField(query, { query = it })
            }
        },
        floatingActionButton = {
            FloatingActionButton({
                scope.launch {
                    val s = Prefs.settings(context).first()
                    val note = Note.new(s.defaultColor, s.defaultFont, s.defaultFontSize)
                    library.save(note)
                    open(note.id)
                }
            }) { Icon(Icons.Filled.Add, "New note") }
        },
        snackbarHost = { SnackbarHost(snackbar) },
    ) { padding ->
        if (notes.isEmpty()) {
            Box(Modifier.padding(padding).padding(32.dp)) {
                Text(if (terms.isEmpty() && tag == null) "No notes yet. Tap + to write one." else "No notes match.",
                    style = MaterialTheme.typography.bodyLarge)
            }
        }
        LazyVerticalStaggeredGrid(
            columns = StaggeredGridCells.Adaptive(168.dp),
            contentPadding = PaddingValues(start = 12.dp, end = 12.dp, top = padding.calculateTopPadding() + 4.dp, bottom = padding.calculateBottomPadding() + 88.dp),
            verticalItemSpacing = 12.dp,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            modifier = Modifier.fillMaxSize(),
        ) {
            items(notes, key = { it.id }) { note ->
                val swipe = rememberSwipeToDismissBoxState()
                SwipeToDismissBox(swipe, backgroundContent = {}, onDismiss = {
                    // Swiping a card away archives it.
                    if (it != SwipeToDismissBoxValue.Settled) change(note, note.archived(), "Note archived")
                }) {
                    NoteCard(note, onClick = { open(note.id) }, onLongClick = { sheetFor = note.id })
                }
            }
        }
    }

    sheetFor?.let { id ->
        val note = all[id] ?: return@let
        ModalBottomSheet(onDismissRequest = { sheetFor = null }) {
            ListItem(headlineContent = { Text(if (note.starred) "Unstar" else "Star") },
                leadingContent = { Icon(if (note.starred) Icons.Outlined.StarBorder else Icons.Filled.Star, null) },
                modifier = Modifier.clickable { change(note, note.with("starred" to json(!note.starred)), null); sheetFor = null })
            ListItem(headlineContent = { Text("Color") }, supportingContent = {
                ColorPicker(note.color) { change(note, note.with("color" to json(it)), null) }
            })
            ListItem(headlineContent = { Text("Archive") }, leadingContent = { Icon(Icons.Outlined.Archive, null) },
                modifier = Modifier.clickable { change(note, note.archived(), "Note archived"); sheetFor = null })
            ListItem(headlineContent = { Text("Delete") }, supportingContent = { Text("Moves it to the trash for 30 days") },
                leadingContent = { Icon(Icons.Outlined.Delete, null) },
                modifier = Modifier.clickable { change(note, note.trashed(), "Note moved to the trash"); sheetFor = null })
            Box(Modifier.padding(bottom = 24.dp))
        }
    }
}
