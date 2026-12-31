# Interface languages

The interface is available in English, Brazilian Portuguese, Spanish, Indonesian,
Simplified Chinese, Vietnamese, Thai, French, German, Russian, Turkish, Polish, Japanese,
Korean and Filipino. **Settings > General > Language** chooses one.
Everyone is asked once, on the first start and before the password setup, with the language
of their Roblox client suggested first. **Match Roblox** uses the language of the Roblox client.

Menus, buttons, settings, the chat page, permission prompts and vault setup are
translated. Long technical explanations, the Code page, tool names and error details are
in English. Right-to-left languages are not laid out yet. Messages, conversation titles, model names and code are never translated. The
language the agent answers in is a separate setting, **Reply language**.

## Add a language

1. Copy a file in `src/ui/languages`, such as `es.lua` (the most complete), to the code of the new language,
   such as `sv.lua`.
2. Set `name` to the language's own name and `locales` to the start of its Roblox locale
   (`"sv"` matches `sv-se` and `sv-fi`; `"zh-tw"` is preferred over `"zh"`).
3. Translate the values. Leave the English keys as they are, and keep each `%s` and `%d`
   in the same order. A text you leave out is shown in English, so a file can be partial.
   French, German, Russian, Turkish, Polish, Japanese, Korean and Filipino are: some
   settings, hints and conversation menus are still in English there.
4. Run `luajit tools/bundle.lua --native` and `luajit test/languages.lua`.

The bundle includes the file, and the client finds it by itself: it appears in Settings
and is used for matching Roblox players. No other code has to change.

## Write translatable text

- `P.text`, `P.button`, `P.field` placeholders, menus, dialogs, toasts and settings rows
  translate a fixed English text by themselves. Add its key to the language files.
- For a text with values, use `language.format("Step %d of %d", index, total)`.
- When code sets `.Text` itself, use `language.text("Ready")`.
- Pass `raw = true` for anything a person, a model or the game wrote.
