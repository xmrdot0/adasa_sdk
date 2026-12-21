# Adasa dashboard

Plays the recordings the Adasa SDK sends: sign in, pick an app, open a
recording. How to run it, give access and put it online:
[../DEVELOPMENT.md](../DEVELOPMENT.md), "Dashboard".

Firebase is only in `lib/data/firebase/`; `lib/data/connect.dart` chooses it.
`test/architecture_test.dart` keeps it that way.
