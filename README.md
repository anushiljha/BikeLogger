# BikeLogger

An iPhone app that records bike rides from the handlebar: position, motion and air
pressure, saved on the phone for analysis in Python.

Its first job is to prove that a ride is complete. An earlier version ran on an old
Galaxy S4, and its exports later showed that 31% of the ride time was missing while
the timer on screen kept counting. So this one shows the time it has actually saved,
and reports every gap when a ride ends.

## Where it stands

Early building. The app records a ride, sounds an alert if recording stops, sums the ride up
when you stop, and sends it to your own PC over a private network. If you forget to stop, the
ride ends by itself after 3 minutes without riding. During a ride, the app and the Lock Screen
show the speed, the miles and the streets around you, turned so that you always ride up. After
one, you see where it went, with any missing part dotted, and can name it. Home shows the streets
around you, turned the way you face, with every road you've ridden, and roads that were new to you
painted. If you want, a ride follows one of Apple Maps' bike routes to a place: search for it, or pull
the arrow out of the Start sign and drop it on the map. Next come tests on real rides.

## Layout

- `Packages/RideCore`: the ride logic in plain Swift, with its tests. It builds on
  Windows, Linux and macOS.
- `Packages/Persistence`: the rides, in SQLite through GRDB. It needs a Mac. The tables are
  drawn in [the schema](docs/SCHEMA.md).
- `ios/`: the app and its Lock Screen card, in SwiftUI for iOS 26.
- `tools/`: for the PC, in Python. `receive_rides.py` receives the rides, `make_map.py`
  makes the map for the app, `read_motion.py` opens a ride's motion in pandas, and
  `rough_roads.py` draws how rough the roads are.

## Running the checks

```
swift test --package-path Packages/RideCore
swift test --package-path Packages/Persistence  # Mac only
python -m pytest tools  # needs pandas and osmium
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
4. In the app, open **Settings**, tap **Address** and type the address `tailscale serve status` shows,
   ending in `/rides/`.

**Export all rides** makes one file with every ride and opens the share sheet, for when the
PC can't be reached.

Past 2 GB, about 130 hours of riding, the oldest rides lose their motion on the phone, but only
the ones the PC has. The PC then has the only copy, so back it up.

## Riding with directions

Start ride on **Home** needs no destination. To be led somewhere, tap the search button beside the tabs,
type a place, and pick one of Apple Maps' bike routes. During the ride you see the next turn on Apple's
map, and a new route if you leave this one. It needs signal, and Apple gets the place you typed and where
you are. The recording doesn't depend on any of it.

## Making the map

During a ride you see the streets, buildings, water and parks around you, with the stop signs,
traffic lights and crossings. They come from
[OpenStreetMap](https://www.openstreetmap.org/copyright), in one small file you make on your
PC. Without it, only the way you came is drawn. Volunteers make the map and signs are missing
from it, so no sign on the screen doesn't mean no stop.

1. Download your whole state's `.osm.pbf` file from
   [Geofabrik](https://download.geofabrik.de). That way the site never learns which part of
   it you ride in.
2. Pick the area, in degrees, and a place outside this repo:
   `python tools/make_map.py <state file> <map file> --area <south> <west> <north> <east>`
3. Start the receiver with `--map <map file>` as well. The app gets the map after it sends
   the rides, and again only when the file changes.

Map data is © OpenStreetMap contributors, under the
[Open Database License](https://opendatacommons.org/licenses/odbl/).

## Drawing the rough roads

`tools/rough_roads.py` colors the streets you've ridden by how much they shook the bike:

```
python tools/rough_roads.py <rides folder> <map.sqlite> <page.html>
```

It writes one page for the browser, which asks nothing from the internet. Point at a street for each
ride's number, or pick one of the roughest places. The script also prints how well a ride agrees with the
others on the same streets. Keep the page out of the repo, because it shows where you ride. How it measures
is described at the top of the script.

## License

MIT, see [LICENSE](LICENSE). The Funnel typeface has its own,
[the SIL Open Font License](ios/Common/Fonts/Funnel-OFL.txt).
