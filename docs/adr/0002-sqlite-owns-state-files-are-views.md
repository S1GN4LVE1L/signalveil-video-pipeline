# SQLite owns pipeline state; files are views and the Founder's input

`opportunities.db` is the single record of every Opportunity, Script and Video state. Files in the Vault (frontmatter, queue folders) are readable copies the scripts rewrite, and a folder move by the Founder (e.g. `pending/` → `approved/`) is read as input and reconciled into the database on the next run. Chosen over frontmatter-as-truth because several workers update the same item and need one place to resolve conflicts, while the Founder still approves with nothing more than Obsidian.
