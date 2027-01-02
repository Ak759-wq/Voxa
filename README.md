# Voxa

A voice and keyboard assistant for macOS. Give Voxa a task, see what happened, and continue from the floating bar. The mic starts a Live session without a wake phrase.

[Download for Apple silicon](https://github.com/Ak759-wq/Voxa/releases/latest) · [Try a short demo](DEMO.md)

## Start here

1. Quit older copies. On macOS 14 or later, unzip the release and put Voxa.app in Applications. The community build is ad hoc signed and has no Apple notarization. If Gatekeeper blocks it, review the source or build locally before deciding whether to approve it in Privacy & Security.
2. Type **Open Calculator** and press Return. This works without an API key.
3. Click the microphone and grant microphone access. Say **Open TextEdit**, then pause. Live keeps listening until you end it, expand the bar or close the window. Use headphones because other voices can trigger actions.
4. To dictate, enable **Settings → Voice → Allow typing into the focused field**. Click an editable field, then say **Type hello from Voxa**. Check the result. The command leaves Return untouched.

The English Live engine uses bundled Whisper tiny.en. Audio is processed on the Mac in temporary files removed after each turn. The engine waits for a pause of roughly 0.6 seconds and supports short commands up to 25 seconds. Loud background noise, accents and quiet input can affect recognition. Apple Speech is available for Hindi, one-shot dictation and fallback. Online Apple recognition is optional. The voice settings include a mic test and a separate Apple Speech test.

## Choose how much access to give

- **Common tasks** use native routes for opening apps, browser navigation, Settings and dictation. Screen Recording is for window inspection. Accessibility is needed for supported controls and typing. Chrome may request Automation access.
- **AI planning** uses Ollama by default. Install [Ollama](https://ollama.com), run `ollama pull qwen2.5vl:3b` and check **Settings → Model & API key**. The download is separate and uses additional disk space. Recent local results inform follow-ups. Stop clears that context. No language model server is bundled.
- **Screen navigation** requires an installed local vision model and Execute mode. Try **Agent find the Privacy & Security section** with System Settings in front. Voxa reads the front window on demand, checks for changes and stops on repeated failures or a changed window. The navigation tools cover scrolling, highlighting and supported controls. They cannot automate every interface.
- **Cloud options** include OpenRouter, Gemini and a compatible HTTPS endpoint. Review what leaves the Mac before sending. Cloud planning uses text. Sharing a window image is a separate action. Free-only mode restricts providers and model choices. Provider limits still apply.
- **WhatsApp** needs a unique chat and a verifiable message field. Sending requires a separate review. Some editors, including custom IDE panels, expose limited Accessibility information. Voxa can decline to type when it cannot verify the target.

Stop with **Option–Command–period** when the shortcut is registered. Stopping cannot undo actions already dispatched.

## Build and check

Use current Apple Command Line Tools and CMake. Run these commands from the source folder.

```sh
bash SpeechBuild.sh
bash Build.command --check
bash Build.command --upgrade
```

The speech script builds pinned whisper.cpp and downloads the English model and licenses. Without that step a clean source build uses Apple Speech. The upgrade script installs in ~/Applications and retains a backup of the previous build. A changed signature can require granting permissions again.

The macOS workflow type-checks the app, runs logic tests, builds the bundle, and runs a smoke test. The smoke test opens Calculator and TextEdit using simulated turns and interruptions. It also checks audio conversion and bundled transcription with synthesized speech when built with Whisper. These checks cannot measure real microphone accuracy or certify third-party app behavior.
