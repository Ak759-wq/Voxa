# Voxa · Voice control for macOS

Voxa is a Swift desktop assistant with a floating command bar. It can open apps, follow a browser search, locate visible text and use an optional local vision model to navigate the front window.

[Download the latest Apple silicon build](https://github.com/Ak759-wq/Voxa/releases/latest) · [Demo guide](DEMO.md)

## Start with a short test

1. On macOS 14 or later, unpack Voxa-macOS.zip, move Voxa.app into Applications and open it. Releases are ad-hoc signed. macOS may require approval under Privacy & Security → Open Anyway.
2. Type **Open Calculator** on Home and click **Run** to check command execution.
3. In Settings, choose your speech language and click **Test Direct live speech**. Allow Microphone and Speech Recognition. Say **Open Calculator**. The test displays the transcript and skips execution.
4. Wear headphones, click **Direct live** on Home and say **Open Calculator**. Wait for Listening, then say **Open TextEdit**. Click **End live** to stop.

## Voice modes

| Mode | How to use it |
| --- | --- |
| Talk once | Speak one command. Turn off Run after I pause to edit the transcript first. |
| Start live | Speak commands directly. Echo reduction is configurable. On supported macOS 26 systems, the first run can download on-device language assets. |
| Direct live | Speak without a wake phrase. This mode uses Apple Speech and skips echo processing. Other voices and videos can trigger actions. Apple online recognition requires opt-in and may send audio to Apple. |

The bar reports **Waiting for mic** when audio buffers stop, **Quiet** for low signal and **Sound** for activity. Sound alone does not identify a speaker or confirm transcription. If you get sound without words, compare **Test microphone** with **Test Direct live speech**. Check the selected language and read the speech error shown in Settings. Live rebuilds a stalled microphone stream up to three times with increasing delays. A recognized command resets the retry count.

## Screen and browser commands

Leave the window picker empty and bring the target app forward. Grant Screen Recording for capture and Accessibility for desktop actions. Try “Check screen”, “Scroll down” and “Point to Downloads”. Guide highlights controls. Execute can press supported navigation controls after checking their role, name and window.

For YouTube, try “Open YouTube”, “Search NASA spacewalk” and “Play the first video”. Chrome may request Automation access. Playback depends on the active tab and exposed controls. The optional [Chrome integration](Bridge/Enable.command) requires the source checkout. Run bash Check-YouTube.command for diagnostics.

## Messaging

Allow Accessibility for Voxa. In the WhatsApp Mac app use the Chats view with the sidebar visible. Try “Message Alex Kim on WhatsApp saying I am on my way” to draft, or “Send a WhatsApp message to Alex Kim saying I am on my way” to review and send. Check the name and message before clicking Send. Voxa checks the name, composer and draft again. The automation depends on an English interface with accessible controls. If lookup fails, open the intended chat manually.

For focused dictation in Antigravity or WhatsApp, enable Live dictation in Voice settings, choose Guide, clear the window selection, start Live and click the message box. Say “Type summarize the current project”. Voxa inserts a draft without pressing Return. Use a regular editable chat field. Secure fields and terminal inputs are unsuitable.

## Local vision agent

Install Ollama, run `ollama pull qwen2.5vl:3b`, and select that installed vision model under Ollama in Settings. Choose Execute, keep the window picker empty and bring the target window forward. Try “Agent find the Downloads section”. Voxa captures the front window and sends it to local Ollama. It can answer, point, scroll and press supported navigation controls. It checks the screen again after actions and stops after three actions or a focus change.

Enable **Use local vision for unmatched live requests** to try the same flow for unrecognized questions without saying “Agent”. This is off by default. Built-in commands take priority. Explicit Ask AI requests use the configured model and review flow. Keep private content out of the target window.

## Build and test

Use Xcode 26 or later for the modern speech engine. From the repository root run the following commands on a Mac.

```bash
bash Build.command --check
bash Build.command
```

The local install goes into ~/Applications. Quit Voxa before running `bash Build.command --upgrade` to replace that copy.

On a macOS 26 test desktop, `bash Build.command --smoke` checks generated four-channel audio and opens Calculator and TextEdit using simulated final transcripts. Physical microphone capture and transcription require the in-app test.
