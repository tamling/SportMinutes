<img src="Logo/logo.png" width="128" alt="SportMinutes logo">

# SportMinutes

A macOS menu bar app that shows how many minutes of sport you did this week. It reads your workouts from your self-hosted [SparkyFitness](https://github.com/CodeWithCJ/SparkyFitness), which collects them from Strava and Apple Health.

<img src="Logo/screenshot.png" width="320" alt="Week overview with goal, categories and calendar">

- Weekly goal in minutes, with minutes and days left
- Minutes by category, with an optional goal for each one
- A crown for every week that reached the goal, with the current row, the best row and the total
- Calendar with a dot for every activity
- Add activities by hand
- Export as CSV or as a calendar file (.ics) for any period
- Daily backups

## Install

```
bash <(curl -fsSL https://github.com/tamling/SportMinutes/releases/latest/download/install.sh)
```

Requirements: macOS 14+, Xcode or the Command Line Tools.

Click the icon to open the overview. The gear at the bottom has Settings, About and Quit. No icon in the menu bar? Open SportMinutes from Applications again. The settings then appear.

## Updates

The app looks for a new release once a day and shows an "Update" button in the overview. You can also check in Settings > Goal. An update builds the new version, installs it and restarts the app, which takes about a minute. The install command above does the same. If an update fails, the details are in `~/Library/Application Support/SportMinutes/update.log`.

## Connect SparkyFitness

1. In SparkyFitness, open Settings > API Key Management and generate a key with read access.
2. In SportMinutes, open Settings > Sparky and enter the address and the key.

- The address must use HTTPS. If this Mac does not trust the certificate, trust it in the keychain or turn on "Accept untrusted certificate".
- The app syncs every 30 minutes and only reads.
- The key is stored in the macOS keychain. After an update, macOS may ask once whether the app may read it.

## What counts

- A week runs from Monday to Sunday.
- If the same workout comes from Strava and Apple Health, it counts once. Two entries are the same if they overlap by at least half of the shorter one. Your own entries win over Strava, Strava wins over Apple Health.
- Crowns are measured against the current goal. If you change the goal, past weeks are counted again. The running week breaks no row before it is over.
- Categories can be renamed or left out in the settings.

## Security

- The app only reads from SparkyFitness, only over HTTPS, and does not follow redirects, so the API key reaches no other server.
- With "Accept untrusted certificate" the connection is still encrypted, but the app no longer checks that it really talks to your server. Someone in your network could then pose as it and read the API key. Use a key with read access only. The option is off by default and never applies to updates.
- Apart from that it only contacts GitHub, for updates.
- The API key is in the keychain and never in the data file, backups or exports.
- The data file and the backups can only be read by your user. They are not encrypted.
- Before every release, the code is checked for known weaknesses (Semgrep) and the whole history for secrets (gitleaks). If something is found, there is no release.

## Files

- Data: `~/Library/Application Support/SportMinutes/data.json`
- Backups: `~/Library/Application Support/SportMinutes/Backups`, the last 30 days with data. A second folder can be chosen in the settings.

## Releases

Every push to `main` creates a release. The version number goes up automatically.

## License

GPL-3.0
