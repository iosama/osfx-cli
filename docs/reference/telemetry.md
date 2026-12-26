# Telemetry

<!-- description: What the osfx command line tool sends when you turn statistics on, and how to turn them off. -->

The `osfx` command can send anonymous usage statistics. **It is off until you say yes.** Only the command-line tool sends them: the Osfx packages and the apps you build send nothing.

## Turning it on or off

You choose whether to send statistics. The first time you run a command at a terminal, `osfx` asks once, and the default is no. Use these commands to check or change your answer:

```bash
osfx telemetry status      # on or off, why, and your install id
osfx telemetry enable
osfx telemetry disable     # also forgets the install id
```

Environment variables override or extend your answer:

| Setting | Effect |
|---|---|
| `DO_NOT_TRACK=1` or `OSFX_TELEMETRY=0` | Off, whatever you answered |
| `OSFX_TELEMETRY=1` | On, including in scripts and CI |
| `OSFX_TELEMETRY_DEBUG=1` | Prints what would be sent, and sends nothing |

Without `OSFX_TELEMETRY=1`, nothing is asked or sent in CI, in scripts, with `--non-interactive` or under a coding agent.

Your answer is kept in `~/.osfx/telemetry.json`, or in `$OSFX_HOME/telemetry.json` when that is set.

## What is sent

`osfx` sends one event after each command, except the `osfx telemetry` commands. The event has these fields:

| Field | Example |
|---|---|
| `install_id` | A random id, made when you say yes. Not derived from your machine or account |
| `command` | `new`, `check`, `make:feature` |
| `result`, `error` | `ok` or `failed`; for a failure a category (`usage`, `restore`, `restore_auth`, `build`, `test`, `other`) or a rule id such as `OSFX017` |
| `duration` | `<1s`, `1-10s`, `10-60s`, `>60s` |
| `batteries`, `structure`, `apphost`, `frontend` | The options chosen, from the fixed set Osfx offers |
| `cli`, `os`, `arch`, `install` | The `osfx` version, `osx`/`linux`/`win`, the processor, and how `osfx` was installed |
| `v` | The version of this list |

**Never sent:** your code, app, module or class names, file paths, argument values, error messages, user or machine names, or environment variables.

## Where it goes

Events go through the Osfx author’s server to PostHog. The command posts to `https://t.osfx.dev`, run by the Osfx author on Cloudflare. It refuses anything that is not on the list above, does not log requests, and forwards the event to [PostHog](https://posthog.com) in the EU. Your IP address is not forwarded or stored, and no location is derived. Events are kept for up to one year.

## Questions and deletion

For questions, write to privacy@osfx.dev. To have your data deleted, include the id from `osfx telemetry status`.
