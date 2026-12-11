# IB and S Afk Mode

A break timer and health quest log for people who play long sessions. Choose Nova or Kai, set a water goal, and take short breaks between matches. Log games by name, date and minutes played in Game log. Session history and daily progress stay on the device. Write a personal sleep note in Stats and revisit it by date. The quest day begins at 6 AM local time.

## Run on iPhone or iPad

Use Flutter with Dart 3.14 or later and Xcode with the iOS 17 SDK or later.

```sh
flutter pub get
flutter run
```

For App Store distribution, sign Runner with the provisioning profile for its bundle identifier.

## Screen previews

```sh
flutter run --dart-define=AFK_PREVIEW=session
```

Available screens are welcome, setup, session, quests, game-log, warm-up, stats and break. Preview mode uses a separate in-memory loadout.

## Checks

```sh
flutter analyze
flutter test
```
