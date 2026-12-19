# Upgrade an app

<!-- description: Move an app to a newer Osfx: the osfx command, the packages, the agent skill and migrations, then check. -->

Goal: your app builds and passes its tests on a newer Osfx.

An upgrade has four parts. Each is separate: updating the command does not change your app.

| Part | How |
|---|---|
| The `osfx` command | `osfx update self` |
| The `Osfx.*` packages | Edit `Directory.Packages.props` |
| The agent skill | `osfx agent update` |
| The database | A new migration, if the model changed |

This procedure has not been run from one release to another as a whole. Work on a branch.

## Before you start

- A committed, passing app: `osfx check`.
- Read the [changelog](../changelog.md) from your version to the new one. Look for **Check when upgrading**.

```bash
git switch -c upgrade-osfx
osfx --version
```

## 1. Update the command

```bash
osfx update self --check     # says whether a newer version exists
osfx update self
```

It updates the way you installed it:

| Installed with | What happens |
|---|---|
| `dotnet tool install` | Runs `dotnet tool update` |
| The install script | Downloads the release, checks its SHA-256, replaces the binary |
| Anything else | It tells you the command to use |

`--check` can lag a few minutes behind a new release for a .NET tool. `--version <version>` installs that version.

## 2. Update the packages

No command does this. In `Directory.Packages.props`, set every `Osfx` and `Osfx.*` version to the new one:

```xml
<PackageVersion Include="Osfx" Version="NEW-VERSION" />
<PackageVersion Include="Osfx.Identity" Version="NEW-VERSION" />
<PackageVersion Include="Osfx.ServiceDefaults" Version="NEW-VERSION" />
<PackageVersion Include="Osfx.Testing" Version="NEW-VERSION" />
<!-- and every other Osfx.* line -->
```

Do this before `osfx add`. `add` gives a new package the version your app already uses.

The other versions a release is built on are in [versions](../reference/versions.md).

## 3. Update the agent skill

```bash
osfx agent update
```

It replaces the skill in `.agents/skills/` and `.claude/skills/` with the command's version, **including your own edits**. Check the diff. A passing `osfx check` reminds you when the skill differs.

## 4. Check for a model change

A new package can change Osfx's own tables.

```bash
osfx check
osfx migrate:status --project src/Shop
```

If `migrate:status` says the model changed, add a migration and read it:

```bash
osfx make:migration UpgradeOsfx --project src/Shop
```

`aspire run` applies it. SQLite (`dotnet run`) does not: delete `src/Shop/shop.db` and `src/Shop/shop.db-*` (loses local data) or change the table yourself. See [change the model](change-the-model.md).

With several projects that own data, run these for each with `--project`.

## 5. In an app with a web app

```bash
osfx client
osfx check
```

No command rewrites the files `osfx new` created, such as `Program.cs`, the AppHost or the pages in `web/`. `osfx client` only regenerates the API client.

## After 0.6.21-preview

Releases after 0.6.21-preview are stricter. Check these:

| Change | What you may see | Do |
|---|---|---|
| `OSFX017` also covers writes to `IOwned` rows | The build fails on `Remove`, `Update`, `Attach` or `Entry` | Load the row with `OwnedBy(user)` first |
| Writes to tenant rows match on the tenant | `409 concurrency_conflict` on a row built from an id | Load the row, then change it |
| Operators need a verified email outside Development and Testing | `403` on `/operator/...` | [Verify the address](team-app.md#operators-in-production) |

## Check it worked

```bash
osfx check                                   # ok
osfx migrate:status --project src/Shop       # exit code 0
```

Then run the app and use it before you merge.

## Common errors

| What you see | Do |
|---|---|
| `This osfx ... wasn't installed by dotnet tool or the install script` | Update it the way you installed it |
| `dotnet tool update failed` | Read the output below the message |
| `differs, kept:` from `osfx agent init` | `init` keeps your files. Use `update` |

## Limits

- No command updates package versions or your own files.
- Rolling back a migration is not covered. Back up a production database first.

## Next

- [`osfx` commands](../reference/cli.md#osfx-update-self)
- [Troubleshooting](../troubleshooting.md)
