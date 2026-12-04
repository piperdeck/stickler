> **Old spec (moved here 2026-12-04).** Superseded by [features/all-notes.md](../features/all-notes.md) and [features/note-states.md](../features/note-states.md).

#stickler #spec
# The All Notes Window
- Stickler's new home window that shows all your notes
- Supersedes the Archive window
- If the window is closed, you can re-open it with CMD-Shift-A
- View either as a list or as a grid
	- List
		- Title (if any)
		- Tags (if any, de-duplicated)
		- Preview of text, Images scaled down to thumbnail-size
	- Grid
		- The top section of all your notes
- Sort by date last modified, date created, or dates timestamped
- In either view, starred notes are listed first
- Actions 
	- Click anywhere on the item to select
	- Double-click to open it in a window (or keyboard shorcut while selected)
	- Button to toggle starred (or keyboard shorcut while selected)
	- Button to Archive (or keyboard shorcut while selected, or drag into sidebar)
	- Button right click, delete trash option to delete (or keyboard shorcut while selected, or drag into sidebar)
- The left side bar is split into two sections. 
	- One section lets you choose tags. 
		- When you click on a tag, the notes are filtered by that tag, and the active tag goes to the top of the list
		- You can sort tags by alphabetical, most notes, last used, or drag to manual sort.
	- The other section lets you choose Active Notes, Archive, or Trash.
		- It's radio style: exactly one of them is always the active one.
- There's a button to create a new note (or CMD-N)
# Note States
Stickler now has four different states notes can be in, expanded from the current two.
Note states:
| **State** | **Visibility** | **Description** | Actions |
| --- | --- | --- | --- |
| Windowed | Visible onscreen | Windowed notes appear as their own sticky-note window, as right now | - Close button or CMD-W to close window (remains active)<br>- Archive button to archive<br>- Three dots > Trash to send to trash |
| Active | Accessible from the main window | Active notes appear in a grid in the main window of Stickler<br> | - Click on note to open in windowed<br>- Archive button to archive<br>- Three dots > Trash to send to trash<br>- Right-click > Archive to archive<br>- Right-click > Trash to send to trash |
| Archived | Accessible from the archive viewer | Archived notes are kept out of sight, but preserved indefinitely | - select/multiselect, button to open in window (also de-archives)<br>- select/multiselect, button to de-archive<br>- Select/multiselect, button to trash |
| Trash | Accessible from the Trash viewer | Notes are deleted permanently after they've been in the trash for 30 days | - select/multiselect, remove from trash (choose whether to make active or archived<br>- select/multiselect, delete permanently |

- Active notes can also be starred, to keep them at the top of the Active Notes grid
- Notes moved to the archive or trash are un-starred. Notes can only be starred if they are active.
- Notes in the Active window can be multi-selected for bulk actions
	- Bulk archive
	- Bulk trash












