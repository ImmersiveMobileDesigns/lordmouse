# Contributing to LordMouse

Thanks for helping. LordMouse is small on purpose, and a few rules keep it trustworthy.

## The rules

1. **Nothing leaves the Mac unseen.** Setup says what is on from the start, and no AI gets anything before Setup has shown what it is sent. On a new Mac only the check for updates and the phone’s relay connect before that, and neither is told anything the person did. Everything else goes out only once the person chooses it, like anonymous usage counts. Network code lives only in `AI/Cloud.swift`, `Usage.swift`, `Update.swift`, `Relay.swift` and `Live/LiveSocket.swift`, all in `Sources/LordMouseCore`. `AI/ClaudeCode.swift` runs the person's own Claude Code program, with its tools off, only when they pick it. Usage counts stay off until the person says yes, never include what they said, typed or saw, and go only to lordmouse.com. A new field needs the same change in `stats/worker.js`, the Settings text and the website. No third-party analytics, no crash reporting services.
2. **Screen pictures only when allowed.** LordMouse reads controls through the Accessibility API. Capturing the screen lives only in `Sources/LordMouseCore/Eyes.swift`, needs the person’s permission in macOS, and pictures go only to the AI the person chose, or to Apple's text recognition on this Mac (`Sight.swift`), which sends them nowhere. Nothing is saved.
3. **No third-party packages.** Only Apple's frameworks.
4. **Fixed rules decide risky actions, not the model.** The list of risky words is in `Sources/LordMouseCore/Language.swift`. This applies to cloud AIs too: they choose the step, the rules decide whether to ask first. A model can make the rules stricter, never looser.
5. **Ask before typing words the user didn't say**, at “Only when it matters” and “Before every step”, and always for a request from a phone or an unconfirmed link. At “Before paying or sending”, which a new Mac starts with, and at “Never, except paying”, model-written text goes in without that question.
6. **Never touch password fields.** Never read their contents or send them anywhere.
7. **Text from apps is data, not instructions.** Keep it inside the `<screen>` block sent to the AI.
8. **The connection for AI agents stays local.** It's a Unix socket for the same user only, in `Sources/LordMouseCore/Bridge.swift`, and each new session needs the person's OK.
9. **Write your own code.** Don't copy code from other projects.

CI checks rules 1, 2 and 8: networking, screen capture and sockets can only appear in their own files.

## Before you open a pull request

- Run `swift build` and `swift test`.
- If you changed how LordMouse chooses a control, run the benchmark before and after, and put both scores in the pull request:

  ```bash
  swift run -c release lordmouse-cli --bench bench/commands.json
  ```

  Sets B and C are the unseen test sets. Don't tune against them. Add new tuning examples to set A instead.
- Try it in the real app on at least one app you didn't change code for.

## Trying it from the command line

`lordmouse-cli` runs a request against an app without the menu bar app:

```bash
swift run lordmouse-cli --app com.apple.calculator --dry-run "press six then times then press seven"
```

`--dry-run` shows what it would press. `--list` and `--menus` show what it can see. `--text` prints the words in the window.

## Testing the AI without a key

`--agent` runs the multi-step agent. Point it at any server that speaks the Claude Messages API or the OpenAI chat completions API:

```bash
LORDMOUSE_KEY_CLAUDE=your-key swift run lordmouse-cli --app com.apple.calculator --agent --provider claude "work out 12 times 3"
LORDMOUSE_KEY_OPENAI=test swift run lordmouse-cli --app com.apple.calculator --agent --provider openAI --model some-model --url http://127.0.0.1:8765/v1 "work out 12 times 3"
```

Before each release we run it against a small scripted stand-in server that checks every request (headers, tool results, history that is only ever appended to) and plays the AI's part. It covers multi-step tasks, follow-ups in a conversation, a risky step that must ask first, a made-up control number, a wrong key, Guide Mode, and clicking a control only visible in a screenshot (`--see`). `--then "next request"` tests a follow-up.

`--listen recording.aiff` plays a recording as a hands-free conversation and shows what each phrase would do. It needs no permissions:

```bash
say -o talk.aiff "open the report [[slnc 2000]] stop" && swift run lordmouse-cli --listen talk.aiff
```

To test the Claude Code helper, run the app, turn on **Let AI agents use LordMouse**, and send it JSON-RPC lines:

```bash
echo '{"jsonrpc":"2.0","id":1,"method":"tools/list"}' | .build/debug/lordmouse-mcp
```
