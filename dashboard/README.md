# Adasa dashboard

Plays the recordings the Adasa SDK sends: sign in, pick an app, open a
recording or follow its events. How to run it, give access, turn on AI
summaries and put it online: [../DEVELOPMENT.md](../DEVELOPMENT.md),
"Dashboard".

Firebase is only in `lib/data/firebase/`; `lib/data/connect.dart` chooses it.
`test/architecture_test.dart` keeps it that way. The AI model is behind
`lib/ai/summarizer.dart`: the backend gives one (Gemini, through Firebase AI
Logic, in `lib/data/firebase/`), and `lib/main.dart` uses it, or Claude with
each admin's own key.
