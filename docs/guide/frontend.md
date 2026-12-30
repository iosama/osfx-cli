# Web app (React)

<!-- description: Create a React app next to your API, run both on one origin, and call your endpoints with a generated, typed client. -->

Add a React web app next to your API, with working sign-in and a typed client for your endpoints. You create and run it, add a screen, set up organisation pages and test it.

**You need:** the .NET 11 SDK, Node 22.18+ and pnpm, the [Aspire CLI](https://aspire.dev), and Docker or OrbStack.

It is optional; an API-only app stays the default. Create the app with it, or [add it to an app you have](#add-it-to-an-existing-app).

## Create and run it

Create the app, then start it with Aspire.

1. Create the app.

   ```bash
   osfx new Shop --frontend react
   cd Shop
   ```

   For organisation accounts, add [the tenant screens](#for-organisations-b2b): `--with tenancy,mail`.

2. Generate the API client, then check everything.

   ```bash
   osfx client
   osfx check
   ```

   `osfx check` ends with `osfx check: ok`. It also checks the web app’s format, lint and types.

3. Run it.

   ```bash
   aspire run
   ```

4. Open the gateway’s address, `https://localhost:8557` for an app named `Shop`, and register.

To add your own page (a route, a sidebar link, a call to your endpoint), follow [add a screen](#add-a-screen).

## Add it to an existing app

In the app’s folder:

```bash
osfx add web
osfx client
osfx check
```

`osfx add web` writes the same `web/` and `client/` as `osfx new --frontend react`. It uses the same templates, where your [`.osfx/templates`](../reference/cli.md) files win. It serves the web app with the API through the AppHost, in either style. The screens follow the batteries the app has: sign-in and account security with `identity`, organisation pages with `tenancy`, password reset with `mail`.

It needs an Aspire AppHost that still has the lines `osfx new` wrote for the API (with its health check). Without `identity`, the scaffold has no sign-in pages; add your own auth before you call protected endpoints. The build writes the OpenAPI document the client comes from, so upgrade an app on an older Osfx first. It changes nothing when there is already a `web/` folder, or when it can’t make the change safely.

## What you get

[Vite+](https://viteplus.dev), React, TypeScript, [shadcn/ui](https://ui.shadcn.com) on [Base UI](https://base-ui.com) with Tailwind, TanStack Router and Query.

- **Sign in:** email and password, then the authenticator code (or a recovery code) when two-factor is on; a passkey; and a button for each provider the API lists (`Osfx:Identity:Providers`).
- **Register**, and an **account** page: change password, two-factor (QR code, confirm, recovery codes, turn off) and passkeys (add, list, remove).
- **Forgot and reset password**, when the app has the [mail battery](mail.md) (without it the API has no such endpoints).
- A signed-in guard on routes, a typed API client, and Playwright tests in `web/e2e`.
- Signed-in pages in one frame, laid out like shadcn’s `dashboard-01`: a sidebar (`src/layouts/app-shell.tsx`) and a header with the page’s title, with a short setup checklist on the first page.

There are no pages for [email confirmation](authentication.md#email-confirmation), [change email](authentication.md#change-email) or [delete account](authentication.md#delete-account). If you turn those on, add the pages.

New apps with a web app set `Osfx:Identity:PasskeyDomain` to `localhost`; change it to your domain before you deploy.

| Where | What |
|---|---|
| `web/src/pages` | Pages |
| `web/src/router.tsx` | Routes |
| `web/src/layouts/app-shell.tsx` | Sidebar and header |
| `client/` | Generated typed client (SDK, runtime, error codes). Never edit it |

## Data and forms

The screens load data with TanStack Query and submit forms to your endpoints.

- **Queries** use the options generated from the API. A tenant’s queries take `headers: forTenant(slug)`, so one tenant’s rows are never shown as another’s.
- **Forms** use [react-hook-form](https://react-hook-form.com). The API does the validating, and its message for a field appears under that field (`src/lib/form.ts`).
- **Removing something** asks first (`ConfirmButton`), and recovery codes can be copied (`CopyOnce`).

## The component library

shadcn/ui components are source code in `web/src/components/ui`, on [Base UI](https://base-ui.com). Add more with `pnpm dlx shadcn@4.24.1 add <name>` in `web/`. `pnpm run check` refuses imports from other component libraries (`no-restricted-imports` in `web/vite.config.ts`).

## For coding agents

`web/AGENTS.md` says how the web app is put together, and `web/CLAUDE.md` points to it.

For the component library, [shadcn/ui publishes its own skill](https://github.com/shadcn-ui/ui). It is optional and Osfx ships no copy of it. To add it (needs pnpm, git and access to GitHub):

```bash
osfx skills install --with shadcn
```

A terminal also offers this after `osfx new --frontend react` and `osfx add web`. It installs the skill, pinned to a tag, into `.agents/skills/shadcn` and `.claude/skills/shadcn` with the [skills](https://skills.sh) installer, which records the commit in `skills-lock.json`, and lists it under `"skills"` in `osfx.json`. It’s shadcn’s text, not Osfx’s. Unlike the Osfx skills, it lets the agent run `shadcn` commands by itself, and it names `shadcn@latest` where `web/AGENTS.md` pins a version. Read it before you rely on it.

## For agents

Once the API has [Agent Auth](agent-auth.md) (`osfx add agent-auth`), `/agents/approve` is where an agent sends its user. It shows what’s asked, the limits and the organisation the agent will act in. It takes a passkey, or for reads only, the password. The Account page lists connected agents, with an off switch. Until then there is nothing to see.

## For organisations (B2B)

Add tenancy to get organisation screens, roles and invitations.

```bash
osfx new Shop --frontend react --with tenancy,mail
```

This gives the app the multi-tenant screens for [tenancy](tenancy.md). `mail` emails the invitations. Choose tenancy before the web app is made: `osfx add tenancy` in an app that already has one does not add these screens. For an app without a web app yet, run `osfx add tenancy mail`, then [`osfx add web`](#add-it-to-an-existing-app).

- **Your organisations** (`/`): the ones you belong to with your role, a form to start one, and the invitations waiting for you.
- **An organisation’s pages** live under `/t/<slug>`: an overview, **Members** (everyone; managers change roles and remove people), and **Invitations** (managers only: invite by email, see and cancel open ones). The switcher in the sidebar moves between organisations. The slug is checked against your organisations before the page loads; a stranger’s address goes home.
- **Every call from those pages carries `X-Tenant: <slug>`**, so the API answers for that organisation only. Query keys include the slug.
- **API keys:** once the API has them (`osfx add api-keys`), managers get a page to make, see and revoke [keys](api-keys.md).
- **Role-gated navigation:** the sidebar shows only what your role may use. The roles and the manager role come from the API (`GET /tenants/roles`, from `options.Roles` and `options.ManagerRole`), so the app keeps no copy. It only hides things: the API refuses the rest.
- **Invitations:** the email links to `/accept?token=...` (the AppHost sets `Osfx:Tenancy:AcceptUrl` to the gateway’s address). Signed out, the person is sent to sign in or register and then back to the link. With the mail battery the app sends the email through `IMailer`; without it, the link is only logged by the API, as the [tenancy guide](tenancy.md) says.
- **Tables** (`DataTable`, TanStack Table). Members and invitations come a page at a time from the API (`Paged<T>`: `?page=&pageSize=`, ten rows by default in the app); `DataTable` takes a `server` prop for that, and without it pages in the browser.

Your own tenant-owned pages go next to the overview: mark the entity `ITenanted` in the API (see [tenancy](tenancy.md#mark-what-belongs-to-a-tenant)), run `osfx client`, and call the generated functions with `headers: forTenant(slug)`. [Add a screen](#add-a-screen) does this step by step.

### Tenant in the path or the subdomain

By default the tenant is in the path: `/t/acme/members`. For `acme.example.com/members`:

1. In the AppHost, after `api` and `web` are declared:

   ```csharp
   web.WithEnvironment("VITE_TENANT_MODE", "subdomain");
   api.WithEnvironment("Osfx__Identity__CookieDomain", "example.com"); // one sign-in for every subdomain
   ```

2. For production, add a wildcard DNS record and certificate for `*.example.com`.

The routes don’t change. `tenantRewrite` in `src/tenant.ts` reads and writes addresses both ways. `/login`, `/account` and the other pages of the app itself are the same on every subdomain.

Creating or switching organisation moves to the other host. An address that isn’t yours goes to your organisations on the parent domain. `Osfx:Identity:CookieDomain` (or `CookieDomain` in `AddOsfxIdentity`) puts that domain on the sign-in cookie, so name a domain you control entirely: every subdomain can read the cookie.

To try it locally, use a parent that browsers resolve without setup. Set the cookie domain to `app.localhost`, because browsers refuse a cookie for bare `localhost`. Sign in at `https://app.localhost:<gateway port>`, and organisations open at `acme.app.localhost`. From `web/`, `SUBDOMAINS=1 BASE_URL=https://app.localhost:<port> pnpm e2e tenants-subdomain` checks the whole flow.

## Add a screen

Add a **Projects** page that lists, adds, renames and deletes projects, with a browser test. You need the `ListProjects`, `CreateProject`, `RenameProject` and `DeleteProject` endpoints from [tenancy](tenancy.md#add-the-endpoints), in an app made with `--frontend react`. `osfx add tenancy` can’t add organisation screens to an existing web app.

### Regenerate the client

Run the generator after you add endpoints:

```bash
osfx client
```

It writes `client/`: a function and query options for every endpoint, and the typed error codes. Never edit those files. A nested `ListProjects.Response` is named `ListProjectsResponse`.

### Write the page

Create `web/src/pages/tenant/projects.tsx`. Every call passes `forTenant(slug)`.

```tsx
import { useState } from "react";
import { useParams } from "@tanstack/react-router";
import { useQuery, useQueryClient } from "@tanstack/react-query";
import type { ColumnDef } from "@tanstack/react-table";
import { createProject, deleteProject, renameProject, type ListProjectsResponse } from "client/gen";
import { listProjectsOptions, listProjectsQueryKey } from "client/gen/@tanstack/react-query.gen";
import { forTenant, type ProblemFor } from "client";
import { ConfirmButton } from "@/components/confirm-button";
import { DataTable } from "@/components/data-table";
import { FormError, FormField } from "@/components/form";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { FieldGroup } from "@/components/ui/field";
import { useApiForm } from "@/lib/form";
import { keepWithin } from "@/lib/keep-within";
import { useRole, useRoles } from "@/tenants";

type Project = ListProjectsResponse;

/** What to tell the person. A code added to the endpoint without a case here fails `tsc`. */
function message(problem: ProblemFor<"CreateProject"> | ProblemFor<"RenameProject">): string {
  switch (problem.code) {
    case "project_exists":
    case "unique_conflict":
      return "There is already a project with that name.";
    case "not_found":
      return "That project is gone. Reload the page.";
    case "concurrency_conflict":
      return "Someone else changed it. Try again.";
    case "invalid":
      return "Check the name.";
    case "rate_limited":
      return "Too many attempts. Wait a moment.";
    case "unauthenticated":
      return "Sign in again.";
    case "forbidden":
    case "cross_site_request":
      return "You can't do that here.";
    case "server_error":
      return "Something went wrong. Try again.";
    default: {
      const unhandled: never = problem;
      return unhandled;
    }
  }
}

/** Creates a project, or renames `project` when given one. */
function ProjectForm({
  slug,
  project,
  done,
}: {
  slug: string;
  project?: Project;
  done: () => void;
}) {
  const { form, showProblem } = useApiForm({ defaultValues: { name: project?.name ?? "" } });

  const submit = form.handleSubmit(async (body) => {
    const headers = forTenant(slug);
    const { response, error } = project
      ? await renameProject({ path: { id: project.id }, body, headers })
      : await createProject({ body, headers });
    // With field errors the API's own messages go on the field; otherwise ours go on the form.
    if (!response?.ok)
      return showProblem(
        error,
        error && !("errors" in error)
          ? message(error as ProblemFor<"CreateProject"> | ProblemFor<"RenameProject">)
          : undefined,
      );
    form.reset({ name: "" });
    done();
  });

  return (
    <form onSubmit={submit}>
      <FieldGroup>
        <FormField form={form} name="name" label={project ? "New name" : "Project name"} required />
        <FormError form={form} />
        <Button type="submit" className="self-start" disabled={form.formState.isSubmitting}>
          {project ? "Save name" : "Add project"}
        </Button>
      </FieldGroup>
    </form>
  );
}

export function ProjectsPage() {
  const { tenant: slug } = useParams({ from: "/app/t/$tenant" });
  const queryClient = useQueryClient();
  const role = useRole(slug);
  // Only hides the button: the API refuses a member's DELETE whatever the screen shows.
  const manager = useRoles().canManage(role);
  const [page, setPage] = useState(1);
  const [renaming, setRenaming] = useState<Project>();
  // forTenant(slug) puts the tenant in the cache key, so one tenant's rows are never shown as another's.
  const { data: projects, error } = useQuery({
    ...listProjectsOptions({ headers: forTenant(slug), query: { Page: page, PageSize: 10 } }),
    placeholderData: keepWithin(slug),
  });
  const refresh = () =>
    queryClient.invalidateQueries({
      queryKey: listProjectsQueryKey({ headers: forTenant(slug) }),
    });

  const columns: ColumnDef<Project>[] = [
    { header: "Project", accessorKey: "name" },
    {
      header: "",
      id: "actions",
      cell: ({ row }) => {
        const p = row.original;
        return (
          <div className="flex justify-end gap-2">
            <Button variant="ghost" size="sm" onClick={() => setRenaming(p)}>
              Rename
            </Button>
            {manager && (
              <ConfirmButton
                variant="ghost"
                size="sm"
                title={`Delete ${p.name}?`}
                description="This can't be undone."
                confirm="Delete project"
                action={async () => {
                  await deleteProject({
                    path: { id: p.id },
                    headers: forTenant(slug),
                    throwOnError: true,
                  });
                  await refresh();
                }}
              >
                Delete
              </ConfirmButton>
            )}
          </div>
        );
      },
    },
  ];

  return (
    <div className="flex max-w-3xl flex-col gap-6">
      <Card>
        <CardHeader>
          <CardTitle>{renaming ? `Rename ${renaming.name}` : "New project"}</CardTitle>
        </CardHeader>
        <CardContent>
          <ProjectForm
            key={renaming?.id ?? "new"}
            slug={slug}
            project={renaming}
            done={() => {
              setRenaming(undefined);
              void refresh();
            }}
          />
        </CardContent>
      </Card>
      <Card>
        <CardHeader>
          <CardTitle>Projects</CardTitle>
        </CardHeader>
        <CardContent>
          {error ? (
            <p role="alert" className="text-sm text-destructive">
              {error.detail ?? error.title}
            </p>
          ) : (
            <DataTable
              columns={columns}
              data={projects?.items ?? []}
              pageSize={projects?.pageSize}
              server={{ page, total: projects?.total ?? 0, onPage: setPage }}
            />
          )}
        </CardContent>
      </Card>
    </div>
  );
}
```

### Add the route

In `web/src/router.tsx`, import the page:

```tsx
import { ProjectsPage } from "@/pages/tenant/projects";
```

Add a route under `tenant`, next to `members`:

```tsx
const projects = createRoute({
  getParentRoute: () => tenant,
  path: "/projects",
  component: ProjectsPage,
  staticData: { title: "Projects" },
});
```

Then add `projects` to the list in `tenant.addChildren([...])`:

```tsx
tenant.addChildren([tenantHome, members, projects, invitations, apiKeys]),
```

### Add the sidebar link

In `web/src/layouts/app-shell.tsx`, add this after the **Members** item:

```tsx
<SidebarMenuItem>
  <SidebarMenuButton
    className={current}
    render={<Link to="/t/$tenant/projects" params={{ tenant: slug }} />}
  >
    Projects
  </SidebarMenuButton>
</SidebarMenuItem>
```

### Check the screen

Format, type-check and run the app:

```bash
cd web && pnpm exec vp check --fix && cd ..    # format, lint, types
osfx check
aspire run
```

Open `https://localhost:8557`, choose an organisation, then select **Projects**. Add a project twice: the second time the page says “There is already a project with that name.”

### Add a browser test

Create `web/e2e/projects.spec.ts`:

```ts
import { expect, test, type Page } from "@playwright/test";

// The projects screen, against the running app (`aspire run`). MAILPIT_URL is the mail-server's web address.
const mailpit = process.env.MAILPIT_URL;
const password = "a long enough password";
const run = Date.now();
const owner = `owner${run}@example.com`;
const member = `member${run}@example.com`;
const slug = `team${run}`;

async function register(page: Page, email: string) {
  await page.getByLabel("Email").fill(email);
  await page.getByLabel("Password").fill(password);
  await page.getByRole("button", { name: "Register" }).click();
}

test("add and rename a project; an invited member cannot delete it", async ({ page, browser }) => {
  test.skip(!mailpit, "set MAILPIT_URL to run this");
  await page.goto("/register");
  await register(page, owner);
  await expect(page.getByRole("link", { name: "Your account" })).toBeVisible();
  await page.getByLabel("Name", { exact: true }).fill("Team");
  await page.getByLabel("Short name, used in the address").fill(slug);
  await page.getByRole("button", { name: "Create" }).click();
  await expect(page).toHaveURL(new RegExp(`/t/${slug}$`));

  await page.getByRole("link", { name: "Projects" }).click();
  await page.getByLabel("Project name").fill("Site");
  await page.getByRole("button", { name: "Add project" }).click();
  await expect(page.getByRole("cell", { name: "Site", exact: true })).toBeVisible();

  // The API's project_exists code, in the screen's own words.
  await page.getByLabel("Project name").fill("Site");
  await page.getByRole("button", { name: "Add project" }).click();
  await expect(page.getByRole("alert")).toHaveText("There is already a project with that name.");

  // An empty-after-trim name: the API's own field message.
  await page.getByLabel("Project name").fill("   ");
  await page.getByRole("button", { name: "Add project" }).click();
  await expect(page.getByRole("alert")).toContainText("required");

  await page.getByRole("button", { name: "Rename" }).click();
  await page.getByLabel("New name").fill("Website");
  await page.getByRole("button", { name: "Save name" }).click();
  await expect(page.getByRole("cell", { name: "Website" })).toBeVisible();

  await page.getByRole("link", { name: "Invitations" }).click();
  await page.getByLabel("Email").fill(member);
  await page.getByRole("button", { name: "Send invitation" }).click();
  await expect(page.getByText(`Invitation sent to ${member}`)).toBeVisible();

  const other = await (await browser.newContext({ ignoreHTTPSErrors: true })).newPage();
  let link = "";
  await expect(async () => {
    const found = await (
      await other.request.get(
        `${mailpit}/api/v1/search?query=${encodeURIComponent("to:" + member)}`,
      )
    ).json();
    expect(found.messages?.length).toBeGreaterThan(0);
    const mail = await (
      await other.request.get(`${mailpit}/api/v1/message/${found.messages[0].ID}`)
    ).json();
    link = /(https?:\/\/\S+\/accept\?token=\S+)/.exec(mail.Text)![1];
  }).toPass();

  const accept = new URL(link).pathname + new URL(link).search;
  await other.goto(accept);
  await expect(other).toHaveURL(/\/login\?redirect=/);
  await other.goto(`/register?redirect=${encodeURIComponent(accept)}`);
  await register(other, member);
  await other.getByRole("button", { name: "Accept" }).click();
  await expect(other.getByText("You're in", { exact: true })).toBeVisible();

  await other.goto(`/t/${slug}/projects`);
  await expect(other.getByRole("cell", { name: "Website" })).toBeVisible();
  await expect(other.getByRole("button", { name: "Rename" })).toBeVisible();
  await expect(other.getByRole("button", { name: "Delete" })).toHaveCount(0);

  await page.getByRole("link", { name: "Projects" }).click();
  await page.getByRole("button", { name: "Delete" }).click();
  await page.getByRole("alertdialog").getByRole("button", { name: "Delete project" }).click();
  await expect(page.getByText("Nothing here yet.")).toBeVisible();
});
```

With `aspire run` going, take the `mail-server` address from the Aspire dashboard:

```bash
cd web
pnpm exec playwright install chromium     # once per machine and Playwright version
MAILPIT_URL=http://localhost:<port> pnpm e2e projects.spec.ts
```

| What you see | Why |
|---|---|
| `TS2305`, no exported member `ResponseOfListProjects` | The type is `ListProjectsResponse`. Check `client/gen/types.gen.ts` |
| `TS2322 ... is not assignable to type 'never'` | The endpoint has an error code your `switch` doesn’t handle |
| `osfx check` fails on format | Run `pnpm exec vp check --fix` in `web/` |
| Playwright says the browser is missing | Run `pnpm exec playwright install chromium` |

The screen has two gaps. `tenant_forbidden` comes from the tenancy middleware, so it isn’t in an endpoint’s `ProblemFor`, and the `never` check can’t catch it. Paging past ten rows and a suspended organisation weren’t tried.

## One origin

The AppHost adds the web app and an [Aspire YARP](https://aspire.dev/integrations/reverse-proxies/yarp.md) gateway.
`/api` goes to the API (the prefix removed) and everything else to the web app, so the browser sees **one origin**:
the API’s cookies work with no CORS, and the cross-site check keeps protecting writes.

- `aspire run`: the gateway sends the rest to the Vite dev server, hot reload included.
- Published: `PublishWithStaticFiles(web)` builds the app and the gateway serves the files, with `index.html` for the app’s own routes.
- The gateway forwards headers, so `X-Tenant` reaches the API, and the browser’s `Host`, so the API and dev server see the address the person typed.

Under `aspire run` the gateway’s address is the one to open. Its port comes from the app’s name and is set in the AppHost
(`gateway.WithHostHttpsPort(...)`), so it is the same on every run; change the number there and in `web/playwright.config.ts`.

## The typed client

`client/openapi.json` is the API’s own OpenAPI document. [Hey API](https://heyapi.dev) turns it into `client/gen`: types, one SDK function per operation (`authLogin`, `authMe`, …), a fetch client and TanStack Query options. `client/scripts/generate.mjs` then writes the runtime (`runtime.ts`, `client.ts`), `error-codes.ts` and `index.ts` from the document’s `x-osfx-*` extensions: cookie credentials, the tenant header name, and the typed error codes below. The output folder is `client/` unless `osfx.json` sets `"client": { "outDir": "..." }`.

```ts
const { data, error, response } = await authLogin({ body: { email, password } });
```

`/api`, cookie credentials (`include`) and the tenant header are set once, in `client/runtime.ts` and `client/client.ts`. Pages import runtime helpers, `call` and error codes from `client`, and SDK functions from `client/gen`.

After you change an endpoint, build (`dotnet build`, `osfx check` or `aspire run`): the build updates `client/openapi.json` (or `osfx.json`’s `client.document`). Run `osfx client` to regenerate the typed client (`client/gen`, runtime, error codes) and commit those files with the API change. `osfx check` with `client/` installed still enforces a fresh client in CI. On a new clone, run `osfx client` once to install packages. Optional: `"client".generateOnBuild": true` or `-p:OsfxClientGenerate=true` runs `pnpm` during build. Multiple API documents (`AddOpenApi("v2")`, …) pair with `"openApi".documentName` in `osfx.json`.

To fail CI on a client that was committed stale, install its packages, build, and compare:

```bash
(cd client && pnpm install --frozen-lockfile)
OsfxClientRequired=true dotnet build      # an error if the client can't be regenerated
git add --intent-to-add client && git diff --exit-code -- client
```

Type names follow your classes. A nested `ListProjects.Response` becomes `ListProjectsResponse`; the whole operation’s response type is then `ListProjectsResponse2`. Check `client/gen/types.gen.ts`.

Every operation’s error codes are typed. `ProblemFor<"AuthLogin">` has one member per code, so a `switch` that forgets
a code doesn’t compile:

```ts
switch (problem.code) {
  case "invalid_credentials": return "That email and password don't match.";
  // ...a code the API adds later fails the build here
}
```

Codes sent by the tenancy middleware, such as `tenant_forbidden`, are not in an endpoint’s `ProblemFor`. Handle them outside the `switch`.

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

Run these before you commit a change to the web app.

- `pnpm test` runs the unit tests (Vite+’s test runner, `src/**/*.test.ts`).
- `osfx check` type-checks `client/` and the web app with `tsc --noEmit`, then runs the web app’s `pnpm run check` (format, lint and types with Vite+). `pnpm exec vp check --fix` formats.
- `web/e2e` holds Playwright tests: sign in, change password, two-factor, passkeys (a virtual authenticator), with mail password reset through Mailpit, and with tenancy two organisations and two people (switching, an invitation accepted from the email, each organisation keeping its own members).

To run the browser tests, start the app with `aspire run`, then in `web/`:

```bash
pnpm exec playwright install chromium     # once per machine and Playwright version
pnpm e2e
```

With mail, set `MAILPIT_URL` to the `mail-server` address from the Aspire dashboard. `BASE_URL` points the tests somewhere else.

## Good to know

Read these before you deploy.

- **Rate limits are shared behind the gateway.** The API sees every request coming from the gateway’s address, so all users share one sign-in limit. Under `aspire run` the AppHost raises it so tests can sign in repeatedly; when you deploy, configure [forwarded headers](security.md#rate-limits) for the gateway only.
- **Sign in with a provider** sends the browser to `/api/auth/external/<provider>` and back to `/auth/external/callback`; the AppHost routes that path to the API, so register `https://<your origin>/auth/external/callback` with the provider. Not yet tried against a real provider.
- The generator needs TypeScript 5.9, so `web` pins it (Vite+’s template uses 7).

## Next

Not using React? See [Vue](vue.md), [Next.js](nextjs.md) and [mobile apps](mobile.md).

The operator console for the people who run a multi-tenant service comes with `osfx add operator`: see [the operator guide](operator.md#the-operator-console).
