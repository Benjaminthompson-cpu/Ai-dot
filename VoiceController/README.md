# Thompson Voice 1.0
Separate personal native iPhone controller, no paid packages. iOS 16+; on-device speech support varies. Build through public GitHub standard hosted Actions. No jailbreak or private iOS APIs.

- Select one phone number via the Contacts picker and assign a unique local alias.
- Speak compound WhatsApp message commands: review the recipient/message, then open the prefilled draft. The user sends within WhatsApp. App does not send a message, place calls or touch another app's screen.
- Speak a YouTube search and refine it to recent videos after returning to Voice. No-key handoff uses YouTube search with a best-effort date term, not a guarantee of newest-first ordering. Optional user-confirmed free-only Google YouTube Data API key enables order=date with up to 20 public results and 15 requests/day locally. Key is never included in source, logs, or a share.
- Custom routines match exact user-defined phrases and invoke a locally installed Shortcuts workflow after explicit review. Its actual actions and completion are controlled by iOS and the user, not this app.
- Voice confirmation is a fresh speech recognition session; no action from partial results. Optional foreground listening; 20-second sessions, on-device only, stop on background/thermal changes. Apple Vocal Shortcuts can launch the app with a trained phrase. The app has no system-wide background mic or private device control.
- Contacts/routines/optional key in protected local storage, excluded from backup. Search context is memory-only. No transcript history or external message sending until reviewed handoff.

See Apple Voice Control, Vocal Shortcuts and Shortcuts URL scheme docs, WhatsApp Click to Chat, and Google YouTube Data API search.list docs. Physical installation and app handoff should be tested on the user's device.
