# Thompson Dot 1.0 — independent iPhone agent
Separate bundle ID `uk.thompson.dot.next`; existing Dot/Thompson OS unchanged. Build is unsigned, intended for the user's existing FlekDeck signing method. No external hosting or paid subscription. Public repository contains code only; no credentials or personal data.

## Setup
Install unsigned IPA using your existing FlekDeck. Open Settings: get a genuinely free API key from Groq and/or OpenRouter, save locally in Keychain, confirm a free-only account (do not enable billing), then allow cloud chat. GPT-OSS 120B on Groq and fixed OpenRouter free route (max pricing zero) are the only providers. No paid fallback; local quota caps of 75 and 45 requests/day, 130k estimated tokens/provider/day, may be stricter than provider quotas. If quota is reached, wait until reset or use the other configured free provider. Provider availability/credentials and actual costs/account settings must be verified by user. No charges intended; do not add payment details.

## Features
- Multi-turn chat, local searchable memory/reference notebook, explicit relevant-memory context consent, save answers, public Wikipedia reference search with source cards and optional cloud synthesis. No general web crawler or background training.
- Local arithmetic, notes, to-do list, explicit notification scheduling, source text/Markdown/code import and sharing. No arbitrary shell or code execution, financial transactions, external messaging or guaranteed autonomous actions.
- On-device Speech framework input only, opt-in 20-second foreground mic session, optional Hey Dot phrase while armed; native speech output. Does not listen while app is closed.
- Local notebook encrypted by iOS Data Protection, excluded from backup; keys are device-only Keychain. Recent history goes to configured free providers when you send a cloud request; opt-in matching memories and attached file excerpt are sent only when explicitly enabled/attached. Research query goes to public Wikipedia API. Cloud providers' own privacy/data terms apply.

CI tests arithmetic, bounded free-only policy, quota reset, selective memory and native IPA compilation. No physical iPhone testing, provider-key validation or always-on background agent claims.

## 1.0.1
Keyboard dismisses after sending, saving keys or memory, adding tasks, calculation, tapping chat content, scrolling or using Done. Blank API-key save buttons are disabled; use Forget Key deliberately. Same bundle ID and storage keys.

## 1.0.2
Guided Connect and test: store full key, confirm free-only cloud use, perform read-only key/account metadata check and one small free reply. Specific setup errors and masked-key rejection; no secrets shown or logged. Optional explicitly enabled sideload fallback uses iOS complete file protection in separate app container directory excluded from backup; Keychain preferred. No key exports. Same bundle ID.

## 1.0.3
Apple Foundation Models on-device answer engine, availability checked at runtime on iOS 26+; no key or subscription, opt-out and preference switch. Normal temperature and foreground only; bounded prompt and output. Cloud or local AI synthesizes retrieved public references, with honest extractive fallback when no model available. Live Premier League football fixtures (e.g. LFC fixtures) use fixed public official Fantasy Premier League metadata and fixture JSON; no question, account, or key is sent to these endpoints. League fixtures only, UK schedule times, not cup fixtures or live scores. No invented current facts if official data fails. Other live sources remain limited. Same bundle ID and 1.0.2 key setup.

## 1.0.4
Smart automatic public web research (toggle off for private questions); only current short public query sent to Tavily Search, no files, memory, or history. Official keyless mode is free but rate-limited; optional user-owned Tavily free-only key, do not enable billing. Basic search only, no paid addons, local 20/day and 600/month limits. Keyless cloud test returned 429, so success is not guaranteed; keyed connection or reference fallback may be needed. Public HTTPS URL reader via Jina Reader keyless (tested public example), rejects credentials/private address patterns; no login, paywall bypass or background crawling. For time-sensitive requests unavailable live source is explicit rather than guessed. Apple Intelligence or free cloud brain synthesizes actual source excerpts. Direct official league fixture/result scores and free personal Open-Meteo weather; no GPS, no paid services, no unsupported competition or alert claims.
