# Changelog

## Unreleased

> **Please test on a Mac before this goes live.** These changes were written on Windows and have not been built or run on a Mac yet. Before making a release with `scripts/release.sh`:
>
> 1. Run `swift build` and `swift test`; CI does this too, but check it passed.
> 2. Try each of these in the built app:
>    - "press option shift command backspace" in Finder asks first (it empties the Trash).
>    - "press return" in Messages asks; in a search box it doesn't.
>    - Start a cloud AI task that will ask before Send, turn on Guide Mode partway, and check the question still appears.
>    - Ask the AI to do something on a web page that says to open another website: it asks before opening it.
>    - With 1Password in front, "open Settings" does nothing.
>    - With "Let it see the screen" on, an AI click on a drawing or canvas asks first, and still lands in the right place when the LordMouse panel overlaps that spot.

- Asks first more reliably. Shortcuts are checked however their keys are written, and Return, ⌘Return and Mail's ⇧⌘D ask before sending on every path, whether you, a cloud AI, your phone or an agent asked.
- Asks before opening a website you didn't name, starting an email to someone you didn't name, or clicking a spot on screen it can't identify.
- Turning on Guide Mode while a request runs no longer approves that request's steps.
- Never presses anything in an app you blocked, even when the request starts with "open".
- Text in apps and websites can no longer pose as your own words to the AI, and the AI can't type text one key at a time to skip the check on words you didn't say.

## 0.1.0 — first preview

- Hold ⌃⌥Space to talk, or tap it to type. Esc stops.
- Presses buttons, menu items, tabs and links in the app in front, in the background, without moving your pointer.
- Joins steps with "then", for example "open Calculator then press six".
- Scrolls to find controls that are out of view, then scrolls back.
- Answers questions about what's on screen, like "what's the total?".
- Says "done" only after it sees the app change.
- Asks before sending, deleting, paying, quitting and similar. Never types into password fields, and asks before typing words you didn't say.
- Guide Mode shows where things are without pressing them.
- Works with Apple Intelligence and Apple's speech recognition on your Mac, with nothing you say or see sent anywhere.
- **Choose your AI** in Settings: Claude, OpenAI, Gemini, OpenRouter, Ollama or any OpenAI-compatible server, with your own key, kept in the keychain. Plain commands still run on the Mac without it.
- **Multi-step goals** with a cloud AI: it looks, acts, checks the result and carries on until the goal is done, for up to 30 steps. Risky steps ask first, whichever AI chose them.
- **Talks back**: answers out loud if you like, and a hands-free conversation mode. Say "stop" or press Esc to end.
- **Sees the screen** (optional, off by default): lets a cloud AI see the front window to use things apps don't name, and click by position. Pictures are never saved.
- **Works with Claude Code** through `lordmouse-mcp`, off by default. LordMouse asks you before each new session.
- Setup handles macOS 27.3's System & App Protection Override, where you choose which apps LordMouse may control.
- **Control it from your phone** (off by default): scan a code on your Mac and use LordMouse Remote on iPhone or Android, from anywhere. Encrypted end to end, each phone approved on the Mac, and risky steps ask on the phone.
- **AI agents**: one click connects Claude Code, Claude for Mac, Codex, Cursor, VS Code, Windsurf or OpenCode. Agents can look, do, wait for something, check status, stop and read their history. A `lordmouse` command for Terminal does the same.
- **Workflows**: save steps as a workflow, from History or Settings, and run it by name, from Siri and Shortcuts, from a `lordmouse://` link, or on a schedule.
- **More AIs**: Claude, OpenAI, Gemini, Grok, Mistral, DeepSeek, Groq, OpenRouter, Vercel AI Gateway, Ollama, LM Studio or any OpenAI-compatible server. Choose how hard it thinks, set a spending cap, and pick a backup AI.
- **More control while it works**: pause, change the plan mid-task, queue the next request, and it pauses when you touch the mouse. Choose when it asks first, and which apps and sites are off limits. Password managers are off limits from the start.
- **More ways to point**: "show numbers" labels every control so you can say "number 5". Ask about an area you drag out. Right-click, double-click, drag, copy and paste.
- **Watch for something**: "tell me when the upload finishes" notifies you, and can say it out loud.
- **"Hey LordMouse"** (off by default): say the wake phrase instead of holding a key.
- **Screen memory** (off by default): search the text you've seen in your apps. It's kept on your Mac only, never from password fields or private windows, and deleted after the days you choose.
- **History and memory**: see what it did, with the cost of cloud requests, and tell it things to remember.
- Listens in your language, with a choice of voice and speed for answers. Change the shortcut, the bar's size and screen, show where it clicks, or show it in the Dock.
- **In your language**: windows, menus and alerts in English, German, Spanish, French, Hindi, Italian, Japanese, Korean, Dutch, Brazilian Portuguese and Simplified Chinese. Step messages, results and built-in commands like "stop" and "open Safari" are still in English.
- **Stray clicks can't say yes**: "Do it" stays off until the pointer moves, so a click meant for something under the bar can't approve a risky step.
- **Updates itself**: checks once a day and installs only versions signed by its developer.
- Runs on **macOS 14 Sonoma or later, on Apple silicon and Intel**. Apple Intelligence needs Apple silicon and macOS 26; other Macs use a cloud AI, Ollama or LM Studio.
- **Help LordMouse grow** (optional, off until you say yes): sends anonymous usage counts once a day. Settings shows exactly what's sent. Downloads, visits and usage are public at [lordmouse.com/stats](https://lordmouse.com/stats).
