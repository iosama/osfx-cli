# The web app (`web/`, from `osfx new --frontend react`)

React, TypeScript, Vite+ (`vp`), shadcn/ui and Tailwind, TanStack Router and Query. Only when the app has a `web/` folder.

## The client is generated, never edited

- `web/openapi.json` is the API's own document. `web/src/api/gen/` (Hey API: SDK functions like `authLogin`, types like `AuthLoginData`) and `web/src/api/error-codes.ts` come from it.
- **After changing an endpoint, run `osfx client`** from the repository root. The API's `ContractFile` test fails until `openapi.json` is current. Commit the changed files.
- Call the SDK, not `fetch`: `const { data, error, response } = await authLogin({ body })`. `/api` and the `X-Tenant` header are set once in `src/api/runtime.ts` and `src/api/client.ts`.

## Errors

- `error.code` is the API's code. `ProblemFor<"AuthLogin">` (from `error-codes.ts`) is a union with one member per code that operation returns: write a `switch (problem.code)` with a `never` default, so a code the API adds later fails `tsc`. See `src/pages/login.tsx`.
- Invalid input: `error.errors` maps request field names to messages (`fieldErrors(error)`); show them beside the fields.

## What the user may do

`useCan()` (`src/auth.ts`) reads `GET /auth/capabilities`: one boolean per policy your endpoints name with `[Access("...")]`, typed, so a misspelled policy doesn't compile. It only hides UI; the server checks every call.

## Pages

`src/pages/` (sign in, register, account with password, two-factor and passkeys; forgot and reset password when the app has the mail battery). Routes are in `src/router.tsx`; add a route and guard it with `beforeLoad: signedIn`. Components are shadcn/ui under `src/components/ui`.

## Many organisations (when the app has `tenancy`)

- Routes `/t/$tenant/...` (`src/router.tsx`); the `beforeLoad` checks the slug against `GET /tenants` and calls `setTenant(slug)`, so every SDK call sends `X-Tenant`. Put new tenant pages in `src/pages/tenant/` and add them under the `tenant` route. Include the slug in query keys.
- Roles and the manager role come from `GET /tenants/roles`; use `useRoles()` (`rank`, `canManage`) to gate navigation. The API still refuses. Members and invitations are paged by the API (`Paged<T>`); pass `server` to `DataTable`.
- The tenant can be in the subdomain (`VITE_TENANT_MODE=subdomain`): `tenantRewrite` maps hosts to the same routes. It needs `Osfx:Identity:CookieDomain` (the parent domain) on the API so one sign-in covers every subdomain.

## Checks

- `osfx check` also runs the web app's `pnpm run check` (format, lint, types). `pnpm exec vp check --fix` formats.
- `web/e2e` is Playwright against the running app: `aspire run`, then `BASE_URL=<gateway address> pnpm e2e` (for the reset test also `MAILPIT_URL`).

## One origin

The AppHost's gateway sends `/api` to the API and everything else to the web app, so cookies need no CORS. The gateway forwards the browser's `Host`; behind it the API sees the gateway's address, so sign-in rate limits are shared (configure forwarded headers for that proxy only when you deploy).
