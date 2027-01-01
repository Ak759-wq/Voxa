# VOXA 0.7.0 · Mac development preview

A native Swift screen assistant with a floating command bar, animated desktop pointer and approved Accessibility actions. This is an independent evolution of Drift. The archive contains source and build scripts. No Apple binary was built or notarized in the Linux development environment.
**Start here** — Read [DEMO.md](DEMO.md) for installation, the rehearsal and architecture. Run `bash Install.command --check` on macOS to check without replacing an installed copy.

## New in 0.7.0

**Live commands now require “Hey Voxa” by default.** Prefix every spoken example below with this phrase in Live mode. Typed input and Talk once are unchanged. Echo reduction is enabled by default in Live. This is a speech filter, not speaker authentication. Use a physical microphone and headphones.

See [the updated demo](DEMO.md) for native front-window controls, supported presses, screen checks, optional local Ollama agent tasks and YouTube pause or resume. The regular installer does not require Chrome. Leave the window picker empty for front-window commands. The selected-window workflow below remains separate.

## Earlier browser and voice features

See [the execution review](EXECUTION.md) for the Chrome connection test, WhatsApp draft setup and limitations. The Chrome toolbar button can open the first visible video independently of the native host. WhatsApp live dictation now uses process-targeted Unicode events. It does not press Return.

## Voice follow-ups

Separate finalized commands arriving during a short pause can now be handed off independently for common browser and Settings sequences. “Play it” can resume a verified Chrome watch page. “Check YouTube” refreshes the tab context when it finds a video. Reader 1.4.0 acknowledges a request before looking for links and skips navigation transitions. A disconnected reader falls back to Accessibility sooner.

## Focused typing and playback

Settings → Voice → Live dictation enables immediate single-line “Type …” insertion in Guide when no window is selected. Click a regular editable field first. Outside WhatsApp, Accessibility must expose a writable selection and a caret with no selected text. TextEdit, Notes, Pages, Chrome, Firefox, Safari, WhatsApp and Practice are eligible, depending on the field. No clipboard or Return key is used. Keep it off around private conversations. Edit pauses listening so you can correct the command bar.

Reload the 1.4.0 Chrome extension and refresh YouTube. Play requests can now send a short-lived video ID to the focused YouTube page via the native host and request playback from its player. The player can decline. A dispatched play request can finish after Stop. Error timings appear in recent activity.


Local live speech can reconnect once per 30 seconds after an established stream fails. Incomplete phrases are discarded. Pause between commands. Short finalized video commands use the faster app timing. The three-slot queue keeps fresh, independent app opens and pointer requests after a failure. Relative actions expire. Without a selected window, start model requests with “Ask AI” during live speech.

For an optional local YouTube reader, run bash Bridge/Enable.command on Mac. In chrome://extensions enable Developer mode and Load unpacked from ~/Library/Application Support/Voxa/YouTube. Reload YouTube. Say “Check YouTube” with Chrome in front. Chrome Automation access is still needed to check the tab. The reader answers on demand with the page URL and first visible video ID via a local native host. Voxa validates the request and page before navigating. A missing reader falls back to Accessibility. This does not stream your desktop. Remove the extension via Chrome and remove the local.voxa.links.json manifest in ~/Library/Application Support/Google/Chrome/NativeMessagingHosts to disconnect it.

Run bash Storage.command for a report. Add --tidy for individual prompts. Check each folder for edits before choosing y. Keep your latest project and any needed backups. New tests clean up their own cache.

## Browser and voice commands

With Chrome, Safari or Firefox in front, say **Open the first link**. Voxa looks for an eligible, visible HTTPS link in page content, using Accessibility. It prefers the top row and then the leftmost link. Order depends on the elements the browser exposes. On YouTube this means a regular video link, including on the home page. No prior search is necessary. A signed-out home page may have no videos. Chrome uses Automation to check the active tab. Keep the intended page visible and avoid sensitive content.

Try **Play the first video** on YouTube. If the Chrome reader is unavailable, Voxa checks the matching watch page for the English YouTube player controls Play (k) and Pause (k). It can press Play once. If it cannot verify playback it says so. It does not clear consent prompts. To open an address directly, say **Open example dot org** or type **Open https://example.org/Help**. Only HTTPS domain addresses without credentials or ports are supported. Links go to the browser and may redirect.

