Before you finish a piece of work that involved changes, build and reinstall each app you changed, as its own CLAUDE.md describes (apps/macos/CLAUDE.md for the Mac). If it won't install because it's running, quit it cleanly and relaunch it afterwards. If you changed `format/`, run `scripts/check-all.sh`.

Ignore the above if you've been asked to work in a separate worktree. In that case, only build and install if specifically instructed to at runtime.

As long as we're on the appropriate feature branch, make frequent commits as you make changes to the code. When you make a commit that's ready for me to review, put the 🛎️ emoji at the beginning of its commit message. If there end up needing to be more changes that mean more commits on top of it, change the 🛎️ emoji to a 💬 emoji. There should only ever be one 🛎️ emoji in any given sequence of commits at any given time.
