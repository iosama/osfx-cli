# Web app (React)

<!-- description: Create a React app next to your API, run both on one origin, and call your endpoints with a generated, typed client. -->

**Goal:** a web app next to your API, with sign-in working, calling your endpoints through a typed client.

**You need:** the .NET 11 SDK, Node 22.18+ and pnpm, the [Aspire CLI](https://aspire.dev), and Docker or OrbStack.

It is optional; an API-only app stays the default. The web app is chosen when the app is created: `osfx add` can't add it later.

## Create and run it

1. Create the app.

   ```bash
   osfx new Shop --frontend react
   cd Shop
   ```

   For many organisations, add [the tenant screens](#for-many-organisations-b2b): `--with tenancy,mail`.

2. Generate the API client, then check everything.

   ```bash
   osfx client
   osfx check
   ```

   `osfx check` ends with `osfx check: ok`. It also checks the web app's format, lint and types.

3. Run it.

   ```bash
   aspire run
   ```

4. Open the gateway's address, `https://localhost:8557` for an app named `Shop`, and register.

To add your own page (a route, a sidebar link, a call to your endpoint), follow [Add a screen](../use-cases/add-a-screen.md).

## What you get

[Vite+](https://viteplus.dev), React, TypeScript, [shadcn/ui](https://ui.shadcn.com) on [UI SDK](https://ui-sdk.dev) with Tailwind, TanStack Router and Query.

- **Sign in:** email and password, then the authenticator code (or a recovery code) when two-factor is on; a passkey; and a button for each provider the API lists (`Osfx:Identity:Providers`).
- **Register**, and an **account** page: change password, two-factor (QR code, confirm, recovery codes, turn off) and passkeys (add, list, remove).
- **Forgot and reset password**, when the app has the [mail battery](mail.md) (without it the API has no such endpoints).
- A signed-in guard on routes, a typed API client, and Playwright tests in `web/e2e`.
- Signed-in pages in one frame, laid out like shadcn's `dashboard-01`: a sidebar (`src/layouts/app-shell.tsx`) and a header with the page's title, with a short setup checklist on the first page.

There are no pages for [email confirmation](authentication.md#email-confirmation), [change email](authentication.md#change-email) or [delete account](authentication.md#delete-account). If you turn those on, add the pages.

New apps with a web app set `Osfx:Identity:PasskeyDomain` to `localhost`; change it to your domain before you deploy.

| Where | What |
|---|---|
| `web/src/pages` | Pages |
| `web/src/router.tsx` | Routes |
| `web/src/layouts/app-shell.tsx` | Sidebar and header |
| `web/src/api/gen` | Generated client. Never edit it |

## Data and forms

- **Queries** use the options generated from the API. A tenant's queries take `headers: forTenant(slug)`, so one tenant's rows are never shown as another's.
- **Forms** use [react-hook-form](https://react-hook-form.com). The API does the validating, and its message for a field appears under that field (`src/lib/form.ts`).
- **Removing something** asks first (`ConfirmButton`), and recovery codes can be copied (`CopyOnce`).

## The component library

shadcn/ui components are source code in `web/src/components/ui`. Under them is UI SDK, which is in beta, so its version is pinned. For [Base UI](https://base-ui.com) instead:

```bash
osfx new Shop --frontend react --ui base-ui
```

The pages are the same; only the components differ. Add more with `pnpm dlx shadcn@4.24.1 add <name>` in `web/`. `pnpm run check` refuses imports from other component libraries (`no-restricted-imports` in `web/vite.config.ts`).

## For coding agents

`web/AGENTS.md` says how the web app is put together, and `web/CLAUDE.md` points to it. The app also gets two [skills](agents.md) in `.agents/skills` and `.claude/skills`:

- `shadcn`: [shadcn's own skill](https://github.com/shadcn-ui/ui), pinned, and changed so that it runs nothing by itself.
- `ui-sdk` (UI SDK apps): points to the skill and docs that ship with the installed version.

`osfx agent update` refreshes them.

## For agents

Once the API has [Agent Auth](agent-auth.md) (`osfx add agent-auth`), `/agents/approve` is where an agent sends its user: it shows what is asked, with the limits and the organisation it will act in, and takes a passkey (or, for reads only, the password). The Account page lists connected agents, with an off switch. Until then there is nothing to see.

## For many organisations (B2B)

```bash
osfx new Shop --frontend react --with tenancy,mail
```

This gives the app the multi-tenant screens for [tenancy](tenancy.md). `mail` emails the invitations. Choose tenancy here: `osfx add tenancy` on an existing app does not add these screens.

- **Your organisations** (`/`): the ones you belong to with your role, a form to start one, and the invitations waiting for you.
- **An organisation's pages** live under `/t/<slug>`: an overview, **Members** (everyone; managers change roles and remove people), and **Invitations** (managers only: invite by email, see and cancel open ones). The switcher in the sidebar moves between organisations. The slug is checked against your organisations before the page loads; a stranger's address goes home.
- **Every call from those pages carries `X-Tenant: <slug>`**, so the API answers for that organisation only. Query keys include the slug.
- **API keys:** once the API has them (`osfx add api-keys`), managers get a page to make, see and revoke [keys](api-keys.md).
- **Role-gated navigation:** the sidebar shows only what your role may use. The roles and the manager role come from the API (`GET /tenants/roles`, from `options.Roles` and `options.ManagerRole`), so the app keeps no copy. It only hides things: the API refuses the rest.
- **Invitations:** the email links to `/accept?token=...` (the AppHost sets `Osfx:Tenancy:AcceptUrl` to the gateway's address). Signed out, the person is sent to sign in or register and then back to the link. With the mail battery the app sends the email through `IMailer`; without it, the link is only logged by the API, as the [tenancy guide](tenancy.md) says.
- **Tables** (`DataTable`, TanStack Table). Members and invitations come a page at a time from the API (`Paged<T>`: `?page=&pageSize=`, ten rows by default in the app); `DataTable` takes a `server` prop for that, and without it pages in the browser.

Your own tenant-owned pages go next to the overview: mark the entity `ITenanted` in the API (see [tenancy](tenancy.md#mark-what-belongs-to-a-tenant)), run `osfx client`, and call the generated functions with `headers: forTenant(slug)`. [Add a screen](../use-cases/add-a-screen.md) does this step by step.

### Tenant in the path or the subdomain

By default the tenant is in the path: `/t/acme/members`. For `acme.example.com/members`:

1. In the AppHost, after `api` and `web` are declared:

   ```csharp
   web.WithEnvironment("VITE_TENANT_MODE", "subdomain");
   api.WithEnvironment("Osfx__Identity__CookieDomain", "example.com"); // one sign-in for every subdomain
   ```

2. For production, add a wildcard DNS record and certificate for `*.example.com`.

The routes don't change: `tenantRewrite` in `src/tenant.ts` reads and writes addresses both ways; `/login`, `/account` and the other pages of the app itself are the same on every subdomain. Creating or switching organisation moves to the other host; an address that isn't yours goes to your organisations on the parent domain. `Osfx:Identity:CookieDomain` (or `CookieDomain` in `AddOsfxIdentity`) puts that domain on the sign-in cookie, so name a domain you control entirely: every subdomain can read the cookie.

To try it locally, use a parent that browsers resolve without setup: set the cookie domain to `app.localhost` (browsers refuse a cookie for bare `localhost`), sign in at `https://app.localhost:<gateway port>`, and organisations open at `acme.app.localhost`. From `web/`, `SUBDOMAINS=1 BASE_URL=https://app.localhost:<port> pnpm e2e tenants-subdomain` checks the whole flow.

## One origin

The AppHost adds the web app and an [Aspire YARP](https://aspire.dev/integrations/reverse-proxies/yarp.md) gateway.
`/api` goes to the API (the prefix removed) and everything else to the web app, so the browser sees **one origin**:
the API's cookies work with no CORS, and the cross-site check keeps protecting writes.

- `aspire run`: the gateway sends the rest to the Vite dev server, hot reload included.
- Published: `PublishWithStaticFiles(web)` builds the app and the gateway serves the files, with `index.html` for the app's own routes.
- The gateway forwards headers, so `X-Tenant` reaches the API, and the browser's `Host`, so the API and dev server see the address the person typed.

Under `aspire run` the gateway's address is the one to open. Its port comes from the app's name and is set in the AppHost
(`gateway.WithHostHttpsPort(...)`), so it is the same on every run; change the number there and in `web/playwright.config.ts`.

## The typed client

`web/openapi.json` is the API's own OpenAPI document. [Hey API](https://heyapi.dev) turns it into `web/src/api/gen`: types, one SDK function per operation (`authLogin`, `authMe`, ...), a fetch client and TanStack Query options. `web/src/api/error-codes.ts` adds the typed error codes below.

```ts
const { data, error, response } = await authLogin({ body: { email, password } });
```

`/api` and `X-Tenant` are set once, in `src/api/runtime.ts` and `src/api/client.ts`.

After you change an endpoint:

```bash
osfx client      # refresh openapi.json from the API, then regenerate the client
```

A test (`ContractFile`) fails when `openapi.json` no longer matches the API, so the client can't go stale.

Type names follow your classes. A nested `ListProjects.Response` becomes `ListProjectsResponse`; the whole operation's response type is then `ListProjectsResponse2`. Check `web/src/api/gen/types.gen.ts`.

Every operation's error codes are typed. `ProblemFor<"AuthLogin">` has one member per code, so a `switch` that forgets
a code doesn't compile:

```ts
switch (problem.code) {
  case "invalid_credentials": return "That email and password don't match.";
  // ...a code the API adds later fails the build here
}
```

Codes sent by the tenancy middleware, such as `tenant_forbidden`, are not in an endpoint's `ProblemFor`. Handle them outside the `switch`.

## When a call fails

A query with nothing to show puts its error on the page, with **Try again** (`src/components/failed.tsx`), so a failed
call never looks like an empty list. For that, a query function asks the SDK to throw:

```ts
queryFn: async () => (await tenantList({ throwOnError: true })).data,
```

## What may the user do?

`useCan()` reads `GET /auth/capabilities`, which lists every policy your endpoints name (`[Access("tenant:admin")]`) and
whether the caller passes it. The names are typed, so a misspelling is a compile error. This hides what would be refused;
the server still checks every call.

## Checks and tests

- `pnpm test` runs the unit tests (Vite+'s test runner, `src/**/*.test.ts`).
- `osfx check` also runs the web app's `pnpm run check` (format, lint and types with Vite+). `pnpm exec vp check --fix` formats.
- `web/e2e` holds Playwright tests: sign in, change password, two-factor, passkeys (a virtual authenticator), with mail password reset through Mailpit, and with tenancy two organisations and two people (switching, an invitation accepted from the email, each organisation keeping its own members).

To run the browser tests, start the app with `aspire run`, then in `web/`:

```bash
pnpm exec playwright install chromium     # once per machine and Playwright version
pnpm e2e
```

With mail, set `MAILPIT_URL` to the `mail-server` address from the Aspire dashboard. `BASE_URL` points the tests somewhere else.

## Good to know

- **Rate limits are shared behind the gateway.** The API sees every request coming from the gateway's address, so all users share one sign-in limit. Under `aspire run` the AppHost raises it so tests can sign in repeatedly; when you deploy, configure [forwarded headers](security.md#rate-limits) for the gateway only.
- **Sign in with a provider** sends the browser to `/api/auth/external/<provider>` and back to `/auth/external/callback`; the AppHost routes that path to the API, so register `https://<your origin>/auth/external/callback` with the provider. Not yet tried against a real provider.
- The generator needs TypeScript 5.9, so `web` pins it (Vite+'s template uses 7).

## Next

The operator console for the people who run a multi-tenant service comes with `osfx add operator`: see [the operator guide](operator.md#the-operator-console).
