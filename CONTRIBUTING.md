# Contributing

Run `./Tools/verify.sh` before submitting changes. Include the macOS and SDK versions, expected behavior and test coverage. Keep the native client, local-only standby, explicit permission prompts, one launch per wake and no automatic retry after an uncertain launch. Never attach private audio or credentials.

## Roadmap

- Validate Hey Chat on independent voices and background noise.
- Test installation, sleep and reconnect on additional Macs.
- Investigate minimized-window handling without stealing focus.
- Complete redistribution review and evaluate signed releases.

Phone-only wake and cross-device arbitration are deferred.
