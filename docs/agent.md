# Hallpass Agent (menu bar)

**Hallpass Agent** is a separate app (`com.oldsalt.hallpass.agent`) with no Dock icon. It stays in the menu bar, polls the system extension for health and recent blocks, and can show macOS notifications when DNS or socket policy fires. Socket blocks are recorded in the filter process; alerts are stored in the **app group** so the agent and main Hallpass window see DNS and socket events together.

The main **Hallpass** app still owns the system extension, MDM-facing configuration, and the settings window. The agent is optional at runtime but ships in the same installer package.

## Install layout

```
/Applications/Hallpass.app
/Applications/Hallpass Agent.app
```

`make release` signs and notarizes both apps. `make package` includes both in `Hallpass-<version>.pkg`.

## Post-install

The package `postinstall` script runs `Hallpass --activate` for the console user, then opens **Hallpass Agent** once so the user can allow notifications.

## User controls

In the agent menu:

| Item | Meaning |
|------|---------|
| Notify on blocks | User notification for real blocks and denials |
| Notify in monitor mode | Notifications for would-block events |
| Open at login | Registers the agent with `SMAppService` |
| Open Hallpass… | Launches the main app |

## Fleet notes

- The agent does not install or approve the system extension; MDM and **Hallpass.app** do that.
- Notifications are **per user account**: macOS asks separately for **Hallpass** and **Hallpass Agent**. Toggles (`Notify on blocks`, monitor mode) live in `UserDefaults` and apply to both apps.
- The agent is **optional at runtime**. Users can quit it and still see **Recent blocks** in the main Hallpass window while it is open; background banners need the agent running or Hallpass in the foreground.
- There are **no MDM keys** for notification prefs yet; fleet relies on post-install opening the agent once and user choice.
- Jamf status and extension attributes still use `Hallpass --jamf` on the main binary only.

## Build identity

Export a **Developer ID Direct** provisioning profile for `com.oldsalt.hallpass.agent` alongside the main app and `*.netd` profiles (see [building.md](building.md)).