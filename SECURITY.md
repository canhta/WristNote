# Security policy

## Reporting a vulnerability

Report security problems privately through GitHub: open the repository's Security tab and choose "Report a vulnerability", or go straight to [the advisory form](https://github.com/canhta/WristNote/security/advisories/new). Only the maintainer can read the report.

Please do not open a public issue, Discussion or pull request for a vulnerability until a fix is out.

Include what you found, the steps to reproduce it, and the device, OS and app version. Do not include real API keys, Note content or other people's recordings; a redacted example is enough.

WristNote has one maintainer, so replies may take a few days. Once the problem is confirmed, a fix and a published advisory follow, and you are credited in the advisory unless you ask not to be.

## Supported versions

WristNote has not been released. Only the current `main` branch is supported.

## In scope

WristNote has no server, so the attack surface is the apps on the Wearer's iPhone and Watch. These are the areas we most want to hear about:

- The Wearer's API key: the OpenAI key must stay in the iPhone Keychain (`AfterFirstUnlockThisDeviceOnly`), never sync, and never appear in the UI after it is saved, in logs, in crash reports or in anything sent to the Watch.
- Audio retention: audio must follow the retention setting (delete after processing, 7 days, keep), must not sync to iCloud, and must be removed from the Watch once the iPhone has it. Report audio that stays behind after its Note is deleted or its retention has expired.
- Logs: they must hold IDs, durations and usage only. Report any transcript text, Note content or audio that reaches a log.
- Data at rest: Notes, Chunks and audio on the iPhone use file protection `completeUntilFirstUserAuthentication` ([ADR-0006](docs/adr/0006-file-protection-until-first-unlock.md)). Report files stored without it.
- Data leaving the device: audio or transcript text sent anywhere other than the Engine the Wearer agreed to, or sent before they agreed.
- Watch-to-iPhone transfer, the `wristnote://` URL scheme, Shortcuts or notification actions that expose or change a Note without the Wearer's action.

## Out of scope

- Problems in iOS, watchOS, WatchConnectivity or OpenAI's API itself. Report those to Apple or OpenAI.
- Attacks that need a device that is already unlocked and in the attacker's hands, or a jailbroken device.
- What OpenAI does with data sent under the Wearer's own key, which is governed by the Wearer's agreement with OpenAI.
