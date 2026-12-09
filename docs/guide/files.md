# File storage

<!-- description: Store and serve files on local disk or S3, with size and type rules, direct uploads and optional virus scanning. -->

```bash
osfx add files      # or: dotnet add src/Shop package Osfx.Files
```

```csharp
builder.AddOsfxFiles();
```

You get an `IFileStore`. Without configuration it writes to `.storage/` under the app (builds and publishes skip dot-folders); with `ConnectionStrings:files` it uses S3 or a compatible service. Files are private.

## Upload

```csharp
[Endpoint("PUT", "/me/avatar")]
[Access(Access.Authenticated)]
public static class SetAvatar
{
    [Fails(422, "file_too_large", "file_type_not_allowed", "file_empty", "file_infected")]
    public static async Task<Results<NoContent, ProblemHttpResult>> Handle(IFormFile file, IFileStore files, CancellationToken ct)
    {
        await using var content = file.OpenReadStream();
        var saved = await files.SaveAsync("avatars", content, file.ContentType, FileRules.Images(maxBytes: 1024 * 1024), ct);
        return saved switch
        {
            StoredFile stored => ...,      // keep stored.Key in your database
            FileRefused refused => Problem.Rule(refused.Code, refused.Detail),
        };
    }
}
```

Clients send multipart form data with a part named like the parameter (`file`). Uploads from other sites' pages are refused like any other [cross-site write](security.md). Don't add `.DisableAntiforgery()` to an upload: it turns that off.

## What the store does for you

- **Names files itself:** `avatars/0192...a1.png`. The client's file name is never used.
- **Applies your rules** while reading: size limit and accepted types (`FileRules.Images()`, `FileRules.Pdf()`, or `new FileRules(maxBytes, "text/csv")`).
- **Checks the bytes** for PNG, JPEG, GIF, WebP and PDF, so a script labelled `image/png` is refused. Other types are taken at the client's word.
- **Leaves out SVG** from images: it can carry script.

- **Keeps tenants apart** when you give each its own folder: `TenantScope.Folder("logos")` ([tenancy](tenancy.md#files)).

- **Scans for malware** when there is a scanner ([below](#scan-for-viruses)).

It does not resize images or check that a file is complete.

## Upload straight to storage

Big files don't have to pass through your app. Your endpoint hands the client a ticket, the client `PUT`s the bytes to the store, then your app checks what arrived:

```csharp
// 1. POST /me/avatar/start  { "size": 48210, "contentType": "image/png" }
var start = await files.CreateUploadAsync("avatars", input.ContentType, input.Size, FileRules.Images(), ct: ct);
// UploadTicket: Key, Url, Method ("PUT"), Headers ({ "Content-Type": "image/png" }), ExpiresAt. Or FileRefused, up front.
// Remember the key against the caller (a pending row); the client then does: PUT ticket.Url with ticket.Headers

// 2. POST /me/avatar/finish  { "key": "avatars/0192...png" }   (the key you remembered, not one from the request)
var saved = await files.CompleteUploadAsync(pending.Key, FileRules.Images(), ct); // StoredFile or FileRefused
```

`CompleteUploadAsync` checks the real size, the type against the bytes, and scans. A file that fails is **deleted** and refused (`file_too_large`, `file_type_not_allowed`, `file_empty`, `file_infected`); `file_not_uploaded` means nothing arrived. Tickets last 15 minutes unless you say otherwise.

- **S3:** the ticket is a pre-signed `PUT` to the bucket. S3 can't cap the size of a pre-signed `PUT`, so an oversized object is accepted by the bucket and removed at completion: add a lifecycle rule that deletes objects never completed, and a CORS rule allowing `PUT` from your site.
- **Local disk:** the ticket points back at your app (`/_files/upload/...`), which holds the size while it streams in, accepts one upload per ticket and answers any origin (the signed address is the permission, there are no cookies).
- Keep a pending row per ticket, and never trust a key from the client: complete only keys you issued to that caller.

## Scan for viruses

Set the address of a [ClamAV](https://www.clamav.net) daemon and every file is scanned before it is stored, through `SaveAsync` and `CompleteUploadAsync` alike:

```json
{ "ConnectionStrings": { "clamav": "clamd.internal:3310" } }
```

Or register your own `IFileScanner` (`ScanAsync(Stream, ct)` returns `ScanResult.Clean` or `new ScanResult("threat name")`) to use another service. An infected file is refused with `file_infected`. **A scan that cannot finish** (the daemon is down, or it refuses the size) throws, so the request fails with `500` and the file is not stored: nothing goes unscanned. clamd's `StreamMaxLength` (25 MB by default) caps what it takes: raise it, or keep your `FileRules` below it.

## Give a file back

Either check the caller in an endpoint and stream it (`await files.OpenAsync(key)`), or hand out a link that expires:

```csharp
var url = await files.TemporaryUrlAsync(key, TimeSpan.FromMinutes(5), ct);
```

Anyone holding the link can download until it expires, so keep it short. Links download; they never render in the browser.

Keys come from your database, not from the request: if a caller can name a key, they can read other people's files.

## S3

```json
{ "ConnectionStrings": { "files": "Bucket=shop;Region=eu-central-1" } }
```

| Part | Meaning |
|---|---|
| `Bucket` | Default `files` |
| `Region` | For Amazon S3 |
| `Endpoint`, `AccessKey`, `SecretKey` | For a compatible service. Without keys, the usual AWS credential chain |
| `CreateBucket` | Create the bucket when first needed. Default: only with an `Endpoint` |

A temporary link points at the endpoint in this setting, so clients must be able to reach that address.

## Local development with Aspire

`dotnet run` needs nothing. To use an S3 server in the AppHost, add [SeaweedFS](https://github.com/seaweedfs/seaweedfs) (Apache-2.0):

```csharp
var storage = builder.AddContainer("storage", "chrislusf/seaweedfs", "4.56")
    .WithArgs("server", "-s3", "-dir=/data")
    .WithEnvironment("AWS_ACCESS_KEY_ID", "shop")
    .WithEnvironment("AWS_SECRET_ACCESS_KEY", "local-development-only")
    .WithHttpEndpoint(targetPort: 8333, name: "s3")
    .WithHttpHealthCheck("/healthz", endpointName: "s3")
    .WithVolume("shop-storage-data", "/data");
var files = builder.AddConnectionString("files", ReferenceExpression.Create(
    $"Endpoint={storage.GetEndpoint("s3")};AccessKey=shop;SecretKey=local-development-only;Bucket=shop"));

api.WithReference(files).WaitFor(storage);
```

The same lines work in a file-based `apphost.cs`; no extra package.

## Tests

Point local storage at a temporary folder: `builder.UseSetting(OsfxFiles.PathKey, folder)`.

Local temporary links are signed with ASP.NET Core Data Protection: they work across restarts only if its keys persist, and local storage is for one instance anyway.
