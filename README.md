<p align="center">
  <img src="docs/media/hero.gif" width="720" alt="The m_notch island opening under the MacBook notch to show three Claude Code sessions">
</p>

<p align="center">
  <img src="docs/media/logo.png" width="128" alt="The m_notch logo: Mikan, a fluffy ginger cat, under a black notch">
</p>

<h1 align="center">m_notch</h1>

<p align="center">
  Turns your MacBook's notch into a little island for your <b>Claude Code</b> sessions.<br>
  See what every session is doing, answer its questions, and glance at your calendar and music,<br>
  without leaving the code you are writing.
</p>

<p align="center">
  <a href="https://github.com/thanmay-strativ/m-notch-app/releases/latest/download/m_notch.zip"><b>⬇ Download m_notch.zip</b></a>
  &nbsp;·&nbsp; <a href="#install">Install</a>
  &nbsp;·&nbsp; <a href="#settings">Settings</a>
  &nbsp;·&nbsp; <a href="#features">Features</a>
  &nbsp;·&nbsp; <a href="#updates">Updates</a>
  &nbsp;·&nbsp; <a href="#credits">Credits</a>
</p>

---

## What it does

You run Claude Code in a PyCharm or VS Code terminal. Normally, when Claude needs you ("Can I run `npm test`?"), you have to notice it, find the right window and type an answer.

With m_notch, the notch grows into an island that shows the question right away. You click **Allow** (or press **⌥⌘Y**) and go back to what you were doing.

- 👀 **See every session:** which project, what it is doing, how much context it has used.
- ✅ **Answer from the notch:** permissions, questions and plans, with risky commands marked in red.
- 📅 **Calendar:** today's meetings with a Join button.
- 🎵 **Now playing:** Music, Spotify or YouTube in Chrome, with play, pause and seek.
- ⏱ **Terminal commands:** a check or a cross when a long command (tests, builds) finishes.
- 🧰 **Tools:** lock the Mac with KeyLock, record the screen, and get back a text you copied earlier.
- 🐾 **A fluffy cat:** five cats that react to what Claude is doing and go for walks.

## Install

> You need a Mac with Apple silicon (M1 or newer) and macOS 15 Sequoia or newer. A notch is nice but not required: without one, the island sits as a small bar at the top of the screen.

**1. Paste this into Terminal** (open Spotlight with ⌘Space, type *Terminal*, press Return):

```sh
curl -fsSL https://raw.githubusercontent.com/thanmay-strativ/m-notch-app/main/install.sh | sh
```

It downloads the latest version, checks its SHA-256 fingerprint, puts **m_notch** in your Applications folder and opens it. A small notch icon appears in your menu bar.

**2. Click "Connect Claude Code…"** when m_notch says hello. You see the change to `~/.claude/settings.json` before anything is written, and a backup is made.

**That's it.** Start Claude Code in a PyCharm or VS Code terminal and watch the notch.

**Example:** Claude wants to run `rm -rf build`. The island opens with a red card that says "risky: rm -rf". You click **Allow** and Claude carries on.

> If m_notch is not running, Claude is never blocked: the hook fails quietly and Claude asks in the terminal as usual.

<details>
<summary><b>Prefer to download the zip yourself?</b></summary>
<br>

