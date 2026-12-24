# Horizon

Called Onward until 0.2. The repository, bundle ID and links keep the old name, so updates still land on the same app.

Maps for trains, buses and walking in the UK, with one voice for the whole trip. Made for iPhone Duo.

**Install:** plug your iPhone into your Mac and run `Tools/setup.sh`. After that your Mac installs updates and renews the app by itself, whenever the phone is nearby.

**Release an update:** raise the number in `Config/Version.xcconfig`, add an entry at the top of `App/News.swift`, and push to `main`.

**Test the navigation:** `swift test`

| Folder | What's in it |
| --- | --- |
| `Core` | Reading routes, picking the simple one, deciding what to say. No Apple-only code. |
| `App` | Screens, location, voice, search |
| `Widgets` | Live Activity, Dynamic Island, home screen widget |
| `Shared` | Used by both the app and the widgets |

Transit data comes from [Transitous](https://transitous.org/sources/) and © OpenStreetMap contributors. Transitous asks that apps using it are open source and not commercial.