**Close Antigravity** requests a normal quit of one matching application. Save prompts can stop it. **Hide Antigravity** leaves it running.

In Settings → Voice, select the closest speech language, then add comma-separated Vocabulary hints for names. These are user defaults, so keep sensitive material out. Restart live mode to apply changes. Hints influence recognition but do not remap commands. Allow longer pauses gives local live speech 0.9 seconds of quiet before dispatch. If legacy recognition times out with partial text, Voxa skips that command and listens again in live mode.

## Controls

Use Home to start a live session, speak once or run a typed command. The overlapping rectangles button floats the command bar (Shift-Command-J). Workspace holds capture and action controls. Under Settings, select Voice, Permissions or Model & API key. Recent activity shows locally measured task durations after dispatch. See DEMO.md for the rehearsal checklist.


## YouTube and app launches in 0.7.0

Say **On YouTube search ocean waves and open the first video** or **Play ocean waves on YouTube in Chrome**. Another option is **Search YouTube for ocean waves** followed by **Open the first video** within 90 seconds. A play command with a topic defaults to YouTube. The browser receives your search. In Chrome, try **Open YT in Chrome** → **Search Apna Collage** → **Play first video**. Voxa checks the active tab’s ID and URL with a fixed AppleScript. macOS may ask to allow Voxa to control Chrome under Privacy & Security → Automation. JavaScript from Apple Events is unnecessary. Keep the same YouTube tab selected. Voxa should refuse a changed tab. On Safari and Firefox, a first-video follow-up reads the current results, but navigating to a new URL may still open another tab.

Keep the results in front. First-video actions use macOS Accessibility to read links in the focused browser window. Voxa checks the matching page for visible watch links. Shorts and playlist links are skipped. Chrome, Firefox and Safari may expose different information. If page consent, an unsupported browser or missing links prevent verification, the search remains available. Player controls and browser playback policy can limit playback. Search alone needs no Accessibility permission.

**Open Settings** launches System Settings. Follow with **Open Privacy and Security**, then **Open Microphone**. Other supported sections include General, Storage, Bluetooth, Wi-Fi, Screen Recording, Sound and Accessibility. Voxa requests specific macOS pane links. Availability varies by version and macOS accepting a link does not prove the pane was displayed. No toggles are changed. **Open Voxa settings** opens this app’s preferences. App discovery checks running apps and direct subfolders in the Applications folders. Discovery stops waiting after six seconds, and launch requests after eight seconds. macOS can still finish a delayed launch. An app with no regular window may have controls in the menu bar.

## Using live voice in 0.7.0

Try **Open Chrome** → **Search YouTube** → **Search for Swift tutorials** → **Open Purge**. Pause briefly between phrases. You can also say **Search YouTube for Swift tutorials in Chrome**. To look up YouTube on Google, say **Search Google for YouTube**. Search commands go directly to the search website via your browser. The site receives your query. No OpenRouter key or window selection is required.

Voxa remembers the last supported search site for 90 seconds. Google, YouTube, GitHub and Wikipedia support searches. Stop clears the context. The live local speech path can queue three follow-ups while an app opens. A queue older than five seconds expires to avoid delayed actions. These are specific follow-ups, not full conversational memory.

If Purge has no unique match, choose **Match app…** and select Purge.app once. This ends live mode. Restart it when ready. The shortcut saves the name and application path locally. Clear these in Settings → Voice → Forget app shortcuts.

For the persistent microphone path, use Start live with legacy speech off. The silence threshold is 0.45 seconds for finalized app opens, pointer and stop commands with a voice signal. Other live commands keep the 0.6-second threshold. Actual latency depends on transcription and the target app. Speak a separate phrase for each command.

Try “Open Visual Studio Code”. The aliases VS Code, V S Code and VSCode use its registered bundle. If the transcript says “Open VSCO”, Voxa first looks for VSCO in Applications, your user Applications folder and System Applications and Utilities. Only if no match exists does it try the registered VS Code app. Other unrecognized open requests check those directories locally by app filename and bundle names and never trigger a cloud question. An exact match can launch an installed application outside the built-in app list. Only built-in apps support subsequent hide, show and quit commands.

