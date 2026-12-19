# Add a screen

<!-- description: Add a page to the React web app: a route, a sidebar link, typed API calls, error messages and a browser test. -->

Goal: a **Projects** page in the web app that lists, adds, renames and deletes projects.

## Before you start

- The app from [an app for teams](team-app.md), with its four project endpoints. It was made with `--frontend react`; `osfx add` cannot add a web app later.
- Node 22.18+ and pnpm. To run it: the [Aspire CLI](https://aspire.dev) and Docker or OrbStack.

## 1. Regenerate the client

```bash
osfx client
```

It writes `web/src/api/`: a function and query options for every endpoint, and the typed error codes. Never edit those files. A nested `ListProjects.Response` is named `ListProjectsResponse`.

## 2. Write the page

`web/src/pages/tenant/projects.tsx`. Every call passes `forTenant(slug)`.

```tsx
import { useState } from "react";
import { useParams } from "@tanstack/react-router";
import { useQuery, useQueryClient } from "@tanstack/react-query";
import type { ColumnDef } from "@tanstack/react-table";
import { createProject, deleteProject, renameProject, type ListProjectsResponse } from "@/api/gen";
import { listProjectsOptions, listProjectsQueryKey } from "@/api/gen/@tanstack/react-query.gen";
import type { ProblemFor } from "@/api/error-codes";
import { forTenant } from "@/api/client";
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

## 3. Add the route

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

And add `projects` to the list in `tenant.addChildren([...])`:

```tsx
tenant.addChildren([tenantHome, members, projects, invitations, apiKeys]),
```

## 4. Add the sidebar link

In `web/src/layouts/app-shell.tsx`, after the **Members** item:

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

## 5. Check it

```bash
cd web && pnpm exec vp check --fix && cd ..    # format, lint, types
osfx check
aspire run
```

Open `https://localhost:8557`, choose an organisation, then **Projects**. Add a project twice: the second time the page says "There is already a project with that name."

## 6. Add a browser test

`web/e2e/projects.spec.ts`:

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

## Common errors

| What you see | Why |
|---|---|
| `TS2305`, no exported member `ResponseOfListProjects` | The type is `ListProjectsResponse`. Check `web/src/api/gen/types.gen.ts` |
| `TS2322 ... is not assignable to type 'never'` | The endpoint has an error code your `switch` does not handle |
| `osfx check` fails on format | `pnpm exec vp check --fix` in `web/` |
| Playwright says the browser is missing | `pnpm exec playwright install chromium` |

## Limits

- `tenant_forbidden` comes from the tenancy middleware, so it is not in an endpoint's `ProblemFor`. The `never` check cannot catch it.
- Not tried: paging past ten rows, and this page with a suspended organisation.

## Next

- [The web app](../guide/frontend.md)
