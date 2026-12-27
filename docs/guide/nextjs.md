# Next.js

<!-- description: Call an Osfx API from the Next.js App Router with the generated typed client: server and client components, cookie forwarding and the tenant header. -->

Call your Osfx API from the Next.js App Router with the generated typed client. Server components forward the visitor’s cookies, and browser calls go through a rewrite.

**Goal:** a Next.js App Router app that calls your endpoints through the typed client in `client/`, from the server and the browser.

**You need:** what [the web app guide](frontend.md) lists.

Osfx has no Next.js template. `client/` is plain TypeScript, so Next.js can import it.

## Set up

Add a Next.js app beside the API and point it at `client/`:

1. Create the app with `--frontend react`, which is what makes `client/`, then add Next.js beside it. In an app you already have, run [`osfx add web`](frontend.md#add-it-to-an-existing-app) instead of `osfx new`:

   ```bash
   osfx new Shop --frontend react
   cd Shop
   osfx client
   npx create-next-app@latest next --ts --app --no-src-dir
   ```

2. In `next/tsconfig.json`, add to `compilerOptions`:

   ```json
   "allowImportingTsExtensions": true,
   "paths": { "@/*": ["./*"], "client": ["../client"], "client/*": ["../client/*"] }
   ```

3. In `next/next.config.ts`, add these two settings and keep the ones already there:

   ```ts
   import { join } from "node:path";

   // client/ is outside next/, so the bundler's root is the folder above both.
   turbopack: { root: join(import.meta.dirname, "..") },
   // The browser calls /api on the Next.js origin; Next.js passes it to the API.
   rewrites: async () => [{ source: "/api/:path*", destination: `${process.env.API_URL}/:path*` }],
   ```

4. Run the API, then Next.js. Node doesn’t trust the .NET development certificate, so export it and pass its path in `NODE_EXTRA_CA_CERTS`:

   ```bash
   dotnet run --project src/Shop --launch-profile https
   ```

   ```bash
   dotnet dev-certs https --export-path next/dev-cert.pem --format PEM
   cd next
   API_URL=https://localhost:7080 NODE_EXTRA_CA_CERTS=dev-cert.pem npm run dev
   ```

   Add `dev-cert.pem` to `.gitignore`. `next build` reads `API_URL` too, because the rewrite’s destination is fixed at build time.

## Server components

The shared client calls the relative address `/api`, which only works in a browser. On the server, make a client for each request: it calls the API directly and forwards the visitor’s cookies.

```ts
// next/lib/api.ts
import { createClient, createConfig } from "client/gen/client";
import { headers } from "next/headers";

export async function serverClient() {
  const cookie = (await headers()).get("cookie") ?? "";
  return createClient(createConfig({ baseUrl: process.env.API_URL, headers: { cookie }, cache: "no-store" }));
}
```

Pass this client to any generated function, with the tenant from the route. Read the request inside `<Suspense>`, or a build with Cache Components fails:

```tsx
// next/app/t/[tenant]/notes/page.tsx
import { describe, forTenant, isProblem } from "client";
import { listNotes } from "client/gen";

type Props = { params: Promise<{ tenant: string }> };

export default function Page({ params }: Props) {
  return (
    <Suspense fallback={<p>Loading</p>}>
      <Notes params={params} />
    </Suspense>
  );
}

async function Notes({ params }: Props) {
  const { tenant } = await params;
  const { data, error } = await listNotes({ client: await serverClient(), headers: forTenant(tenant) });
  if (isProblem(error, "ListNotes", "unauthenticated")) redirect("/login");
  if (!data) return <p role="alert">{describe(error)}</p>;
  return <ul>{data.items.map((note) => <li key={note.id}>{note.title}</li>)}</ul>;
}
```

Never call `setTenant` in code that runs on the server: it’s one variable for the whole process, so one visitor’s tenant would be sent for another. Use `forTenant(slug)` on each call.

## Client components

In the browser, use the generated functions as they are. They call `/api`, and the rewrite keeps the cookie on one origin. Importing `client` sets up the error objects.

```tsx
"use client";
import { describe, fieldErrors, forTenant } from "client";
import { createNote } from "client/gen";

const { error } = await createNote({ headers: forTenant(tenant), body: { title } });
if (error) setErrors(fieldErrors(error));
else router.refresh(); // server components read the list again
```

Sign in from a client component with `authLogin`, so the browser gets the API’s cookie. A cookie set on a server-side call stays on the server.

## Writes from the server

You can write from a server action with `serverClient()`. The API’s [cross-site check](security.md#cross-site-requests) is for browsers and doesn’t apply to this call, so keep Next.js’s own server action origin check on.

## In production

Set up your reverse proxy for two things:

- Route `/api` to the API in your reverse proxy, without the prefix, or keep the rewrite.
- The API sees your Next.js server or proxy as the caller, so signed-out visitors share the [sign-in limit](security.md#rate-limits). Configure forwarded headers for that proxy only.
