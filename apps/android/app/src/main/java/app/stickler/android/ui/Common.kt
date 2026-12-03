package app.stickler.android.ui

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.outlined.Delete
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import app.stickler.android.Library
import app.stickler.android.format.Note
import app.stickler.android.format.preview
import app.stickler.android.format.str
import app.stickler.android.format.title
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.time.Duration
import java.time.Instant

/** A note's card: its color, title, the start of its text, and its first image. */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun NoteCard(note: Note, selected: Boolean = false, onClick: () -> Unit, onLongClick: () -> Unit, modifier: Modifier = Modifier) {
    val dark = isSystemInDarkTheme()
    Card(
        colors = CardDefaults.cardColors(containerColor = Palette.note(note.color, dark), contentColor = Palette.onNote(dark)),
        modifier = modifier.fillMaxWidth()
            .then(if (selected) Modifier.border(3.dp, MaterialTheme.colorScheme.primary, CardDefaults.shape) else Modifier)
            .clip(CardDefaults.shape)
            .combinedClickable(onClick = onClick, onLongClick = onLongClick),
    ) {
        val image = note.images.firstOrNull()?.str("file")
        if (image != null) Thumbnail(image)
        Column(Modifier.padding(16.dp)) {
            Row(verticalAlignment = Alignment.Top) {
                if (note.title.isNotEmpty()) Text(note.title, style = MaterialTheme.typography.titleMedium, maxLines = 3,
                    overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
                else Spacer(Modifier.weight(1f))
                if (note.starred) Icon(Icons.Filled.Star, "Starred", Modifier.size(18.dp).padding(start = 4.dp))
            }
            val preview = note.preview
            if (preview.isNotEmpty()) {
                if (note.title.isNotEmpty()) Spacer(Modifier.padding(top = 6.dp))
                Text(preview, style = MaterialTheme.typography.bodyMedium, maxLines = 8, overflow = TextOverflow.Ellipsis)
            }
            note.trashedAt?.let {
                val days = Note.TRASH_DAYS - Duration.between(it, Instant.now()).toDays()
                Spacer(Modifier.padding(top = 6.dp))
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Icon(Icons.Outlined.Delete, null, Modifier.size(14.dp))
                    Text(" Deleted in ${days.coerceAtLeast(0)} days", style = MaterialTheme.typography.labelSmall)
                }
            }
        }
    }
}

@Composable
private fun Thumbnail(file: String) {
    val bitmap by produceState<Bitmap?>(null, file) {
        value = withContext(Dispatchers.IO) {
            runCatching {
                val f = Library.shared.imageFile(file)
                val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeFile(f.path, bounds)
                var sample = 1
                while (bounds.outWidth / (sample * 2) >= 480) sample *= 2
                BitmapFactory.decodeFile(f.path, BitmapFactory.Options().apply { inSampleSize = sample })
            }.getOrNull()
        }
    }
    bitmap?.let {
        Image(it.asImageBitmap(), null, contentScale = ContentScale.Crop, modifier = Modifier.fillMaxWidth().heightIn(max = 160.dp))
    }
}

/** A row of note colors to pick from. */
@Composable
fun ColorPicker(selected: String, pick: (String) -> Unit) {
    val dark = isSystemInDarkTheme()
    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        for (name in Note.NOTE_COLORS) {
            Column(Modifier.size(48.dp).clip(CircleShape).clickable { pick(name) }.semantics { contentDescription = name.replaceFirstChar(Char::uppercase) },
                verticalArrangement = Arrangement.Center, horizontalAlignment = Alignment.CenterHorizontally) {
                Column(Modifier.size(36.dp).clip(CircleShape).background(Palette.note(name, dark))
                    .border(1.dp, MaterialTheme.colorScheme.outline, CircleShape),
                    verticalArrangement = Arrangement.Center, horizontalAlignment = Alignment.CenterHorizontally) {
                    if (name == selected) Icon(Icons.Filled.Check, null, tint = Palette.onNote(dark), modifier = Modifier.size(20.dp))
                }
            }
        }
    }
}

/** A filter of the tags in use, as a dropdown. */
@Composable
fun TagMenu(expanded: Boolean, dismiss: () -> Unit, pick: (String?) -> Unit) {
    DropdownMenu(expanded, dismiss) {
        DropdownMenuItem(text = { Text("All tags") }, onClick = { pick(null); dismiss() })
        for ((tag, count) in Library.shared.tagCounts()) {
            DropdownMenuItem(text = { Text("#$tag  ($count)") }, onClick = { pick(tag); dismiss() })
        }
    }
}

@Composable
fun SearchField(query: String, change: (String) -> Unit, modifier: Modifier = Modifier) {
    OutlinedTextField(query, change, placeholder = { Text("Search, or #tag") }, singleLine = true,
        shape = RoundedCornerShape(28.dp), modifier = modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 4.dp))
}
