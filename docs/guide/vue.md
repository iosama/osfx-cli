# Vue

<!-- description: Call an Osfx API from a Vue 3 and Vite app with the generated typed client: cookie sign-in, the tenant header and typed errors. -->

Call your Osfx API from a Vue 3 and Vite app with the generated typed client. The API’s cookie handles sign-in, and errors come back with typed codes.

**Goal:** a Vue app that signs in and calls your endpoints through the typed client in `client/`.

**You need:** what [the web app guide](frontend.md) lists.

Osfx has no Vue template. `client/` is plain TypeScript, so a Vue app can import it. Its TanStack Query file (`client/gen/@tanstack`) is for React, so don’t import it.

## Set up

Add a Vue app beside the API and point it at `client/`:

1. Create the app with `--frontend react`, which is what makes `client/`, then add a Vue app beside it. In an app you already have, run [`osfx add web`](frontend.md#add-it-to-an-existing-app) instead of `osfx new`:

   ```bash
   osfx new Shop --frontend react
   cd Shop
   osfx client
   pnpm create vue@latest vue
   ```

2. In `vue/tsconfig.app.json`, add the `client` alias under `compilerOptions`:

   ```json
   "paths": { "@/*": ["./src/*"], "client/*": ["../client/*"] }
   ```

   The generated code imports with `.ts` extensions, so TypeScript needs `allowImportingTsExtensions`. `@vue/tsconfig` already sets it.

3. In `vue/vite.config.ts`, add the same alias, and send `/api` to the API:

   ```ts
   resolve: {
     alias: {
       "@": fileURLToPath(new URL("./src", import.meta.url)),
       client: fileURLToPath(new URL("../client", import.meta.url)),
     },
   },
   server: {
     fs: { allow: [".."] },
     proxy: {
       "/api": {
         target: "https://localhost:7080",
         secure: false, // the .NET development certificate
         rewrite: (path) => path.replace(/^\/api/, ""),
       },
     },
   },
   ```

4. Run the API with `dotnet run --project src/Shop --launch-profile https`, and the app with `pnpm dev` in `vue/`.

To run it under `aspire run` instead, point the AppHost’s `AddViteApp("web", "../../web")` at `../../vue`. The gateway then puts the app and `/api` on [one origin](frontend.md#one-origin), and the proxy above is not used.

## Sign in

The client calls `/api` with `credentials: "include"`, so the API’s sign-in cookie comes and goes by itself. There’s no token to store:

```ts
import { describe } from "client/client";
import { isProblem } from "client/error-codes";
import { authLogin, authMe } from "client/gen";

const { error } = await authLogin({ body: { email, password, twoFactorCode } });
if (isProblem(error, "AuthLogin", "two_factor_required")) askForCode();
else if (error) message.value = describe(error);

const { data: me, response } = await authMe(); // response.status is 401 when signed out
```

Keep the app and the API on one origin, with the proxy or the gateway. Calling the API’s address directly needs [CORS](security.md#cors), and writes from another site are [refused](security.md#cross-site-requests).

## Tenant header

With [tenancy](tenancy.md), say which organisation each call is for:

```ts
import { forTenant, setTenant } from "client/client";

await listNotes({ headers: forTenant("acme") }); // this call
setTenant("acme");                               // every later call
```

Importing `client/client` also sets up `setTenant` and the error objects below, so import it before the first call (in `main.ts`, or wherever you import it from first).

## Errors

A call returns `{ data, error }`. `error` has the API’s `code`, `detail` and, for invalid input, `errors` by field:

```ts
const { error } = await createNote({ body: { title } });
errors.value = fieldErrors(error);   // { title: ["The Title field is required."] }
```

With `throwOnError: true` it throws instead; test the thrown value with `isApiError`. `ProblemFor<"CreateNote">` types the codes one operation can return, so a misspelled code doesn’t compile. See [results and errors](results-and-errors.md).

## Keep it checked

Type checking catches API changes: `vue-tsc -b` (part of `pnpm build`) fails when an endpoint changes under a screen. After changing the API, run `dotnet build` and commit [the regenerated client](frontend.md#the-typed-client).
