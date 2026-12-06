# Publish through YouTube's and TikTok's own APIs from one Distribution worker

vidIQ and Higgsfield both offer publishing tools, but each requires interactive approval in its own UI and would put publish rights inside agents that also do creative work. Instead one Distribution worker, with no model and no MCP servers, publishes Gate-2-approved Videos through the YouTube Data API (private upload with `publishAt`) and TikTok's Content Posting API (inbox drafts), holding the only publish credentials. Third-party schedulers may later replace one platform's publisher behind the same interface.
