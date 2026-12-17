---
name: dotnet-client-initialization
description: Load before constructing an APIMatic .NET SDK client in C#, registering it in a service container, or writing the factory that builds it — the client options class, HttpClient ownership and lifetime, dependency-injection registration in ASP.NET Core, and inbound webhooks.
---

# Initializing an APIMatic .NET SDK client

This applies to **any** APIMatic-generated .NET SDK. Replace placeholders with the real names from the
SDK you are using:

- `{Api}Client` — the single public client class (e.g. `FooClient`).
- `{Api}ClientOptions` — its options class.
- `{RootNamespace}` — the SDK's root namespace, used in `using` directives. This can differ from the NuGet
  package id (you install by the package id but `using` the namespace).

## Shape of the client

APIMatic .NET SDKs expose **one public client class** constructed from an `HttpClient` and an options
object:

```csharp
public {Api}Client(HttpClient httpClient, {Api}ClientOptions options)
```

Operations hang off **controller properties** (`client.{ApiGroup}.{Operation}(...)`) or sit directly on the
client (`client.{Operation}(...)`). Take them from the contract sheet (grounded from the SDK map/source), not
a decompiled or reflected view of the installed package — see `dotnet-calling-endpoints`.

The options class always carries these knobs (auth properties vary per API — see
`dotnet-authentication`):

```csharp
public class {Api}ClientOptions
{
    public ServerEnvironment Environment { get; set; } = ServerEnvironment.Default();
    public RetryOptions Retry { get; set; } = new();
    public LoggingOptions Logging { get; set; } = new();
    public ServerOptions Server { get; set; } = new();
    public TimeSpan Timeout { get; set; } = TimeSpan.FromSeconds(100);   // per ATTEMPT, not per call
    public IReadOnlyList<SdkHook> Hooks { get; set; } = [];   // request/response observation —
                                                              //   see dotnet-configuration-resilience § Hooks
    // + one nullable credentials property per auth scheme the API declares, and — for a static
    //   scheme — a nullable {Scheme}Provider delegate asked on every request (see dotnet-authentication)
}
```

`Logging` is a **built-in** request/response logger: under `Add{Api}Client` it is **already on**; on a client
you construct yourself a `{API}_LOG` environment variable — `{API}` being the SDK name in upper snake case — can
turn it on, unredacted JSON bodies included. Set `Logging.LoggerFactory` explicitly either way.
**dotnet-configuration-resilience** covers
`Retry`, `Timeout`, `Logging`, `Server` / `Environment` (including **overriding the base URL**) and pagination.

## Direct instantiation

```csharp
using {RootNamespace};
using {RootNamespace}.Servers;

var options = new {Api}ClientOptions
{
    Environment = ServerEnvironment.Default(),   // pick the environment your API exposes
    // ...set the auth credentials property your API uses, or leave it null and set its
    //    {API}_* environment variable instead (see dotnet-authentication)
};

var httpClient = new HttpClient { Timeout = Timeout.InfiniteTimeSpan };   // reuse a single long-lived instance
var client = new {Api}Client(httpClient, options);
```

### HttpClient lifetime

The SDK does **not** own the `HttpClient` — you provide it. Reuse one instance for the app's lifetime
(or use `IHttpClientFactory`); do not create one per request. Attach custom `HttpMessageHandler`s here for
logging, proxies, or custom TLS (see `dotnet-configuration-resilience`).

**Set its `Timeout` to `Timeout.InfiniteTimeSpan`.** `options.Timeout` bounds each attempt; a finite
`HttpClient.Timeout` (default `100s`) still applies beside it and cuts an attempt short whenever it is the
shorter of the two.

**Keep the SDK client long-lived too.** Its constructor builds and owns the retry policy (from
`options.Retry`), the per-attempt timeout (from `options.Timeout`), the logger (reading `{API}_LOG`) and the
auth schemes — for OAuth2 the scheme
holds the access-token cache, so a fresh client starts with an empty cache and **pays a token request on its
first call**. Reuse one SDK client for the app's lifetime; construct per request only where credentials
genuinely differ per request, and expect the token fetch.

## Choosing the server / base URL

Select the environment with `options.Environment = ServerEnvironment.{Environment}` — one constant per
environment (e.g. `ServerEnvironment.Production`, or region constants). Base-URL and templated-parameter
overrides live at `options.Server.{ServerName}.{Environment}`, NOT directly on `ServerOptions` — see
**dotnet-configuration-resilience**. The constants and template parameters come from the contract sheet
(grounded from the SDK map/source).

## Dependency injection (ASP.NET Core / generic host)

Every APIMatic .NET SDK ships a `ServiceCollection` extension named `Add{Api}Client`. It registers the
SDK's **own named** `HttpClient` — the name is the `ServiceCollectionExtensions.HttpClientName` constant,
`nameof({Api}Client)` — with no timeout of its own, registers the client over it, and **returns that named
client's `IHttpClientBuilder`**. It runs your `configure` callback **once, when the client is first resolved**
(so the callback may read `IConfiguration` or environment variables, but **not** scoped services):

```csharp
using {RootNamespace};
using {RootNamespace}.Servers;   // ServerEnvironment lives here, not in the root namespace

builder.Services.Add{Api}Client(options =>
    {
        options.Environment = ServerEnvironment.Default();
        options.Timeout = TimeSpan.FromSeconds(10);   // SET THIS. Default 100s, and it bounds one ATTEMPT
        // options.{Scheme} = new {Scheme}Credentials { ... };
    })
    .ConfigurePrimaryHttpMessageHandler(() => new SocketsHttpHandler
    {
        PooledConnectionLifetime = TimeSpan.FromMinutes(5),   // needed: the client is a singleton (below)
    });
```

