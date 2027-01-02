# Voxa demo

Start with headphones, a blank TextEdit document and no private windows visible.

1. Type **Open Calculator** and press Return. Check that Calculator becomes active.
2. Start Live from the microphone. Say **Open TextEdit**. Wait for the window to appear, then say **Hide it** to test a follow-up.
3. Enable focused typing under Settings → Voice. Return to Live, click inside an empty TextEdit document and say **Type hello from Voxa**. Verify the text.
4. With Screen Recording granted, say **Check screen**. The result should identify the front app and count visible text regions.
5. Optionally, with Ollama and a local vision model installed, choose Execute, bring System Settings forward and say **Agent find Privacy and Security**. Check the target before continuing.
6. End Live. Use Stop to clear the session.

If typed commands work and voice fails, run the microphone test under Settings → Voice. Check Sound → Input and the microphone permission for the installed copy. Compare Apple Speech with Whisper by disabling offline Whisper for Live. A working mic alone does not establish that transcription or the target app is working.