Click **Start live** once with **Run after I pause** enabled. Say **Open Chrome**, wait for **Listening**, then say **Open YouTube**. Use **End live** or say **Stop listening**. **Talk once** is for a single turn. The voice shortcut starts live mode when automatic run is enabled.

Voxa opens known destinations through macOS without calling a model. Say **Open YouTube in Chrome** to specify the browser, or use **Open YouTube** within three minutes of opening Chrome, Safari or Firefox. Otherwise Voxa uses a supported foreground browser or the macOS default. Other supported sites include Gmail, Google, Google Maps, Google Drive, Google Docs, YouTube Music, GitHub, ChatGPT, WhatsApp Web, Wikipedia and Reddit. Browser handoff does not confirm that the page loaded.

**Send text once** is a separate privacy decision for a cloud question. Permission to use a microphone or launch Chrome does not authorize sending the transcript to a provider.

## App plans

- Say **Open Calculator then hide it then open Notes**. Directly requested app sequences run without a review dialog by default. Voxa checks each app before advancing. It stops on failure and reports which step failed. Previous actions remain in effect.
- **Hide it** or **Show it** uses the last verified app for up to 45 seconds. A quit or Stop clears that reference.
- General questions with no selected window can use the configured model as text. **Ask AI** forces the text route even with a selected window. The model can propose opening, showing or hiding supported apps named in the request. Review each proposal. Text planning shares the model settings used for screen guidance. Cloud transmission requires confirmation.
- The floating bar offers **Text AI** while waiting for a window. A 20-second idle wait skips the request in hands-free mode. The voice endpoint checks microphone activity alongside transcript timing.
- See the [source comparison](DEMO.md). The optional command `bash Build.command --check` type-checks the full Mac source and runs the portable suite without installing or changing the current app.

## Upgrading from an earlier version

Quit Voxa with Command-Q. Extract this archive. In Terminal run:

```bash
cd ~/Downloads/Voxa-0.7.0
bash Build.command --upgrade
```

The upgrade builds and checks the new app before moving the previous matching bundle into a hidden backup directory under ~/Applications. The terminal prints its location. This does not reset privacy permissions. The default signature is ad hoc. If you already use a signing identity you can supply its name with VOXA_SIGN_IDENTITY. A different signature may require reauthorization. Avoid repeated builds during diagnosis.

Open Settings → Permissions → Verify access. The preliminary CoreGraphics result is only a hint. ScreenCaptureKit lists available windows directly. To test a real frame, open an ordinary TextEdit document, choose Workspace, select its window and click Capture. A preview confirms the frame was obtained. Verify access alone does not take a screenshot. A successful window list with zero eligible windows is different from an authorization error.

Accessibility trust is checked separately. A read-only Finder role query tests communication when trusted. Test microphone for 3 seconds checks live input without recording a file or invoking speech recognition. The report under Show running app in Finder is selectable. Share just those diagnostic lines if needed. They exclude your key, path, window titles, audio and screen contents.

## Build on your Mac

Use macOS 14 or newer and current Apple Command Line Tools (Swift 6 compiler in Swift 5 language mode, macOS 15 or newer SDK recommended). Apple silicon is the primary target. The scripts build for the host architecture.

1. Unzip the project. Open Terminal in the Voxa-0.7.0 directory. If needed run `xcode-select --install` and wait for installation.
2. Run `bash Test.command` for offline logic checks, then `bash Build.command`. This builds Voxa.app locally, ad hoc signs it, verifies the signature and opens it. The script installs in ~/Applications and refuses to overwrite an existing copy. Quit previous builds before installing.
3. For a harmless practice target, run `bash Practice.command`. It creates and opens Voxa Practice.app. No data leaves the fixture itself.
4. In VOXA, review the access explanation. Grant Screen Recording only to list and capture windows. Grant Accessibility to use desktop actions. Use the same Mac permission to try the practice checkbox. Reopen the app after permission changes and use Verify access. The agenda workflow requires neither permission.
5. Use the wind menu in the menu bar to reopen VOXA. Stop with the button, menu or Option-Command-period when registered. Esc is local to the panel. Stop clears the session key and snapshot. It cannot retract a transmitted request, an already dispatched action or a saved file.

## Voice access, hands-free and pointer

