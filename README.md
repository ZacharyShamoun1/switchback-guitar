# Switchback Guitar

An iPhone app for beginner guitar: chord switching, play-along songs, a tuner and a metronome.

- **Core/** holds the music and listening code. It runs without a phone: `cd Core && swift test`.
- **App/** holds the iPhone screens. `xcodegen generate` makes the Xcode project from `project.yml`.
- **Check** runs on every push. It tests the core, runs the app on a simulated iPhone, and saves screenshots to the `screenshots` branch.
- **TestFlight** uploads a build. Start it from the Actions tab. It needs four repository secrets: `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8` and `APPLE_TEAM_ID`.

Every sound is made by the app. Songs still in copyright include chord patterns only, with no lyrics or tunes.
