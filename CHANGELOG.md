# Rocket Guard 0.4.1

- **Fixed: restoring could write over the wrong macro.** When a restore created a macro and also replaced the text of
  another one, the game's re-sorted list could make it hit a different macro of yours. Please update.
- **You always see the list first**: every restore, undo or copy that would change a macro opens the list of macros
  before anything is written. This includes **Restore all** and your own character's versions.
- **None of your macros is replaced unless you mark it**: one with the same name and another text comes unmarked. It comes
  marked only when you are putting back what the game changed, or undoing a restore.
- **At the game's macro limit it stops and tells you**: nothing is deleted to make room.
- **Copy to all**: a character with no room, or with a macro that would be replaced, asks you at login before copying.
