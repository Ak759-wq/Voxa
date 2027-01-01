# Voxa 0.7.0 · Execution review

In Live mode, prefix all spoken examples below with **Hey Voxa**. The optional extension is only for YouTube.

The reported “No matching browser document” message came from the Accessibility fallback. Voxa reached it because the Chrome reader had not supplied a usable result. The screenshot proves recognition succeeded. It cannot tell us whether the extension was installed, the native process launched or the page was ready.

## YouTube on Google Chrome

1. Run the installer with --chrome. In chrome://extensions, enable Developer mode and reload **Voxa · YouTube links**. If missing, choose Load unpacked and select ~/Library/Application Support/Voxa/YouTube. Verify version 1.4.0. Pin the extension via Chrome’s puzzle icon.
2. Refresh a normal www.youtube.com search results page. The OK badge confirms a handshake with the native executable. OFF means disconnection. Hover for the error. A question mark means the toolbar action could not find an eligible link. Clicking the pinned icon is an action. It opens the first visible regular video in this tab even without a native connection. Browser autoplay rules apply.
3. To test voice integration without playing anything, stop live mode. In the project directory run **bash Check-YouTube.command**. Switch back to Chrome within six seconds and wait five seconds. Read the Terminal result. The test uses a fresh request ID. It prints no URLs or page text.
4. Start live, return to Chrome, say “Check YouTube” then “Play the first video”. Allow macOS Automation for Chrome. If Chrome blocks autoplay, use the player’s Play button. Check YouTube is separate from the toolbar click. The Accessibility fallback now tries to locate the current document from the window center before traversing the whole tree. It never clicks that point.

## WhatsApp on macOS

Enable Settings → Voice → Live dictation into the focused field. Use Guide with no selected window. Give Voxa Accessibility permission. Start live and open the intended chat yourself. Click the empty message box and say “Type I will be five minutes late”. Check the draft and send it yourself. No contact search, recipient selection or automatic sending. The app requires a supported focused text field. Search fields, secure fields, control characters and sensitive phrases are blocked. If insertion is unverified, check the field before repeating. A focus change can interrupt a partially typed draft.

## Reference evidence

[Freefall's executor](https://github.com/walidboulanouar/freefall/blob/fa158a33c32015ba89e0bc81e23e38678ca09824/app/Sources/FreefallClient/Executor.swift) checks input focus and verifies edits. Its [event poster](https://github.com/walidboulanouar/freefall/blob/fa158a33c32015ba89e0bc81e23e38678ca09824/app/Sources/FreefallClient/EventPoster.swift) supports process-targeted Unicode input. Voxa previously required AXSelectedText to be writable in every app and recognized only one of its two WhatsApp identifiers for dictation. The new path targets WhatsApp only, checks focus for each chunk and never uses the clipboard.

[Skydive's public description](https://openai.com/index/meet-skydive/) describes continuous audio and screen context. No private Skydive implementation was available. Voxa uses on-demand browser and Accessibility observations. These tests do not establish parity.

Offline validation covers Swift command logic, focus policy, Unicode chunking, native message framing, a simulated extension worker and synthetic YouTube markup in Chromium. The Mac installer checks Swift compatibility before upgrade. Only a test on the target Mac can confirm real Chrome permissions, actual playback and WhatsApp field behavior.
