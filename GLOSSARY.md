# Signalveil video pipeline

Turns Signalveil's daily feed digest into human-approved Shorts and long-form videos for YouTube and TikTok. Nothing reaches a viewer without the founder's approval.

## Ideas and scripts

**Digest**:
The daily Markdown file the RSS digest writes; the pipeline's only input from the feeds.
_Avoid_: Feed summary, newsletter

**Opportunity**:
A scored story idea drawn from the Digest, a candidate for becoming a Video.
_Avoid_: Record, item, topic, lead

**Beat**:
The set of topics the channel covers: AI tools for developers, developer tooling, and AI and software security.
_Avoid_: Niche, vertical, category

**Opportunity score**:
The 0–100 rating of an Opportunity; at or above the threshold (70) it is shown to the Founder.
_Avoid_: Rank, priority

**Cluster**:
A group of Opportunities that cover the same underlying story.
_Avoid_: Duplicate group, thread

**Competitor**:
Another YouTube channel on the Beat that the Founder watches.
_Avoid_: Rival, competitor channel, watched channel

**Competitor video**:
A video published on a Competitor's channel; never a Video, which is always the Channel's own.
_Avoid_: Upload, competitor post

**Competitor Short**:
A Competitor video one minute or shorter (live streams excluded); the Breakout baseline counts only these.
_Avoid_: Short (for a Competitor's video)

**Competitor coverage**:
The Competitor videos on the same story as an Opportunity, published in the recent past.
_Avoid_: Covered-by-competitor, overlap

**Breakout**:
How many times more views a video got than its channel's typical video.
_Avoid_: Outlier score, outlier baseline, virality

**Claim**:
One factual statement a Script makes, tied to the source that supports it.
_Avoid_: Fact, assertion

**Script**:
The approved narration and Claims for one Video.
_Avoid_: Draft (once approved), copy

## Videos

**Outline**:
The ordered list of points a Script's narration makes, written with the Script so later steps can plan Shots against it.
_Avoid_: Beats (Beat is a news area)

**Source tag**:
The on-screen credit for a Claim: the host of its cited source, set by code, never written by a model.

**Video**:
One finished render, of kind `short` or `long`.
_Avoid_: Clip (for anything not cut from a parent), post, upload

**Short**:
A vertical Video under one minute.
_Avoid_: Reel, TikTok (as a noun for the video)

**Roundup**:
The weekly long Video covering the week's top 3–5 Clusters, reusing their checked Claims and Shots.
_Avoid_: Deep dive, compilation, weekly video

**Recording**:
A screen recording or demo the Founder makes; every Roundup must contain at least one.
_Avoid_: Footage, capture

**Clip**:
A Short cut from a parent long Video.
_Avoid_: Highlight, excerpt

**Shot**:
One visual segment of a Video, rendered locally or by Higgsfield.
_Avoid_: Scene, B-roll (as the general term)

**Still**:
The first frame of a Higgsfield Shot, shown to the Founder in the Video's file and approved before it is animated; a thumbnail plate stays a Still.
_Avoid_: Hero frame, keyframe

**Voiceover**:
The narration audio of a Video, read word for word from its Gate 1-approved Script by vidIQ in one fixed voice, or by Kokoro when vidIQ fails or hits its cap.
_Avoid_: Narration (that is the Script's text), voice track, TTS

**Draft voice**:
A free Kokoro reading of an approved Script, made on request to hear wording and timing before vidIQ credits are spent; never published.
_Avoid_: Preview, test voiceover

**Packaging**:
The title and thumbnail chosen for a Video.
_Avoid_: Metadata, thumbnail set

## Gates and people

**Pick**:
The Founder's choice of a shown Opportunity, made by moving it to `approved/`; it starts that Opportunity's Video.
_Avoid_: Selection, approval (reserved for the Gates)

**Gate 1**:
The founder's approval of a Script, after fact checks.
_Avoid_: Script review

**Held**:
A Video stopped by the judge or a rule check, waiting for the Founder: before Gate 1, over its Script, to reject it or send it back to the step that held it; before Gate 2, by the caption checks over its Voiceover or by the assembly checks over its render, to reject it or accept it; at Gate 2 or after it, by a Packaging edit that fails its checks, a publish time already passed or a YouTube session that ended without the Video, to reject it or approve it again.
_Avoid_: Flagged, escalated (in Founder-facing text)

**Gate 2**:
The founder's approval of a finished Video and its Packaging before it is scheduled.
_Avoid_: Final review, publish approval

**Channel**:
The YouTube channel the pipeline publishes to, @nullsignalveil.
_Avoid_: Account, page

**Founder**:
The one person who approves at both Gates and owns the channel.
_Avoid_: User, creator, admin

**Rejection reason**:
The optional one-word cause the Founder gives when moving an Opportunity, a Script or a Video at Gate 2 to `rejected/` (e.g. boring, wrong, covered).
_Avoid_: Feedback, note

**Attention**:
The section at the top of the daily note listing what is waiting on, or blocked for, the Founder.
_Avoid_: Alerts, inbox
