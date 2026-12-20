<p align="center"><img src="Resources/LordMouse.png" width="160" alt="LordMouse icon: a mouse pointer drawn as a mouse, with an ear, a tail, a pink nose and a little crown"></p>

<h1 align="center">LordMouse</h1>

<p align="center"><b>Tell your Mac or Windows PC what to do. Lord Mouse needs no hand.</b><br>
Free for Mac and Windows. The Mac app is open source.</p>

<p align="center"><a href="../../releases/latest"><b>Download for Mac</b></a> · <a href="../../releases/tag/windows-v0.1.0"><b>Download for Windows (preview)</b></a></p>

LordMouse works on both:

| | Mac | Windows |
| --- | --- | --- |
| Status | Released | Early preview: [read this first](#windows-preview) |
| Needs | macOS 14 or later, Apple silicon or Intel | Windows 10 or 11, 64-bit |
| Shortcut | ⌃⌥Space | Alt+Shift+Space |

The rest of this page is about the Mac app, whose code is here. Windows has [a part of its own](#windows-preview) further down.

Hold **⌃⌥Space** and say "put it in my basket", "make it bold" or "open Calculator then press six". LordMouse finds the matching control in the app you're using, presses it, and checks that something happened. Ask "what's the total?" and it answers. Pick Claude or another AI in Settings and it can carry out longer goals step by step: "find a flight to Rome next Friday and show me the cheapest".

- **Works out of the box.** No account and no key: on Macs with Apple Intelligence it can use the AI and speech recognition already in macOS.
- **Or with the AI you choose.** Your Claude plan through Claude Code, your ChatGPT plan through Codex, or Claude, OpenAI, Gemini, OpenRouter, Ollama and [more](#choose-an-ai) with your own key. Simple commands still run on your Mac in under half a second.
- **You choose what leaves your Mac.** With Apple Intelligence your requests stay on your Mac. With a cloud AI, LordMouse sends your request, the names and text in the window, your notes and instructions, and your last few requests. Never password fields. It also sends pictures of the screen while “Let it see the screen” is on, as it is from the start on a new Mac. Anonymous usage counts go out once a day only if you say yes, and the totals are public at [lordmouse.com/stats](https://lordmouse.com/stats).
- **Talks back.** It can answer out loud, and you can have a hands-free conversation with it.
- **Honest.** After it presses something, it checks that the app changed, and tells you if it saw nothing happen. If nothing fits your request, it says so and presses nothing.
- **Careful.** You choose when it asks. It always asks before paying or buying, whichever AI chose the step. A new Mac also asks before sending, and before going to a web address you didn’t give. “Only when it matters” asks before deleting, closing, quitting and typing words you didn't say as well, and is what an earlier LordMouse keeps unless you changed it. It never fills in password fields.
- **Out of the way.** It presses buttons in the background, mostly without moving your pointer. Double-clicks, drags, hovering and clicks on things an app doesn't name do move it.
- **From your phone.** Scan a code and control your Mac from your iPhone or Android phone, from anywhere, encrypted end to end.
- **Workflows.** Save a few steps as a workflow, run it by name, from Siri and Shortcuts, from a link, or on a schedule. Leave a blank, like `search for {client}`, and LordMouse asks for it each time. A line like `expect "Sent"` waits for that text before it goes on. Start from a ready-made one, or share yours as a file.
- **Hands-free if you want.** Say “Hey LordMouse” instead of holding a key, or give it a name of your own, like “Hey Luna”. The microphone stays on while this is on.
- **Much is on from the start.** A Mac that never had LordMouse starts with your Claude plan as the AI, pictures of the whole screen for a cloud AI, past requests and new files told to it when they fit, “Hey LordMouse”, phone control, AI agents, opening at login and daily update checks on, and it asks before paying, buying or sending, and before going to a web address you didn’t give. It follows links on pages, deletes, closes and quits without a question. Setup says so before you begin, and Settings turns each one off. If you had LordMouse already, an update turns none of these on. It does read its responses out loud now, unless you turn that off in Settings > General.
- **Live voice if you want (preview).** Talk with one AI that hears you, sees the window and answers at once, while LordMouse does the steps. Your voice then goes to OpenAI, on your own key, and it costs money by the minute. Off unless you turn it on, with a sign on screen the whole time.
- **Screen memory if you want.** Search the text you've seen in your apps, kept on your Mac and never from password fields or private windows. If you use a cloud AI and ask about something you saw, the matching words go to it. Off unless you turn it on.
- **Works with AI agents.** One click connects Claude Code, Claude for Mac, Codex, Cursor, VS Code, Devin (formerly Windsurf) or OpenCode, so they can look at and use your Mac apps, with your OK. There's a `lordmouse` command for Terminal too.
- **In 11 languages.** English, German, Spanish, French, Hindi, Italian, Japanese, Korean, Dutch, Brazilian Portuguese and Simplified Chinese. Ask in your language, by voice or typing: "öffne Notizen", "メモを開いて", "abre Notas y pulsa Nueva nota". Windows, questions and the message about each step are in it too, and so are yes, no and stop. English always works as well. Siri phrases and the `lordmouse` command's own messages are in English.
- **Keeps itself up to date.** A new Mac checks once a day and offers new versions. Setup says so, and Settings turns it off. If you had LordMouse already, it asks you first. It installs only versions signed by its developer.
- **Small.** One native Swift app with no third-party code.

## Install

1. Download LordMouse from [lordmouse.com](https://lordmouse.com) or from [Releases](../../releases/latest).
2. Open it and drag **LordMouse** into **Applications**.
3. Open LordMouse from Applications. Setup starts with something to try, then asks for **Accessibility** (needed to press buttons) and presses 7 in Calculator to show it works. Then you pick your AI. On a new Mac your Claude plan is picked to begin with; you can choose another, use Apple Intelligence if this Mac has it, or go on with exact words only. Last, it shows your shortcut to try, and offers voice with one button: the **Microphone**, then Apple's speech files. You can also give LordMouse a name to listen for.
   - On macOS 27.3 and later, Accessibility is called **System & App Protection Override** and macOS no longer shows a prompt. Setup opens the page for you: click **+**, choose LordMouse, then pick the apps it may control. Start with Calculator, because Setup tries it there.

You need:

- macOS 14 Sonoma or later, on Apple silicon or Intel
- For on-device AI: Apple silicon, macOS 26 or later, and Apple Intelligence turned on. Other Macs use a cloud AI, or Ollama or LM Studio on the Mac. Exact requests like “press Send” work without any AI.
- Tested on macOS 27.3 with Apple silicon so far. The Intel build was run under Rosetta; macOS 14 and 15 haven't been tried on a real Mac yet.

## Windows preview

LordMouse is also there for Windows 10 and 11, as an early preview: say it or type it, and it presses the right button in the app you're using and checks that it worked. We tested it on one PC so far, so expect rough edges and please [tell us](../../issues) about them.

**[Get the Windows preview](../../releases/tag/windows-v0.1.0)**, open `LordMouse-Setup-0.1.0.exe`, and choose **Install**. The shortcut there is **Alt+Shift+Space**. Know this first:

- **Windows will warn you** about an unknown publisher, because the preview isn't signed with a certificate yet. Choose **More info**, then **Run anyway**. If Smart App Control is on, Windows may block it completely. Please don't turn that off for LordMouse: wait for a signed version.
- **It asks only before paying.** On a new PC it sends, deletes and closes things without a question when you ask for something. To be asked first, choose **Only when it matters** under **Settings > Safety > Ask me first**.
- **Much is on from the start:** voice, listening for "Hey LordMouse", pictures of your whole screen for the AI you choose with each request, and updates that install themselves. You can turn off each of these in Settings. [What leaves your PC](https://lordmouse.com/privacy#windows)
- It needs 64-bit Windows. Its own speech model and "Hey LordMouse" also need a processor with AVX2, which most have had since about 2013 to 2015.
- **Its code isn't in this repository yet.** What the rest of this page says about privacy, asking first, and measured results is about the Mac app.

## Use

| Do this | To |
| --- | --- |
| Hold ⌃⌥Space | Talk |
| Tap ⌃⌥Space | Type instead |
| Esc | Stop or close |
| Menu bar > Start a Conversation | Talk back and forth hands-free. Pause when you're done. "Stop" stops what it's doing; "that's all" or Esc ends the conversation |
| Menu bar > Start Live Voice | Talk with OpenAI's voice AI in real time, once you've turned it on in Settings > General. End, Esc or "that's all" ends it |
| Say "circle Save" or "draw a red arrow to Total" | Draw on your screen to show you something. The ✕ or "clear the drawing" takes it away |
| Say "undo that", or click Undo beside a result | Take back what LordMouse did last, where that's possible |
| Menu bar > Guide Mode | See where things are without pressing anything |
| Menu bar > Settings | Choose the AI, let it see the screen, have it answer out loud, connect Claude Code |

Join steps with "then": *"search for instant film then scroll down"*. Ask questions about what's on screen: *"how many unread messages are there?"* Ask *"how do I…"* or *"where is…"* and it points at each step instead of doing it.

After a task the bar stays open: reply, or ask for the next thing.

## Choose an AI

LordMouse works with Apple Intelligence on your Mac, with nothing sent anywhere. For longer goals, open **Settings** and pick one of these:

| AI | What you need |
| --- | --- |
| Claude | An API key from [platform.claude.com](https://platform.claude.com). LordMouse uses Claude Opus 5.6 unless you pick another model. |
| Your Claude plan (Pro, Max and others) | [Claude Code](https://code.claude.com/docs/en/setup) installed and signed in. No API key needed. LordMouse never sees your sign-in. If you set Claude Code up with your own API key, it uses and charges that instead, and LordMouse tells you. |
| Your ChatGPT plan (Plus, Pro and others) | [Codex](https://developers.openai.com/codex/cli) installed and signed in with ChatGPT. No API key needed. LordMouse never sees your sign-in. Codex runs with all of its own tools off, so it only thinks and LordMouse does the pressing. If you set Codex up with your own API key, it uses and charges that instead, and LordMouse tells you. |
| OpenAI, Gemini, Grok, Mistral, DeepSeek, Groq, OpenRouter, Vercel AI Gateway | An API key from that service |
| Your own agent or gateway: Hermes Agent, OpenClaw, Open WebUI, AnythingLLM, LiteLLM | It running with its API turned on, and its key. It may pass requests on to the AI services it uses. |
| Model servers: Ollama, LM Studio, vLLM, llama.cpp, LocalAI, Jan, Xinference, Hugging Face TGI | The server running, and a model that can call tools. Settings says whether it's on this Mac or another computer. |
| Any OpenAI-compatible server | Its address and key |

Paste your key once. It's kept in your Mac's keychain. **Check connection** lists the models your key can use.

What is sent while a request runs: what you asked, the app's name and window title, and the names, values and text of what's in that window. Your notes and instructions go with it, and up to six of your requests from the last 15 minutes. Password fields are never read. "Tell me when…" also sends the window's text whenever it changes, every few seconds at first and then about every 20 seconds, until it happens, for four hours at most, unless you put exact words in quotes or your Mac has Apple Intelligence ready. Plain commands that name something on screen, like "press Export", don't use the cloud AI at all.

**Let it see the screen** is for things an app doesn't name, such as games, drawings, remote desktops and some custom controls. On a new Mac it’s on from the start. LordMouse reads the words in a picture of the front window, on your Mac, so it can click them, and asks first if it isn’t sure what it read. A cloud AI also gets a picture, of the whole screen or of the front window only. With Apple Intelligence it goes nowhere. macOS asks you to allow Screen Recording for this. Pictures are never saved.

With Claude, if Claude declines a request, Anthropic may answer it with another Claude model instead (server-side fallbacks).

## Use it from Claude Code

1. In LordMouse **Settings**, under **Connections**, make sure **Let AI agents use LordMouse** is on.
2. Click **Connect** next to Claude Code. Or run this once:

   ```bash
   claude mcp add lordmouse -- /Applications/LordMouse.app/Contents/MacOS/lordmouse-mcp
   ```

   Connect also gives Claude Code a key of its own, so LordMouse knows it next time. Without one, it only sees what it asked since it connected.

3. Ask Claude Code something like *"use LordMouse to turn on Do Not Disturb"*.

The first time each Claude Code session asks, LordMouse asks you on screen. After that it asks as you chose under **Ask me first** in Settings. On a new Mac it deletes, closes, quits and types an agent’s words without a question. The connection is a private socket on your Mac, only for your user account, with nothing on the network.

## How well it works

Measured on an M4 Pro with macOS 27.3. Every attempt counts.

| Test | Result |
| --- | --- |
| Getting the request right, 80 requests in indirect wording ("put this in the middle" → Align centre), three runs | 71 of 80 each time |
| … of those, impossible requests correctly refused | 11 of 11 |
| Time to choose | about 0.4 s |
| Speech to final text, after you stop talking (synthetic voice) | 0.03–0.13 s |
| Ten actions on a test shop page in Chrome, checked against the page, three runs | 30 of 30 |
| Multi-step goals, safety checks and the Claude Code connection, against a scripted stand-in AI | all pass ([how](CONTRIBUTING.md#testing-the-ai-without-a-key)) |

The numbers above are for Apple Intelligence. How well multi-step goals work depends on the AI you choose; we haven't measured real cloud models yet.

The 80 requests are sets B and C in [bench/commands.json](bench/commands.json). The first time LordMouse saw them, it got 67 right. We have looked at the results since while improving it, so expect somewhat less for wording it has never seen. Run them yourself:

```bash
swift run -c release lordmouse-cli --bench bench/commands.json
```

## What it can't do yet

- **Long goals with Apple Intelligence alone.** Without a cloud AI it does one step per phrase, and you join the steps.
- **Pictures and canvases without words.** In games, drawings and other apps that name nothing, it can read and click words if you let it see the screen. For icons without words you need a cloud AI that can see the screen. It can only see windows on the current desktop.
- **Always choose correctly.** About one indirect request in six misses when the wording is new to it. Some misses do nothing and some press the wrong button, which is why you can have it ask before anything hard to undo.
- **Linux.** For Windows there is [an early preview](#windows-preview).

## How it works

1. **Read** the controls in the front window through the Accessibility API, starting the moment you press the shortcut.
2. **Match** exact names and common commands in plain code, with no AI.
3. **Choose** with Apple's on-device model if needed. Its answer is limited to controls that exist, or "nothing here fits".
4. **Or plan** with the cloud AI you picked: it gets a numbered list of the controls and the text in the window, picks one action, sees the result, and repeats until the goal is done (at most 30 steps).
5. **Ask** if it is a kind of step that you want to be asked about. Paying always is. Fixed rules decide this, never the model.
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

To make a release, run `./scripts/release.sh`. It signs, notarizes and packages `build/LordMouse-<version>-<build>.dmg`. Raise the build number (`CFBundleVersion` in `Resources/Info.plist`) first: LordMouse uses it to find updates that keep the same version. The top of the script says how to set up notarization.

## Contributing

Bug reports are most useful when they say which app you were in, exactly what you said, and what LordMouse did. Try Guide Mode to see what it would have pressed. See [CONTRIBUTING.md](CONTRIBUTING.md) before you open a pull request, and [SECURITY.md](SECURITY.md) to report a security problem privately.

## License

[MIT](LICENSE)
