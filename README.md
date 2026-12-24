# BikeLogger

An iPhone app that records bike rides from the handlebar: position, motion and air
pressure, saved on the phone for analysis in Python.

Its first job is to prove that a ride is complete. An earlier version ran on an old
Galaxy S4, and its exports later showed that 31% of the ride time was missing while
the timer on screen kept counting. So this one shows the time it has actually saved,
and reports every gap when a ride ends.

## Where it stands

Early building. The app records a ride, sounds an alert if recording stops, sums the ride up
when you stop, and sends it to your own PC over a private network. Next come tests on real
rides, first of all with the phone locked, then distance.

## Layout

- `Packages/RideCore`: the ride logic in plain Swift, with its tests. It builds on
  Windows, Linux and macOS.
- `Packages/Persistence`: the rides, in SQLite through GRDB. It needs a Mac. The tables are
  drawn in [the schema](docs/SCHEMA.md).
- `ios/`: the app, in SwiftUI for iOS 26.
- `tools/`: for the PC, in Python. `receive_rides.py` receives the rides, and
  `read_motion.py` opens a ride's motion in pandas.

## Running the checks

```
swift test --package-path Packages/RideCore
swift test --package-path Packages/Persistence  # Mac only
python -m pytest tools  # needs pandas
```

The app itself builds on a Mac with Xcode 26 or later. All of them run on every pull
request.

## Running it on an iPhone

1. Create `ios/Config/Local.xcconfig` with one line,
   `DEVELOPMENT_TEAM = <your team ID>`. It stays out of git.
2. Open `ios/BikeLogger.xcodeproj`, pick your iPhone and run.

## Getting the rides onto your PC

After Stop, the app sends the ride to your PC through [Tailscale](https://tailscale.com),
a private network between your own devices. The PC checks that the file is whole and
answers with its SHA-256, and the ride counts as sent only if that matches. A ride that
can't go is tried again the next time you open the app.

1. Put Tailscale on the PC and the iPhone, with the same login.
2. On the PC, start the receiver with a private folder outside this repo:
   `python tools/receive_rides.py <folder> --login <your Tailscale login>`
3. As an administrator, open an address for it that only your devices can reach:
   `tailscale serve --bg --set-path /rides http://127.0.0.1:8766`
4. In the app, tap **Send to PC** and type the address `tailscale serve status` shows,
   ending in `/rides/`.

**Export rides** makes one file with every ride and opens the share sheet, for when the
PC can't be reached.

## License

MIT, see [LICENSE](LICENSE).
