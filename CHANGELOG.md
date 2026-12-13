# Rocket Guard 0.4.1

**Nothing of yours is replaced or deleted without your yes. Please update.**

- **Fixed: restoring could write over the wrong macro.** When a restore created a macro and also replaced the text of
  another one, it could hit a different macro of yours.
- **Fixed: restoring the Edit Mode removed your other layouts.** The layouts the copy does not have now stay. If they do
  not all fit in the game's limit, nothing is changed and the addon tells you.
- **The list of macros opens before anything is written**, with two sides: what goes in, and your macros now. With every
  slot taken, you pick which of yours leave and which ones come in, or use **Replace all** or **Leave it as it is**.
- **One of your macros is replaced only if you mark it, and deleted only after one more question**, with the names. A copy
  of how it was is kept first, to undo.
- **If the slots fill up halfway, it stops and asks again** what leaves and what goes in.
- **Copy to all**: a character with no room, or with a macro that would be replaced, asks you at login before copying.
