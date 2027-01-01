# Voxa · Hackathon demo
**0.7.0 | Swift for macOS | Local speech and desktop actions**

Voxa turns spoken or typed commands into actions on a Mac. It remembers recent apps and browser context, uses a local command parser for common tasks and validates the target before acting. Cloud planning is optional. The core demo needs no API key.

## Install and rehearse

Requires a Mac, Apple Command Line Tools and macOS 14 or newer. Continuous on-device speech needs macOS 26, a current SDK and Swift 6.2 or newer. The archive is source. Quit Voxa using Command-Q and extract the ZIP into Downloads.

```bash
cd ~/Downloads/Voxa-0.7.0
bash Install.command
```

The installer checks the app source and runs logic tests before replacing an older build. It keeps the previous app as a hidden backup under ~/Applications. If macOS asks, grant permissions to ~/Applications/Voxa.app and reopen it. Screen Recording permits capture. Accessibility permits supported actions. Chrome Automation is separate. The Chrome helper is optional.

1. Choose your headset or built-in microphone in System Settings → Sound → Input. Avoid a virtual device that mixes speaker sound. Use headphones in a noisy demo space.
2. In Voxa → Settings → Voice, choose the closest supported language and prepare local speech. Keep “Require Hey Voxa” enabled. Leave legacy speech off when local speech is available. If your audio device cannot use echo reduction, switch that option off and use headphones.
3. Turn on Ask before quitting apps. Use a non-sensitive document. Leave the floating window picker at Choose window. Choose Guide for pointing or Execute for supported navigation. Start live and click into the app to demonstrate.
4. Speak **Hey Voxa** at the beginning of every live command. Use a short pause between turns. Other people or a recording saying the phrase can still trigger it. Use End live and Talk once for manual control. Stop cancels work that has not already been dispatched.

## A one-minute demo without an extension or model

Open this guide as a document with headings visible in a scrollable Mac window. Keep the floating bar visible. Use the microphone indicator to show when listening is active.

| Say | What to check |
|---|---|
| Hey Voxa, check screen | The bar shows the front app and number of text regions recognized locally. |
| Hey Voxa, scroll down | Voxa sends a scroll and compares text before and after. |
| Hey Voxa, scroll up | The document moves back if the app accepts the scroll. |
| Hey Voxa, find on screen Architecture and references | It searches for that exact visible label and can scroll down three times. Use a standalone heading rendered without Markdown symbols. |
| Hey Voxa, open Settings | System Settings opens. |
| Hey Voxa, open Privacy and Security | The recent app supplies context for the pane request. |
| Hey Voxa, stop listening | Live mode ends. |

If speech fails, use Edit to switch to the keyboard for app commands. Front-window actions require the target app to be active. For WhatsApp drafts, see EXECUTION.md. The wake phrase applies there too.

## Optional local vision agent

With Ollama running and an installed local vision model selected under Model, choose Execute before starting live. Use a non-sensitive window. Say **Hey Voxa, agent find the overview and point to it**. Only this explicit Agent path sends successive window images to the local Ollama endpoint. It can scroll, point, press supported navigation controls and report a model answer. It checks focus, window identity and visible text between steps. It stops after three actions, an ambiguous target, an unsupported action or no observed text change. Dynamic pages can trigger a stop. Model answers can be mistaken. It cannot send messages, buy items, type arbitrary text or complete unrestricted tasks. No model download is included.

## Optional Chrome video demo

With a regular YouTube watch page in front in Chrome, say **Hey Voxa, pause the video** and **Hey Voxa, resume**. The native fallback requires matching accessible player controls. If Chrome hides those controls, use the optional reader by running `bash Bridge/Enable.command`. Reload extension 1.4.0 in chrome://extensions or use Developer mode → Load unpacked and select ~/Library/Application Support/Voxa/YouTube. Refresh YouTube. Run `bash Check-YouTube.command` on a results page to test the reader. Browser autoplay rules and ads can interrupt this demonstration.

## Architecture and references

- **Input.** LocalSpeech.swift keeps one microphone stream. Harness.swift groups finalized segments, preserves dictation and queues short follow-ups. Local actions can run while listening. Review or window selection can pause it. Legacy speech restarts per turn.
- **Routing.** Home.swift, Browser.swift and FollowUp.swift use recent app and site state. Unsupported tasks may require a selected window or explicit model request. There is no continuous desktop video upload.
- **Execution.** macOS launches apps, resolves Settings links and exposes editable controls via Accessibility. ChromeTab.swift checks tab identity and address before navigation. Bridge/ returns a visible video ID or player state over a local native host. Web searches reach the requested website. The demo does not send screen images or microphone audio to an AI provider.
- **Limits.** The browser helper only operates on www.youtube.com. The pointer is a visual overlay. General-purpose autonomous clicking, perfect transcription and universal text insertion are outside this build.

| Public reference | Design lesson |
|---|---|
| [OpenAI Skydive overview](https://openai.com/index/meet-skydive/) | Continuous audiovisual input and interruption. Only the public description was available. Voxa uses on-demand observation. |
| [Freefall stream lifecycle](https://github.com/walidboulanouar/freefall/blob/fa158a33c32015ba89e0bc81e23e38678ca09824/src/freefall/live/agent.py) | Separate live input, paused state and execution. |
| [OpenDive client](https://github.com/rpaszekdev/opendive/blob/542ccaa337ae2ba4b7d854abe6cb0c0a98ea5206/app/Sources/FreefallClient/ClientSession.swift) | Refresh UI state and validate targets before action. OpenDive credits Freefall. |
| [OpenAI Agents SDK voice pipeline](https://github.com/openai/openai-agents-python/blob/main/src/agents/voice/pipeline.py) | Distinguish a long-lived transcription session from each completed turn. |

These references informed the review. They are not bundled runtimes. The included Swift tests and offline Chromium fixtures exercise routing and simulated browser behavior. Live macOS speech, permissions and real YouTube playback require rehearsal on the target Mac.
