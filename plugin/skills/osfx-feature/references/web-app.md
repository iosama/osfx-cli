# The web app (`web/`, from `osfx new --frontend react`)

Docs: https://osfx.dev/docs/guide/frontend

No `web/` yet: `osfx add web`, then `osfx client`. A screen for your own endpoints:

```tsx
// web/src/pages/tenant/projects.tsx
const { data } = useQuery(listProjectsOptions({ headers: forTenant(slug), query: { Page: page, PageSize: 10 } }));
const refresh = () => queryClient.invalidateQueries({ queryKey: listProjectsQueryKey({ headers: forTenant(slug) }) });

// web/src/router.tsx, under the tenant route (add it to tenant.addChildren too)
const projects = createRoute({ getParentRoute: () => tenant, path: "/projects", component: ProjectsPage, staticData: { title: "Projects" } });
```

Then add the link in `src/layouts/app-shell.tsx`. A response type is named after the operation (`ListProjectsResponse`): take names from `client/gen`, don't guess. Tenancy codes such as `tenant_forbidden` are not in `ProblemFor`.

React, TypeScript, Vite+ (`vp`), shadcn/ui on Base UI and Tailwind, TanStack Router and Query. Only when the app has a `web/` folder. Read `web/AGENTS.md` first. shadcn's own skill is optional: suggest `osfx skills install --with shadcn` to the user, don't run it unasked.

## The client is generated, never edited

- `client/openapi.json` is the API's own document. `client/gen/` (Hey API: SDK functions like `authLogin`, types like `AuthLoginData`), `client/error-codes.ts`, `client/runtime.ts`, `client/client.ts` and `client/index.ts` come from it. The pages of batteries an app may not have (API keys, agents) call through `call` from `client`, so the app builds either way. Import runtime helpers from `client`; SDK functions from `client/gen`.
- **After changing an endpoint, build** (`osfx check` does): the build updates `client/openapi.json`. Run **`osfx client`** to regenerate `client/` and commit. `osfx check` with `client/` installed still requires a fresh client in CI. `osfx client` once on a new clone to install packages.
- The build runs `Program.cs` without a database: startup work that needs one goes behind `if (!OsfxBuildTime.IsWritingOpenApi)`.
- Call the SDK, not `fetch`: `const { data, error, response } = await authLogin({ body })`. `/api`, cookie credentials and the tenant header are set once in `client/runtime.ts` and `client/client.ts` from the document's `x-osfx-*` extensions.

## Errors

- `error.code` is the API's code. `ProblemFor<"AuthLogin">` (from `client`) is a union with one member per code that operation returns: write a `switch (problem.code)` with a `never` default, so a code the API adds later fails `tsc`. See `src/pages/login.tsx`.
- A failed call returns, or with `throwOnError: true` throws, an `ApiError` (`client`): an `Error` carrying `code`, `detail` and `errors`.

## Loading data

- Use the generated options (`client/gen/@tanstack/react-query.gen`): `useQuery(tenantMembersOptions({ headers: forTenant(slug), query: { Page: page } }))`, and invalidate with the matching `...QueryKey({ headers: forTenant(slug) })`. **A tenant's data takes `forTenant(slug)`**: without it two tenants share a cache entry.
- By hand: `queryFn: async () => (await tenantList({ throwOnError: true })).data`, never `.data ?? []` (a failed call would look empty). A query with nothing to show hands the error to the route (`src/components/failed.tsx`).
- `allPages` (`src/lib/all-pages.ts`) collects a short paged list, for a picker or an export.

## Forms and actions

- `const { form, showProblem } = useApiForm({ defaultValues })` (react-hook-form), `<FormField form={form} name="email" label="Email" />` and `<FormError form={form} />`. The API validates: after a failed call, `showProblem(error)` puts each field's message on the field and the rest on the form. Name fields as the request does.
- What can't be undone: `<ConfirmButton title confirm action>`, whose action throws on failure (`throwOnError: true`).
- A secret the API sends once (a key, recovery codes): `<CopyOnce message values />`.

## What the user may do

`useCan()` (`src/auth.ts`) reads `GET /auth/capabilities`: one boolean per policy your endpoints name with `[Access("...")]`, typed, so a misspelled policy doesn't compile. It only hides UI; the server checks every call.

## Pages

`src/pages/` (sign in, register, account with password, two-factor and passkeys; forgot and reset password when the app has the mail battery; `/agents/approve` and the connected agents on Account, which show something once the API has Agent Auth). Routes are in `src/router.tsx`; a signed-in page is a child of the `app` route (the sidebar and header), with `staticData: { title }` and a link in `src/layouts/app-shell.tsx`. Components are shadcn/ui under `src/components/ui`; no other component library.

## Many organisations (when the app has `tenancy`)

- Routes `/t/$tenant/...` (`src/router.tsx`); the `beforeLoad` checks the slug against `GET /tenants` and calls `setTenant(slug)`, so every SDK call sends `X-Tenant`. Put new tenant pages in `src/pages/tenant/` and add them under the `tenant` route. Include the slug in query keys.
- Roles and the manager role come from `GET /tenants/roles`; use `useRoles()` (`rank`, `canManage`) to gate navigation. The API still refuses. Members and invitations are paged by the API (`Paged<T>`); pass `server` to `DataTable`.
- The tenant can be in the subdomain (`VITE_TENANT_MODE=subdomain`): `tenantRewrite` maps hosts to the same routes. It needs `Osfx:Identity:CookieDomain` (the parent domain) on the API so one sign-in covers every subdomain.

## Checks

- `osfx check` runs `tsc --noEmit` over `client/` and `web/` (a changed API that breaks a page fails here), then the web app's `pnpm run check` (format, lint). `pnpm exec vp check --fix` formats.
- `web/e2e` is Playwright against the running app: `aspire run`, then `pnpm e2e` (for the reset test also `MAILPIT_URL`). The gateway's local port is set in the AppHost; `BASE_URL` points the tests elsewhere.

## One origin

The AppHost's gateway sends `/api` to the API and everything else to the web app, so cookies need no CORS. The gateway forwards the browser's `Host`; behind it the API sees the gateway's address, so sign-in rate limits are shared (configure forwarded headers for that proxy only when you deploy).
