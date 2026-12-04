# Rocket Guard 0.2.1

- **Fixed: the login warning that never went away.** The Edit Mode hands frame positions with long decimals
  (7.5001826) and writes them to its file with one (7.5); after a reload the same frame looked "changed" and the
  warning came back at every login, even right after Restore all. Positions are now compared as the game keeps them.
- **Restore all no longer rewrites Edit Mode layouts that are already right.** If you were caught in the loop, you may
  have the same layout more than once in the Edit Mode list; the copies are the same, and you can delete the extra ones
  there.
