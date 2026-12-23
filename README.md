# BikeLogger

An iPhone app that records bike rides from the handlebar: position, motion and air
pressure, saved on the phone for analysis in Python.

Its first job is to prove that a ride is complete. An earlier version ran on an old
Galaxy S4, and its exports later showed that 31% of the ride time was missing while
the timer on screen kept counting. So this one shows the time it has actually saved,
and reports every gap when a ride ends.

## Where it stands

Early building. The app opens and shows an empty clock; recording comes next.

## Layout

- `Packages/RideCore`: the ride logic in plain Swift, with its tests. It builds on
  Windows, Linux and macOS.
- `ios/`: the app, in SwiftUI for iOS 26.

## Running the checks

```
swift test --package-path Packages/RideCore
```

The app itself builds on a Mac with Xcode 26 or later. Both run on every pull
request.

## Running it on an iPhone

1. Create `ios/Config/Local.xcconfig` with one line,
   `DEVELOPMENT_TEAM = <your team ID>`. It stays out of git.
2. Open `ios/BikeLogger.xcodeproj`, pick your iPhone and run.

## License

MIT, see [LICENSE](LICENSE).
