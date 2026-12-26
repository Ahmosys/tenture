---
name: verify
description: Check a Tenture change by running a separate build that does not touch the user's resident, and trying to break it. Use before saying a change to a command, the picker, a transition or the resident is done, before opening a pull request, or when the user says it still does not work.
---

# Verify

Passing unit tests are not proof: the proof is what the built program did.

1. **Run** `swift test`. Done when it passes.
2. **Build a separate copy**: follow "Trying a change without touching the user's setup" in `AGENTS.md`, all five steps. Every command below uses the build of the copy, with its temporary home. Done when its `status` answers and the user's `tenture status` has not changed.
3. **See it.** For a bug, reproduce it on a copy of `main` first. Run the command, or open the picker, and take a screenshot. Done when you saw the change itself, not only an exit code of 0.
4. **Try to break it.** Take the cases the change can reach:
   - an empty folder, a missing folder, a damaged image, a very large image
   - a mistake in the settings, then its correction, while the resident runs
   - several commands during a transition, and `previous` with no history
   - one screen and several, `--display` with a wrong name
   - picker: keyboard only, pointer only, a search with no result, light and dark, closing halfway
5. **Resident, transition or slideshow:** run `sh Tests/ResidentTests.sh` in the copy. It animates the real desktop: say so before you start it. For the resident or image decoding, also compare memory and speed before and after.
6. **Clean up**: stop the resident of the copy, then delete the copy and its home. Done when only the user's resident runs.
7. **Report** what you ran and what you saw, with a screenshot for a visual change. List what you could not check, such as a second screen or native mode.

`Tests/NativeTests.sh` changes the real wallpaper: ask first.
