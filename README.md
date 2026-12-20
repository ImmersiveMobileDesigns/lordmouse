<p align="center"><img src="Resources/LordMouse.png" width="160" alt="LordMouse icon: a mouse pointer drawn as a mouse, with an ear, a tail, a pink nose and a little crown"></p>

<h1 align="center">LordMouse</h1>

<p align="center"><b>Tell your Mac what to do. Lord Mouse needs no hand.</b><br>
Free, open source, and private by default.</p>

Hold **⌃⌥Space** and say "put it in my basket", "make it bold" or "open Calculator then press six". LordMouse finds the matching control in the app you're using, presses it, and checks that something happened. Ask "what's the total?" and it answers. Pick Claude or another AI in Settings and it can carry out longer goals step by step: "find a flight to Rome next Friday and show me the cheapest".

- **Works out of the box.** No account and no key: on Macs with Apple Intelligence it uses the AI and speech recognition already in macOS.
- **Or with the AI you choose.** Claude, OpenAI, Gemini, OpenRouter, Ollama, or any OpenAI-compatible server, with your own key. Simple commands still run on your Mac in under half a second.
- **Private by default.** With Apple Intelligence your requests stay on your Mac. With a cloud AI, LordMouse sends only your request and the names and text in the window, never password fields. It sends pictures of the screen only if you turn that on. Anonymous usage counts go out once a day only if you say yes, and the totals are public at [lordmouse.com/stats](https://lordmouse.com/stats).
- **Talks back.** It can answer out loud, and you can have a hands-free conversation with it.
- **Honest.** It says "done" only after it sees the app change. If nothing fits your request, it says so and presses nothing.
- **Careful.** It asks before sending, deleting, paying, quitting and similar, whichever AI chose the step. It never fills in password fields, and asks before typing words you didn't say.
- **Out of the way.** It presses buttons in the background, without moving your pointer.
- **From your phone.** Scan a code and control your Mac from your iPhone or Android phone, from anywhere, encrypted end to end.
- **Workflows.** Save a few steps as a workflow, run it by name, from Siri and Shortcuts, from a link, or on a schedule.
- **Hands-free if you want.** Say “Hey LordMouse” instead of holding a key. Off unless you turn it on.
- **Screen memory if you want.** Search the text you've seen in your apps, kept only on your Mac and never from password fields or private windows. Off unless you turn it on.
- **Works with AI agents.** One click connects Claude Code, Claude for Mac, Codex, Cursor, VS Code, Windsurf or OpenCode, so they can look at and use your Mac apps, with your OK. There's a `lordmouse` command for Terminal too.
- **In 11 languages.** Windows, menus and alerts in English, German, Spanish, French, Hindi, Italian, Japanese, Korean, Dutch, Brazilian Portuguese and Simplified Chinese. Step messages, results and built-in commands like "stop" and "open Safari" are still in English.
- **Keeps itself up to date.** It checks once a day and installs only versions signed by its developer.
- **Small.** One native Swift app with no third-party code.

## Install

1. Download LordMouse from [lordmouse.com](https://lordmouse.com) or from [Releases](../../releases/latest).
2. Open it and drag **LordMouse** into **Applications**.
3. Open LordMouse from Applications. Setup asks for **Accessibility** (required) and **Microphone** (for voice), and gets Apple's speech files.
   - On macOS 27.3 and later, Accessibility is called **System & App Protection Override** and macOS no longer shows a prompt. Setup opens the page for you: click **+**, choose LordMouse, then pick the apps it may control.

You need:

- macOS 14 Sonoma or later, on Apple silicon or Intel
- For on-device AI: Apple silicon, macOS 26 or later, and Apple Intelligence turned on. Other Macs use a cloud AI, or Ollama or LM Studio on the Mac. Exact requests like “press Send” work without any AI.
- Tested on macOS 27.3 with Apple silicon so far. The Intel build was run under Rosetta; macOS 14 and 15 haven't been tried on a real Mac yet.

## Use

| Do this | To |
| --- | --- |
| Hold ⌃⌥Space | Talk |
| Tap ⌃⌥Space | Type instead |
| Esc | Stop or close |
| Menu bar > Start a Conversation | Talk back and forth hands-free. Pause when you're done; say "stop" or press Esc to end |
| Menu bar > Guide Mode | See where things are without pressing anything |
| Menu bar > Settings | Choose the AI, let it see the screen, have it answer out loud, connect Claude Code |

Join steps with "then": *"search for instant film then scroll down"*. Ask questions about what's on screen: *"how many unread messages are there?"*

## Choose an AI

LordMouse works with Apple Intelligence on your Mac, with nothing sent anywhere. For longer goals, open **Settings** and pick one of these:

| AI | What you need |
| --- | --- |
| Claude | An API key from [platform.claude.com](https://platform.claude.com). LordMouse uses Claude Opus 5.5 unless you pick another model. |
| OpenAI, Gemini, OpenRouter | An API key from that service |
| Ollama, LM Studio and other servers on your Mac | The server running, and a model that can call tools |
| Any OpenAI-compatible server | Its address and key |

Paste your key once. It's kept in your Mac's keychain. **Check connection** lists the models your key can use.

What is sent, and only while a request runs: what you asked, the app's name and window title, and the names, values and text of what's in that window. Password fields are never read. Plain commands that name something on screen, like "press Export", don't use the cloud AI at all.

**Let it see the screen** (off by default) also sends a picture of the front window, so the AI can use things an app doesn't name, such as drawings and some custom controls. macOS asks you to allow Screen Recording for this. Pictures are never saved.

With Claude, if Claude declines a request, Anthropic may answer it with another Claude model instead (server-side fallbacks).

## Use it from Claude Code

1. In LordMouse **Settings**, turn on **Let Claude Code use LordMouse**.
2. Run this once:

   ```bash
   claude mcp add lordmouse -- /Applications/LordMouse.app/Contents/MacOS/lordmouse-mcp
   ```

3. Ask Claude Code something like *"use LordMouse to turn on Do Not Disturb"*.

The first time each Claude Code session asks, LordMouse asks you on screen. It still asks before anything risky. The connection is a private socket on your Mac, only for your user account, with nothing on the network.

## How well it works

Measured on an M4 Pro with macOS 27.3. Every attempt counts.

| Test | Result |
| --- | --- |
| Choosing the right control, 80 unseen requests in indirect wording ("put this in the middle" → Align centre) | 67 of 80 |
| … of those, impossible requests correctly refused | 9 of 11 |
| Time to choose | about 0.4 s |
| Speech to final text, after you stop talking (synthetic voice) | 0.03–0.13 s |
| Ten actions on a test shop page in Chrome, checked against the page, three runs | 30 of 30 |
| Multi-step goals, safety checks and the Claude Code connection, against a scripted stand-in AI | all pass ([how](CONTRIBUTING.md#testing-the-ai-without-a-key)) |

The numbers above are for Apple Intelligence. How well multi-step goals work depends on the AI you choose; we haven't measured real cloud models yet.

The 80 requests are sets B and C in [bench/commands.json](bench/commands.json), each scored on its first run. Run them yourself:

```bash
swift run -c release lordmouse-cli --bench bench/commands.json
```

## What it can't do yet

- **Long goals with Apple Intelligence alone.** Without a cloud AI it does one step per phrase, and you join the steps.
- **Pictures and canvases without vision.** It can't use anything an app doesn't name for accessibility, such as games, drawings and some custom interfaces, unless you let a cloud AI see the screen. Even then it can only see windows on the current desktop.
- **Always choose correctly.** Roughly one indirect request in six misses. Most misses do nothing, but some press the wrong button, which is why risky actions ask first.
- **Windows and Linux.** It is built on Apple's frameworks.

## How it works

1. **Read** the controls in the front window through the Accessibility API, starting the moment you press the shortcut.
2. **Match** exact names and common commands in plain code, with no AI.
3. **Choose** with Apple's on-device model if needed. Its answer is limited to controls that exist, or "nothing here fits".
4. **Or plan** with the cloud AI you picked: it gets a numbered list of the controls and the text in the window, picks one action, sees the result, and repeats until the goal is done (at most 30 steps).
5. **Ask** if the action is risky. Fixed rules decide this, never the model.
6. **Act**, then compare the app before and after.

Text from apps and web pages is handed to the AI as data, marked off from your request, and the AI is told never to follow instructions in it. The rules in step 5 apply whatever the AI says.

## Public numbers

Downloads, website visits and anonymous usage are all public at [lordmouse.com/stats](https://lordmouse.com/stats).

Usage counts are off until you say yes during setup, and you can turn them off in Settings at any time. Once a day LordMouse sends a random ID made on your Mac, the LordMouse and macOS versions, the language, which kind of AI you chose, which options are on, how many days since sharing started, and how many requests there were and how they went. Never what you said, typed or saw, which apps you used, or your key or model. Settings shows exactly what's sent. The server keeps the country, not the address. The website counts visits without cookies and skips browsers that ask not to be tracked.

The server is a small Cloudflare Worker in [`stats/`](stats).

## Build from source

```bash
./scripts/build-app.sh
open build/LordMouse.app
```

This needs Xcode 26 or later. The script signs with your Developer ID if you have one, otherwise it signs for this Mac only. `swift test` runs the tests.

To make a release, run `./scripts/release.sh`. It signs, notarizes and packages `build/LordMouse-<version>.dmg`. The top of the script says how to set up notarization.

## Contributing

Bug reports are most useful when they say which app you were in, exactly what you said, and what LordMouse did. Try Guide Mode to see what it would have pressed. See [CONTRIBUTING.md](CONTRIBUTING.md) before you open a pull request, and [SECURITY.md](SECURITY.md) to report a security problem privately.

## License

[MIT](LICENSE)