1. Download [m_notch.zip](https://github.com/thanmay-strativ/m-notch-app/releases/latest/download/m_notch.zip) and double-click it.
2. Drag `m_notch.app` into **Applications** (updates can only replace it there).
3. Open it. macOS says it "cannot verify" the app, because m_notch has no paid Apple developer signature. Click **Done**, then **System Settings → Privacy & Security → Open Anyway**. Or run `xattr -dr com.apple.quarantine /Applications/m_notch.app` once.
</details>

<details>
<summary><b>Optional extras</b></summary>
<br>

- **Model, context and plan usage in the island:** Settings → Agents → **Status line relay: Install…**. Your own status line keeps printing the same thing.
- **Claude settings in another folder** (for example with `CLAUDE_CONFIG_DIR`): Settings → Agents → **Settings folder**. Codex has its own folder field.
- **Codex:** Settings → Agents → Codex **Install…**, then run `/hooks` once in Codex and trust the m_notch hook.
- **Calendar, now playing and long terminal commands:** Settings → Extras.
</details>

## Features

### Every session at a glance

Hover the notch to peek, click to open. Each row shows the project, what Claude is doing right now, and a stats line (model, context used, tool calls, uptime). Click a row to jump to that project's window in PyCharm or VS Code.

<p align="center"><img src="docs/media/island-sessions.png" width="720" alt="Open island with three sessions, their status and stats"></p>

### Answer without switching windows

Permission requests, Claude's multiple-choice questions and plans (Approve plan, Keep planning) show as cards. A question you don't want to answer has Skip: Claude carries on with its own judgment. Risky commands (`rm -rf`, `sudo`, `git push --force`, writes to `.env` or outside the project) turn the card red and can only be allowed one at a time (no Always).

<p align="center"><img src="docs/media/island-permission.png" width="720" alt="A permission card asking to run a command, with Allow, Always and Deny buttons"></p>

Changed a file? Click its chip (`views.py +12 -3`) to see the diff, then **Open at line** to jump there in your IDE.

### Small while you work

When you move the pointer away, the island shrinks to a small bar: your buddy on the left, and on the right a check or a cross when a long terminal command ends, or an orange count when requests wait for you. After a few quiet seconds it hides completely.

<p align="center"><img src="docs/media/island-compact.png" width="720" alt="The small island with the cat and session dots"></p>

### Calendar

A calendar tab next to the house icon shows your week. Tap a day to see its meetings, with a red "now" line, a countdown to the next one and a **Join** button for Zoom, Google Meet, Teams and Webex links. It reads the macOS Calendar app, so add your Google or Outlook account there. Turn it on in **Settings → Extras**.

<p align="center"><img src="docs/media/calendar.gif" width="720" alt="Calendar tab switching between days of the week"></p>

### Now playing

Whatever shows in Control Center's "Now Playing" (Music, Spotify, a YouTube video in Chrome, a podcast) appears in a music tab with the artwork, a progress bar you can drag to seek, and previous, play/pause and next. On by default.

<p align="center"><img src="docs/media/music.gif" width="720" alt="Music tab with artwork, a moving progress bar and playback buttons"></p>

### Terminal commands

Install the zsh hook in **Settings → Extras**. When a command that ran 30 seconds or more ends, the island shows it, for example `pytest -x  web-app  failed (exit 1) after 2m 10s`. Editors, ssh, REPLs and commands you stop with Ctrl-C are skipped.

### Tools: lock, record, clipboard

The tab with four squares:

- **Record screen** records the screen you are on. While it runs, the notch shows a red dot and the time; click **Stop recording** there, in the island's top band or in the menu bar menu. The movie goes to the folder you chose in the ⇧⌘5 toolbar. macOS asks once for Screen Recording.
- **Capture…** opens the same toolbar as ⇧⌘5, for screenshots or a part of the screen.
- **Lock Mac** shows up when [KeyLock](#keylock) is installed.
- **Clipboard** keeps the last 20 texts you copied; click one to copy it again. It is off until you turn it on.

<p align="center"><img src="docs/media/tools.png" width="720" alt="The Tools tab with Lock Mac, Record screen, Capture and the clipboard"></p>

#### KeyLock

KeyLock is a separate app that blocks the keyboard and mouse clicks while the screen stays on. With a KeyLock version that knows m_notch, **Lock Mac** locks, and **Unlock…** shows its prompt. m_notch can never unlock by itself: that always takes Touch ID or your password. Clicks are blocked while locked, so usually you just press any key.

While the Mac is locked, a cat leaves the notch, grows big and walks over the whole screen. It hides while the Touch ID prompt is up and goes home when you unlock. Try it without locking: **Settings → Tools → Show it for 20 seconds**. The same page turns it off.

### Pick your buddy

Five fat, fluffy cats of our own: Mikan the ginger tabby, Sumi the tuxedo cat, Miso the siamese kitten, Hana the calico, and Neko, who wears any color you pick. Your cat looks at your pointer, thinks while Claude works, bounces when it needs you and celebrates when it is done. Click it for a random trick (three quick clicks make it dizzy).

Its magic picks itself: on **Auto** the light around the cat changes every minute or so, and each time it leaves the notch or comes home. **Fireflies** drift and blink, **Stardust** circles in pastels, **Moonlight** brings a small moon, **Aurora** waves northern lights, **Blossom** lets cherry petals fall and **Bubbles** rise and pop. Like one best? Pick it, or turn magic **Off**, in **Settings → Appearance** or behind the gear.

**Click the cat** in the open island and it casts a spell, never the same one twice in a row: fireworks, butterflies, a shower of shooting stars, hearts that wind around it, floating in a ring of light, or melting into sparks and flashing back. For example, three quick clicks set off fireworks, hearts and butterflies at once.

**They go for walks.** The cat sits in the notch, types on a tiny laptop while Claude works, waves when Claude needs you, washes and naps. Every few minutes it leaves the notch for a slow stroll along the menu bar (only there; the whole screen is for when [KeyLock](#keylock) has the Mac locked): it toddles, sits, washes, naps, stretches, hops round and comes back in a swirl of light. On a walk the lights stay at home, so your wallpaper stays clean. It never blocks a click, stays out of full-screen apps, and runs home at once when Claude needs you. Rest the pointer on it to pet it. Try **Settings → Appearance → Take a walk**. To stop the walks, turn off **Goes for walks** there, or **Cat goes for walks** in the menu bar menu.

<p align="center"><img src="docs/media/cats.png" width="720" alt="The five cats, and the three kinds of light around them"></p>

<details>
<summary><b>See all 10 outfits</b></summary>
<br>
<p align="center"><img src="docs/media/outfits.png" width="720" alt="Ten outfits: propeller cap, headphones, flower crown, graduation cap, halo, devil horns, antlers, heart glasses, chef hat, ninja headband"></p>

Pick **Auto** and the outfit follows the season: devil horns in October, antlers in December, a flower crown at Easter.
</details>

## Settings

Click the menu bar icon, then **Settings…**. Everything is grouped like System Settings: pick your cat, its magic and its outfit, connect Claude Code and Codex (including a custom settings folder), turn tools and extras on and off, and check for updates. The window is light; **General → Dark settings window** makes it dark.

<p align="center">
  <img src="docs/media/settings-appearance.png" width="49%" alt="Appearance settings: the cat on its stage, and tiles for cats, magic and outfits">
  <img src="docs/media/settings-agents.png" width="49%" alt="Agents settings with the Claude and Codex settings folders and hook status">
</p>

## Keyboard shortcuts

| Keys | What it does |
|---|---|
| ⌥⌘Y | Allow (or Approve plan) |
| ⌥⌘N | Deny (or Keep planning) |
| ⌥⌘A | Always allow |
| ⌥⌘1 to ⌥⌘4 | Pick a question option |
| ⌥⌘M | Open or close the island, any time |

The answer shortcuts only work while a request is waiting, so they never clash with your IDE.

## Updates

m_notch checks GitHub for a new version once a day. When one is out, it asks **Install and Relaunch?**: it downloads the new version, checks its SHA-256 fingerprint, replaces itself and opens again. You can also click **Check for Updates…** in the menu bar, or turn the daily check off in **Settings → About**.

> After an update, macOS may ask again for Accessibility (used to raise the exact project window), Calendars and Screen Recording. That is because the app is signed on this Mac, not with a paid Apple certificate, so every version looks new to macOS. Just allow it again.

## Privacy

Everything stays on your Mac. The hook server only listens on `127.0.0.1` and needs a secret token, now playing is read locally, and the calendar is read from the Calendar app. The clipboard list is off by default, lives only in memory, skips texts that password managers mark as private, and is hidden while the Mac is locked. The only thing m_notch sends out is the daily update check to GitHub.

<details>
<summary><b>Build from source</b></summary>
<br>

You need macOS 15 or newer and the Xcode Command Line Tools (`xcode-select --install`). Full Xcode is not required.

```sh
git clone https://github.com/thanmay-strativ/m-notch-app.git
cd m-notch-app
scripts/dev.sh test   # run the unit tests
scripts/dev.sh app    # build build/m_notch.app, sign it for this Mac and open it
```

To publish a new version (needs the [GitHub CLI](https://cli.github.com) and a clean working tree):

```sh
scripts/release.sh 0.2.0 "What changed, in one line"
```

It sets `VERSION`, commits and tags it, builds the app, and uploads `m_notch.zip` with its `.sha256` file to a GitHub release. Installed copies pick it up within a day.

The design notes, with how each part works, are in [`docs/specs/2026-10-09-m-notch-design.md`](docs/specs/2026-10-09-m-notch-design.md).
</details>

<details>
<summary><b>Manual checks before a release</b></summary>
<br>

These need a real Mac and cannot run as unit tests:

- [ ] Hover the notch to peek, click to open, move away to close.
- [ ] Buttons work on the first click (Allow, Deny, a session row, a diff chip).
- [ ] A real permission prompt in the PyCharm terminal: Allow, Deny and Always from the notch. Answering in the terminal instead closes the card.
- [ ] A Claude question, including a multi-select one: the answer reaches Claude.
- [ ] Plan mode: the plan shows, and Approve plan and Keep planning work.
- [ ] A session in the VS Code Claude panel shows up, and ↗ jumps to VS Code.
- [ ] A diff chip, then "Open at line", opens the file at that line in PyCharm and VS Code.
- [ ] Calendar: real events show with their colors, days and weeks slide smoothly, Join opens the call.
- [ ] Now playing: a YouTube video in Chrome shows up, and pause, next, previous and seeking work.
- [ ] Terminal hook: `sleep 31; false` in a new terminal tab shows a red cross with "failed (exit 1) after 31s".
- [ ] Two screens: move the pointer to the other one with the island small, and right after it was open. It slides up, then drops down there.
- [ ] Tools: record a few seconds on each screen, stop from the notch, and play the movie.
- [ ] KeyLock: Lock Mac locks, the big cat walks, a key press shows Touch ID with no cat over it, and the cat goes home after unlocking.
- [ ] Update: with an older version installed, **Check for Updates…** offers the new one and relaunches into it.
</details>

## Credits

m_notch stands on the shoulders of these open source projects. Thank you!

- **[coucou](https://github.com/Louis-CFM/coucou)** by Louis Raillé: the notch island, its animations and the character engine are ported from coucou, under the MIT License (see [`LICENSES/coucou-MIT.txt`](LICENSES/coucou-MIT.txt)). coucou's own Mochi character, names, icon and sounds are not used: m_notch's cats are its own designs.
- **[mediaremote-adapter](https://github.com/ungive/mediaremote-adapter)** by ungive: the idea of reading "Now Playing" through the system's `/usr/bin/perl`, which still works since macOS 15.4 locked it down.
- **[boring.notch](https://github.com/TheBoredTeam/boring.notch)**: inspiration for putting music and a calendar in the notch.
