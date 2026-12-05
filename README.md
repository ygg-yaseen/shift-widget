# ShiftWidget ⏱️

A small macOS **menu bar app** that tracks your **8-hour work shift**. It tells you how much time is left, **when you can check out**, and takes off any **leave hours**. All times are shown in **Indian Standard Time (IST, Asia/Kolkata)**, whatever your Mac's time zone is.

It's one Swift file. You don't need Xcode, dependencies or an Apple developer account.

---

## Features

- **Lives in the menu bar.** Click the clock icon to open the panel, and click anywhere else to close it.
- **Live countdown in the menu bar.** While a shift is running, the time left shows next to the icon (for example `3:42`). After 8 hours the icon lights up as a **green checkmark** and the overtime shows (for example `+0:15`).
- **Two ways to enter time:**
  - **Check-in time:** the time you started work (read as IST).
  - **Worked so far:** how long you've already worked. The app counts on from the moment you type it.
- **Check in / Check out buttons** in both tabs:
  - *Check-in time* tab: **Check in** fills in the current IST time. **Check out** stops the clock and records when you left.
  - *Worked so far* tab: **Check in** starts or resumes counting. **Check out** pauses it and saves the time worked so far, which is handy for breaks.
- **Leave hours:** whatever leave you enter is taken off the 8-hour shift. For example, 2h of leave means you need 6h that day.
- **Checkout time:** the exact IST time you can leave.
- **Progress bar**, plus *Worked* and *Required* totals.
- **"You can check out now"** appears in green when your time is done, and the countdown switches to overtime.
- **Saves what you type**, so your entries are still there after a quit or restart.
- **No Dock icon.** It runs as a background accessory app.

## Requirements

- macOS 13 (Ventura) or later, because the app uses SwiftUI `MenuBarExtra`.
- The Swift compiler from Xcode or the Xcode Command Line Tools:

  ```bash
  xcode-select --install
  ```

## Install

### With Homebrew (recommended)

```bash
brew tap ygg-yaseen/tap
brew trust --formula ygg-yaseen/tap/shift-widget   # Homebrew asks you to trust third-party formulas once
brew install shift-widget
shift-widget                                       # opens the app in your menu bar
```

The formula builds the app from source on your Mac, so you need the Xcode Command Line Tools (`xcode-select --install`).

Start it automatically at login:

```bash
brew services start shift-widget
```

Update to the latest version:

```bash
brew update && brew upgrade shift-widget
```

### From source

```bash
git clone https://github.com/ygg-yaseen/shift-widget.git
cd shift-widget
./build.sh
open ~/Applications/ShiftWidget.app
```

`build.sh` compiles `ShiftWidget.swift`, puts it into a `ShiftWidget.app` bundle with `Info.plist`, signs it ad-hoc and copies it to `~/Applications`. Running `./build.sh <dir>` builds into `<dir>` only and skips the copy.

### Start at login (source install)

Open **System Settings → General → Login Items**, click **+**, and choose `~/Applications/ShiftWidget.app`.

### Updating

After you change the source, quit the running app (⏻ button in the panel) and run `./build.sh` again.

## Usage

1. Click the **clock icon** in the menu bar.
2. Choose a mode with the switch at the top:
   - **Check-in time**: press **Check in** when you arrive, or type when you started. Press **Check out** when you leave.
   - **Worked so far**: press **Check in** to start counting, or type how long you've worked. Press **Check out** to pause (for a break) and **Check in** again to resume.
3. If you took leave today, type it in **Leave**.
4. Read the countdown, the **Checkout at** time and your progress.

### Accepted input formats

| Field | Examples | Meaning |
|---|---|---|
| Check-in time | `9:30`, `09:30 am`, `9:30pm`, `930`, `21:15`, `9` | A clock time today, in IST. Without am/pm it's read as 24-hour. |
| Worked so far | `3h 20m`, `3:20`, `3.5`, `45m`, `1h30` | A duration. A plain number means hours. |
| Leave | `2`, `1.5`, `1h 30m`, `90m` | A duration, capped at 8h. |

A field you can't use gets a red border.

### Example

| Input | Result |
|---|---|
| Check-in `9:30 am`, no leave | Checkout at **5:30 PM** IST |
| Check-in `9:30 am`, leave `2` | Required 6h → checkout at **3:30 PM** IST |
| Worked `5h`, typed at 2:00 PM IST | Checkout at **5:00 PM** IST |

## How it works

```
required  = 8h − leave
start     = check-in time            (Check-in mode)
          = time typed − worked      (Worked-so-far mode)
worked    = now − start
remaining = required − worked        (negative = overtime)
checkout  = start + required
```

All times are formatted with `TimeZone(identifier: "Asia/Kolkata")`. Check-in times are read as clock times on today's date in IST.

## Project structure

```
shift-widget/
├── ShiftWidget.swift   # The whole app: parsing, model, SwiftUI views, MenuBarExtra
├── Info.plist          # App bundle metadata (name, version, menu-bar-only)
├── build.sh            # Compiles, bundles, ad-hoc signs and installs to ~/Applications
└── README.md
```

## Customising

- **Shift length:** change `shiftSeconds` near the top of `ShiftWidget.swift` (default `8 * 3600`).
- **Time zone:** change `IST = TimeZone(identifier: "Asia/Kolkata")`.
- **Menu bar text:** edit `MenuBarLabel` to show only the icon, or the checkout time instead.

Rebuild with `./build.sh` after any change.

## Uninstall

Quit the app, then for a Homebrew install:

```bash
brew services stop shift-widget
brew uninstall shift-widget
```

For a source install:

```bash
rm -rf ~/Applications/ShiftWidget.app
defaults delete ShiftWidget 2>/dev/null; defaults delete local.shiftwidget 2>/dev/null
```
