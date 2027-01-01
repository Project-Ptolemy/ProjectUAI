# Changelog

## UI LIB 1.12.0 - January 1, 2027

- `Tree` shows nested items, draws only the rows in view and can load a branch when it opens.
- `History = true` lets players undo and redo settings with Ctrl+Z and Ctrl+Y.
- `window:Command` adds actions that the finder runs by name.
- New example: an explorer for live instances.
- Fixed: icons in a list that scrolls inside a page stay within the page's edge too.
- The client now embeds the 1.12.0 guide, so agents can use everything since 1.8.0.

## UI LIB 1.11.0 - January 1, 2027

- `CodeInput` is a code editor with line numbers, colors and a syntax check that marks the
  line with the mistake.
- `SortList` is a list that drags into order, by mouse, touch or keys.
- `VectorInput` edits a Vector3 or Vector2 with one field per axis.
- New example: a script pad that runs what you write.

## UI LIB 1.10.1 - January 1, 2027

- Fixed: arrows, check marks and chart lines no longer show past the edge of a scrolled page.

## UI LIB 1.10.0 - January 1, 2027

- `Stats` shows up to eight headline numbers as tiles.
- `window:KeybindList()` lists the keys that work right now above the game and lights up
  the ones that are on.
- A section heading can carry one action, such as Reset.

## UI LIB 1.9.0 - January 1, 2027

Less code for what most scripts need. Only the script UI library changed.

- `PlayerDropdown` lists the players in the server with headshots and keeps itself current.
  A player joining does not close an open menu.
- `section:ProfileManager()` adds Load, Save as and Delete for named profiles.
- Table rows can have their own menu of actions.
- Buttons and grouped actions can ask first with `Confirm`.
- A notification can be updated in place and show progress.

## UI LIB 1.8.0 - January 1, 2027

Only the script UI library changed.

- New controls: `Table` with sortable columns, search and paging; `Chart` for a live line or
  bars; `Log` for timestamped events; `RangeSlider` with two thumbs.
- Pages can have two columns. They stack by themselves when there is no room.
- Tabs can gather under group headings and show a badge.
- `DependsOn` shows or enables a control or section by the values of others, and follows
  loaded profiles too.
- `window:AutoSave(name)` restores one profile and keeps it saved. A value that no longer
  exists is skipped instead of refusing the whole profile.
- `Finder = true` adds a search across every tab, also on Ctrl+F.
- `window:Prompt` asks for one value and `window:Ask` waits for a yes or no.
- `OnVisibilityChanged`, `OnTabChanged` and `GetState` report what the window is doing.
- A keybind can flip a toggle with `Toggles`, and the HUD can sit in other places.
- Wide lists show their search field beside the title, which leaves room for another row
  on phones.
- Windows with many controls open about three times faster, and changing one control no
  longer repaints the rest.
- Fixed: a tab shown after every tab had been hidden did not open.

## 4.3.7 - Built to last

December 31, 2026. Roblox client, Cowork bridge, Windows desktop app and Android
companion: **4.3.7** (Android version code 12). UI LIB is **1.7.1**, embedding
SDK **1.1.0**, relay protocol `2`.

### Roblox client

- The interface can be read in 14 more languages. The first start asks which one, and
  Settings changes it. Text without a translation stays in English.
- The Subagents page and its details window are rebuilt. Running and finished work are
  listed apart, a whole row opens its details, reports keep their formatting, and a
  failed task can be tried again from there.
- Any number of subagents can run at once. The old limit of 12 is gone; Settings can
  still set one.
- Agents have a full method for making scripts: survey the game, prove one action, build
  on a tested skeleton where only one feature at a time moves the character and a broken
  one does not stop the others, then operate the finished window themselves and repair what
  does not work. When something cannot be read or tried they take the next best route and
  say so.
- `scripting_docs` has four new sections: `learning_a_game`, `reliable_scripts`,
  `script_recipes` with 17 tested parts such as quests, purchases, travel, marks and saved
  settings, and `script_review`. One read now returns a whole section.
- Checking, running or analyzing a script lists likely faults with their lines, such as a
  helper used before it exists or two loops that both move the character. The list is
  advice: every script still compiles and runs as before.
- New theme: Pitch, pure black and white.
- Eight new seasonal themes: Lunar New Year, St Patrick's Day, Easter, Diwali, Spring,
  Summer, Autumn and Winter. All fifteen now have a landscape, a hanging string on the
  home page, richer colours and livelier weather.
- Tool calls in the chat show their target in code type, how long they took, and a quiet
  highlight while they run.
- The message box grows one line at a time, keeps Send in view and goes back to one line.
- A failed interface rebuild is tried again, and the launcher reopens a window that
  could not be shown.
- `run_luau` refuses a hook whose original is still nil when the hook runs.

### Fixes since the first 4.3.7 build

- Conversation search shows the matching words in its preview when the message joins
  them with a hyphen, an underscore or several spaces.
- A problem report also removes a display name in any script or with symbols, and the
  whole Windows account folder when its name has a space.
- The log no longer rewrites words such as `task-manager` or `disk-usage` as if they
  held an API key.
- Code fenced on a single line no longer turns the rest of a reply into a code block,
  and a link keeps brackets that are part of its address.
- Setting a position, size or colour from an incomplete value is refused with a reason
  instead of filling the missing parts with zero, and a plain list such as `[0, 10, 0]`
  works.
- Adding keypoints to a number or colour sequence in Coding places each one in the widest
  gap on the existing curve. Adding two used to make Apply refuse.
- Agents can find, read and press script windows on executors that keep them outside
  CoreGui, and reading all interface text no longer returns UAI's own chat.
- In a narrow card, such as a provider's connection details, each value now sits right
  under its label.
- In Settings the close button lines up with the search field, status values start with a
  capital letter, and Infinite Yield no longer repeats its mode.
- Agents can set gradients, particle curves and image slices from plain text, and walking
  to a point above or below reachable ground stops early and says how far off it is.
- Quiz scores are listed highest first, and a started quiz or auto-reply names its limit
  in questions or replies instead of messages.
- A chat agent's reply that is too long for one message ends on a whole word.
- When Gemini returns a broken tool call and nothing else, the request is sent once more
  instead of ending the turn.
- When a provider's server is down or its address is wrong, the error says so instead of
  suggesting that the client's identity was refused.
- Typing `/` lists every command: the list scrolls by touch, wheel or arrow keys instead
  of stopping at the seventh. On the home page it no longer covers the window's header,
  and the chosen row is highlighted.
- The conversation outline shows replies as plain text, without Markdown marks.
- Every built-in tool step has its own wording in a conversation, such as "Edited a script
  tab" instead of "Used code edit".
- Counts of one read correctly when clearing queued messages, deleting objects, rotating
  keys and checking a draft.
- A skill whose title has a colon or a slash installs from GitHub, and a description that starts
  with a quotation mark keeps it.
- An API key pasted with quotes, `Bearer` or a name such as `OPENAI_API_KEY=` around it is
  saved as the key alone.
- A table in a reply gives a short column only the width of its text, so more tables fit a phone
  without scrolling sideways.
- Ctrl+Shift+N starts a new conversation, and Logs has **Problems only** for failed requests,
  warnings and errors.
- Conversations and messages from long ago show their year, and setting the device's clock back
  no longer holds up saving.
- Sent messages sit in a closer bubble: less space around the words, and none left over when a
  short message was measured wider than it is drawn.
- When an OpenAI model declines in writing, its words are shown instead of "empty completion".
- **Maximum request wait** now covers Gemini, and a blank text block in an earlier Claude reply no
  longer makes the next request fail.
- UI library: `Reset` keeps working after `SetOptions` removes a control's default, and stepping
  down from a maximum between two steps no longer skips one.
- On a phone, a long tab name such as **Commands** is no longer cut while its neighbours have room,
  **New** in the code workspace becomes a plus instead of half a word, and the model name beside
  Send gets the space of the context percentage when it does not fit.
- Dialogs no longer leave a blank band between their heading and first control. **Find in conversation**
  and **Conversation outline** give the space of their bottom bar to the results; **Search older** and
  **Show older** now sit under them, and only while there is more. On **Infinite Yield**, the load button
  sits beside the state, which leaves more of a phone screen for the commands.
- When a provider asks for a longer wait than the request has left, its own message appears at once.
  Before, the request slept until its deadline and then reported only that.
- A conversation that grew too long for Gemini, Grok, Mistral, Kimi, Qwen, Bedrock or a local llama.cpp
  server is now shortened and sent again by itself. Their wording was not recognised, so the turn
  stopped. This also works when the provider does not say how long is too long.
- When only the reply is too large for the room a Claude prompt leaves, UAI asks once for the reply that
  fits. It used to save a smaller reply limit for every later turn.
- With **Unlimited tool calls** on, a model stuck on one identical call is stopped after eight in a row.
  Each repeat was already refused, but the turn went on and kept spending tokens.
- A subagent that never reached a provider, ran out of time or got no answer is marked **Failed**, with its
  problem and a retry button. It was marked done, and the main agent read the error as its report.
- After a restart the client reopens the conversation you last worked in, not the one you pinned.
- Usage history no longer grows with every conversation ever made. The file is rewritten after each request, so
  long-time users paid for it in small stutters.
- `web_read` can list a page's links with their full addresses, from the page it already has, so the agent can go
  from an index to the page it needs.
- `web_search` tries DuckDuckGo's light page when the full one answers with nothing.
- A tool option written in another letter case, such as `get` for `GET`, is accepted instead of costing a turn.
- On a phone, the notice about setting up a provider is one row and leaves the conversation more room.
- The line that shows what the agent is doing no longer sits on a filled band across the whole conversation.
- Searching memories, skills, UI mods, evidence, earlier conversations and the vault finds an entry that has all the
  words you typed, not only one with them side by side. In the vault, notes with the exact phrase still come first.
- The agent is told which memory was removed when saving one more goes past the limit of 60.
- An Infinite Yield or plugin download that hangs gives up after 45 or 30 seconds. It kept trying for five minutes.
- Tools that take a path accept the ways a script writes one: `game.Players.LocalPlayer`, `game:GetService("Players")`,
  `:WaitForChild("Name")` and `['Name']`. Nothing in a path is run.
- A provider that puts its error in a list or an object, as Google's OpenAI-compatible address does, is quoted in its
  own words. Before, the message could read `table: 0x…` or give no reason.
- Settings survive a game that closes during a save. A damaged `config.json` is restored from a second copy, which holds
  keys only when they are encrypted with your password; otherwise the keys need to be entered again.
- The script checker no longer fails on a counting loop with a missing end value, and the log names a saved conversation
  that could not be read.
- UI LIB: `window:Notify("Saved")` shows its text, and a list passed to a single-choice dropdown says what to pass instead.
- One damaged tool call from a model no longer makes a provider refuse the rest of the conversation. Cut-off arguments,
  repeated ids and unusable names are corrected in the history that is sent back; the tool's own error is unchanged.
- A plugin made with the plugin maker keeps text that runs over several lines exactly as written.
- In a narrow window, the providers in the strip no longer touch each other or the **Add** button.
- Longer labels in the fact lists of Settings and Providers, such as translated ones under **Usage**, are no longer cut off.
- A settings file with a value of the wrong kind, such as text in the provider list, no longer stops startup. Only that
  value returns to its default. Damaged permissions return to asking first.
- A saved conversation with unusable values in it can be opened and continued. It opened before, but every message failed.
- **Import from a file** in Settings uses the default for a value of the wrong kind, and a damaged list of kept tool
  results no longer stops that conversation from keeping new ones.
- A skill whose description runs over several lines keeps all of it, also without the `>` mark.
- An attached file with a long name keeps the start of its name and its type. It was renamed `pasted-input.txt`.
- Search finds a name in either case in every interface language, so `настройки` finds **Настройки**. Curly quotation marks
  from a phone keyboard work for exact phrases. Chat quizzes and auto-replies compare answers the same way.
- UI LIB: dropdown, list and window searches ignore case in those languages too, and a divider writes `Größe` as `GRÖßE`.
- UI LIB: the HUD, key/value rows and sliders show large whole numbers in full (`123456789012`, not `1.23456789e+11`) and
  fractions without float noise.
- Times over an hour read as hours and days, so a server's uptime is `1d 0h` instead of `1453m 12s`. Code, comparison and
  attachment details say `1 line` and `1 byte`.
- Chat messages, quizzes and replies sent to `team` reach your team in games on the current Roblox chat, which names each
  team's channel after its colour. They used to fail with "No sendable chat channel".
- The player tools accept a username written the way Roblox shows it, `@name`.
- `@` in the message field lists objects that share a name once, and works with names in other alphabets.
- `key_press` accepts a space character and common spellings such as `ArrowUp`, `LeftCtrl` and `PgDn`.
- One object that the host refuses to read no longer ends an instance search, a class count or a remote recording's setup
  early, and no longer breaks the paths of the objects beside it.
- Chat tools accept the channel names `all`, `general` and `team` in any case.
- A very small session cost shows as less than $0.0001 instead of $0.0000.

### Kilo free models

- Free models are recognised from Kilo's own prices, so `reflection/beam-contributor`,
  `stealth/glyph-cluster` and future models are labelled Free without an update.
- The free tunnel in the bridge and in UAI Relay no longer depends on a model's name.
- The connection test leaves room for thinking and no longer shows an empty result.
- An error from the model's host shows that host's explanation, not only "Provider
  returned error".

### Updates in both apps

- Downloads end only when nothing arrives any more, so slow connections finish.
- The release list may grow to 16 MiB. The old 2 MiB limit would have stopped updates
  after about a hundred releases.
- A damaged newest release no longer hides an older usable one.
- UAI Relay checks every three hours instead of every 15 minutes to save mobile data.

### UAI Bridge

- A crashed bridge worker starts again with the same connection, up to three times in
  ten minutes. A request that was running is never sent twice.
- **Get desktop app** in Cowork opens the newest release.

### UAI Relay for Android

- A finished reply is delivered on time when the provider only sends keepalives after it.
- When a stream ends with a provider error, Roblox shows that error instead of a dropped
  connection.
- A reply that does not fit in memory fails alone instead of closing the app.
- A start that Android refuses in the background is tried again later.

## 4.3.6 - Both apps, redesigned

December 30, 2026. Roblox client, Cowork bridge, Windows desktop app and Android
companion: **4.3.6** (Android version code 11). UI LIB is **1.7.1**, embedding
SDK **1.1.0**, relay protocol `2`.

UAI Relay 4.3.5 updates itself. From 3.7.2 or older, uninstall the old app once,
install the new APK and pair again.

### New lines on every keyboard

- On phones and tablets, Return starts a new line at the caret and keeps the keyboard
  open. Roblox closes the keyboard and leaves the text on one line, so the client adds
  the line itself. Only Send sends.
- A **New line** button is in the message box, Quick chat, the Code toolbar and other
  tall text fields on touch screens.
- With a keyboard, Shift+Enter starts a line in the message box and Quick chat, and
  Ctrl+Enter sends a message with several lines. The shortcuts dialog lists the keys.
- The message box grows with its lines, and the code editor keeps the indentation.
- UI LIB 1.7.1 does the same in `Input` with `MultiLine`, which no longer calls
  `OnSubmit` for Return on a phone.

### UAI Relay for Android

- Text and thinking appear in Roblox while the provider writes them. The preview is
  separate; the finished reply is still the provider's original bytes.
- New design with Home, Activity and Settings, in light and dark. Home shows the reply
  in progress and the route from Roblox to the provider. Activity keeps the last 30
  replies, without their text.
- **Open Roblox**, a Quick Settings tile, and a notification with status and a timer.
- A check of what Android still blocks, and a report to share without keys or messages.
- A port that is taken gets an explanation and another one to use. Settings Android can
  no longer decrypt start fresh instead of closing the app.
- A reply finishes when the provider sends its last event and leaves the connection
  open. A newer release is noticed while an older update waits to be installed.

### UAI Bridge for Windows

- New Home, Connections, Activity and Settings pages that follow the Windows light or
  dark setting, with a layout for narrow windows.
- **Set up and start** installs Node.js when it is missing, starts the bridge and opens
  Cowork.
- Kilo, OpenCode, Cline and MCP can be switched while the bridge runs. **Restart
  bridge** applies them and waits for a reply in progress.
- Activity lists what happened since the app opened and copies a report without chat,
  names or keys.
- Optionally open with Windows, and keep running next to the clock when closed. The
  taskbar button blinks when UAI waits for an answer.
- An update installed while the bridge runs turns it on again afterwards.

### Cowork in the browser

- Tools are listed by group, with one switch per group and plain permission names.
- Permission requests show code and values as text instead of JSON, and say how many
  wait when there are several.
- **Tunnels** is now **Free models**, with name, status and actions on one row.
- Return starts a new line on phones and tablets. Code blocks use the colours of their
  own theme, so dark code on a light page is readable.
- The Workspace pages stay in view beside the conversations.

## 4.3.5 - One version, one design

December 27, 2026. Roblox client, Cowork bridge, Windows desktop app and Android
companion: **4.3.5** (Android version code 10). UI LIB is **1.7.0**, embedding
SDK **1.1.0**, relay protocol `2`.

**UAI Relay must be reinstalled once.** This version is signed with a new key, so
Android cannot install it over 3.7.2 or older. Uninstall the old app, install the new
APK and pair again. Later versions update themselves as before.

### Report a problem