⚠ **The extension registers the client as a `singleton`.** It calls `CreateClient(HttpClientName)` *once* and
holds that `HttpClient` for the process lifetime (it also sets an infinite handler lifetime), so
`IHttpClientFactory`'s handler rotation never applies to it and a DNS change is never picked up — the app
keeps calling a decommissioned IP after a provider fails over, until a restart. Re-registering the client as
transient over `HttpClientName` does not help: that client's handler never rotates either, and each
resolution starts with a fresh, empty OAuth token cache (see the lifetime note above). The fix is in the
sample: set `PooledConnectionLifetime` on the primary handler so the pool recycles connections on a timer,
and keep the SDK client long-lived.

**Configure the transport on the returned builder.** Custom `DelegatingHandler`s (logging, proxies, custom
TLS) chain onto it — `.AddHttpMessageHandler(() => new MyHandler())` — and apply to the SDK's named client
only, so no other `HttpClient` in the app is affected. Leave its `HttpClient.Timeout` infinite: `options.Timeout`
is the per-attempt bound (see **dotnet-configuration-resilience** § *Bounding a call*). If you add a resilience
handler such as `AddStandardResilienceHandler()`, set `options.Retry = RetryOptions.Disabled()` so the two
retry layers do not multiply attempts. That handler's own timeouts then bound each call too, and they throw
its own exception types, not `SdkTimeoutException`: set them to match `options.Timeout`, or catch them at your
boundary.

The client is registered with `TryAddSingleton`:
- A second `Add{Api}Client` call adds no client, and its `configure` callback never runs. Whatever it chains
  onto the returned builder still applies, to the one named client both calls share.
- A `{Api}Client` you registered earlier wins. The transport you chain onto the returned builder reaches it
  only if your registration builds it from
  `CreateClient({RootNamespace}.ServiceCollectionExtensions.HttpClientName)`.

### Registering a second client yourself

For a second instance with different options — a write client with retries off, a different credential —
register it yourself, under a key or behind a wrapper type of your own:

```csharp
using {RootNamespace};
using {RootNamespace}.Core.Configuration;

const string WriteClientName = "{Api}.Writes";   // your own constant — keeps this pipeline separate

services.AddHttpClient(WriteClientName, c => c.Timeout = Timeout.InfiniteTimeSpan)   // options.Timeout bounds each attempt
    .ConfigurePrimaryHttpMessageHandler(() => new SocketsHttpHandler
    {
        PooledConnectionLifetime = TimeSpan.FromMinutes(5)   // needed: the client below is a singleton
    });

services.AddKeyedSingleton("writes", (sp, _) =>
{
    var httpClient = sp.GetRequiredService<IHttpClientFactory>().CreateClient(WriteClientName);
    var options = new {Api}ClientOptions
    {
        Timeout = TimeSpan.FromSeconds(10),   // per attempt — the default 100s is too long for a request path
        Retry = RetryOptions.Disabled(),
        // environment, server, credentials
    };
    return new {Api}Client(httpClient, options);   // configure options BEFORE constructing
});
```

Only `Add{Api}Client` fills `options.Logging.LoggerFactory` and `options.TimeProvider` from the container; set
them yourself on a client you register this way. `PooledConnectionLifetime` keeps DNS fresh behind a
long-lived client; `options.Timeout` stops a hung provider holding an attempt. Set both.

Then inject it by its key. A plain `{Api}Client` parameter resolves the client `Add{Api}Client` registered,
which retries, so writes sent through it can still be duplicated. `[FromKeyedServices]` is in
`Microsoft.Extensions.DependencyInjection`:

```csharp
public sealed class MyService(
    [FromKeyedServices("writes")] {Api}Client writes,   // retries off: the client registered above
    {Api}Client reads)                                  // Add{Api}Client's client, retries on
{
    public Task DoWork() => writes.{ApiGroup}.{Operation}(/* ... */);
}
```

## Inbound webhooks — what `Core/Webhooks/` does and does not give you

Every SDK ships `Core/Webhooks/`: `WebhookRequest` (`FromStream`, `FromBytes`, `TryGetHeader` — a
body-and-headers holder) and the `public abstract` `WebhookEventParser<TEvent>` and `WebhookEvent<…>`.
**`WebhookEventParser<TEvent>.Parse` verifies nothing** — it checks the body is a JSON object and builds the
event; it is a deserializer, not a security boundary.

If the SDK has a `{RootNamespace}.Webhooks` namespace, it holds a concrete `{Api}WebhookParser`, registered
by `services.Add{Api}Webhooks()`. If that namespace also holds a public `{Api}WebhookSignatureVerifier`,
verify with its `bool Verify(WebhookRequest)` before you parse: it is built from `WebhookOptions` (`Secret`,
`TimeProvider`, and `ReplayTolerance` where present) and registered by
`services.Add{Api}WebhookSignatureVerifier(o => o.Secret = ...)`; its constructor throws
`InvalidOperationException` on a blank `Secret`. Without that class, verification is yours to write against
the provider's published scheme — `Core/Webhooks/Signing/SignatureVerifier` is `internal` and cannot be
called from your code.

## Next

- Configure authentication → **dotnet-authentication**
- Make your first call → **dotnet-calling-endpoints**
- Tune retries/timeouts/logging → **dotnet-configuration-resilience**
