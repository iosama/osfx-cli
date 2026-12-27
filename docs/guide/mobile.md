# Mobile apps

<!-- description: Call an Osfx API from Expo or React Native with the typed client, or from Swift and Kotlin with code generated from openapi.json. -->

Call your Osfx API from a mobile app. Expo and React Native reuse the typed TypeScript client, and Swift and Kotlin generate code from `openapi.json`.

**Goal:** a mobile app that calls your endpoints with types from the API.

**You need:** an API at an HTTPS address the phone can reach. A phone can’t reach your computer’s `localhost` and doesn’t trust the .NET development certificate. Use a deployed address or an HTTPS tunnel.

Osfx has no mobile template. It gives you two things: the TypeScript client in `client/` and the OpenAPI document `client/openapi.json`. Both come with `osfx new --frontend react`, or [`osfx add web`](frontend.md#add-it-to-an-existing-app) in an app you have.

## Choose how to sign in

Use a bearer token if you have an identity provider, and a cookie for the API’s own accounts:

| | Use it when | The app sends |
|---|---|---|
| Bearer token (recommended) | You have an identity provider | `Authorization: Bearer <token>` |
| Cookie | The API’s own accounts (`/auth/login`) | The cookie `/auth/login` sets |

For tokens, sign the user in with your provider’s mobile SDK or an OpenID Connect library. Use the authorization code flow with Proof Key for Code Exchange (PKCE), and [configure the API](authentication.md#tokens-from-an-identity-provider). Osfx never turns a password into a token. The account endpoints under `/auth/*` that change a password or two-factor are for cookie accounts only.

For cookies, keep the platform’s cookie store on, call only HTTPS, and expect `401` when the session ends. Native calls aren’t affected by the [cross-site check](security.md#cross-site-requests).

**Never ship an [API key](api-keys.md) in an app.** Anyone who has the app can read it.

With [tenancy](tenancy.md#choosing-the-tenant), send `X-Tenant: <slug or id>` with either sign-in. The API checks membership on every call.

## Expo and React Native

The mobile app imports `client/` as the web app does. These steps set up Expo, with the app in `mobile/` beside `client/`:

1. In `mobile/tsconfig.json`, add to `compilerOptions`:

   ```json
   "allowImportingTsExtensions": true,
   "noEmit": true,
   "paths": { "client": ["../client"], "client/*": ["../client/*"] }
   ```

2. Let Metro read the folder, in `mobile/metro.config.js`:

   ```js
   const { getDefaultConfig } = require("expo/metro-config");
   const path = require("node:path");

   const config = getDefaultConfig(__dirname);
   const clientRoot = path.resolve(__dirname, "../client");
   config.watchFolders = [clientRoot];
   config.resolver.extraNodeModules = { ...config.resolver.extraNodeModules, client: clientRoot };
   module.exports = config;
   ```

3. Set the address before the first call. The client’s own `/api` only works in a browser:

   ```ts
   import { setTenant } from "client";
   import { client } from "client/gen/client.gen";

   client.setConfig({ baseUrl: process.env.EXPO_PUBLIC_API_URL });

   client.interceptors.request.use(async (request) => {
     const token = await accessToken(); // yours: from secure storage, refreshed when needed
     if (token) request.headers.set("Authorization", `Bearer ${token}`);
     return request;
   });

   setTenant("acme"); // sent as X-Tenant from now on
   ```

Calls, `describe`, `fieldErrors` and typed codes work as in [the web app](frontend.md#the-typed-client). For cookies, leave out the interceptor: the client already sends `credentials: "include"`.

React Native without Expo might also need a `URL` polyfill, because `client/client.ts` reads `URL.pathname`.

## Swift and Kotlin

Generate native code from `client/openapi.json`. The document is OpenAPI 3.2, which [OpenAPI Generator](https://openapi-generator.tech) 7.29 can’t read. Give the generator a copy labelled 3.1, which it supports in beta:

```bash
sed 's/"openapi": "3.2.0"/"openapi": "3.1.1"/' client/openapi.json > openapi-3.1.json
openapi-generator-cli generate -i openapi-3.1.json -g swift6 -o ios-client
openapi-generator-cli generate -i openapi-3.1.json -g kotlin -o android-client
```

Check the output whenever your API starts using something new to 3.2, such as streamed responses.

The two generated clients differ in where you set these:

| | Swift (`swift6`) | Kotlin (`kotlin`, OkHttp) |
|---|---|---|
| Address | `OpenAPIClientAPIConfiguration.shared.basePath` | `NotesApi(basePath = ...)` |
| Token and `X-Tenant` | `.shared.customHeaders` | An OkHttp interceptor, passed as `client` |
| Cookies | `URLSession` keeps them | Give OkHttp a `CookieJar`; it has none by default |
| Error body | `ErrorResponse.error(status, data, _, _)` | `ClientException.response` |

Every error body is a `Problem` with a `code`. Decode it and branch on `code`, not on the message. The generators don’t type the codes per operation. See [error codes](../reference/error-codes.md) for the built-in ones.
