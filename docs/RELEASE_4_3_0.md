# Project UAI 4.3.0

December 27, 2026. Roblox client: **4.3.0**. The Cowork bridge stays at **4.2.5**,
the Windows desktop launcher at **4.2.2** and the Android companion at **3.7.2**
(version code 9).

## Long conversations

- **Prompt bar.** Above the chat, see which question you are reading, how far
  through the conversation you are, and step between prompts. Ctrl+Up and
  Ctrl+Down work too.
- **Conversation outline.** Ctrl+Shift+O, Message options or Find a command lists
  every retained prompt with its reply, tool calls and failures. Filter the list
  and choose one to read from there.
- **Formatted while it is written.** Finished paragraphs, lists, tables and code
  appear formatted during a reply and do not move when it ends. Code in progress
  shows its newest lines and a line count.
- **Your place.** A **New** line marks replies that arrived while you were reading
  elsewhere.

## Performance

Measured offline on a 600-message conversation. These are script times in the
LuaJIT test harness, not Roblox frame times.

| Work | 4.2.5 | 4.3.0 |
| --- | --- | --- |
| Scroll event | 2.6 ms | about 0.05 ms |
| Scroll frame | 3.0 ms | about 0.5 ms |
| New reply at the history limit | 0.9 ms | about 0.2 ms |
| Save during a turn | 53 ms | about 6 ms |

Opening a conversation takes about as long as before.

## Look and seasonal themes

The coral identity stays, with a cleaner finish: headers, spacing, corners,
buttons, selection and animations now match across the chat, all eight Code tabs,
Settings, every dialog and the other panels, with less decoration and repeated
text.

Halloween, Christmas, New Year, Valentine's Day, Earth Day, Pride and Peace Day
are rebuilt. Each has its own surfaces, accent, second colour, window outline,
greeting and home-screen icons, with the same text contrast as the standard look.
They follow your local date, or choose one in **Settings > General > Appearance**.

Each season also moves behind the conversation and sidebar:

| Season | Effect |
| --- | --- |
| Christmas | Falling snow |
| Halloween | Ghosts and rising embers |
| New Year | Fireworks |
| Valentine's Day | Rising hearts |
| Earth Day | Falling leaves |
| Pride | Confetti |
| Peace Day | Drifting feathers |

Turn them off with **Settings > General > Seasonal effects**. Reduced motion and
hiding the window stop them too, and phones get fewer pieces.

There are 28 new icons, so Chat, Cowork, Code, Subagents, Providers, Tools, UI mods
and Micro-goals no longer share them.

Code now fills a large or maximised window. Other panels keep your reading width.
Editor search shows its position, with **Match case** and **Whole word** buttons.

## Fixes

- Chat no longer stays hidden behind Code after Code is opened again while it is
  still loading.
- Changing theme or layout twice in quick succession no longer leaves an extra
  window running.
- The model list keeps more room on a landscape phone while the keyboard is open.
- List items that wrap onto a second line no longer crowd the next item.
- Opening a folder from the composer menu opens a conversation in that folder,
  including custom folders and Universal.
- **New file here** starts in the folder you chose, even before that folder has
  been opened.
- Explorer returns to an available root when its saved root no longer exists.
- A closing dialog no longer takes the next click, and quick presses in the
  tutorial are no longer dropped.

Embedding SDK stays **1.1.0**, UI LIB **1.6.0** (archived for new agent work) and
relay protocol `2`.

Reload from the published script to update. [Roblox client](https://raw.githubusercontent.com/Project-Ptolemy/ProjectUAI/main/dist/uai.lua)
