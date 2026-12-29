def spoken_text(script):
    """The exact text read by the Voiceover: hook first, then narration."""
    hook = script.get("hook") if isinstance(script, dict) else None
    narration = script.get("narration") if isinstance(script, dict) else None
    if not isinstance(narration, str) or not narration.strip():
        return ""
    if isinstance(hook, str) and hook.strip():
        return f"{hook.strip()} {narration.strip()}".strip()
    return narration.strip()
