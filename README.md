# Car

<small>Car was rewritten as 4.0 in D</small>

---

This is the source code for Car 4.0. Car is a fast package manager written in D (historically Nim, C and Python).

Instead of the old approach of making a new file for every config (especially in 3.0), Car now stores everything in a SQLite database.
Also, instead of downloading a full package list and just writing it, it downloads it and writes it into the database on pkglist updates.
This way, the time complexity goes from O(n) to O(1) on install.