Quit older copies. Open ~/Applications/Voxa.app each time. Settings → Permissions → Show running app in Finder reveals the exact copy. After changing permissions, quit and reopen that same app. Use Verify access to check Accessibility trust and screen window enumeration without capturing an image.

On supported Macs with macOS 26+, Swift 6.2+ and a macOS 26 or later SDK, select English (US) and press **Prepare local speech** in Settings. Grant microphone access and wait for language files to download if needed. SpeechAnalyzer works independently of the Speech Recognition privacy list. Setup does not record sound. The microphone test checks audio input only. Older tools or unsupported devices use legacy recognition. Only legacy mode needs both privacy permissions.

**Start live** opens a floating bar. Leave it open. Wait for Listening before each request. On-device live mode keeps the microphone and analyzer open across local app and website commands. A pause of about 0.6 seconds helps separate commands. Up to three finalized commands can wait up to five seconds during local execution. Screen tasks, review and AI requests pause the stream. Legacy speech restarts each turn. End with End live, the menu bar, or “stop listening” while listening. Option-Command-period stops the task too. Expanding or minimizing the bar, switching to a full-window review (including cloud sharing), closing the window, or encountering a recognition failure ends live mode. Start it again when ready. Use a quiet room because other voices may trigger commands. If enabled, online recognition may send each listening turn to Apple.

Say **Show pointer**, click the arrow at the left of the bar or choose **Test pointer** to display a small indigo arrow at your current mouse position for about two seconds. It does not capture, click or require permissions. For a target, choose Workspace → Guide, select and capture a window, tap the screenshot, uncover that spot and choose Point on desktop.

## Start by speaking

Open Home and click **Talk once** to shrink the window to a floating bar. Wait for Listening. Say “Open Calculator” and pause. The transcript appears in the command field. A recognized launch command opens the app without a model or a screen capture. Press Finish to end early. Stop clears the session. **Control-Option-Space** toggles voice while Voxa's main window is open and the shortcut is available. Option-Command-period remains Stop.

In Settings → Voice, turn off Run after I pause to edit the transcript before pressing Run. The default requests on-device US English. English (India) and Hindi are options if supported by your Mac. Fixed command phrases currently use English. Recognition uses Apple's Speech framework. No voice model is bundled. When on-device recognition is unavailable, use typing, try another language or choose legacy mode and explicitly allow Apple online recognition. That option can send audio to Apple. If denied in legacy mode, check both privacy panes for Voxa, reopen and try Talk again. If the input is silent, check System Settings → Sound → Input.

## App controls

Try **Hide WhatsApp** and **Show WhatsApp** with the native Mac app running. Then say **Close WhatsApp**. Voxa requests a normal quit immediately by default. Close, Quit and Exit ask the named application to quit normally, including all its windows. No force quit is used. If the application stays open, check for a save prompt. Finder quit is disabled.

In 0.7.0, **Settings → Voice → Ask before quitting apps** starts off, including on upgrade. Turn it on to review a direct command containing a quit anywhere in the sequence. Any voice heard during live mode can trigger an app command. If the named app is already closed, the sequence continues without another quit attempt. These local commands work in Guide without a window selection, screenshot or model. They operate on named supported Mac applications only. To close a WhatsApp Web tab, use the browser directly.

## What you can do

- **Open Calculator**, **Open TextEdit**, **Open Finder**, **Open Preview**, **Open Safari** or **Open Notes**. Other supported launches include Chrome, Calendar, Mail, Music, Messages, Maps, Reminders, System Settings, WhatsApp, Photos, Firefox and Visual Studio Code. Try “Could you open Chrome, please?” Launches and local templates work independently of screen mode. They run immediately with automatic run enabled.
- **Agenda for Project kickoff** opens an editable local agenda preview. Choose a folder to save a new file and open it in TextEdit. The app verifies the saved bytes.
- In Home, list and select an authorized window. In Guide, say **Show me Agenda ready** with the practice app selected. An exact unique OCR match points without using a model. Other questions use your selected vision model.
- In Execute try **Scroll down** in a supported scroll area or **Type Hello Ada** in a disposable TextEdit document with a caret. Voxa checks the control at the center of the selected window. If the center misses, choose the spot manually in Workspace. Review the action before approving it. A click matched by OCR also requires approval. AI suggestions still require Review. App sequences support up to five app actions. Screen clicks, typing and scrolling remain separate actions with individual approval.
- For cloud questions, review the captured window in Workspace, press Ask and confirm. Local Ollama questions can run directly. The microphone audio is never included in the vision request. The transcript can be sent with the picture.

