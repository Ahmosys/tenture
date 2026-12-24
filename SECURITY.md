# Security

Only the latest version receives fixes.

To report a vulnerability, use the [private form](https://github.com/Ahmosys/tenture/security/advisories/new) instead of a public issue. Describe the problem, how to reproduce it, and the version (`tenture --version`).

Tenture makes no network connection. It reads your images and settings, writes to its folders in `~/Library` and to `~/.config/tenture`, and runs with your own rights. It runs no other program than the command that you give in `onChange`, and `launchctl` to start at login.
