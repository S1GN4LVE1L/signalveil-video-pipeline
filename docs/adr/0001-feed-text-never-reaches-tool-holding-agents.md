# Feed text never reaches an agent that holds tools

Feed items, fetched sources and competitor titles are written by strangers and can carry prompt injection. Only tool-less model calls and plain scripts may read them; any agent holding a tool (vidIQ, Higgsfield, publishing, shell) sees only schema-validated output such as charset-locked search queries or an approved Script. This is why step 1 is split in two and why the v1 fact-check judge is a tool-less `claude -p` rather than Antigravity, whose built-in shell and file tools are not yet proven blocked.

## Consequences

Adding any new agent means checking which inputs it sees and giving it its own `--strict-mcp-config`; a CI invariants test enforces this. Viewer comments count as untrusted text too: no worker reads or posts them; the Founder handles comments in YouTube Studio.