## Screen assistance

Guide is the default. If a screen request needs a window, the floating bar holds the transcript and pauses hands-free listening. Use ↻ to list windows if necessary, select one and press Run. Skip discards that request and resumes a live session. The bar shows the last result while listening. App launches can highlight a visible window using its position without capturing a screenshot. The launch highlight is temporary and does not track a moving window.

- **Ollama** is the default. Install and start [Ollama](https://ollama.com/), then run `ollama pull qwen2.5vl:3b` if you want that model. Use Discover installed models. VOXA checks the first 40 entries and requires a local model reporting vision support. Model downloads require internet. Configure Ollama for local use only. Disconnect externally to test offline operation.
- **OpenRouter** lets you [get a key](https://openrouter.ai/keys) and find free vision models. Choose a result, enter your key, then test. The free-only filter checks the public catalog again before each inference. It requires an image input, text output, a :free ID and zero listed prices. No automatic model retry or provider fallback. Availability and billing remain subject to the provider.
- **Gemini** and **Custom** require disabling Free only. Check [Gemini pricing](https://ai.google.dev/gemini-api/docs/pricing) and use a currently available image-capable model ID. For custom endpoints enter a trusted HTTPS Chat Completions base URL including its version path before entering the key. Fees may apply. Confirm each cloud request, including tests. Text tests do not prove vision support.
- Select **Choose a window** or use Workspace → Refresh. Select a visible window and capture once. Expand Read text locally for offline OCR. Review the image before asking. Use Start live in Home or the floating bar for live transcription. Read aloud uses system speech synthesis.
- **Preview** requests a plan. **Observe** returns text. **Guide** can mark a point on the desktop. None of these modes sends input.

## Use the floating bar and pointer

1. Choose a visible window and capture it. Keep the target uncovered. Press **Float** or **Shift-Command-J** to switch to a draggable, always-on-top command bar. You can also choose Float command bar in the wind menu. **Expand** restores the full window.
2. In Guide or Execute, ask for the location of a control. A valid model suggestion shows a small indigo pointer for about four seconds. Alternatively, click a spot on the expanded screenshot and choose **Point**. This manual path requires no model. If the bar overlaps the target, drag it aside. Cloud questions from the bar expand for image review before you press Ask again.
3. Expand to Workspace. In Execute choose Click, Type, Scroll up or Scroll down. Press **Review**. Inspect the live control and action, then approve once within 20 seconds. Stop with **Option-Command-period**. Do not move the mouse during dispatch. Recapture after each action.
4. The pointer is a click-through visual guide. The macOS Accessibility API presses the control under the marker without moving your physical cursor. Each action is user-approved. The model cannot trigger an action on its own.

| Action | Supported targets |
| --- | --- |
| Click | Calculator digit buttons, Preview zoom and page buttons, Finder navigation and view buttons, Voxa Practice checkbox |
| Type | TextEdit document or practice title. Place the caret with no selected text first. A single line up to 500 characters is inserted at that caret. The marked spot picks the field, not the character offset. |
| Scroll | Mark content inside a vertical scroll area in TextEdit, Preview, Finder or Practice. Each action requests 15% of the scrollbar range. |

English Accessibility labels and writable controls are required. Apps may expose different roles or labels by macOS version. Unsupported actions fail closed. If the result says Dispatched, inspect it before proceeding. Only confirmed readbacks say Verified. There is no unrestricted clicking, unattended input, workflow recording or bundled voice recognizer.

## Troubleshooting

If compilation fails, check the first error in Voxa-build.log next to Build.command. This file contains compiler output and can include local paths.

If windows are missing, check Screen Recording, relaunch, make the window visible and refresh. Refresh after resizing or renaming. Rebuilding may require reauthorizing an ad hoc signature. If the global shortcut is occupied, free it and click Verify access. Practice execution stays disabled without it. If the checkbox is missing, ensure a single fixture window with no modal dialog is open. If a model is missing, update Ollama or refresh the provider catalog. HTTP 429 requires waiting for quota or explicitly choosing another model.

See [architecture, limitations and demo](DEMO.md).