- **Report this problem** under a failed reply opens a diagnostic report to paste in
  [Discord](https://discord.gg/9xYyyYuKap). It is also in the profile menu, Logs,
  Settings > Developer, Find a command and `/report`. After two failures in ten minutes
  UAI offers it, at most twice a day.
- The report and the support bundle now include the provider's answer to failed requests,
  tool errors, likely causes, recent steps, the executor's missing functions, device and
  Roblox versions, relay state and usage. There is a short version for one Discord message
  and a file to attach.
- The report window opens with a picture of the steps and a 23-second video with sound,
  on executors that support `getcustomasset`. The video downloads only when you tap
  **Watch the video**, and is kept for next time.
- Saved credentials are removed by exact value, not only by known key formats, and the
  player's name, user ID and desktop user folder are removed too. Nothing is uploaded.

### Illustrated tutorial

- Each of the six Getting started pages has its own picture, on executors that support
  `getcustomasset`. The pictures are built in, so nothing is downloaded.

### Script windows (UI LIB 1.7.0)

- UI LIB is active again and redesigned. Windows have a slim title bar, text
  navigation and compact rows, and contain only what the script declares. The bottom
  attribution, logo, player profile and Appearance tab are gone. The search field and
  theme button are opt-in. A small "Made with Project UAI" line ends each page.
- Script windows no longer have seasonal themes. Holiday palettes in existing scripts and
  profiles load as Neutral. The seasonal themes of Project UAI itself are unchanged.
- Windows fit their content, and a script with one tab opens as a small window without
  navigation. Fields, menus, buttons and readouts line up in one right-hand column.
- Minimizing rolls the window up into its title bar; restoring rolls it back out where
  the bar was left. `window:Hud` adds a status readout that stays while minimized.
- Layout is checked from a 240-pixel phone to a wide desktop, at normal and large text.
  The touch resize grip has its own strip and no longer covers controls.
- Agents get the `ui_library_docs` tool, UI guidance and the `interface` project starter
  back.
- Scripts written for 1.6 load the same URL without edits, keep their saved profiles and
  replace their open 1.6 windows. See
  [Moving from 1.6](docs/UI_LIBRARY.md#moving-from-16), including how to pin the old look.

### Fixed

- **Reading web pages.** The agent can open an address with a port and no `https://`,
  such as `example.com:8080`, and accented letters, currency signs and fractions written
  as HTML names come through.
- **Cowork.** Mirroring the client to the browser encodes its state once instead of twice
  and slows down when that takes long, so a long model list costs fewer frames. A receipt
  the bridge refuses is offered once a second instead of six times.
- **Rate limits.** A retry waits as long as the provider asks. OpenAI's exact wait in
  milliseconds and Google's wait inside its error are both read now, and a used-up daily
  Gemini quota is reported at once instead of being retried.
- The log level chosen in Settings applies from the next start, and debug lines no longer
  fill the log on a new install.
- Logs and reports hide more kinds of keys: Google, Groq, xAI, Hugging Face, NVIDIA and
  Perplexity keys, Basic credentials, and any field whose name ends in key or token.
- Unlocking the vault does less work, so starting with a password is quicker.
- **The UAI button in every game.** In games that keep replacing the camera, the button that
  brings the window back ignored clicks and could not be moved. A press now only ends when
  the screen really changes size.
- **Ctrl+Shift+U** shows or hides the window, also in games that lock the mouse to the middle
  of the screen. Opening the window there frees the mouse until it closes.
- **Prompt caching.** Every step now repeats the previous request exactly and adds to its
  end. Todos, memory, goals, the date and the permission mode used to sit in the
  instructions, so changing any of them made the provider charge full price for the whole
  conversation again. Tool definitions are always written in the same order, each provider
  gets the caching option it documents, and a conversation stays on one API key.
- **Gemini 3 and 4 work again.** They always receive the thinking level they require, and a
  tool call from another model or an older conversation no longer fails for a missing
  thought signature, including through a custom OpenAI-compatible endpoint. Speech, picture
  and live models are left out of the model list.
- **OpenAI.** GPT-6.3 Astra, GPT-5.1 through 5.6 and later models use OpenAI's Responses API
  on its own endpoint. Pro, Codex and Cyber models failed before because they have no other
  route. The system prompt is now cached on GPT-6.2 and later, which charged full price for it
  on every step. Accounts without organization verification no longer fail when OpenAI refuses
  thinking summaries or streaming. The model list hides entries that cannot chat, and dated
  GPT-5.4 and 5.5 snapshots use the long-context price.
- **Claude.** Opus 4.6 and Sonnet 4.6 no longer receive a temperature they refuse while thinking.
  The OpenAI-compatible Anthropic entry says that it has no prompt caching or visible thinking.
- A reply that the provider or connection cuts off no longer ends the turn at once. UAI
  discards it without running its tools and asks for a shorter one, up to twice. If that
  fails too, the error says how long the last reply ran and how much arrived.
- Installing a store plugin that is already saved but not loaded now loads it. A plugin that
  fails to start is reported and removed instead of being called installed, and plugins with
  a dot in their filename can be installed.
- Closing the provider editor also closes the provider gallery opened from it. Choosing
  a provider there afterwards caused an error.
- The Code tab opens again when the active script is 200,000 bytes or longer, which
  is more than a Roblox text box accepts. The editor shows the start of the script
  as read-only and says so. The complete script stays saved and still runs.
- The Code tab opens faster with many files or large ones. Each open folder is listed
  once instead of again on every layout change and every opened file, and a large file
  highlights and measures only the lines on screen.
- Nested Markdown lists keep their levels in replies, and an unclosed bold, italic or
  code mark no longer affects the text after it.
- UAI Relay and the bridge no longer keep using a Kilo tunnel that has failed.
  Requests kept going to it for up to an hour and each ended with "The provider
  connection ended before a complete response arrived (599)", although nothing had
  been sent. They now use the direct connection and can start a new tunnel later.
- UAI Relay keeps a complete reply when the provider closes the connection untidily
  after its final event. It used to discard the reply and report 599.
- Idle relay connections are released after 30 seconds and live ones are pinged, so
  a request is less likely to start on a connection the provider already closed.
- Relay connection errors say whether the request was sent and what to do next.

- Claude models that check their earlier reasoning no longer refuse a long tool task
  because the clock in the instructions moved on, and a refused signature costs one
  retry instead of the whole conversation.
- Claude replies that think, act and think again are sent back in that order, with tool
  input exactly as written. A gateway that leaves out a tool call's ID still works.
- A background subagent waits for a free slot instead of giving up after 45 seconds. A
  blocking one that finds no slot says so, not that it was stopped.
- Editing or retrying a message updates a connected browser. It used to fail silently.
- A persistent network capture stays on. It used to stop when its duration ran out.
- Setting Gravity's part mode to **normal** clears the override.
- A tool call refused for repeating itself now appears in the conversation.
- Output limits written like "1,048,576" in a provider's error are read correctly.
- Setting a number or colour in the game is no longer reported as failed because Roblox
  rounded it. A walk speed of 16.7 reads back as 16.700001, which is the value asked for.
- Teleporting, moving the camera or setting a position keeps the way it was facing.
- A long walk continues to its target. Roblox drops the order after 8 seconds, so it is
  given again. Stopping the reply stops the character.
- Large numbers are shown in full, such as 12345.678 instead of 1.235e+04.
- An unknown BrickColor name is refused instead of turning the part grey.
- A property that is infinite, such as a mover's force, can be edited in the Explorer.
- A tool called through tool search gets its own time limit, plus the time you need to
  approve it. It used to be cut off after 25 seconds.
- Web search no longer shows a result with its neighbour's description. Pages with source
  code keep all their text, line breaks and indentation.
- Skills install from a repository or folder page, from any default branch and from names
  with underscores. Quoted and multi-line descriptions are read correctly.
- The Infinite Yield store installs the exact plugin you name, and says so when a removed
  plugin's file could not be deleted. A failed download is tried again after a minute.
- Pressing a button works for older interfaces that only listen for a plain click.
- The evidence list shows every recorded result, and cannot read another conversation's.
- Saving works again after a folder was deleted outside the client.
- When you answer a question late, the agent's further work and its final message appear
  below the question. The work used to join the block above it, with both messages stacked
  underneath.
- Waiting for your answer or approval no longer uses up the reply's 15 minutes. A late
  answer could end the reply right after you gave it.
- A question you did not answer says "No answer" or "Dismissed" instead of "Done".
- Claude models named with a dot, such as claude-opus-4.8 on OpenRouter, get their effort
  levels and no longer receive a temperature they refuse. Opus, Sonnet and Haiku 5.5 have
  their own defaults.
- Dragging with the agent's mouse lets go where the pointer was moved to. It used to let
  go where the button was pressed. Punctuation keys such as / and ; can be pressed.
- A renamed conversation that is cleared can get a new title from its next message.
- The remote template keeps firing for the time you set. It used to stop after 10 seconds.
- Game chat containing <, > or & is read as it was typed, so quiz answers and keyword
  replies match it.
- A pattern search that ignores case keeps classes such as %S and %D. They used to match
  the opposite.
- The plugin store no longer saves a web page as a plugin when a file is missing. Stopping
  a chat loop that does not exist says so.
- The status line says "Reading a file" instead of "Running file_read".
- Fetching models after an automatic proxy switch uses the new address's settings.
- Remote captures cost less, and checking a large settings import is much faster.
- 999,960 shows as "1M" instead of "1000K", and one minute as "1m 0s".
- The log hides an API key even when the entry is cut off in the middle of it.
- Providers can always be moved up and down, also after one was removed. Removing the active
  provider switches to the next enabled one in your list.
- Updating an older memory changes that memory. The new text could be saved beside it
  and never read.
- A pattern search that starts with `^` matches the start of the script only once.
- Tool input with real line breaks inside quotes is read instead of refused.
- Reading a conversation by title no longer picks an internal subagent, and a list offset
  past the end says so.
- A player who has left the game can be removed from Gravity's targets.
- Long text in emoji or non-Latin scripts stays readable in the Explorer and remote
  captures. It could turn into hex when it was cut off in the middle of a character.
- Script projects with large tables of numbers can be inspected and built. Every digit
  used to count toward the size limit.
- Web pages with uppercase tags, tables or plain blocks keep their line breaks.
- An attribute can be set to the text "nan" or "inf".
- Watching outgoing remotes no longer risks changing the game's own calls. While a capture
  or block rule was on, a `FireServer` could be sent on as a different method.
- A script saved to a file can be saved again after that file was deleted outside the client.
- A blank to fill in, such as "Name: ______", keeps its line in replies.
- Several tool calls in one reply run separately with providers that do not number them.
- Tool calls a provider sends without an ID keep their own results from step to step.
- Permission prompts close when the turn stops or the wait runs out, instead of staying to be
  answered one by one. A remembered answer or a new mode also settles the calls already waiting.
- A list the model sends as text is read as a list, instead of failing the tool call.
- System messages in the game chat are named "System" when the game sends them without a name.
- Outdenting with the caret at the start of a line no longer moves it to the line above.
- A new script in the Code tab never repeats the name of one you still have.
- Explorer says it is searching while a large game is searched.
- A shallow object export of a large model is no longer marked as partial.
- An invalid search pattern such as `a[` is refused with a clear message in code search and
  Explorer, instead of stopping the search with an error.
- Back and Forward skip conversations you have deleted.
- When you choose the Quick Chat key, Esc keeps the current one and Shift, Ctrl or Alt alone is
  ignored. Leaving the page stops waiting for a key.

### Added

- The line under the chat title shows how much of the conversation's input was read from the
  provider's cache, such as **87% cached**. Context details show the token counts.
- 29 providers in the library: MiniMax, Moonshot, Zhipu, DashScope, SiliconFlow and StepFun
  hosts for both regions, Xiaomi MiMo, LongCat, Tencent TokenHub, Meta, Inception, Poe,
  CoreWeave, DigitalOcean, Crusoe, Vultr, GMI Cloud, Inference.net, io.net, Synthetic,
  Morph, Berget, Cortecs, ZenMux, AIHubMix, Helicone, LLM Gateway and 302.AI. Hyperbolic, Yi
  and Kluster have closed and are no longer offered; saved connections still load.
- DeepSeek costs are estimated by its peak and off-peak hours, 15 more providers have
  direct prices, and an introductory price gives way to the one published to follow it.
- **Infinite Yield has its own screen**, under More in the sidebar. Run commands and see
  what each one did, search every command, manage plugins, install community plugins and
  run Luau beside Infinite Yield's own functions.
- **Plugin maker.** Make an Infinite Yield plugin by filling in a form: commands with typed
  arguments, on and off switches, repeating commands and reactions to events. Switching off,
  error messages and cleanup are included. Start from an example, reopen a plugin to change
  it, or edit its source.
- The agent can read and change Infinite Yield's live values, run code inside it and build
  or change plugins one command at a time.
- **Continue** on the newest failed or stopped reply, in the Roblox client and the
  bridge. It sends straight away and leaves an unfinished draft alone. In the Roblox
  client, failures also offer **Change model** and **Get help**.
- **Edit, retry and branch** in the Roblox client. Editing or retrying replaces that
  message and what followed it, with a confirmation when later messages would go.
  Branching copies the conversation up to that point and leaves the original alone.
  Changes already made in the game are not undone.
- Copy, Retry, Quote and **Retry with another model** under replies, **Open in Code**
  on Lua blocks, and buttons for the answers a reply asks for (`ui.suggestReplies`).
- `/` commands and `@` mentions in the message box: players, game objects, workspace
  files and saved notes. Up in an empty box edits the last message.
- **Host check**: a weak host gets a notice naming the missing functions, such as
  `hookfunction`, what stops working, and advice to switch. It shows in full once per
  host, then as a short reminder that can be turned off. **Check this host** in Find a
  command and Settings > Window shows the same list.
- Syntax colours for Lua, JavaScript, Python, shell and JSON in bridge replies, plus
  nested and task lists, multi-line quotes, rules and strikethrough.

### Improved

- Setting and entering the master password matches the rest of the client: the UAI mark, one
  centred heading, a form that ticks each rule as you type, and a separate card for
  continuing without encryption.
- The Discord and donation windows come back every few days. They can no longer be
  dismissed for good, never open while you are busy and never appear twice in a day.
- A conversation set not to be saved no longer keeps large tool results in the workspace,
  and clearing or deleting a conversation removes the results kept for it. Results kept by
  subagents are no longer left behind.
- The support bundle counts the messages in each conversation instead of always reporting
  zero, and leaves out conversation titles, which can quote the first message.
- Tools say so when the agent sends an argument they do not have, and read `instanceId` as
  `instance_id`. A misspelled filter or option used to be dropped without a word.
- 178 tool parameters that reached the agent as a bare name now say what they mean.
- When OpenCode refuses a free Zen model, the error says why and offers a one-tap switch to Kilo Code, which has free models over its API with no key, account or bridge.
- Resizing the window no longer recolours every visible code block.
- The model picker opens quickly for providers with hundreds of models.
- Quick Chat's Send button stays off until there is something to send.
- Remote capture status lists each blocking rule with its ID, so the agent can remove one
  rule without clearing them all. Code, capture and filter tools explain more of their inputs.
- A conversation you chose not to save is no longer listed, searched or read by the agent
  in your other conversations.
- Long replies take less work to draw while they arrive, and text with long runs of spaces,
  digits or brackets no longer freezes the client.
- Logging a long token, hash or encoded value no longer freezes the client, and neither does
  a reply with many unfinished links. Secrets are hidden in logs exactly as before.
- Reading a web page with many unclosed tags no longer hangs the client.
- When the agent searches its archived context, it now gets up to 12 matches and is told
  when there are more.
- Failed tool calls are counted in the header line, after the number of calls, instead of
  on a separate button. Open the line to see which calls failed.
- Your account at the bottom of the sidebar lines up with the chat panel and fills
  only when hovered, pressed or open. A dot on your photo is green when a provider is ready and amber when it needs setup.
- The window header stops saying "no provider" as soon as one is set up.
- A sent message that wraps no longer loses its second and later lines in the chat. Messages
  over 1,200 characters are shown whole too, instead of with "characters omitted" in the
  middle. The model always received the full text.
- Pausing, resuming, enabling or disabling Gravity for this session only no longer saves it.
- Network capture uses the capture ID it accepts: stopping or clearing refuses when another
  capture has started since, and an export can be limited to one capture.
- The Infinite Yield screen has icons on its tabs, rows and actions. A store plugin's page
  lists its author, date, file and links, with a button to copy each link.
- The Infinite Yield plugin store shows each plugin's description, usage, date, size and links,
  and searches descriptions and authors. The source can be read before installing, an installed
  plugin can be replaced with the store's copy, and an install lists the commands it added.
- Infinite Yield commands from the agent report whether they finished, failed or are still
  running, with any message Infinite Yield showed. Unknown commands suggest similar names.
- Tool tasks on Anthropic's own API can reuse Claude's prompt cache for the tools,
  instructions and conversation so far, which lowers the cost of each step. Set a raw
  `cache_control` parameter to `false` to turn it off.
- Streaming does less work for each token, settings are read about five times faster, and
  starting the client reads each saved conversation once instead of twice.
- Conversation search waits for a pause in typing before it reads your saved chats, so
  typing stays smooth with long histories.
- Agent steps, long conversations and an idle window use less processing time. Provider keys,
  tool definitions, permissions and message text are no longer checked again from scratch
  on every step.
- Dragging a slider updates the setting once per step, not on every pointer move, and long
  code blocks in JavaScript, Python and JSON colour faster.
- The Logs, Tools and Providers panels no longer redraw while another panel is open, and the home
  screen opens faster because activity figures are drawn only when you open them.
- Moving the caret in the Code tab only updates its status line. The tab, its library and its
  history wait while they are out of sight.
- File search, code search and reading on-screen text do less work, and a file search over
  many files needs fewer pages.
- The Roblox client has a new look. The page is a rounded card on a darker window, with
  coral kept for the main action.
- Home centres the message box, with things to start with and recent
  conversations as two lists below it. The first message glides the box to the bottom.
- The message box has two rows: the prompt, then permissions, model and a round send
  button. Short windows keep the single row.
- The sidebar has the Project UAI name, a coral **New conversation** button and one row for
  Vault, Goals, Settings and More.
- Settings sit in cards, and main buttons use the accent. Conversations use the medium width by default
  (`ui.transcriptWidth`).
- Replies reserve closer to their real height before they are drawn, so long
  conversations move less while scrolling.
- One design across the client, bridge, desktop app and companion: the same
  surfaces, text colours, coral accent and mark.
- The bridge web interface is rebuilt visually: larger text, clearer navigation,
  the conversation title in the top bar, starter cards and calmer activity, settings
  and sign-in views, in light and dark. The sidebar starts open on wide windows and
  remembers your choice.
- The desktop app has a new title bar, icon navigation, status card and controls.
- UAI Relay has live status indicators, bordered cards, whole-row expanders and a
  new icon.
- The chat is redesigned around its text: your messages are right-aligned bubbles, each
  turn's work is one quiet line, and a reply ends with one small row for its actions,
  model and speed. Times and message actions appear when you point at a message.
- Messages, plan and message box share one side margin, and lists, headings and the `/`
  menu are spaced evenly.
- Stronger agent instructions: own the outcome, verify effects in the game, debug from
  evidence, read less and batch more. The agent is told which functions the host lacks.
- Permission requests say in plain words what will happen, show short values as lines
  and how many more are waiting. Closing one refuses that call only, and never saves
  "Remember this answer".
- Questions from the agent are set as readable text, and an empty Send no longer
  dismisses them.
- The phone sidebar opens on your conversations: one row of controls, a row of
  tool icons, and full-width names. Hold a conversation for its menu. The jump
  button no longer covers the buttons under a reply.
- Micro-goals keep Start and Complete on each task and move the rest into **More**.
  Tasks to finish first are picked by name instead of by ID.
- **Work in the chat is one quiet line.** What the agent says stays in the conversation,
  and the thinking and tool calls between two messages fold into a line such as "Ran 3
  scripts, read a file". While something runs, the line names it. Tap it for a timeline
  of every step, and tap a step for its exact input and result. Long chats are lighter,
  because a line replaces the rows that each call used to add.
- A "running task" line under the chat opens your subagents while they work. Their
  **Tools** tab lists each call the same way, in plain words.
- Attached files show as names.
- Motion across the whole client: the window, sidebar, panels, settings pages, Code
  tabs, menus, dialogs, folders, tool details and new messages move into place with
  shared timings.
- On a phone held sideways the window takes the full height beside Roblox's own buttons
  and most of the width, nearly twice its former area. Text, buttons and spacing are
  larger on every phone and tablet, and tablets open a larger window.
- Phones and tablets use the desktop arrangement: a full-height window held sideways,
  named buttons in the sidebar and the message box in the middle of Home. Mobile text
  and spacing are smaller by default; Text scale still adjusts them.
- **Settings > General > Square window** on phones and tablets opens a smaller 1:1 window
  that leaves more of the game in view. It remembers its own size and place.
- The Roblox client on phones fills more of the screen and opens clear of Roblox's own
  top buttons.
- The desktop window opens larger, so toolbars and Home keep to one line, and
  double-clicking its header maximises or restores it.
- Dialogs give the row that only held **Close** to their content. The Mod workspace says when no mod is active, and card titles are larger.
- A shorter sidebar: one search button, folders beside **Browse conversations**, UI mods
  under **More**, a pin on pinned conversations and waiting work at the end of the row.
- Find a command, Browse conversations, the outline and settings search share one result
  list with icons. Up and Down select and Enter opens.
- Menus follow Up, Down and Enter, open on the current choice and align their labels.
  One conversation menu serves the sidebar, header and `/` commands, with **Pin** and
  **Mark read**.
- Pages no longer repeat the title already in the header. Limits that are switched off
  read **None** with a dimmed slider.

## 4.3.0 - Long conversations and a refined look

December 27, 2026. Roblox client: **4.3.0**. The Cowork bridge stays at **4.2.5**,
the Windows desktop launcher at **4.2.2** and the Android companion at **3.7.2**
(version code 9); none of their code changed. UI LIB remains **1.6.0**, embedding
SDK **1.1.0**, relay protocol `2`.

### Added

- Prompt bar above the transcript: the question being read, its position, reading
  progress, and previous/next prompt (Ctrl+Up / Ctrl+Down). It hides for a single
  prompt and in short windows.
- **Conversation outline**: every retained prompt with its reply, tool calls,
  failures and status, with a filter and a jump. Open it from the prompt bar,
  Message options, Find a command or Ctrl+Shift+O.
- Live formatting for streamed replies. Finished blocks are drawn once and stay
  where they are when the reply ends; code in progress shows its newest 16 lines
  and a running line count.
- A **New** line where replies arrived while you were reading elsewhere, a brief
  outline on the destination of a jump, and the sent time on prompts.
- Seasonal effects behind the conversation and sidebar: snow (Christmas), ghosts
  and embers (Halloween), fireworks (New Year), rising hearts (Valentine's Day),
  falling leaves (Earth Day), confetti (Pride) and feathers (Peace Day). Each piece
  is one engine tween with a fixed count, halved on phones. They stop while the
  window is hidden, with reduced motion, or with **Settings > General > Seasonal
  effects** (`ui.seasonalEffects`, on by default).
- 28 new icons, drawn by `tools/draw_icons.js` on the existing 24-unit grid. Chat,
  Cowork, Code, Subagents, Providers, Tools, UI mods, Micro-goals and most Settings
  pages have their own, and every profile menu row has one.

### Improved

- Scrolling, viewport passes and reading anchors visit only rows near the screen.
  In the offline 600-message benchmark a scroll event fell from 2.6 ms to about
  0.05 ms and a scroll frame from 3.0 ms to about 0.5 ms.
- Saves during a turn reuse the encoded form of unchanged messages and events
  (53 ms to about 6 ms in the same benchmark). In-place edits are still detected,
  and idle conversations keep no extra copy.
- At the history limit, only expired rows are released instead of rechecking all
  of them.
- A cleaner, modern finish on the existing coral identity: matching headers,
  spacing, corners, buttons and selection across every panel, with less
  decoration and repeated text.
- All eight Code tabs share one layout for tabs, toolbars, lists and empty views.
  Code uses the full width of a large or maximised window; other panels keep the
  chosen reading width.
- The naming and script-header rules in the agent prompt say the same in about half
  the words, which brings standing instructions back under their 12,000-byte budget.
- Editor search shows its position (`2 of 9`) with **Match case** and **Whole word**
  buttons. Explorer and Remote spy hide controls that have nothing to act on.
- Settings, menus and dialogs follow one structure. Hover, press, open and close
  animations match throughout and respect reduced motion.
- All seven seasonal themes are rebuilt: cleaner surfaces at the standard
  look's brightness, stronger accents, a second colour for your messages and
  selections, a coloured outline that follows the window's rounded corners, and a
  greeting with drifting icons on the home screen.

### Fixed

- Chat no longer stays hidden behind Code. Panels can wait on files while they
  build; opening Code again in that time built it twice and left the first copy on
  screen with nothing able to close it. Each panel now builds once, and the last
  panel you asked for is the one shown.
- Changing theme or layout twice in quick succession rebuilds the window once more
  instead of leaving an extra one running.
- Dialogs tighten their header and footer in short keyboard space, so the model list
  keeps more room on a landscape phone.
- List items that wrap onto a second line keep their spacing instead of crowding the
  next item.
- Opening a folder from the composer menu opens a conversation in that folder,
  including custom folders and Universal.
- **New file here** starts in the folder you chose, even before that folder has
  been opened.
- Explorer returns to an available root when its saved root no longer exists.
- A closing dialog no longer takes the next click, and quick presses in the
  tutorial are no longer dropped.

## 4.2.5 - Protocol, relay and Code workspace fixes

December 26, 2026. Roblox client and Cowork bridge: **4.2.5**. The Windows desktop
launcher stays at **4.2.2** (WPF shell unchanged; it loads the updated client
script and updates the bridge independently) and the Android companion stays at
**3.7.2** (version code 9, runtime unchanged). UI LIB remains **1.6.0**,
embedding SDK **1.1.0**, relay protocol `2`.

- Models and gateways that reject function tools alongside Chat Completions'
  default `reasoning_effort` now retry on `/v1/responses` instead of failing
  with HTTP 400: automatically on Responses-capable routes (OpenAI Responses
  models, AgentRouter, OpenCode Zen/Go) and as a bounded probe on other
  OpenAI-compatible gateways exposing `/responses` beside `/chat/completions`,
  pinned for future turns only after a Responses reply succeeds. Dropping or
  remembering `reasoning_effort` is never used for this refusal (the server
  default cannot be removed that way).
- Fix repeated 599 `Could not confirm relay submission` failures from the UAI
  Relay companion app, which declines new jobs with HTTP 503 `at capacity; retry
  shortly` once four jobs are active. Capacity refusals now retry with backoff
  (up to 25s) instead of failing after about two seconds. Works over protocol `2`
  with already-installed 3.7.2 companion apps. Also check whether the relay
  already accepted an unacknowledged POST by ID before re-POSTing, handle local
  HTTP slot contention patiently, and report specific companion or bridge causes
  (capacity limit, update pause, stopped service, transport) instead of an
  unexplained 599.
- Surface nested relay error messages on 4xx refusals; the bridge reports
  oversized request bodies as HTTP 413 and returns a machine-readable
  `inference_capacity` code on 503 refusals.
- Return to HTTP fallback immediately when all four native WebSocket workers
  are busy instead of queueing the fifth socket request inside rate admission.
- Recover Code panel layout cleanly when a view update fails and never show Chat
  and Code at the same time when switching panels. Remove per-row delete buttons
  from the workspace file tree (keeping confirmed deletion in the toolbar,
  context menu and menu), fit toolbar buttons and hints without truncation, and
  make **Show failures** in tool runs a bordered control with a failure count
  and open/hide state.
- Ship the refreshed December 25 model lists and pricing (including GPT-6.3
  Astra, Claude Opus/Sonnet 5.6 and Gemini Helium traits) and script header /
  Luau naming prompt rules from commits `6c2ef24` and `7234cdc` in their first
  client release since 4.2.2.

See [release notes](docs/RELEASE_4_2_5.md).

## 4.2.2 - Workspace refresh

December 8, 2026. Client, bridge package and Windows desktop: **4.2.2**.

- Micro-goals shows the objective, task progress and relevant actions together.
- Master Vault puts note actions, filters and pagination above the results.
- Tools opens with collapsible groups. Search expands matching groups, and
  tool rows and details load on demand.
- The Mod workspace shows the current mod and its panels. The manager groups
  creation, search and saved versions.
- UI LIB is archived for new agent work. Existing scripts can keep loading the
  published standalone bundle.
- OpenCode tunnel discovery finds OpenCode Rune and the legacy
  `ai.opencode.desktop` Electron installation layout alongside existing CLI
  installations. The 4.2.2 desktop app embeds the matching client and bridge.

See [release notes](docs/RELEASE_4_2_2.md).

## 4.2.1 - Chat replies and faster release notes

December 7, 2026. Roblox client script: **4.2.1**.

- Keep the context for an agent's question visible while waiting, after the
  answer, and when reopening a saved conversation. The agent now knows to put
  the result in a standalone final reply.
- Rotate disclosure arrows as work, tool details, reasoning and the plan open
  and close.
- Open What's New with two release cards and load older entries in batches.
  Search still covers the full release history.
- Refresh bundled model metadata and pricing from December 7 sources.

See [release notes](docs/RELEASE_4_2_1.md).

## 4.2.0 - Chat activity and response reliability

December 6, 2026. Roblox client and Cowork bridge: **4.2.0**.
The **4.1.1** Windows launcher can install the updated Cowork bridge.

- Group reasoning, progress updates and tool calls under a compact **Worked for**
  row above each answer in Roblox and Cowork. Open individual calls to inspect
  input and results. Conversation search opens the work row for a matching update.
- Report reasoning-only completions as incomplete across Chat Completions,
  Messages, Responses and Gemini. Keep partial answers visible when an output
  limit stops generation, with a separate notice explaining the limit.
- Keep explicitly marked reasoning out of answer text and retain Responses
  reasoning delivered only through stream deltas. Cowork settles a stream that
  sent its final event and left the HTTP connection open.
- Reserve one UAI instance per Roblox client during startup, replacement and
  unload, including across isolated globals and without `getgenv`.
- Recover a missing Cowork or Android relay result with a bounded check of the
  same job and preview cursor. Report a confirmed relay restart without
  submitting the inference again.
- Add the ScriptBlox review badge to the README.

See [release notes](docs/RELEASE_4_2_0.md).

## 4.1.1 - Provider retirement, Zen fixes and request limits

November 22, 2026. Client, bridge package and Windows desktop: **4.1.1**.
UI LIB remains **1.6.0**, embedding SDK **1.1.0**, Android companion **3.7.2**.

- Add a global requests-per-minute setting and optional limits for individual
  providers. Shared inference attempts wait for available capacity, with visible
  waiting feedback, cancellation and the caller's original deadline preserved.
- Open What's New automatically once per client release after startup and
  credential access. Saved release state prevents repeat popups on later executions.
- Remove Project UAI Free and HCNSEC presets, bundled community credentials,
  access schedules, automatic free-routing probes and their native/browser controls.
- Migrate old configurations and imports: remove community-only records and
  references, strip retired shared keys using one-way fingerprints, and retain
  personal HCNSEC connections as custom endpoints with aligned key metadata.
- Preserve encrypted credential recovery and the existing password/storage gate.
  If no enabled provider remains, retain chat drafts and direct users to setup.
- Support direct free OpenCode Zen Chat API authentication without a personal
  key; preserve personal-key API routing even when an installed CLI is available.
- Discover free Chat eligibility from the official model catalog instead of a
  hardcoded public-model whitelist. Verify fresh scoped metadata before sending;
  decision-only models and incomplete or priced rows cannot become public Chat.
- Scope Zen compatibility, preserve model-specific protocols, and retain real
  UAI tools during optional CLI handoff. Go/custom settings and request ownership remain effective.
- Redact Zen's `oc_sk_` keys in diagnostic text as well as credential fields.
- Refresh provider guides, onboarding, downloads and the matching release artifacts.

See [release notes](docs/RELEASE_4_1_1.md) and
[provider migration](docs/providers/migration.md).

## 4.0.5 - Steadier agents, faster conversations

November 15, 2026. Client, bridge package and Windows desktop: **4.0.5**.
UI LIB remains **1.6.0**, embedding SDK **1.1.0**, Android companion **3.7.2**.

- **Bridge stops:** accepted inference retains its verified endpoint through missed
  desktop discovery probes and transient route health changes. Stop, changed
  credentials and explicit disconnect remain effective; no uncertain request replays.
- **Kilo models:** request plain JSON from the live catalog to avoid undecoded
  Brotli responses, and report compressed or unexpected replies clearly.
- **Long conversations:** reduce repeated context estimation and Markdown work,
  defer closed reasoning content, and replay Cowork snapshots in bounded batches.
- **Native mod panels:** script mods declare workspace sections, controls and
  values through an owned `context:CreatePanel` API that follows UAI's native theme
  and lifecycle.
- **Mobile size:** preserve handheld metrics across rotation, Window layout and
  synthetic mouse capabilities instead of switching to desktop dimensions.
  Provider setup also keeps the typing row within short keyboard bounds.
- **Personas:** UAI, Femboy, Catboy, Gremlin, Tsundere, Goth, Drill Sergeant,
  Evil Genius and Brainrot, with previews in native and Cowork Agent settings.
- **Ponytail:** shared system instructions use the project's adaptation of the
  smallest-complete-change workflow, with callers, cleanup and focused verification.

See [release notes](docs/RELEASE_4_0_5.md) and [agent voice](docs/AGENT_VOICE.md).

## 4.0.0 - a major release

November 14, 2026. Client, bridge package and Windows desktop: **4.0.0**.
UI LIB remains **1.6.0**, embedding SDK **1.1.0**, Android companion **3.7.2**.

This release starts a new direction for updates: persistent agent workspaces,
reusable technical knowledge and progress backed by recorded results.

- **Master Vault:** a native, executor-local Markdown knowledge base for recipes,
  bug fixes, remote contracts, instance configurations, project notes and references.
  Search by text, type, status and scope; record sources and verification evidence.
  Bundled starter notes can be copied and adapted without overwriting user notes.
- **Knowledge editing:** create, edit, import and export notes with revision and
  full-content conflict checks. Unconfirmed writes retain recovery drafts and
  require reviewing the current file before another save.
- **Micro-goals:** persistent conversation objectives with small dependent tasks,
  completion criteria, evidence and blockers. A native board supports explicit
  editing, pause, resume and ordering; restoring a board never starts inference.
- **UI mods:** native appearance presets, custom workspace panels and unrestricted
  full-access Lua scripts. Save/import stage disabled definitions; Apply directly
  activates the exact saved revision under normal tool permissions. Edit retained
  versions, export portable JSON, share it and import it on another client.
- **Mod recovery:** owned cleanup and remount callbacks, exact-source preflight,
  tracked outstanding startup/callback work, and an explicit safe-mode loader.
  Scripted selections never execute automatically after a fresh load.
- **Delegation:** the main agent can assign **Read only** or **Full access** workers;
  parent scope and saved denials remain authoritative in either preset.
- **Response rate:** completed native and Cowork replies show a subdued
  `tk/s request avg` from provider output counts and request wall time.
  Missing measurements stay hidden; buffered replay never estimates speed.
- **Automatic desktop connection:** removed manual native bridge ports, tokens,
  Enabled controls and executor bridge downloads. Discovery uses the running
  Windows app; legacy manual values are stripped from settings and transfers.
- **Agent continuity:** vault discovery and goal state use existing permissions,
  tool families and bounded result pages. Retrieved notes remain historical data,
  with current user instructions and observations taking precedence.
- **Questions in every permission mode:** system instructions require `ask_user`
  for genuine questions and required decisions even under **Allow everything**.
  Dismissal or timeout supplies no answer or consent.
- **Models and pricing:** refreshed 1,855 exact model/provider entries across
  15 providers from the November 14 feeds and reviewed official references.
  Added current model limits, context tiers and reasoning settings; scheduled
  rates remain unknown and introductory estimates expire at their published end.
  Documented direct OpenAI GPT-6 tool routes use Responses with signed history.
- **Storage:** migration preserves Vault notes and UI mod packages. Changed builds
  wait for their native work and retain unsaved knowledge, goal and mod forms.
- **Browser tool forms:** tools with an argument named `id` now submit correctly;
  footer actions retain their intended form association.
- **Workspace polish:** Master Vault, Micro-goals and UI mods have sidebar icons.
  Their forms fit the current contents and usable viewport, with scrolling for
  long editors, metadata and history.

Validation uses external offline harnesses, deterministic build checks and the
official Luau compiler. This release has no in-game validation; synthetic checks
do not establish Roblox rendering, executor compatibility or live server behavior.
See [release notes](docs/RELEASE_4_0_0.md) and
[verification record](docs/TESTING_4.0.0.md).

## 3.8.0 - October 31, 2026 - Everyday work, easier

Client, bridge, browser workspace and Windows desktop: **3.8.0**.
UI LIB: **1.6.0**. Embedding SDK: **1.1.0**. Android companion: unchanged **3.7.1**.

### Script goals and tool discovery

- New installations use the Focused tool profile: available actions fit into at most nine families plus seven direct workflow tools. Saved profiles remain selected.
- Each family lists exact action names and supplies full schemas on demand. Calls retain the original action's validation, approvals, hooks, deadlines and conversation/request scope.
- All, Lean and task-specific profiles remain available. Hidden permitted actions can still be reached through tool_search.
- On-demand tool help includes validated, copyable examples for 25 core workflows without executing them or adding their full detail to every request.
- Script goals persist with the conversation and follow Define, Inspect, Plan, Build, Validate and Review stages.
- Goals contain 1–16 acceptance criteria, stage evidence and explicit block, resume and rewind actions. Code shows the saved goal and copyable progress.
- Validation records actual compiler and test receipts. Source changes invalidate prior checks; checks that began before an edit or a replacement goal cannot validate the new work.
- A failed final check reopens validation. Completion requires current successful syntax checks and evidence for every acceptance criterion.
- Typing invalidates goal state immediately and coalesces its save after a short pause; explicit goal actions save immediately.

### Code workspace and project creation

- Create a basic project or a UI LIB interface starter from Code, with a manifest, settings and tests. The interface starter separates its view from a testable domain model and owns cleanup.
- Review every proposed new file before applying a project. Existing files and unsaved bound Code drafts are protected.
- Project setup drafts survive cancelled previews. Untouched proposals are discarded, while applied or partial checkpoints remain available for recovery.
- Cancelled or stale previews cannot resume writes after a yielded read; opening another turn, clearing a conversation or unloading invalidates the captured operation.
- Quick-open scripts with Ctrl+P and search retained workspace source with Ctrl+Shift+F. Results show source lines and reject stale revision locations.
- Jump to a line and Unicode column with Ctrl+G. Navigation is guarded against a document changing before the delayed focus operation.
- Toggle comments, duplicate or delete selected lines, trim trailing spaces and convert indentation between tabs and four spaces as undoable source changes.
- Reopen recently closed script views with Ctrl+Shift+T, cycle open tabs with Ctrl+Tab, close other views and copy a script's name from its tab menu.
- Reload a clean draft from disk while preserving edits or bindings changed during the read. An unavailable existence probe cannot be treated as a missing file.
- Document details show lines, bytes, line-ending style and selection size. Library, file and history search support words, phrases and excluded terms.
- Source comparisons copy bounded change summaries and identify the current change region. Previous change starts at the final region correctly.
- Clear completed run output while retaining running work. Empty output and omitted printed lines are described explicitly.
- Typed forms retain detached drafts, validate required and whole-number values, focus invalid fields, support Enter submission and reject repeated in-flight submissions.
- Virtual lists support page and edge navigation and handle empty selections safely.

### Obsidian vaults

- Connect up to 16 local Obsidian or Markdown vault folders through the bridge. Connections start read-only; disconnecting preserves notes.
- Vault paths reject traversal, hidden entries, symbolic links or junctions, hard-linked notes and non-Markdown files. Replaced roots become unavailable.
- Read UTF-8 Markdown notes up to 1 MiB in explicit bounded pages. Native full-note assembly verifies one revision, byte count and advancing offset throughout.
- Create, replace or append notes with revision checks. Stale revisions and uncertain writes require reading current state before another explicit save.
- Search paths and note content with bounded traversal and visible incomplete-coverage notices.
- Inspect titles, headings, inline tags, raw frontmatter and supported scalar properties. Frontmatter inspection does not claim complete YAML parsing.
- Explore wiki links, local Markdown links and backlinks with explicit resolved paths and ambiguous matches; code examples are excluded from backlinks.
- Browser vault controls include connection management, vault selection, paginated browse/search, new-note drafts, editing, copy and download.
- Native Settings opens the note browser, editor, metadata and link navigation directly, including folder/text filters and pagination.
- Native saves preserve existing CRLF style and verify the returned path, revision and size. Unconfirmed saves cannot be blindly repeated.
- Conflict review offers Keep draft or Use file after reading the current note. Neither review action writes.
- Closing an editor keeps up to eight unsaved or uncertain note drafts in memory. A ninth is refused without evicting edits; recovery clears on unload.
- Agent vault tools retain UAI permissions and each vault's read-only policy. Models cannot connect arbitrary folders or enable editing; listings omit absolute folder paths.
- Damaged vault configuration is preserved for recovery, filesystem errors are sanitized and bridge packages include the required vault modules.

### Conversation organization and recovery

- Pin conversations within folders. Pinned histories also receive priority when restoring the bounded set of loaded conversations.
- Unread reply and failure counts follow actual background output. Viewing or marking a conversation read clears them; minimized windows do not silently mark output read.
- Browse All, Pinned, Unread or failed, Running and Has draft views, with title, folder and recent-transcript search.
- Conversation browsing and transcript results fill the dialog width, wrap long titles and size to their contents. Blank searches retain all conversations, and closing the browser releases its filter menu.
- Find in conversation supports words, quoted phrases, exclusions, message/reply/error filters and older-result continuation, then opens the stable transcript event.
- Composer drafts recover from existing conversation storage after a typing pause. Oversized updates preserve the previous complete recovery, and restoring never sends.
- Draft recovery follows the conversation's existing storage choice and adds no separate recovery file. Draft details show word/byte counts and offer Copy text.
- New file references retain SHA-256 fingerprints where supported, detecting same-size edits before sending restored follow-ups. Older references retain their size checks.
- Large attachment fingerprints check cancellation in bounded batches and yield by elapsed CPU time, keeping other work responsive without forcing frame delays on fast hashes.
- Attachment details show paths, sizes and validation state, copy paths and remove references without deleting files.
- Task plans and bounded notes persist per conversation. Active tasks restore as pending; completed and dropped tasks retain their state.
- Queued follow-up messages and plan details can be copied. Home continuation cards show retained messages, pending work and draft state without switching the worker.
- Markdown export previews retained dialogue before copying or saving, excludes tool internals and hidden reasoning, and verifies saved output.
- Conversation search offers further result pages and preserves Unicode excerpts instead of presenting system/tool context as an ordinary reply.

### Conversation and delegated-work lifetime

- Conversation checkpoints serialize overlapping writes and retain newer dirty revisions.
- Burst creation of background conversations coalesces sidebar refreshes into one owned update, avoiding repeated full-list layouts.
- Deleting a conversation or choosing Not saved cleans up an already-running old checkpoint and reserves its ID until that write finishes.
- Stale callbacks cannot change the storage choice of a removed conversation or recreate deleted history.
- Delegated workers intersect the parent's available original actions and request-local exclusions. Full presets and later follow-ups cannot widen an earlier child's scope.
- Stopped or replaced tool contexts remain cancelled even when a later send clears the conversation's ordinary abort flag.

### Provider setup and key management

- Project UAI Free is an optional Providers library preset. Fresh, reset and empty imported configurations no longer insert a provider automatically.
- HCNSEC remains separate for personal keys. Community authentication is restricted to the official Free endpoint and historical mixed setups migrate separately.
- Preset transitions remove incompatible community authentication while preserving supported user settings and labels.
- Free availability distinguishes schedule closure, paused keys and locked access. Countdown refreshes preserve the favorite label and actionable status.
- Exact model IDs share trimmed UTF-8 validation, a 160-byte limit and rejection of control characters.
- Catalog parsing deduplicates IDs, bounds processing and reports invalid, non-chat or partial results without caching an unusable empty catalog.
- Model selections and list edits restore the previous in-memory state when saving fails.
- Model lists support search, favorites-only filtering, up to 100 favorites and the last 12 unique successful selections per provider.
- Favorite and recent-model changes reorder existing controls, preserving focused search and scrolling instead of rebuilding the catalog.
- Public configuration transfers retain model shortcuts without keys, validate provider buckets and limits, and detach applied preference snapshots.
- Key management searches names and status without searching secrets, and refreshes preserve focused edits.
- Replacing a key pool preserves surviving key names, pause state, accounting identities and selected-key position; removing a pinned key restores rotation.
- Provider cards expose sanitized health, availability, paused-key counts and effective API/transport explanations.
- Duplicate setup opens an unsaved draft with safe connection/model settings and omits credentials and custom header/body maps.
- Reset learned compatibility clears inferred API/output behavior while preserving quota cooldowns, health and accepted request ownership.
- Browser provider forms validate model IDs, headers and preset transitions. Stale forms cannot recreate removed providers.

### Network and model compatibility

- A shared deadline begins before WebSocket setup. HTTP fallback, provider retries and proxy recovery spend the original remaining request budget.
- Deadline parsing rejects invalid or nonfinite inputs while retaining the explicit unlimited relay policy.
- Retry-After accepts bounded numeric seconds and GMT HTTP dates for cooldown scheduling.
- Custom HTTP header names, values and counts, plus URL and User-Agent input, are bounded and validated before dispatch.
- Vendor pricing requires the documented HTTPS vendor route; arbitrary paths and stacked API suffixes no longer inherit vendor pricing.
- Bearer authorization matching is case-insensitive for per-key accounting without treating unrelated header formats as Bearer credentials.
- OpenCode, Cline and Kilo capabilities require supported schemas and coherent states; malformed or stale snapshots show unavailable.
- Model refreshes and bridge callbacks reject results from replaced provider settings or obsolete connection generations.

### UI LIB 1.6 appearance

- Neutral is the default palette, with Graphite, Ocean, Forest and Rose alternatives across Dark and Light themes.
- Built-in Appearance offers Standard/High contrast, Comfortable/Compact/Spacious density, Rounded/Soft/Square shape and Sans/System/Mono typography.
- Simple tab headings are the default. Detailed shows section/control counts; Hidden removes the introduction and remains hidden during search.
- Appearance changes preserve field drafts, focus and validation, and remeasure text using the selected font.
- The library retains fixed Project UAI | UI LIB. attribution, text-only navigation/actions and its frame-drawn brand and window controls.

### UI LIB controls and script workflow

- NumberInput combines typed finite values, bounds, step quantization, Less/More actions and form validation.
- TextView supplies selectable read-only text, bounded append, scroll-to-end and honest clipboard failure results.
- ItemList provides stable item IDs, search and explicit pages for up to 500 entries, retaining only a still-valid selection after replacement.
- ActionGroup exposes one to eight named actions with independent busy states and owned asynchronous work.
- Callout presents a semantic message with an optional owned action. KeyValue displays up to 64 ordered responsive facts with copied snapshots.
- Complete-form GetValues/SetValues, per-field drafts, required/pattern/custom validation, commit and reset support larger script forms.
- Named profiles store values and appearance through supplied storage callbacks and validate the full data before application.
- Window-owned tasks, delayed work and debounce are cancelled during cleanup, including same-ID window replacement.
- Stable-ID Reveal and search open the correct tab/section, expand collapsed content and scroll to a control without activating it.
- Seven runnable examples and focused appearance, forms, lifecycle, profiles, collections and readout guides accompany the generated bundle and embedded reference.

### Native settings, focus and everyday controls

- Both settings surfaces search public labels, categories and exact paths, then reveal the matched control. Saved values and credentials never enter the index.
- Settings search/category changes preserve field instances, unfinished drafts and reading position where the pane remains valid.
- Sliders support keyboard/controller steps, Home/End and Page Up/Down with a single commit; hidden controls and text-entry focus suppress slider shortcuts.
- Disabled switches, rows and buttons ignore activation. Busy buttons remain unavailable across enable refreshes, and read-only fields support select-all.
- Hiding the main window releases text/gamepad focus while retaining drafts. Quick Chat preserves caret/selection across appearance rebuilds and keeps rejected sends.
- Password setup Enter advances to confirmation, Show/Hide preserves selection and leaving the app remasks visible passwords.
- What's new searches release notes and copies the entire latest release even with an active filter.
- Failed invite copies select the existing read-only link for manual copying. Cached ready headshots avoid repeated resolution during view rebuilds.
- Timeout messages explain uncertain completion and link directly to request-wait settings.
- Find a command reaches actions, settings and conversation titles. Ctrl+K, Ctrl+Shift+P, Ctrl+comma and Ctrl+L provide common navigation and focus shortcuts.
- Shared clipboard workflows report host refusals instead of claiming a successful copy.

### Script loading screen

- A responsive branded startup card replaces the plain loading pill.
- Prepare, Restore and Open stages follow real startup boundaries. Actual loaded-component counts remain separate from stage progress.
- Elapsed time and a hint after eight seconds without progress explain slow startup without inventing an overall percentage.
- Failures retain a readable failed stage until dismissed; full exceptions remain in the console.
- Successful completion waits until the bridge, embedding SDK and final initialization finish. Pulse, listeners and delayed exit work are owned and cleaned up.
- The native reduced-motion setting remains retired.

### Desktop 3.8.0 and embedding SDK 1.1.0

- The standalone Windows app packages the 3.8.0 client, bridge and required Obsidian browser assets, retaining extraction manifests and hash validation.
- Desktop capability parsing matches native rules, clears stale details on disconnect and ignores delayed update callbacks from an obsolete bridge generation.
- Ctrl+1 through Ctrl+5 navigate Workspace, Connections, Updates, Settings and Tunnels through the existing commands.
- SDK request events, completion data, snapshots and await results are detached from internal state.
- SDK scopes own delayed callbacks, cancel them on destruction, release completed resources and expose active resource counts.
- SDK tool registration bounds descriptions and schema depth/size while preserving validated union argument types.
- The Android companion remains unchanged at 3.7.1.

### Website, guides and release preparation

- Website tool filters have shareable query/group/risk URLs, restore on load and update browser history without adding unrelated parameters.
- Website setup distinguishes optional Project UAI Free from personal-key HCNSEC and links Obsidian and getting-started guidance.
- The README is a short introduction with focused setup, conversation, provider, Code, UI LIB and troubleshooting guides.
- Startup and settings/accessibility guides explain the new native controls; SDK documentation clarifies authentication, reruns and resource lifetime.
- Release notes include a file-by-file change ledger that separates authored source, regression tests, examples and generated outputs.
- Client, bridge, browser workspace and desktop target 3.8.0, with independently versioned UI LIB 1.6.0 and SDK 1.1.0. Local preparation does not publish a release.

See the [file-by-file ledger and verification record](docs/POLISH_2026_10.md)
and [release artifact notes](docs/RELEASE_3_8_0.md).

## 3.7.2 - October 29, 2026 - Password vault and scheduled free access

- Offer password protection by default and a red **Continue without encryption**
  choice. The explicit alternative verifies reversible byte-encoded storage,
  preserves key pools, leaves saved API keys unprotected, and skips future password
  prompts. Existing encrypted vaults must unlock or reset before opting out.
  Legacy session-only preferences alone cannot make this choice.
- Use AES-256-SIV and PBKDF2-HMAC-SHA256 entirely in bundled Luau. Existing
  byte-encoded and plaintext keys migrate with their exact pool metadata after an
  encrypted save is staged and verified. Cancellation and failed saves preserve
  current keys. Password changes and locking are available in Privacy.
  New vaults and explicit password changes use **100,000 iterations** for less
  derivation work. Existing 600,000-iteration vaults keep their recorded count;
  using Change master password, including the same password, rewrites at 100,000.
  Password entry remains required on each execution while a vault is enabled.
- Show encryption/unlock progress as a compact percentage with Cancel and Exit
  at the screen edge. The password dialog and backdrop hide during the wait;
  access remains gated, and failure or cancellation restores entry.
- Encrypt custom authentication fields alongside key pools and omit temporary
  key-rotation maps, which can contain duplicate keys.
- Exclude credentials from normal settings copies and diagnostics. Keep a separate
  clearly labelled private copy that retains encryption when enabled or reversible
  encoding otherwise. Encrypted imports request their source password before
  review; imports retain this device's storage choice and vault password.
  Older byte-encoded imports remain supported for migration.
  Preserve unreadable encoded records and reject unsafe imports instead of silently
  discarding credentials. Existing exported files and backups are not automatically erased.
- Replace the included community credential, migrate exact retired included keys
  on the official endpoint and store only a community reference in config/exports.
  Encode its bundle representation to deter literal searches; it remains recoverable
  by scripts with equivalent executor access. Personal keys are not rotated remotely.
- Admit included Project UAI Free requests daily from **20:00 to 06:00 UTC+8**
  (Beijing/Singapore), with UI guidance and paused off-hours background probes.
  Accepted replies continue across closing; personal HCNSEC keys are unaffected.
- Explain that dashboard key replacement/revocation differs from UAI's request
  rotation. Bridge, desktop and companion implementations remain unchanged.
- Keep reasoning levels visible when enabling reasoning support in a short model
  picker. Compact provider details and the effort caption first; only extremely
  limited keyboard space uses the existing Options fallback.
- Rename the Claude Code Settings tab to **Project UAI**.

## 3.7.1 - October 25, 2026 - UI polish, individual API keys and Kilo free routes

- The Roblox client joins the bridge, web UI and Android companion (version
  code 8) at 3.7.1. The Windows desktop remains 3.7.0. Installed bridges and
  companion apps pick the patch up automatically from the `v3.7.1` GitHub
  release; the companion APK keeps the existing production signing identity.
- Manage provider credentials in a dedicated modal with named, masked entries.
  Add, rename, replace or remove one entry without overwriting the others.
  Rotation is the default; choose one specific key for inference and discovery.
  Removing the selected key restores rotation. Apply/Cancel keeps edits isolated,
  and configuration transfers retain key names and request preferences.
  Preserve existing key pools, automatic rotation and unsaved provider drafts;
  saved credentials stay masked, including keys shorter than five characters.
- Pause and resume individual keys without deleting their names or local usage.
  Show requests and input/output tokens per key, with estimates marked. Keep a
  paused selected key pinned until the user resumes it or changes the selection.
- Show each conversation's AI request count in its header and context breakdown.
  Count retries, tool follow-ups, summaries and subagents; retain local counters
  across reloads. Earlier untracked requests are not reconstructed.
- Finish the provider gallery and configuration polish with clearer sections,
  model controls and validation. Keep the setup guide expanded by default.
- Fit log details and context breakdown to their contents, retaining scrolling
  when space is limited. Give shared modal bodies consistent padding and improve
  the Discord invitation, tutorial and donation dialogs.
- Keep model search, provider selection and footer controls fixed while the model
  list scrolls. Show names and metadata on separate lines, preserve focused fields
  through compact layouts, and keep reasoning options reachable on small screens.
- Group related settings, reveal the selected category, wrap long answer choices
  and improve tool, conversation and subagent rows. Keep larger text readable in
  compact controls, captions and forms.
- Keep long Code documents and previews visible while selecting text, with bounded
  syntax and selection layers aligned to native line spacing. Improve comparison
  contrast, document tabs, status details and resize gesture cleanup.
- Accept Kilo free routes whose model id ends in `free` behind any separator:
  `:free`, `/free` or `-free`. `reflection/beam-free` — the only free route
  spelled with a dash in the October 25 catalog — and the `openrouter/free`
  router previously failed the tunnel's model check, bypassed quota recovery
  and returned the anonymous refusal directly. Verified live: with the local
  address limited, the same `reflection/beam-free` request completed HTTP 200
  through a fresh Tor exit. See [Kilo quota recovery](docs/KILO_TUNNEL.md) and
  the [3.7.1 verification](docs/TESTING_3.7.1.md).

## 3.7.0 - October 25, 2026 - Models, tunnels and faster workflows

- Align the Roblox client, bridge/web UI, Windows desktop and Android companion
  at 3.7.0; Android advances to version code 7 with its existing production signer.
- Use native Responses for AgentRouter GPT models, with the selected reasoning
  effort, stateless requests and optional tool fields preserved. Verify an actual
  UAI tool batch and result replay with `gpt-6.1-sol`. See [AgentRouter](docs/AGENTROUTER.md).
- Add Vercel AI Gateway, Friendli, Venice, Nscale, Arcee, AI/ML API and Perplexity
  Orchestrator presets with documented access labels and [setup guides](docs/providers/README.md).
  Filter explicitly incompatible catalog entries and add searchable model menus.
- Add a Tunnels page to the Windows bridge and Cowork for OpenCode, Kilo and
  Cline. Cline uses the separately installed, signed-in CLI and its live free
  model catalog. The new Cline (Bridge) provider requires the local bridge;
  Roblox keeps tool execution, approvals and Stop. See [setup](docs/CLINE_TUNNEL.md).
- Detect installed OpenCode and Cline apps before Cowork starts. Keep installation,
  enablement and connection readiness separate, with an independent refresh.
- Refresh the Roblox model picker with searchable saved providers, clearer model
  details and connection health, and larger controls on touch devices. Cancel
  stale catalog refreshes when closing the picker or switching providers.
- Keep the Remotes Following action readable on narrow screens with larger text;
  the toolbar scrolls instead of compressing the action label.
- Refresh prices and context/reply limits from five catalog sources on October 25:
  1,760 entries across 15 providers, including 401 Kilo entries and five exact
  Cline free promotions. Preserve unknown prices and provider-specific rates.
- Add multiword Tools and Logs searches, ranked tool discovery and useful schema
  page sizes. Avoid building hidden parameter controls and cloning every schema
  during discovery. Bound retained logs after redaction.
- Reject invalid token counters, retain cache-write totals and persist unknown-cost
  request counts in usage history. Show incomplete cost coverage on Home.
- Keep Cowork catalogs current after provider changes while preserving focus and
  scroll. Cancel closed catalog dialogs and discard late results; unrelated state
  snapshots no longer rebuild large model lists.
- Recover completed anonymous Kilo quota refusals through a private Tor tunnel,
  enabled by default and started only when needed. Limit circuit retry to one,
  suppress repeated terminal refusals for 60 seconds, preserve deadlines and
  cancellation, and exclude signed-in requests and other providers.
- Add switches and live connection status in the apps, Cowork web UI and Roblox.
  Honor upstream `x-should-retry: false` instead of repeating terminal refusals.
- Ship the Windows helper by pinned, verified download and native Tor in the
  Android APK. Retain old bridge updater compatibility by embedding new modules
  in its existing release package filenames.
- Correct stale Kilo quota claims and document the observed IP-scoped recovery,
  account limits, shared-exit limitations and [setup](docs/KILO_TUNNEL.md).
  Recovery does not guarantee unlimited requests.
- Include the 3.6.7 WPF desktop, reliable bridge payload packaging, manual update
  checks and cache cleanup. See [verification](docs/TESTING_3.7.0.md).
- Fix tunnel shutdown races, retained-request memory accounting and stale
  browser connection status after disconnect or bridge replacement. Update the
  Android build toolchain for the current Tor library's compile API requirement.

## 3.6.6 — October 23, 2026 — A provider gallery and a clearer queue

- Rebuild the add-provider flow as a gallery. Add a provider opens three tiers --
  Recommended, Paid and Local -- with a search field that spans them, a result
  count, and one card per provider carrying a description, an access line and an
  access label. The custom-endpoint card closes every tier. Choosing a card seeds
  the editor with that preset; nothing is written until Save.
- Grow the catalog to 66 presets: 16 recommended, 38 paid, 11 local and the custom
  endpoint. Recommended now reads Project UAI Free (Included), AgentRouter (Free
  tier), OpenCode Zen (Free models), OpenRouter (Free models), OpenCode Go (Free
  CLI), then Kilo, OVHcloud, Gemini, Groq, Cerebras, Mistral, ModelScope, Z.ai,
  NVIDIA NIM, Cloudflare Workers AI and Aion Labs.
- Label access honestly. Hybrid services are recommended and named by their free
  half, so OpenCode Zen, OpenRouter and OpenCode Go are never labelled Paid.
  Highlighting is carried by the catalog, so the accent border stays on Project
  UAI Free, AgentRouter and OpenCode Zen wherever they sit in the list.
- Keep the catalog free of routes this client cannot serve. LLM7 is removed;
  GitHub Models was retired on 30 July 2026; Perplexity's root-path API and
  Databricks' invocations route would be misrouted by the base-URL normaliser and
  remain reachable only through a custom endpoint. Kilo and OVHcloud no longer
  send the Claude Code identity.
- Rebuild the queued-messages surface as Up next: a state line with a dot,
  numbered cards with the next message marked, edit, reorder and remove on a quiet
  row, an empty state, and a live byte counter in the editor. The composer's queue
  strip is tinted and shows the held state as a dot.
- Open the settings modal from the sidebar's Settings row (formerly Customize) on
  the General pane, and remove the duplicate Settings entry under More. Give the
  profile menu's Tutorial row its icon.
- Document the gallery in [SPEC.md](SPEC.md) and
  [provider compatibility](docs/PROVIDER_COMPATIBILITY.md), and record the focused
  verification in [3.6.6 testing](docs/TESTING_3.6.6.md).
- Ship the client as 3.6.6. The bridge already ships as `bridge-v3.6.6`; the
  Windows and Android downloads remain 3.6.5 until their own builds.

## Bridge 3.6.6 — October 22, 2026 — Runtime context for MCP harnesses

- Tell external MCP harnesses what they are actually connected to. The
  `initialize` instructions and every tool description now state that tools act on
  one live Roblox client, that Roblox Studio is never involved, that reads observe
  this client's replicated DataModel, and that writes stay local and remain subject
  to the game server. A harness model previously received only its own system
  prompt, so it could answer as if UAI were a Studio project.
- Apply the same statement to the OpenCode tunnel, which sent no instructions at
  all and passed tool descriptions through unchanged.
- Refresh the conversation reading surface. Transcript, composer, tables and code
  share one 720px measure; headings use a 28/22/18/15 ladder with balanced wrapping;
  each answer is separated by a hairline and introduced by a monogram byline with a
  model chip; the activity drawer is a quiet footnote row instead of a card; and
  tables, code headers, inline code, links and the floating jump control were
  restyled. No markup or class contract changed.
- Publish the bridge package as `bridge-v3.6.6`. Existing installs receive it
  automatically while idle. Client, desktop and Android downloads stay 3.6.5.

## 3.6.5 — October 21, 2026 — Reliable connections and a refreshed desktop

- Release the client, bridge, Windows app and signed Android companion together
  as 3.6.5. Preserve verified updates and the Android production signing identity.
- Refresh the Windows launcher with clearer connection status, setup, runtime
  and update controls. Correct single-instance startup so an unowned existing
  mutex does not silently discard the first launch; retain early restore requests.
- Share unfinished native HTTP ownership on touch-only devices across discovery,
  new requests, Stop and supported client reloads. Keep one independent bounded
  cancellation lane, and retain desktop parallel capacity.
- Enforce Always use relay after failed discovery. Stop oversized or malformed
  relay replies once without polling the same unusable response indefinitely.
- Check the complete UTF-8 companion response, including both JSON escaping
  layers, before expanding large provider bodies. Return a small 413 error above
  8 MiB, preserving the exact receipt and original provider submission.
- Bound expanded mobile reasoning before Markdown formatting and native layout.
  Label the excerpt and preserve full reasoning in model context and persistence.
- Add read-only network and payload capture (`net_capture`). Fixed forwarding
  hooks observe executor and game HTTP, `HttpService` methods, `loadstring`,
  `load`, `require` and queued code without rewriting arguments or results.
  Bounded records redact credentials, link responses to compiled chunks by hash
  or thread, flag code-like responses that never compile, exclude UAI's own
  requests and compiles, and restore hooks on Stop. See
  [the capture guide](docs/NET_CAPTURE.md).
- Add opt-in tool profiles and a `tool_search` toolbox. **All tools** stays the
  default; leaner profiles declare a core set, while hidden tools remain callable
  with the same permissions, groups and conversation scope. See
  [the tool context guide](docs/TOOL_CONTEXT.md).
- Retain large tool results in a durable per-conversation evidence ledger without
  changing the inline receipt. The default 8 KiB threshold skips small results and
  tools with their own persistent home, and identical results are deduplicated.
  Writes are queued and batched off the tool path with a 64-result / 4 MiB bound,
  so a fast model cannot grow the queue or block every call on disk. Settings →
  Agent → Tool evidence can switch to all, large or off. `evidence`
  lists, searches and pages full text or structured data after compaction, while
  `evidence_clear` removes a conversation's ledger. Other conversations remain
  unreadable.
- Add a local, redacted support bundle for bug reports. It collects capabilities,
  provider health, permissions, enabled tools, session metadata, recent HTTP
  failures and logs, while excluding API keys, memory, custom instructions,
  conversation text, file contents and captured payloads.
- Include bridge 3.6.2's verified OpenCode execution permission gate. The reported
  Android SIGSEGV has no native backtrace; these fixes remove reproduced defects
  without claiming to identify or reproduce that device crash.

## Bridge 3.6.2 — October 21, 2026 — OpenCode execution permission gate

- Fix the remaining `OpenCode could not verify that a desktop tool was blocked`
  failure after 3.6.1. OpenCode's native execution wrapper did not always ask for
  permission, and a tool could appear before its pending permission request.
- Install a private execution gate in the isolated OpenCode server, preserving
  the native schemas required by free models. Host tool execution must ask for
  permission; exact UAI calls on the private remote tool server remain available.
  Wait for the matching permission and confirmed interruption before returning
  blocked-action feedback to the Roblox conversation.
- Publish the bridge package as `bridge-v3.6.2`. Existing desktop 3.6.0 installs
  receive it automatically when idle. Client stays 3.6.1; desktop and Android
  downloads stay 3.6.0.

## 3.6.1 — October 20, 2026 — OpenCode tunnel tool recovery

- Keep OpenCode conversations running when the model selects a desktop tool.
  Verify that its permission is blocked, interrupt the native session, and return
  a non-executable receipt so the Roblox agent can select a real available tool.
- Preserve provider order for mixed desktop/Roblox tool batches, including MCP
  calls that arrive out of order. Stop, invalid handoffs and provider errors remain
  terminal; desktop actions are never approved and native prompts are not replayed.
- Release client and bridge 3.6.1. Existing desktop 3.6.0 fetches the bridge and
  web files automatically while idle; refresh the browser and reload the published
  Roblox client. Desktop and Android app downloads remain 3.6.0.

## 3.6.0 — October 19, 2026 — Clearer conversations and reliable connections

- Rebuild the public Project UAI page with a white monochrome palette, responsive
  layouts, an interactive animated 3D centerpiece and SVG motion. Keep installation,
  downloads and the searchable tool catalog close at hand, with pause and
  reduced-motion support.
- Rebuild bridge conversations around the assistant's answer. Each turn has one
  heading and a collapsed activity drawer for tools, thinking and delegated work.
  Expand details when needed; approvals and failures remain visible.
- Give reasoning a readable formatted view with its own Copy action. Present
  errors with a clear explanation and recovery actions, keeping original
  technical diagnostics available in a separate disclosure.
- Find installed OpenCode CLI binaries behind npm and Bun launchers, in common
  Windows user/system folders, active nvm paths and macOS app resources. Handle
  quoted PATH entries and show detected versions with actionable setup guidance.
- Decode compressed companion POST requests before JSON parsing. Previously,
  gzip message bodies produced `invalid executor request` before inference could
  start even when pairing succeeded. Bound both wire and expanded request sizes,
  preserve authentication and same-job retries, and report malformed encodings
  without logging credentials or message contents. The reported Delta failure
  occurs at this decoding stage; its device-specific encoding remains unobserved.
- Redesign UAI Relay around clear connection status, one Start/Stop action,
  short setup steps and compact request activity. Keep advanced settings and
  diagnostics out of the main setup flow while retaining update recovery controls.
- Release client, bridge, Windows desktop and signed Android companion 3.6.0.
  Existing production Android installs keep their signing identity and pairing.
- Keep bridge update status tied to the version actually serving requests during
  an automatic worker replacement.

### Changes since 3.5.6

- Correct the mobile OpenCode guidance. OpenCode now works on Android through the
  UAI Relay app from Discord: install and start the app, then connect it in UAI.
  A user confirmed OpenCode inference on a Delta Android phone after manually
  retrying an initial `Relay rejected the request (400)`. Phone tool execution,
  tool-result replay and background survival remain unverified.
- Add companion 3.5.7's authenticated POST transport for Delta builds where
  `request` fails on loopback but `HttpGet` works. The client discovers through
  `HttpGet` and uses `HttpPost` for pairing and authenticated operations,
  preserving job IDs, deadlines and cancellation. A companion update is required.
- Probe companion request compatibility with unauthenticated hello requests.
  A completed executor exception can try the minimal documented request format
  and distinct native request aliases. A validated, authenticated selection is
  retained for local polling and cancellation; provider requests are not replayed
  to discover a working transport. Diagnostics identify the attempted formats.
- Keep native HTTP timeouts positive after worker scheduling; fractional remaining
  budgets no longer become `Timeout = 0`. The original caller deadline still
  applies and a timed-out native request keeps its slot until it actually ends.
- Allow five seconds per companion discovery and pairing exchange. Report the
  actual connection, HTTP or protocol failure instead of treating every failed
  hello as an absent companion. Discovery remains quiet during background scans.
  See [discovery verification](docs/TESTING_RELAY_DISCOVERY.md).

## 3.5.6 — October 18, 2026 — Mobile relay reliability and automatic updates

- Fix companion request admission by sending finite timeouts as integer seconds,
  matching the Android protocol instead of submitting rejected fractional values.
- Negotiate unlimited default inference with updated companions, removing the
  unintended five-minute client limit while keeping each executor exchange within
  five seconds. Explicit deadlines and older companions retain finite budgets.
  Lost polls reuse the original job; Stop, lost receipts and upstream failures
  stay terminal without replaying inference.
- Authenticate saved pairing, repair explicitly rejected tokens, and rediscover
  a newly started companion when sending instead of waiting through idle backoff.
- Show live client contact separately from saved pairing, plus accepted/active
  requests, received bytes and safe failure categories. Accepted jobs immediately
  own foreground activity and a wake lock. A two-minute ownership lease cancels
  orphaned jobs after Roblox stops polling and releases idle resources.
- Add automatic Android update checks at startup and every 15 minutes while the
  app or relay process runs. Download compatible official releases by default,
  verify size, SHA-256, package/version/SDK and signing certificate, and preserve
  verified downloads across restart. Manual download remains available.
- Require Android installation approval and idle work before replacing the app.
  Persist the owned installer session and admission pause across interruptions;
  resume the relay only after successful replacement or cancellation of that
  session. Explicit Stop remains authoritative.
- Publish the signed Android companion with release metadata and a checksum.
  Earlier debug-signed installs need a one-time uninstall/reinstall and new
  pairing; production updates use the same signing key and preserve app data.
- Add executor loopback/polling/cancellation probes and a controlled delay fixture.
  OpenCode text, tool calls and tool-result replay passed on Windows using the
  companion's Java HTTP library and settings. **Native Android, mobile executor
  behavior and OpenCode acceptance on a phone remain unverified.** OpenCode free
  models remain unsupported on mobile; use Project UAI Free or another supported
  provider. See [mobile research](docs/OPENCODE_MOBILE_RESEARCH.md). (Corrected
  October 18, 2026: mobile OpenCode requires the UAI Relay app from Discord.)
- Ship client, bridge, Windows desktop and Android companion 3.5.6. UI LIB remains
  1.3.0 and SDK 1.0.0. See [companion updates](companion/UPDATES.md) for signing and
  installation details.

## 3.3.5 — October 18, 2026 — Stronger agents and desktop bridge

- Strengthen main and worker prompts with exact native tool-call rules,
  schema-aware arguments, observed targets, complete pagination, safe recovery
  and evidence-based completion. Keep detailed guides on demand.
- Fix the incomplete 128-tool workaround from `fbd093a`: retain access to tools
  beyond the provider's declaration ceiling through a bounded catalog adapter.
  Tool execution still uses the original dispatcher, scope and permissions.
- Refresh the desktop dashboard with persistent OpenCode tunnel, MCP server,
  browser-open and automatic desktop-update switches. Minimize stays on the
  taskbar; closing the app stops its bridge and exits instead of hiding in the tray.
- Check the installed OpenCode CLI version and required API routes, distinguish
  disabled/missing/failed states, and report actionable setup details. Verify
  real native tool handoff and tool-result replay with CLI 2.0.32.
- Improve queued-message review, editing, ordering and clearing in Roblox and
  the browser, preserving attachment ownership and rejecting stale edits.
- Refine bridge assistant responses and tool-call cards with readable outcomes,
  clear progress, and deliberate access to exact inputs and results.
- Ship matching client, bridge and Windows desktop 3.3.5 artifacts. UI LIB stays
  1.3.0 and SDK 1.0.0; the mobile companion is unchanged.

## 3.3.1 — October 17, 2026 — Live bridge previews and interface fixes

- Move native temperature controls to Models → Options → Temperature so they
  no longer squeeze the model list. Soften free-model outlines in Roblox.
- Restore the queued-message count and review action above the native composer.
- Give bridge tool calls compact summaries, clear status and readable errors,
  with full inputs and results available on demand.
- Deliver real bridge text and reasoning previews to Roblox while inference is
  still running. Keep the completed response authoritative and avoid replaying
  buffered Gemini responses as live output.
- Stop counting waiting relay jobs as native HTTP connections. Concurrent bridge
  agents retain capacity for their short polls without inheriting the executor's
  inference deadline. Provider errors and Stop still settle the original job.

## 3.3.0 — October 17, 2026 — MCP, bridge redesign and queued follow-ups

- Connect Claude Code, Codex, Cursor, OpenCode and other MCP clients to UAI's
  Roblox tools over authenticated Streamable HTTP or stdio. The standalone
  desktop executable supports `--mcp-stdio` and discovers the running bridge.
  Tool calls use normal UAI permissions and isolated sessions, with cancellation
  and receipts that prevent replaying uncertain effects.
- Copy an agent setup prompt from Settings → MCP, with the detected connection
  details and instructions to configure and verify the connection.
- Rebuild the bridge workspace and assistant responses. Open Connection,
  Settings and the other management screens as modal workspaces. Improve
  model selection and reasoning controls, show context estimates and compaction
  limits, and remove superseded styles.
- Send follow-up messages while the agent works in Roblox or the bridge. Queue
  them in order for a safe boundary after the current response or tool batch,
  with visible pending status and a separate Stop action.
- Adaptively route included HCNSEC access using small verified tool probes and a
  ten-second request target. Keep provider `auto` when no compatible fast route
  is known; real user prompts are never raced or replayed to measure speed.
  Automatic free routing is enabled by default and can be disabled under
  Settings → Agent → Automatic free routing. A routed request names the selected
  model and points to that setting; disabling it preserves already active work.
- Give free models noticeable rounded green outlines in Roblox and the bridge.
- Support Google's native Gemini protocol, including paginated model discovery,
  image inputs, tool calls/results, thinking controls and scoped signature replay.
  Route OpenCode Go Gemini models through the same adapter.
- Choose Auto, Send or Omit for each model's temperature policy. Honor documented
  restrictions and remember explicit unsupported-temperature refusals within the
  provider/model scope without treating ordinary range errors as compatibility.
- Inspect subagent progress, task, tool activity and results in richer preview
  modals in Roblox and the bridge, with contextual follow-ups for finished work.
- Expand the environment guide with capabilities, permissions, native workflows,
  shared state, cleanup and official sUNC references. Strengthen main and worker
  instructions while loading detailed guidance on demand.
- Prevent removed pictures from returning when an in-flight upload completes.
- Select scripts or actions in Code Library and remove them with one batch
  confirmation. Preserve hidden selections and reject stale deletion previews.
- Improve Explorer subtree navigation, search, multi-selection and field-value
  inspection. Give Remote Spy visible capture duration, scope, filters and call
  summaries with direct caller and Explorer actions.
- Use native text and selection together while dragging or selecting code.
  Calibrate syntax line spacing from native font bounds and stop caret-follow
  scrolling from shifting the canvas during a drag.
- Set client, bridge and Windows desktop to 3.3.0. UI LIB and SDK stay at 1.3.0
  and 1.0.0. See [focused verification](docs/TESTING_3.3.0.md).

## 3.2.0 — October 15, 2026 — Project UAI Free and OpenCode desktop

- Start empty provider setups with Project UAI Free, using included public HCNSEC
  access and its verified `auto` router. Preserve existing providers and credentials.
- Improve the welcome with thanks for continued support, variable capacity/speed,
  possible future free providers and https://discord.gg/9xYyyYuKap.
- Strengthen the direct OpenCode desktop workaround with the live-verified desktop
  identity, retaining compatibility tools and Chat/Responses recovery without a bridge.
  Add an optional desktop bridge path using a separately installed official CLI
  server, with live model discovery, owned sessions and tool handoff to Roblox.
  The CLI binary is not packaged.
- Remove retired OpenCode proxy targeting/recovery, migrate old URLs to Zen and
  retain only AgentRouter on the proper proxy domain, without a Workers.dev fallback.
- Add a separate OpenCode Go preset, catalog and model-specific Chat, Responses
  and Messages routing. Preserve canonical and legacy Go paths, keep paid Go
  outside the free CLI backend, and distinguish subscription, privacy-region
  and retired-proxy refusals. Gemini's native Go protocol is not implemented.
- Clearly mark OpenCode free models unsupported on mobile, including the Android
  companion. Add Discord help to provider, conversation, tool and bridge errors.
  (Corrected October 18, 2026: mobile OpenCode requires the UAI Relay app from Discord.)
- Refresh provider-specific model prices and context/reply limits. Account for
  documented cache rates and long-context tiers, keep unknown prices unknown,
  and show included Project UAI Free usage at zero cost.
- Set client, bridge and Windows desktop to 3.2.0. UI LIB and SDK versions remain
  1.3.0 and 1.0.0. See [focused verification](docs/TESTING_3.2.0.md).


## 3.1.0 — October 14, 2026 — Bridge improvements

- Replace the bridge's UAI logo with a text-only Cowork identity and redesign the
  full workspace: navigation, conversations, connection, providers, tools, agents,
  loops, activity and settings. Rebuild dialogs with stable headers and actions, scrollable content,
  mobile layouts, focus restoration, and protected asynchronous actions. Improve
  provider, model, tool, conversation, import and composer-option workflows.
- Keep mobile navigation compact when conversation text is enlarged. Refine
  dialog, drawer and page transitions while respecting browser system motion
  preferences.
- Reduce sidebar navigation and profile text in the Roblox mobile client, keeping
  touch targets and the text-scale preference intact.
- Select Web runtime on authenticated bridge connection and restore Game runtime
  on disconnect. Show the connection-driven runtime in both Cowork interfaces.
- Quiet routine companion discovery, back off unavailable probes, reject stale
  pairing results, and bound mobile command polls to short waits.
- Remove the overall Cowork request deadline and its setting. Bridge jobs wait
  for completion, Stop or a real failure; short polling calls recover a stalled
  executor request without resubmitting inference.
- Carry OpenCode Responses inference through the bridge, including streamed text,
  reasoning, tool events and image input. Preserve the four October 13 OpenCode
  fixes and selected keys across protocol recovery. Direct requests retain their
  original deadline; Cowork requests have no overall duration limit.
- Keep provider stream errors terminal even when a later completion marker arrives.
- Permanently enable client animations and remove the motion configuration from
  settings, browser controls, commands and saved/imported preferences.
- Highlight deadline errors with a link to the official Discord tutorial help.
- Automatically verify and stage new GitHub bridge releases, activate them only
  after work is idle, retain the pairing token and restore a working version if
  the update cannot start.
- Redesign the Windows desktop app with connection, runtime and update status.
  Detect installed Node.js or download a verified LTS runtime inside the app;
  keep Node.js separate from the app and retain a manual installation link.
- Ship one independent Windows executable with embedded bridge, browser, client
  and license files. Prepare verified files in a private cache automatically;
  no ZIP extraction or adjacent support folder is needed.
- Fetch desktop app updates from GitHub releases automatically, apply on restart,
  and retain the previous installation for rollback.

See [focused verification and limitations](docs/TESTING_3.1.0.md).
UI LIB remains 1.3.0; the embedding SDK remains 1.0.0.

## 3.0.0 — October 13, 2026

Less repeated work when agents inspect, edit and verify scripts, with more
precise tool outcomes and bounded runtime work.

### Script authoring and inspection

- Cache lexical outlines and syntax outcomes by exact source and compiler
  identity. Recheck saved bytes and dependencies; compile execution wrappers
  fresh. Read Code line ranges without splitting the complete source.
- Add `file_find` for filename-only discovery and `script_test` module/case
  selectors for focused verification. Zero matching cases is a failure.
- Verify exact file edits after writing, reuse staged patch hashes, page saved
  actions and templates, and expose typed action/template inputs more clearly.
- Honor advertised script/Explorer page sizes. Retain HTTP and readable web
  responses for contiguous continuation without refetching. Hidden GUI ancestors,
  skipped source files and unavailable retained details remain explicit.

### Agents and runtime

- Rotate ready API keys across successful requests, including model discovery
  and request snapshots. Preserve the selected key during proxy recovery and
  skip rate-limited keys without advancing twice.
- Avoid repeated growing-string copies in fragmented SSE parsing and repeated
  batch rescans during tool-result repair. Prose previews skip tool arguments.
  Responses assembly unifies call identities and enforces call/argument limits.
- Bound recursive schema validation, preserve valid union values, and return
  useful small result receipts immediately. Conversation search adds explicit
  scopes and bounded traversal; product metadata uses a short refreshable cache.
- Include all Anthropic prompt-token categories in context accounting and
  restore persisted lifetime model/hour statistics.
- Coalesce debounce bursts into one scheduled wakeup, skip ASCII runs during
  UTF-8 processing, chunk bytecode encoding, and evict captured calls through a
  private queue. Summary reads avoid copying unrequested argument graphs.

### Tool outcomes and lifecycle

- Report observed clamped/partial property writes. Validate camera batches
  before writing and resolve exact player usernames before display-name matches.
- Own held input until release succeeds; Stop, revocation and unload attempt
  cleanup without claiming to undo native effects. Performance samples and
  temporary interaction listeners release their resources.
- Page IY discovery, accept saved plugin source paths, verify installations,
  and reuse bounded official Gravity source snapshots. Chat history uses stable
  backward cursors and channel filters.
- Cancel unavailable confirmation dialogs, verify embedded icon files
  individually, and reject stale mascot animation callbacks.
- Continue queued questions after cancelling one conversation's prompt, and
  release the composer's parent-size listener when its shell is destroyed.
- Cancel provider connection tests when their editor closes or connection/model
  changes. Ignore stale model discovery after provider selection or lifetime changes.

UI LIB remains 1.3.0 and the embedding SDK remains 1.0.0. Bridge, desktop and
companion changes are outside this release workstream. The site build refreshes
published version metadata, the tool catalog and the documentation mirror.
See [focused verification](docs/TESTING_3.0.0.md) and the
[agent](docs/AUDIT_3.0.0_AGENT.md), [runtime](docs/AUDIT_3.0.0_RUNTIME.md) and
[scripting](docs/AUDIT_3.0.0_SCRIPTING.md) audit records. Work counters and offline
fixtures are evidence of avoided work, not native performance benchmarks.

## 2.8.0 — October 12, 2026

Reliable scripting, clearer failures, larger attachments, and focused audit fixes.

### Script execution and projects

- Distinguish source, compilation, wrapper and stale-revision failures in
  structured tool results. Preserve canonical source paths and reject oversized
  sources before instrumentation. Capture managed-task arguments and multiple
  returns on hosts that expose `table.unpack` without the legacy global.
- Preserve runtime errors and disclose omitted output. Ordinary script errors
  no longer receive a blanket do-not-retry warning when no work remains pending;
  native calls and unmanaged continuations retain their cooperative limits.
- Report project test discovery failures per module and retain completed results
  when the case limit is reached. Invalid test exports no longer erase earlier
  results or prevent unrelated modules from reporting their failures.
- Validate template values, quote string data, clean up temporary monitoring
  connections, and preserve the dispatched tool's success or failure status.
  Reject stale Code proposals before storing them and isolate action inputs.

### Agent and provider behavior

- Deliver structured tool results to the model, including instance/source IDs,
  listings, revisions and continuation cursors. Previously, native tools could
  return those fields successfully while the model saw only a generic sentence.
  Preserve bounded result delivery and retained-detail access.
- Add an on-demand scripting reference with a short quickstart, exact tool
  examples, saved-file and editor workflows, focused debugging, cleanup,
  source inspection and UI LIB guidance. Main and subagents can read the
  relevant sections without adding the whole manual to every request.
- Preserve the required OpenCode compatibility tool declarations and streaming.
  Add clear guidance explaining which declared names are compatibility
  placeholders and point failed calls to the available Project UAI tools,
  without treating them as aliases or expanding a conversation's permissions.
- Give main and subagents concise Luau and source-path guidance matched to their
  available tools. Distinguish syntax compilation from API or behavior checks,
  and stop suggesting memory, naming or task-list tools outside their scope.
- Restrict the default read subagent preset to read-risk tools. Reject unknown
  presets, classify conversation/memory/task-list mutations as writes, and keep
  client diagnostics under `client_status` without replacing `agent_status`.
- Reject truncated JSON arguments for every tool instead of guessing missing
  targets or filters. Normalize memory keys consistently when writing, reading
  and deleting them.
- Keep token-truncated batches out of the repeated-call streak because they did
  not execute. A later complete, repaired call can run instead of being blocked
  as a repeated action.
- Honor supported sampling settings in the Messages adapter. Limit transient
  retry classification inside successful HTTP responses to explicit error
  fields, so ordinary response text cannot accidentally trigger a retry.
- Support Zen models that only speak the Responses protocol. A request for one
  switches to that lane automatically on a protocol refusal, carries the
  standard tool declarations, and is remembered per endpoint and model.
  Free-tier lockout and unsupported-protocol refusals no longer count toward
  provider benching.

### Larger attachments

- Raise text and code attachments and browser uploads to 10 MiB per file, with
  a larger per-draft budget and a matching pending-upload allowance. Large
  inputs still become verified `pastes/` files read with the file tools, and a
  failed save never falls back to sending the source inline.

### Readable results and permission review

- Keep Code editing and previews readable when syntax highlighting fails;
  render run output literally so logs do not depend on the Lua lexer.
- Show complete permission arguments and source with expandable previews and
  a full-argument viewer. Allow, Deny and dismissal settle once and release
  the prompt before presenting the next queued request.
- Retain complete orphaned tool results, count unread failures in Latest, and
  provide Show failures to open the relevant result bodies. Existing disclosure
  and scroll choices remain under the reader's control.

### Source inspection and decompilation

- Validate decompiler output before accepting or caching it. Reject empty or
  comment-only notices, invalid UTF-8, oversized source and service documents;
  continue to the next available fallback when native output is unusable.
- Stop starting fallbacks after a source request expires or all its readers
  cancel. Bound bytecode requests and retry waits, discard late completions,
  and keep native operations counted until they actually return.
- Install luacid in a private environment without replacing executor globals.
  Remove its unbounded response cache so explicit Refresh can obtain fresh
  source. Distinguish an unavailable decompiler from a service that was tried
  and failed, without exposing raw service or host error bodies.

### Runtime tools and release maintenance

- Correct typed remote prefixes such as `vec3:` and document `string:` for
  literal prefix text. Parse numeric components as complete finite values,
  including exponents, without silently accepting extra coordinates.
- Report failed input adapters accurately, verify hierarchy changes, and restore
  the previous Gravity selection when an update fails where restoration is possible.
  Bound fallback world/performance scans and disclose incomplete results.
- Protect executor capability probes, retain fractional wall-clock deadlines
  during temporary clock failures, preserve nil callback arguments, and validate
  calendar keys. Redact more credential formats in logs, including source labels.
- Add bundle-to-source line ranges to the generated manifest, fix website risk
  filtering and the bulk-read example, and synchronize animated catalog counts
  with their generated text. Update active release references to 2.8.0 while
  preserving historical reports. UI LIB remains 1.3.0 and embedding SDK 1.0.0.

Verification scope and recorded results are in
[the 2.8.0 checklist](docs/TESTING_2.8.0.md).

## 2.7.0 — October 9, 2026

Portable files, faster routine work, and clearer reasoning and provider feedback.

### October 11 update

- Stop presenting a failed decompile as script source. A decompiler that fails
  returns a comment notice rather than raising, so the notice is rejected, the
  bundled luacid fallback is tried, and its own failure is reported with the
  reason instead of being cached or displayed as code.
- Install the bundled luacid fallback with the executor's bytecode and HTTP
  functions pinned behind the host's own globals, and refuse unreadable or empty
  bytecode before a request. It now works where a host compiles chunks into a
  narrower environment. `lune run test/luacid_fallback.luau` covers it with the
  real Luau compiler.
- Retry an empty success from the decompile service instead of storing it as an
  empty script, so a transient empty response cannot stick for the session.
- Add the ByteFall service as a second bundled decompiler fallback, so a host
  that cannot run the compiled luacid client still has a plain-HTTP path.

### October 10 update

- Refresh model/provider identity on fallback requests. Isolate request-hook
  edits from saved conversation history, registered tool schemas and later attempts;
  honor cancellation and replacement frame callbacks before dispatch.
- Release tool waiters promptly on Stop or permission/scope revocation without
  closing native continuations. Discard late progress/results and prevent old
  invocations from reviving after a new turn or restored permission. Invalid dynamic
  timeouts use a finite fallback, and fractional deadlines are reported accurately.
- Shorten and share main/subagent instructions, remove conflicting workflow rules,
  and include specialized guidance only for the tools offered in that request.
  Routine work no longer requires a task list, delegation, or repeated planning.
- Read relevant or explicitly requested skills and reuse unchanged bodies still
  in context. Bound the enabled skill inventory to 3 KiB with an omission notice;
  the complete inventory and bodies remain available through paginated reads.
- Replace injected memory values with a 2 KiB key index. Search saved keys/values
  or read exact keys with continuation offsets, keeping old workarounds available
  without treating them as current instructions or reordering stored entries.
- Give subagents the current model, host instructions, reply language, tool scope
  and their own task list. Let follow-up requests take precedence over the original
  assignment while retaining useful evidence.
- Clarify ordinary Roblox client actions and distinguish local effects from
  server-confirmed results. Direct agents to inspect available actions and report
  specific limits; game rules or anticheat alone do not justify blanket refusals
  of ordinary scripting requests.
- Make tool discovery match execution permissions, including explicit allow/ask
  rules in read-only mode. Preserve capability checks and conversation scopes.
- Distinguish permission rules and user declines from unanswered approval timeouts
  or cancelled prompts. Late answers cannot execute a settled call or save a rule;
  agents continue other allowed work without an extra confirmation.

### Earlier 2.7.0 changes

- Use one concise filesystem contract for file tools, search, compilation and
  execution. Preserve canonical paths and existing nested folders; generate ASCII
  game folders and recover from inaccessible saved Unicode paths without moving data.
- Resolve different executor listing bases against actual files. Keep leading
  spaces, reject ambiguous paths, and retain usable entries from incomplete listings.
- Preserve damaged or future-format game-folder identity files instead of silently
  replacing them during prompt construction.
- Default new configurations to Low reasoning effort. Preserve saved choices,
  expose Provider default, and explain the real request and output limits.
- Show the same global effort control in the model modal when Reasoning support
  is enabled for any model. Preserve documented scales, expose Provider default,
  and follow external setting changes without leaving subscriptions after close.
- Default new access settings to Allow everything while preserving saved modes
  and explicit tool rules. Use the same label in the composer.
- Label clipped reasoning as an excerpt instead of showing an apparent 5,999-token
  limit. Retain that label across replay; format folded reasoning only when opened,
  reuse parsed text during resizing, and keep plain text readable if formatting fails.
- Keep standing instructions ahead of live metadata for a more reusable prompt
  prefix, and guide routine work toward focused actions and relevant checks.
- Add the existing Project UAI brand mark to its profile-menu entry and support modal.
- Preserve bounded, redacted provider error details from JSON and plain-text SSE
  failures. Failed streams remain terminal, including after partial output.
- Keep live answer and reasoning preview limits independent, and probe each
  unreadable game folder only once during recursive discovery.
- Repair an output-ceiling refusal that names the field in the gateway's own
  spelling (for example HCNSEC's `field MaxTokens invalid`): lower the ceiling to
  the bound it states, retry, and remember it for later turns.
- Point OpenRouter app attribution, the Cowork bridge download and the published
  loader and site links at the project's new Project-Ptolemy repository after the
  move from the personal account. Saved OpenRouter providers are updated on the
  next start; a referer set by hand is left alone.

## 2.6.0 — October 4, 2026

Reliable context, consistent game files, and theme controls.

- Compact older complete tool exchanges within a long task while preserving the
  current user request and recent full evidence. Bound rolling summaries and
  reserve space for them; require a smaller context before committing changes.
- Include tool arguments, exact paths, search cursors, previous summaries, and
  active-task context in bounded summary input. Preserve history on cancellation
  or failed manual compaction; explain the result in Compact now. Automatic
  unavailable summaries retain labelled bounded excerpts instead of only drop notes.
- Count summary calls in usage, count structured tool arguments in estimates,
  and retire historical tokenizer-error overhead after context shrinks. Bound
  replies to remaining known context, enforce temporary caps after provider
  overrides, and let smaller fallback models attempt compaction once.
- Keep internal subagent coordination reminders from displacing the actual user
  task. Recognize equivalent consecutive tool batches despite JSON key order or
  whitespace, while preserving distinct argument types.
- Make reads, listings, search, writes, appends, edits, and deletes share reusable
  `files/...` paths. Remove the inconsistent prefix handling that created extra
  `files/` directories. Real nested directories and legacy paths remain reachable.
- Select game workspaces deterministically by PlaceId, reuse existing folders,
  and keep display names separate from safe filesystem names. Preserve readable
  Unicode and emoji, use host NFC normalization when available, handle reserved
  Windows names, and bound long names. Existing folders are not renamed or merged.
- Verify migration destinations before deleting originals. Preserve conflicting
  files, failed/partial copies, nested content, and incompletely listed directories.
- Add bounded pagination to `file_list`; increase default bulk-read slices within
  the existing shared result budget and reuse equivalent path reads within a batch.
  Keep existing search cursors and ordered exact-edit validation; add no new tools.
- Use cached game metadata and exact workspace paths in main/subagent prompts.
  Guide scoped inspection and related bulk reads without requiring whole-game
  scans, decompilation, or preparatory file creation.
- Add a separate ProjectUAI section to the player profile menu, with project
  information and Star us on GitHub. Open the repository when supported, with
  clipboard and selectable-link fallbacks. Keep the existing What's New section.
- UI LIB v1.3.0 builds on its existing Light/Dark palettes and live bindings:
  add a built-in sun/moon mode icon beside the window controls, `GetTheme`, `ToggleTheme`, optional
  `ThemeToggle=false`, appearance persistence in existing profiles, and improved
  custom-accent foreground contrast. Preserve controls, drafts, overlays, and layout.
- Validate with focused context, filesystem, tool, provider, subagent, and UI
  checks. The complete native test suite was not run. See the
  [investigation and validation report](docs/INVESTIGATION_2026_10.md).

## 2.5.6 — October 3, 2026

Live subagent monitoring and lower client overhead.

- Start delegated work in the background by default, returning an agent ID
  immediately. The main agent continues independent work and checks progress
  periodically with `agent_status`, using bounded waits only when it needs a
  child's result. Collect reports before the final answer; Stop and terminal
  parent exits stop unfinished children. Explicit blocking dispatch remains available.
- Revamp subagent details with the current step, provider/model, tool progress
  and results, latest delivered text and reasoning, elapsed time, and final
  report. Keep Stop available while working. Buffered connections show output
  when the provider response arrives.
- Update existing subagent cards and detail rows at a bounded rate, preserving
  reading position and controls. Limit retained activity and previews; release
  view subscriptions when closed and reset current activity on follow-up runs.
- Fix modal fitting that could trigger `Maximum re-entrancy depth (80) exceeded
  calling task.defer`. Coalesce layout events into one pending fit across frames,
  skip unchanged dimensions, reuse header measurements, and cancel work on close.
- Remove per-event listener-list copies while preserving nested events,
  subscription changes and yielding callbacks. Idle code editors and previews
  blink their caret without rescanning syntax or measuring unchanged text.
- Refresh the sidebar subagent count only when the count changes. Tighten the
  spacing between the profile name and provider, including larger text settings.
- UI LIB remains v1.2.1; the embedding SDK remains v1.0.0.

## 2.5.5 — October 3, 2026

Tighter client spacing and calmer modal transitions.

- Open modals, Settings and Quick Chat with a short fade at their final size.
  Remove entrance scaling that repeatedly reflows text and controls. Closing or
  reopening during a transition settles cleanly, and reduced motion is immediate.
- Reduce modal header padding and remove unused body space from confirmations
  that contain only a description. Keep actions and fields reachable above the
  keyboard.
- Group settings labels, inputs and help text together, use consistent section
  spacing, and keep compact rows side by side when their contents fit.
- Tighten provider form notes, welcome cards and release-note groups; hide empty
  provider hints. Keep starter actions readable as the available width changes.
- Remove doubled gaps around fenced code blocks and the empty sidebar space
  below collapsed navigation. Align conversation headings and folder actions
  with the other sidebar rows.
- UI LIB remains v1.2.1; the embedding SDK remains v1.0.0.

## 2.5.0 — October 2, 2026

The desktop interface on mobile, clearer small text, working layout choices, and
ten tools for creating modular scripts.

- Use the original desktop interface on mobile with layout dimensions, spacing
  and radii reduced to 55%. Keep the normal sidebar, header, welcome view,
  composer, Quick Chat, Settings, Providers and Code tabs. Remove the separate
  mobile navigation and destination, document, category and provider pickers.
- Keep the compact layout while raising the text baseline to at least 10px
  before the user's text scale and standard icons to at least 12px. Give tiny
  drawn icon strokes whole-pixel bounds and a minimum one-pixel thickness.
- Make the Layout setting take effect on mobile: Sheet uses the bottom, Panel
  the right edge, and Window the centre. Each explicit layout remembers its own
  placement per orientation. Auto retains its compact placement, and desktop
  window settings remain independent.
- Preserve live fields, drafts, selections and scroll positions through rotation,
  keyboard changes and sidebar toggles. Keep Minimize, Maximise and Close in the
  shared header, with the launcher available after minimizing.
- Scroll the original Code and inspector composition when height is limited,
  keeping its normal tabs, action rows and native inputs. Keep shared menus and
  form actions bounded above the keyboard, and retain Settings category drafts.
- Add `project_scaffold` and `project_map` to stage a working modular script and
  inspect saved file hashes, function outlines and literal dependencies.
- Add `project_patch`, `project_patch_read` and `project_patch_apply` for reviewed,
  coordinated file changes with version checks and verified writes. Refuse
  conflicting files and unsaved bound editor drafts before applying.
- Add `project_patch_restore` and `project_patch_discard` for conditional recovery
  and checkpoint cleanup. Checkpoints belong to the conversation and expire after
  ten minutes or unload. Multi-file writes are not atomic; partial results are
  reported and unknown or externally changed bytes are never blindly restored.
- Add `script_analyze` for host syntax diagnostics and literal project dependency
  checks. Report missing compilers explicitly; full Luau type and Roblox API
  analysis are not included.
- Add `script_test` for declared behavioral tests with assertions, fixture data,
  fresh module caches per case and failure reports. Tests use managed client
  execution and share native game state; they are not an isolated test process.
- Add `project_build` to compile and export a deterministic standalone `.lua`
  bundle with source line locations and a recovery checkpoint, without running it.
- Update the main and subagent prompts for source review, coordinated edits,
  build inspection and focused testing. Document the manifest, tool API and limits
  in the [script project guide](docs/SCRIPT_PROJECTS.md).

## 2.4.0 — October 1, 2026

Mobile spacing, touch workflows, provider recovery, and community access.

- Keep ordinary mobile typing in one compact composer row in either orientation;
  expand explicitly for longer drafts. Reduce nested card, dialog, header and
  navigation padding while preserving full touch targets. Return more space to
  history results when a keyboard is open.
- Keep Quick Chat drafts and selection through rotation; mobile Return inserts
  a newline. Vertical swipes across sliders scroll the page without changing the
  setting, and cancelled gestures release their input ownership.
- Give mobile Code navigation and document selection dedicated pickers, retain
  editing space above the keyboard, and adapt Find controls to narrow widths.
  Settings categories retain their forms and scroll positions when revisited.
- Tighten source-block and reasoning insets. Keep Copy reachable beside long
  metadata, and resize nested code, table and reasoning viewports above keyboards.
- Retry explicit unauthorized-client refusals from official OpenCode and
  AgentRouter endpoints once through `puai-proxy.davidzk.tech`, then retain the
  new Base URL. Requests and keys pass through the proxy, which has a shared
  90,000-request daily limit. Invalid keys, unrelated errors and custom endpoints
  do not cause a switch; cancellation and the request deadline still apply.
- Offer an optional community HCNSEC key in provider setup, without replacing a
  user's saved provider. Discover available models or enter an ID manually.
- Add a Discord invitation after five minutes of use and an idle pause, at most
  once per client load and every two weeks. It waits for a visible idle chat or
  home screen, with no draft, keyboard, active request, reading position or other
  dialog to interrupt. Not now keeps the cooldown; Don't show again or successful
  Copy invite stops reminders. The menu remains available for manual access.

## 2.2.0 — October 1, 2026

Modal polish, workspace cleanup, agent-named conversations, and donations.

- Keep modal and dialog cards rounded at the bottom, and show a description-only
  confirmation in full instead of clipping it to one line. Opaque footers, the
  settings navigation bar, and mobile navigation no longer square the card's
  edge: each inner edge stays straight against the body while the outer corners
  follow the card's radius.
- Let the agent name a conversation from the user's request once its subject is
  clear, so the list reads as topics rather than opening lines. A conversation
  the user has named keeps its title -- the rename tool is not offered there, a
  direct call is refused, and subagents have no title to set.
- Delete files and folders from the Files pane, from the toolbar, the right-click
  menu, or the row's close control, behind one confirmation. Deleting drops the
  file's binding, and the workspace root is never deletable.
- Fall back to the bundled luacid decompiler when the host has none or its
  decompiler fails, so `script_source` still reaches source through the
  executor's own bytecode and HTTP functions.
- Add a Donate entry to the profile menu: Donate with Robux opens the Project
  Ptolemy donation place after a confirmation, and Ko-fi copies its link.
- Rebuild model pricing and the model directory from the OpenRouter and LiteLLM
  datasets, covering current and newly released model ids.

## 2.1.1 — September 30, 2026

Long streaming and Remote Spy reliability.

- Keep long streamed replies: the frame budget no longer discards a valid answer,
  frames are assembled as they decode, and a long response no longer benches the
  provider after three attempts.
- Restore the client's thread identity for deferred work, so a capture-view refresh
  scheduled from a Remote Spy hook is not refused when an executor drops the
  injected identity on scheduled threads.
- Report a failed capture-view refresh once instead of aborting the view and
  repeating several times a second.

## 2.1.0 — September 30, 2026

Native mobile improvements, conversation folders, UI LIB v1.2.1, and embedding SDK 1.0.0.

- Add conversation folders: choose a game, Universal, or a custom folder when
  creating a chat; optionally name the chat, move existing chats, rename folders,
  and remove folders while keeping their conversations in Universal.
- Improve the native mobile client in short keyboard layouts: keep form actions
  scrollable at full touch size, reveal focused fields through clipping and nested
  scrolling, and filter/search mobile conversation history by folder. Keep New
  conversation and workspace actions reachable by scroll above a keyboard.
- Polish UI LIB on mobile with slimmer content padding, wrapped section titles
  and dialog actions, pinned dropdown search when space permits, and picker
  targets that reflow while open. Vertical swipes no longer change horizontal
  sliders or color bars; hide, rotation, and cancellation release scroll ownership.
- Add embedding SDK 1.0.0 with UI-free boot (`ui = false`), reuse without toggling
  (`reuse = true`), public hooks/permissions, and explicit native conversation
  navigation. Existing standalone loading still mounts the application.
- Add owned integration scopes for cleanup, UAI/Roblox subscriptions, hooks, and
  custom tools. Unregistering an owned tool releases its pending approvals and
  invalidates cooperative calls without removing a later replacement.
- Add structured requests with exactly one success, failure, or cancellation
  outcome, protected progress/completion callbacks, cooperative Stop, and waiting
  with optional timeout. Session removal and client unload settle pending requests.
- Add named conversation lookup/open without implicit selection, duplicate-ID
  rejection, and creation options for activation and ephemeral history.
- Validate session options, copy tool filter maps, and preserve conversation tool
  policy and budgets across persistence. Skip unsupported or invalid saved policy
  while retaining its file; older histories keep their legacy defaults.
- Expand the [embedding guide](docs/EMBEDDING.md), add a
  [UI-free SDK example](examples/embedding/sdk.lua), and migrate workbench lifetime
  handling to owned scopes. Add focused offline SDK and example coverage.

## 2.0.5 — September 27, 2026

Responsive long chats, real image input, and UI LIB v1.2.0.

- Mount nearby messages and Markdown chunks while measured spacers preserve
  scroll position. Minimize and navigation suspend rendering and release timers;
  restoring keeps the measured rows and reconciles retained updates without
  losing the draft or reading anchor.
- Batch browser snapshot layout, preserve reading position, and defer
  streaming preview paints while the browser document is hidden.
- Send actual PNG/JPEG/WebP content through the bridge to Chat Completions and
  Anthropic Messages image blocks. Keep compact, conversation-owned references
  in Lua; preserve retry identity and report expired current attachments explicitly.
  Reload the updated client and restart the updated bridge. A vision-capable model
  is required; older clients cannot accept these image sends.
- Add a pinned UI library sidebar profile with the local player's headshot,
  display name, username, and game. Keep readable fallbacks during Roblox lookups.
- Use text for library navigation and action labels, including dropdown selection
  states and disclosure buttons. The frame-drawn Project UAI mark and the
  minimize/close/resize window glyphs remain. Legacy tab Icon fields are ignored;
  the fixed `Project UAI | UI LIB.` attribution stays.
- Add owned, reversible transitions and reduced-motion support for library
  entrances, controls, pickers, and notifications. Settle interrupted animations,
  retain visible focus, and stop remeasuring every control during window dragging.
- Update the public guide, examples, in-game notes, and regression coverage for
  viewport lifecycle, provider image payloads, profile layout, and motion cleanup.
- Add a comprehensive [embedding reference](docs/EMBEDDING.md) and
  [assistant workbench example](examples/embedding/README.md) for custom host UIs,
  sessions, tools, hooks, provider setup, state binding, and cleanup. Expand the
  UI library's embedded agent guide with application and extension patterns.

## 2.0.0 — September 26, 2026

Project UAI UI LIB and shared script interface guidance.

- Introduce the standalone [UI library](docs/UI_LIBRARY.md), loaded from this
  repository through `loadstring`. Project UAI is now 2.0.0; the new library's
  independently versioned API starts at 1.0.0.
- Provide buttons, toggles, checkboxes, sliders, text and numeric inputs,
  searchable single/multi-select dropdowns, segmented controls, keybinds, color
  pickers, labels, paragraphs, dividers, badges, and progress indicators.
- Include responsive tabs and sections, search, dark/light themes, text scaling,
  dialogs, notifications, minimize/restore, and desktop resizing. Compact layouts
  account for safe areas and keyboard obstruction.
- Guide main agents and subagents to declare controls and write application logic.
  The bundled `ui_library_docs` reference supplies the exact API offline; starter
  and showcase scripts demonstrate it without custom GUI construction.
- Own control state, validated configuration import/export, optional profiles,
  callback tasks, input listeners, and script cleanup in the library. Reusing a
  window Id releases its previous window and registered resources.
- Keep the fixed `Project UAI | UI LIB.` footer without a leading separator and
  draw the mark and icons from frames, so no uploaded asset is required. Dropdown
  options accept a player profile image at the start of the row and in the closed
  field, the minimize/close controls carry no resting fill, and minimize leaves a
  draggable, branded restore pill. The existing agent client UI is preserved.
- Publish both bundles and manifests with the 2.0.0 release. The
  [manual audit and validation record](docs/UI_LIBRARY_AUDIT.md) documents library
  coverage and the remaining native Roblox rendering/input checks.

## 1.9.0 — September 26, 2026

Cowork browser workspace, executor installation, and UI reliability.

- Rework the browser workspace with quieter surfaces, responsive navigation,
  clearer setup, local themes, accessible controls, and restrained motion.
- Download bridge packages with `.txt` extensions for restricted executor
  filesystems. Verify pinned packages, restore filenames with Node, and preserve
  the previous launcher after failed downloads or reinstalls.
- Render incremental responses without rebuilding stable Markdown blocks.
  Reconcile saved replies, show provider errors and replay gaps, and bound
  command, response, and preview memory.
- Add validated PNG/JPEG/WebP previews with upload progress, cancellation, retry,
  ownership, and reload recovery. The model receives text markers only.
- Preserve full text/code drafts asynchronously, guard repeated sends, and show
  delivery recovery when an acknowledgement is lost.
- Organize bridge tests under `bridge/tests/`; replace obsolete plans and handoff
  logs with the [bridge guide](bridge/README.md) and lasting native documentation.
- Keep the composer and task controls reachable on short screens, wrap long
  provider URLs and dialog titles, and anchor Jump to latest above the composer.
- Preserve pending answers, permission choices, open tasks, and keyboard focus
  during live updates. Show each permission request's conversation and refresh
  provider, model, and permission selections without discarding active edits.
- Keep errors inside their dialog, recover token entry after authentication
  failures, and correct light-theme contrast, code hover states, and high-contrast
  focus and Stop controls.
- Number this Cowork release consistently in the changelog, in-game notes,
  client bundle, and generated website.

## 1.8.0 — September 25, 2026

Chat stability, provider compatibility, and native client improvements.

Available in game under **App menu → What's new**, also reachable from
**About → What's new**. Reload the updated native bundle to see the bundled notes.

- Correct provider URLs for loopback/LAN hosts, IPv6, custom prefixes and query
  strings. Scope discovered model lists and learned request repairs to their
  connection; preserve manual models after discovery/auth failures.
- Default vLLM to optional auth, add llama.cpp/SGLang presets, avoid unsupported
  Ollama tool defaults, preserve object-shaped tool arguments and recognize small
  local context/output limits. Honor bearer auth for Messages gateways.
- Apply local identity/auth defaults when choosing a preset inside Add Provider.
  Connection edits discard fetched model choices and cancel obsolete discovery
  without losing manual ids. Switching presets clears the previous gateway URL.
- Preserve full paths and identity/auth headers in gateway sockets, accept split
  and combined SSE events, clean up late connections, and allow HTTP fallback only
  before dispatch. Document the custom gateway contract and remove obsolete
  transport-ceiling claims. See [provider compatibility](docs/PROVIDER_COMPATIBILITY.md)
  and [native release evidence](docs/NATIVE_COMPLETION.md).
- Preserve dialogue during long tool/subagent runs with independent history
  budgets. Keep call/result pairs and worker summaries together, save the same
  retained history, disclose history limits, and recover surviving dialogue from
  older context-only or activity-only saves.
- Draw the window directly on every device and maximize it without rebuilding
  the interface. Preserve reading position across refreshes and layout changes.
- Replay long conversations in bounded slices while queuing incoming events;
  cancel stale replay on switch, clear and destruction. Release expired GUI rows,
  nested code rows, timers and replay buffers as history rolls over.
- Add **Message options → Refresh conversation** for recovery during live work.
  Fall back to readable source when Markdown rendering fails, preserve original
  worker timings/counts, and search retained dialogue after model compaction.
- Record native behavior and validation in
  [the implementation report](docs/NATIVE_COMPLETION.md).
- Include these changes in the in-game notes and restore the unread marker when
  notes change within the same client version.
- Remove the 8,192-token executor reply ceiling from both provider adapters,
  including native HTTP fallback. Keep configured output budgets and model limits.
  Render buffered replies immediately, forward real socket previews, and request
  concise progress messages between work steps. Center Add in the horizontal
  provider list, including after resizing.
- Repair the token context breakdown's category widths and shared accounting.
  Estimate prepared system/schema overhead, calibrate against dispatched history,
  invalidate measurements after provider/endpoint/model changes, and coalesce
  live refreshes with cleanup on close.
- Unify source/decompile provenance, explicit errors, deduplicated bounded requests,
  refresh generations, display pinning and expiry. Inspected Source and decompiled
  documents are read-only; editable extraction is explicit and never runs source.
- Guard Explorer hierarchy actions with the displayed selection identity/revision;
  distinguish primary, focus, anchor and clicked objects. Cancel stale queries,
  retain canonical pages and show runtime/display limits and incomplete counts.
- Reuse shifted syntax and line measurements, bound long-line drawing, share UTF-8
  coordinates, show multiline selection and search matches, and recover source
  expiry. Improve compact layouts, scoped shortcuts, autosave retry and conflicts.
- Use one Remote Spy target resolver, selected-target/30-second defaults, neutral
  hook attribution and explicit retained-wrapper status. Require portable-script
  review, open caller source outside hooks, and export frozen capture/source
  provenance. Account for late pinned completions and revoke agent capture promptly.
- Bound native workers, logs, callbacks and response parsing. Clean up after errors
  and preserve cancellation. Native timeout/unknown-outcome requests are terminal;
  this supersedes the historical smaller-request timeout retry described below.
- Keep transient progress out of retained transcripts, restore the newest saved
  conversations, and preserve unsaved threads beyond the memory retention target.
  Reject repeated run dispatch and stale Library removal confirmations.
- Reset stopped subagents for follow-up, keep queued follow-ups cancellable and
  reject duplicate dispatch. Honor the displayed concurrency range and prevent
  unlimited workers from inheriting the disabled finite queue budget.
- Add a fail-fast native verification command, performance contracts, actual Luau
  syntax compilation, deterministic module manifests and generated-output checks.
  Current features/limits: [native contract](docs/NATIVE_CLIENT.md). The bundle,
  generated site and in-game notes identify this release as **1.8.0**.

## Workspace organization — September 24, 2026

- Guide the agent to organise game work under `files/<place name> (<PlaceId>)/`, with authored and edited scripts in the game folder root and decompiled or dumped source in its `dump/` subfolder. Reserved path characters in the place name are dropped so the folder stays valid.
- Keep the per-game layout a default rather than a boundary: the file tools still reach shared utilities, other places' folders, cross-game notes, and `pastes/`, so the agent reads and writes outside the current game's folder whenever the work calls for it or the user names a path.

## 1.7.0 — September 24, 2026

- Rebuild the Coding tab around shared Luau documents, native multiline editing, line numbers, Find/Go to line, indentation, explicit Run/Stop, retained output, a script/action library, and typed action inputs.
- Add a workspace file browser rooted at `UAI`, with expandable folders, file opening, Save/Save as, and disk-conflict checks that preserve edited drafts.
- Keep syntax highlighting visible while editing, show the caret and selection, and restore each document's cursor position. Keep Run and Save adjacent, with Stop shown while a run is active.
- Stabilize Explorer selection and expansion during live refreshes, keep context actions attached to the clicked object, and retain horizontal scrolling for deep trees.
- Make remote capture available directly from Start/Pause/Stop, expand incoming event discovery, and preserve filtered calls and edited replay drafts as results arrive.
- Replace History and Game changes with searchable timelines and inline reviews, including before/after values and conflict-aware Restore/Undo actions.
- Add consistent inner padding and outer spacing to Coding buttons, toolbars, document tabs, search controls, and dialog actions. Crowded toolbars scroll, focused actions stay reachable, and tree rows allow room for larger text and touch targets.
- Verify Coding layouts at 320, 390, 620, and 960 px with pointer/touch input, comfortable/compact density, and enlarged text. Native game testing remains separate from these source and geometry checks.
- Add verified Code persistence with two snapshots, preserved legacy/damaged data, explicit save status, revision checks and changed-build protection. Closing a view retains its document; navigation and rebuild retain drafts.
- Add native Explorer with lazy hierarchy, cancellable search, stable object IDs, desktop/touch multiple selection, typed supported properties/attributes/tags, guarded hierarchy actions, source opening, bookmarks, world picker and metadata export. Recorded property/attribute changes support conflict-aware Undo.
- Add native Remotes with explicit capture scopes/lifetimes, incoming events, host-dependent outgoing capture, pause/stop, bounded typed values, view/admission filters, traffic rules, reviewed one-shot replay, generated scripts, offline import and verified split exports. Capture state remains visible on the minimized launcher.
- Converge instance/script/remote tools on shared services, preserve native-call arity, reject stale references/revisions, and paginate source/capture/result details. Direct calls work without a compiler; timed-out calls report outstanding status and are never retried automatically.
- Add lifecycle cleanup and agent-authorization revocation without changing model tool limits or concurrency. No third-party Dex/SimpleSpy window is downloaded or launched.
- Document native client workflows and capability limits, including source access, capture backends, and the scope of Game changes Undo.

## Context and provider improvements — September 23, 2026

- Learn model context windows from provider refusals, persist them in `agent.forceContext`, and compact then retry the same turn once before provider fallback.
- Merge previous rolling summaries with newer history, preserving earlier facts if a summary request fails.
- Add **Message options → Context breakdown** with distinct colors for system prompt and tools, messages, rolling summary, and unused space, plus the model window and compaction point.
- Show before/after token estimates in compaction notices and align their status dots with the text.
- Add a delete button for each saved memory while retaining **Forget everything** and live list updates.
- Feature AgentRouter with its registration requirement highlighted, the Anthropic Messages protocol, and its required Claude Code identity enforced for requests and model discovery.

## Documentation — September 23, 2026

- Document the planned native Explorer and Remotes integration, including provenance, shared services, controls, capability fallbacks, and verification. Those features subsequently shipped in 1.7.0; the old plan has been retired in favor of the current native documentation.

## 1.6.0 — September 23, 2026

- Save inputs over 8,000 bytes intact as verified files in `UAI/pastes/`, up to 2 MiB each. Send a compact file reference instead of copying the source into the conversation. Short inputs remain inline.
- Upload long browser inputs and code attachments separately in ordered chunks. Native and browser composers support attachment-only sends, preserve surrounding instructions, and keep drafts when saving or sending fails.
- Read saved pastes in UTF-8-safe slices of at most 6,000 source bytes, including batch reads. `file_search` accepts explicit `pastes/` paths; explicit file scopes cannot be shadowed by similarly named workspace files.
- Add Project Gravity integration: inspect the live shape catalog and settings, start/stop/pause, target players, configure formations and controls, and invoke real shape buttons through Gravity's native handlers.
- Complete Gravity controls with paginated held-part inspection and session-scoped IDs; native selection, pin/manual/shape assignments, group movement, rideability, physics overrides, and release actions. Stale IDs, changed selections during shape loading, invalid batches, and unsupported runtimes are rejected before mutation.
- Add native core/shape keybinding edits with conflict checks, favorites, manual Slingshot launch/charge, and a complete settings reset. Expose interface, FPS, visual performance, core color, ignore tags, and Part Control panel defaults with live effects and refreshed controls on desktop and mobile.
- Add `gravity_plugin_read` for the module guide, working template, and local/official source. `gravity_plugin_write` accepts saved source paths, verifies files, validates setup once, and registers or reloads custom shapes with cleanup. Desktop and mobile Gravity launchers pass their live context; the integration follows reloads and unloads.
- Add `gravity_launch` to download and run the official Project Gravity loader from UAI when it is not already present, report the live status, and reload it on `force`. Shape inspection and the plugin guide now cover the `FrameTracking` flag.
- Keep loaded plugin callbacks usable after setup while respecting explicit task cancellation. Verify restored source after a failed plugin write before reporting recovery.
- Guide the main agent and subagents toward successive batches of normally 1–4 independent tool calls, instead of emitting dozens at once. Tool-call limits and concurrency settings are unchanged.
- Size automatic compaction to the model: when a model's context window is known, older turns are summarised starting at `agent.contextFraction` (80% by default) of it, with `agent.contextTokens` as a hard ceiling. Context pressure is calibrated against each provider's reported prompt-token count, so the system prompt and tool schemas are counted rather than estimated. A **Compact now** action in the composer's message-options menu folds older turns on demand, and the **Summarise old turns** switch now gates only the paid summary while the conversation is still trimmed to fit.
- Show a live context-window counter beside the model in the composer -- the share of the budget the next request will spend. Give the agent a proper way to review earlier conversations: `conversation_list` triages threads with their opening request, `conversation_read` returns a condensed digest by default (or the verbatim transcript with `full=true`), and `conversation_search` now returns each thread's id so it can be opened.

- Replace the temporary mobile dragging fix with a landscape-focused touch layout: compact multiline input, searchable conversation navigation, wider action sheets, and full-width settings forms.
- Preserve drafts, selections, open forms, and separate landscape/portrait placement through rotation. Keep the keyboard clear of input and focused form fields, and restore the launcher when minimized.
- Keep attachments in a bounded horizontal strip and retain access to them from Message options when keyboard space is tight. Mobile Enter adds a line; Send submits.
- Keep desktop styling, layout, and saved placement independent of the mobile changes.

## 1.5.0 — September 20, 2026

### Added

- `iy_players` resolves IY selectors to live player names before targeting commands, with bounded text and a complete structured name list.
- `iy_control` manages native IY events, keybinds, aliases, waypoints, settings, and repeat loops. Alias and waypoint inspection includes pagination; waypoint removal and clearing default to the current place, with `all_places=true` for clearing every place.
- IY settings now include `gui_scale` and `logs_webhook`, applied through native commands with asynchronous dispatch and saving reported explicitly.
- Add `iy_plugin_read` and `iy_plugin_write` for custom plugins with shared globals, multiple commands, aliases, syntax checks, returned-table validation, and live reloads.

### Improved

- The desktop profile control shows your Roblox headshot beside a clearer name and provider hierarchy. Its menu adds a matching identity header, a live provider summary, roomier actions, and visible hover and open states, with an initial fallback while avatars load.
- `iy_cmds` shows native argument signatures and short descriptions alongside names, aliases, and plugin origins, retaining compatibility with older IY versions.
- Buffered HTTP uses an 8,192-token default reply ceiling through `agent.executorReplyCeiling`, without changing the saved `agent.maxTokens` setting. Configured WebSocket streams, the enabled web relay, and explicit token overrides bypass this default; set the new option to `0` to disable it.
- Both provider adapters can retry a request that returns nothing after 20–130 seconds with a smaller reply and reduced reasoning effort when available. A valid completion saves the working ceiling for that provider and model so later turns can start smaller.
- File-writing guidance favors targeted `file_edit` and `file_edit_many` changes to keep replies within executor request windows.
- `check_luau` accepts saved scripts by `path`, matching `run_luau` and saved-paste reads. Large-script guidance uses small sequential writes and checks/runs by path to avoid sending source repeatedly.
- Main and subagent prompts require reading every enabled skill first in every new or resumed conversation. Skill bodies and inventories paginate within the result budget; restricted subagents gain read access without skill mutation tools.

### Fixed

- Alias and waypoint edits validate inputs before changing live state, refresh IY's GUI, and clear tables in place. Coordinate waypoints use validated, floored values instead of IY's buggy coordinate command; deletion preserves other places' waypoints.
- Failed WebSocket connections apply the safer ceiling when falling back to HTTP. Cancellations and already-minimal requests skip recovery retries, and malformed or empty replies do not create learned token caps.
- `file_write` and `file_append` reject content over 2 MiB per call before writing, preserving existing files.
- Interrupted write arguments cannot be repaired into partial edits or scripts. Token-limited tool batches run no calls and ask the model for smaller complete requests.
- Profile headshots explicitly resolve and preload with bounded retries. Images remain renderable while loading; closing a view discards late results while native requests finish on live coroutines.
- Managed script stopping uses cancellation flags instead of closing native coroutines, removing UAI cancellation paths that can leave Roblox callbacks trying to resume a dead thread. Self-cancellation, finished handles, long delays, and callbacks after a successful run use the same guarded lifecycle. External engine waits retain an explicit cancellation limitation.
- Failed turns release their busy state and invalidate old tool contexts; starting another main or subagent turn cannot revive failed or stopped workers.
- The minimize/restore launcher preserves the grab offset, waits for a drag threshold, tracks one pointer, and separates dragging from activation. Focus loss and rebuild clean up listeners; temporary viewport and keyboard changes preserve the preferred placement.
- Align task markers and notification content across text sizes and input modes. Preserve task disclosure choices, cap long plans, and exclude skipped tasks from completion progress.
- Add conversation titles and Open chat actions to notifications. Preserve other unread conversations, keep notification stacks within the available viewport, and stop the busy pulse when work finishes.

## 1.4.0 — September 19, 2026

### Added

- `instance_query` combines name, class, and tag filtering with selected property and attribute reads. `instance_get_many` inspects up to 20 known paths, retaining successful results when another path is missing.
- `file_search` searches literal text across workspace files with filename globs, case selection, line numbers, byte offsets, and resumable cursors.
- `file_read_many` reads up to 12 workspace files or saved pastes within one shared output budget. `file_edit_many` preflights up to 20 ordered edits to one file before a single write.
- The public showcase includes copyable starter prompts and a searchable catalog generated from the real bundled tool registry.

### Improved

- Instance searches traverse incrementally, stop when a page fills, and cooperate with Stop. A one-result query in the regression fixture inspects one node in a 3,000-node subtree without calling `GetDescendants`.
- File-search cursors can resume directly at a byte offset. Repeated file slices share a bounded cache within a batch; the cache ends with the call.
- The agent prompt guides combined queries, selected fields, batch reads, exact edits, and continuation handling to reduce unnecessary tool round trips.
- The public website has a new responsive layout, stronger text contrast, keyboard focus styles, a skip link, reduced-motion support, and video that plays on request.
- `node tools/build_site.js` generates the public catalog and release counts and synchronizes the root and `docs/` publishing copies. It refuses a stale Lua bundle; `--check` verifies without writing.

### Fixed

- Parsed, JSON-quoted instance path segments preserve names containing dots, brackets, quotes, control characters, or surrounding whitespace. Known Character, CurrentCamera, and PrimaryPart references resolve as instance links.
- String property coercion preserves whitespace; scalar numeric conversion rejects nonfinite values. Schema validation enforces batch array limits.
- Search results expose unreadable files and incomplete inventories. File searches bound directory, file, and line scans and count skipped files toward their whole-file read budget. Stopped edits report cancellation; stale files are preserved and unchanged edits avoid writes.
- Repeated website copy clicks retain their original labels. Clipboard failures offer text selection and visible feedback. Mobile navigation resets on link clicks, Escape, outside interaction, and viewport changes.
- Public tool names and counts match the shipped registry. The site no longer describes managed execution as a security sandbox or claims a fixed setup time.

## 1.3.0 — September 19, 2026

### Added

- `check_luau` compiles source without executing it.
- `file_edit` performs exact replacements, including empty replacements and explicit replace-all. It refuses missing, ambiguous, overlapping, or stale matches and bounds edited files to 2 MB.
- `file_read` and `script_source` return contiguous slices with byte offsets for reading the remainder. Saved-paste references work with bare, `pastes/`, and `UAI/pastes/` paths.

### Improved

- `run_luau` reports print/warn output, readable tables, cycles, and multiple return values, with bounded UTF-8 output. Loop checkpoints preserve source literals and line numbers.
- Execution deadlines are configurable from 1 to 60 seconds, defaulting to 10. The call waits for functions scheduled through its `task.spawn`, `task.defer`, and `task.delay` wrappers; Stop, deadlines, errors, and unload cancel managed tasks.
- Parallel tool results reach the transcript as each finishes while retaining the original order in model context. Progress updates identify their call.
- Roblox and Cowork show distinct execution states; exact edits have Before/After listings. Cowork includes multiline code fields, typed controls, validation, copyable output, and improved small-screen and keyboard behavior.

### Fixed

- Compile/runtime failures now produce failed tool results. JSON repair only changes syntax outside quoted strings and refuses unfinished string arguments.
- Explicitly canceled Luau tasks stay canceled after their parent succeeds, including on hosts without working native cancellation; self-cancellation stops the current task immediately.
- Dispatch rechecks tool-group and conversation restrictions after approval and skips stopped calls. Failed and stopped turns return to Ready.
- Explicit filesystem refusals and listing failures are reported. Append fallback preserves existing contents when reading fails. Windows path suffixes and control characters cannot bypass scope validation.
- Send acknowledgements preserve newer drafts and attachments, including edits that return to the original text. IME confirmation does not submit; unavailable browser storage does not break chat; asynchronous attachments remain with their original conversation.
- Tool-only restored transcripts stay visible; missing saved results stop displaying “Running.” Child summaries and scoped progress render correctly.
- Targeted Lua checks retain canonical module IDs and resolve imports outside the selected subtree.

### Execution limits

Managed execution is not a security sandbox or a rollback mechanism. Dynamically loaded code, engine calls, and callbacks registered on engine signals are outside its cancellation guarantee. On hosts without usable `task.cancel`, managed waits cooperate with cancellation and the result explains any remaining uncertainty. Successful scripts may still register persistent engine callbacks; their later work is outside the completed tool call.

Earlier release notes remain in `src/runtime/changelog.lua` and the in-app **What's New** view.
