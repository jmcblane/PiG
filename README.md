# PiG

<p>
  <img src="images/pig-main-window.png" alt="PiG new-chat home and open chats" width="49%">
  <img src="images/pig-chat-session.png" alt="PiG chat with collapsed icon rail and tool activity" width="49%">
</p>
<p>
  <img src="images/pig-split-terminal.png" alt="PiG chat with split terminal" width="49%">
  <img src="images/pig-command-palette.png" alt="PiG command palette for chats, agents, and projects" width="49%">
</p>

PiG is a SwiftUI macOS GUI for the `pi` coding agent, with optional Antigravity (ACP) support.

## Requirements

- macOS 14+ and a Swift toolchain (Xcode or compatible Swift installation)
- `pi` installed (and optionally `agy` for Antigravity ACP chats)

## Features

### Projects & chats

- Open chats in a sidebar on the left with a pixel folder per project (or the agent's mascot), title, and status; swipe to mark done (`⇧⌘T` to reopen the last done chat), drag to reorder, and pin or collapse to an icon rail (`⌘S`)
- New-chat home view with a destination picker for projects, agents, or Quick Chats and a one-click continue bar for recent chats
- `⌘K` palette for open chats, all chats, agents, projects, files, models, and actions; use `↑`/`↓` or `Ctrl-P`/`Ctrl-N` to move through results
- Project files in a popover from the top bar
- Quick Chats: standalone chats that don't belong to a project, with a configurable folder in Settings → General
- Chat names generated automatically (by the chat's model or a model you pick); “Rename with AI” generates a new title from the opening chat turns
- Chat Tree view to jump to earlier points, plus fork a chat directly from any of your messages on hover
- Find in chat (`⌘F`, `⌘G`, `⇧⌘G`) with per-match highlighting, and search across all chats (`⇧⌘F`)
- Several chats can run at once; idle chats unload automatically to save memory and reload when reopened
- macOS notification when a reply finishes while you're in another app

### Agents

- Create reusable `pi` agents with a geometric mascot and tint color, default folder, model, thinking level, skills, and custom extensions
- Selected skills are automatically appended to the agent's system prompt
- Pick an agent from the new-chat destination chip or `⌘K` palette; agent chats show the agent's mascot in the open-chats list and icon rail

### Chat & composer

- Markdown rendering with syntax-highlighted code previews and paragraph-by-paragraph streaming
- Copy assistant replies as plain text; right-click the copy button to keep Markdown instead
- Tool activity groups that expand to show commands, diffs, and file reads
- Background jobs (including nested jobs) stay visible while running, with results linked back to the tool call
- Detailed views of subagent runs
- Optional display of the model's thinking traces
- Attach images by pasting or dragging; click images to zoom, pan, copy, or save the original
- `@` completion for files and skills as inline tokens, and slash-command suggestions
- Queue steering and follow-up messages while the agent works (`Option-Up` returns queued messages to the composer)
- Context use shown as a ring below the composer (click for Chat Statistics: token usage, context, messages, and tool calls); thinking level as clickable rising bars

### Inline HTML controls

![Interactive accent and WCAG contrast picker inside PiG chat](images/pig-inline-html.png)

In both `pi` and Antigravity ACP chats, the agent can add interactive controls directly to its replies—sliders, color pickers, contrast checkers, counters, and more—styled to match your theme.

Try asking: **“Show me an interactive color picker.”**

Controls run in a sandbox without network or local-file access. Buttons can send a predefined message to the agent after you confirm it. Right-click to open a control in its own window, or to view, copy, or save the HTML. Control state resets when you reload or reopen the chat.

### Models & usage

![Model picker with pinned models and keyboard shortcuts](images/pig-model-picker.png)

- Model and thinking-level pickers for each chat, including discovered Antigravity (ACP) models and modes when `agy` is installed
- Pin favorite models for quick switching (`⌘1`–`⌘9`) and drag to reorder them
- Default model and thinking level for new chats, or a work-hours schedule with separate model and thinking-level settings for work and off-hours
- Dedicated Usage tab in Settings with subscription quota meters for ChatGPT/Codex, Claude (including `claude-bridge`), Grok, and Antigravity, shown automatically for configured accounts

### pi integration

- Manage extensions and skills in Settings → Extensions
- Support for extension UI: prompts (select, confirm, input, editor), notifications, status items, widgets, and window title
- Pi maintenance in Settings → Pi: configure the `pi` path, check for updates, update `pi` and extensions inline, and view “What's New”

### Workspace

- File tree popover: create, rename, and trash files; reveal in Finder; open in Terminal; copy paths and references
- Custom actions: a button in the title bar that runs saved shell commands for the project, with output shown in the chat
- Built-in terminal ([SwiftTerm](https://github.com/migueldeicaza/SwiftTerm)): [fullscreen](images/pig-fullscreen-terminal.png) (`⌥⌘F`), vertical split (`⌘D`) or horizontal split (`⇧⌘D`), with tabs; opens in the chat's project folder

### Appearance

- Nine glow themes: Oxocarbon (default), Finder Blue, Dusk, Seoul256, Nord, Rosé Pine, Tokyo Night Storm, Ayu Light, and GitHub Light
- Customizable interface and code fonts with searchable font pickers
- Adjustable text size (`⌘+` / `⌘−` / `⌘0`)
- Native SwiftUI app for macOS 14+

## Download

Download the Apple silicon app from [Releases](https://github.com/jmcblane/PiG/releases). It isn't notarized, so you may need to allow it in System Settings → Privacy & Security after the first launch attempt.

Check for updates from PiG → Check for Updates…

## Build

```sh
scripts/build-app.sh
open dist/PiG.app
```

Requires macOS 14+ and a Swift toolchain. Add `--clean` for a clean build; optional signing settings are documented in `scripts/build-app.local.env.example`.

If PiG can't find `pi`, set its path in Settings → Pi.

For a separate demo app with fake projects, chats, and an agent:

```sh
scripts/build-demo.sh
open .demo/PiG.app
```

The demo uses its own app preferences and data in `.demo/` (gitignored), without
copying credentials or reading your chat history. Rebuilds preserve demo data;
quit the demo and move `.demo/home` to the Trash to seed fresh chats next time.
Requires Python 3 in addition to the build requirements above.

Third-party licenses are in `THIRD_PARTY_NOTICES.md`.
