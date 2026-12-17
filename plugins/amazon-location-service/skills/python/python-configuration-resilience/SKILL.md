---
name: python-configuration-resilience
description: Load before configuring or tuning an APIMatic-generated Python SDK client — choosing the server or base URL, retries, idempotency keys, timeouts, proxies and TLS, turning on request/response logging, or running your own code on every request with hooks. Covers the default retry policy and what it repeats, what a timeout bounds, the built-in HTTP logging (off by default; `logging_options`, `{ROOT_PACKAGE}_LOG` and a per-call `log_level`), request and response hooks (`hooks=` on the client and per call), and what the SDK leaves to you.
---

# Configuration & resilience for an APIMatic Python SDK

> Throughout this skill, `{...}` is a placeholder for a name you take from your SDK (e.g. `{Api}Client`,
> `{group}`, `{root_package}`) — replace it with the concrete identifier from the source.

Configuration is not an options object here. Everything is either a **constructor keyword** on the
client (`python-client-initialization`), a field on a **config model** — the server config,
`RetryOptions` or `LoggingOptions` — or a **per-call `request_options`**. There is no third place to look.

## What this SDK does not do for you

| Capability | What to do instead |
|---|---|
| **Circuit breaking, rate limiting** | Your own, around the call |
| **A mock/offline mode** | Point `base_url` at a mock server, or supply a fake transport (`python-testing`) |

What the SDK *does* own: the request pipeline, auth application and token caching, response decoding,
error mapping, connection pooling, one timeout, the retry loop (on by default — see *Retries* below),
HTTP logging (silent until its logger is raised — see *Logging* below), and streamed file and
event-stream responses (`python-file-handling`, `python-event-streams`).

## Server and base-URL configuration

Server selection is **not** an environment enum. The constructor takes one of four shapes, set by what
the API declares — take yours from the contract sheet; the SDK map's *Servers & auth* section settles
which arm it is:

| The API declares | Constructor keywords |
|---|---|
| one server, one environment | `base_url: str \| None = None` |
| one server, several environments | `environment` (a string literal alias with a default), then `base_url` |
| several servers, one environment | `server_config: {Server}ConfigOrDict \| None = None` |
| several servers, several environments | `environment`, then `timeout`, then `server_config` |

```python
client = {Api}Client(base_url="https://api.example.com", {scheme}=...)   # base-url arms
client = {Api}Client(server_config={"{server}": {"base_url": "..."}}, {scheme}=...)   # several servers, ONE environment
client = {Api}Client(environment="production", server_config={"{server}": {"production": {"base_url": "..."}}}, {scheme}=...)   # several servers, SEVERAL environments
```

**The two `server_config` arms nest differently, and every config model is `extra="forbid"`, so the
wrong nesting raises `ValidationError` rather than being ignored.** With one environment each server's
field holds `base_url` directly. With several, each server's field holds **one field per environment**
and the `base_url` sits inside the environment's variant — passing `{"{server}": {"base_url": ...}}`
there fails with `Extra inputs are not permitted`.

Either way `server_config` is a pydantic model with a dict companion, holding **one field per server
the API declares**. Template variables sit beside `base_url` at
whichever level carries it.

**Omitting the server keyword silently selects the API's first-listed environment — often a
sandbox.** Production credentials against it fail like a credentials problem, not an environment one.
Pass the server explicitly in every environment, production included.

**Server template variables are only reachable in the `server_config` arms.** They are fields on the
config class, so where the constructor takes a `server_config` you set them there. Where it takes a
`base_url`, the client builds the config itself — there is no path to a variable, and your only lever
is replacing the whole URL with `base_url`. Variables always carry a declared default (a constant or an
enum member), so a call still works untouched; it just goes wherever the default points.

Resolve the environment from configuration with an explicit map and **fail on an unknown value** rather
than falling through to a default:

```python
BASE_URLS = {"sandbox": "https://sandbox.example.com", "live": "https://api.example.com"}
base_url = BASE_URLS[settings.environment]     # KeyError beats a silently wrong environment
```

Where the SDK manages OAuth, **the token endpoint is derived from the same server**, so environment and
auth can never drift apart. Pointing `base_url` at a mock server or recording proxy therefore redirects
the token fetch too.

## Retries — on by default

A client built without `retry_options` uses the **default policy** in the table below. Retrying is
configured by one options class, `RetryOptions` (from `{root_package}.core`), passed to the
client in any of four spellings:

```python
from {root_package}.core import HttpMethod, RetryOptions

client = {Api}Client(retry_options=3, {scheme}=...)                  # a count: max_retries=3, every other field at its default
client = {Api}Client(retry_options={}, {scheme}=...)                 # every field at its default, as omitting it does
client = {Api}Client(retry_options={"max_retries": 5}, {scheme}=...)  # a dict: the fields you name, the rest at their defaults
methods: frozenset[HttpMethod] = frozenset({"GET"})                  # held in a variable: annotate it
client = {Api}Client(
    retry_options=RetryOptions(max_retries=5, http_methods_to_retry=methods),
    {scheme}=...,
)                                                                    # the model itself
```

**Turning retries off** is `max_retries` set to `0`, in whichever spelling: `retry_options=0`,
`{"max_retries": 0}` or `RetryOptions(max_retries=0)`. Leaving `retry_options` out, or passing `None`,
`{}` or `RetryOptions()`, all give the **default policy** — none of them turns retrying off.

`RetryOptions` is a frozen pydantic model and its dict companion is a closed `TypedDict`, so a misspelt
key or an out-of-range value (a negative count, a `backoff_factor` below `1`) raises `ValidationError`
at construction rather than being ignored.

| Field | Default | Meaning |
|---|---|---|
| `max_retries` | `3` | Retries *after* the first attempt; `0` disables |
| `initial_delay` | `1.0` | Seconds before the first retry |
| `backoff_factor` | `2.0` | Multiplier per retry; `1` keeps the delay constant |
| `max_delay` | `60.0` | Ceiling on any one wait, a `Retry-After` included |
| `max_jitter` | `0.5` | Widest random addition to a wait, in seconds; `0` removes it |
| `status_codes_to_retry` | `frozenset({408, 429, 500, 502, 503, 504})` | Statuses that qualify |
| `http_methods_to_retry` | `frozenset({"GET", "HEAD", "PUT", "OPTIONS"})` | Methods that may be repeated at all |

The wait before retry *n* (from 0) is `min(initial_delay × backoff_factor ** n + jitter, max_delay)`,
or the server's `Retry-After` — seconds or an HTTP date — capped at `max_delay` when it sends one.

A call is repeated only when **all** of these hold:

- its method is in `http_methods_to_retry` — this gates dropped connections and timeouts as well as
  statuses, so the default never repeats a `POST`, `PATCH` or `DELETE`;
- it failed with a status in `status_codes_to_retry`, or with no response at all;
- its body can be sent again — `bytes`, a `Path`, JSON, form and text bodies can; a binary body or a
  multipart file read from an open stream cannot;
- retries remain.

A `401` is never in the default set. One to a token the SDK issued is re-sent once with a fresh
token, with no wait and without spending a retry; one to a Basic, bearer or API-key credential is
returned as it is (`python-authentication`). Whatever you add to `status_codes_to_retry` is retried, so leave out
statuses that cannot succeed a second time. When the last attempt fails, you see what a single attempt
would give you: the `ApiError`, the raw response's `Failure`, or `SdkConnectionError` with the HTTP
library's exception on `__cause__`.

A **custom transport** must raise `SdkConnectionError` (`SdkTimeoutError` for a timeout) from `send`
for a failed send to be retried, naming the call as `method=request.method, url=safe_url(request.url)`
(`from {root_package}.core import SdkConnectionError, SdkTimeoutError, safe_url`). Its response's reads
must raise the same for a body they could not deliver. The shipped `Httpx2Client` does both.
Anything else it raises reaches you, unwrapped, on the first attempt.

### Per-call overrides

`request_options` overrides two fields for one call; the rest stay the client's:

```python
client.{group}.{operation}(arg, request_options={"max_retries": 0})                     # this call: no retries
client.{group}.{operation}(arg, request_options={"status_codes_to_retry": frozenset({429, 503})})  # this call: a narrower set
```

**Do not wrap the call in a second retry layer** (`tenacity`, a loop of your own): attempts multiply,
and each of your attempts is a new call with a new idempotency key (below). If you need behaviour the
options cannot express, turn the SDK's off for that call and own it.

### Making a write safe when you retry

**Every operation other than a `GET` sends an `Idempotency-Key` header** — a UUID minted once per call,
unless the operation has its own `Idempotency-Key` header parameter, which is then a keyword you set.
Within the SDK's retry loop every attempt carries the *same* key, which is what makes adding `POST`
to `http_methods_to_retry` safe **where the provider deduplicates on it**. A retry you write yourself is
a new call and mints a new key — the provider sees two submissions.

Where the operation declares the parameter itself, derive the key from what the request is for, and
reuse it on every attempt and every repeat:

```python
request_id = derive_ref(request)                     # the same on every attempt and every repeat — never uuid4()
client.{group}.{operation}(body, {idempotency_key}=request_id)
```

Two things the signature will not tell you, both of which need the provider's own documentation:

- **Whether the provider actually enforces it.** The header being sent is not a guarantee that a
  resend is deduplicated.
- **The retention window.** Keys expire, and windows differ per API — so a resend after a long backoff
  may no longer be collapsed.

**Where the provider ignores the key, retrying a write is a real duplication risk.** Keep `POST` out
of the gate; the safe recovery is to re-read state and decide, not to resend. Some such operations are
naturally idempotent (cancelling an already-cancelled resource is usually harmless), but that is a
per-operation judgement — make it deliberately rather than retrying the whole class.

### ⚠⚠ The same operation arriving twice

Everything above stops one call being *sent* twice. It does not stop one operation being *requested*
twice — a double-submit, a caller retry, a redelivered message, two workers racing. The SDK's own
`Idempotency-Key` does not help here: it is new on every call. Stopping it needs a claim that outlives
the request and the process, taken atomically:

```python
ref = derive_ref(request)                  # from what the request is for — never uuid4()
if not try_claim(ref):                     # insert-or-fail: the store rejects the second claim, you catch it
    return load_existing(ref)              # may still be in progress — do not report it done
result = client.{group}.{operation}(...)   # `ref` as its idempotency key, if the operation declares one
complete(ref, result)
```

Build `try_claim` on whatever this codebase already uses to enforce uniqueness, and add no new store or
dependency for it. If it has nothing that can hold such a claim, stop and raise that with the user.

⚠⚠ An in-process lock (`threading.Lock`, `asyncio.Lock`, a module-level dict), a single-process or
single-host assumption or an exists-then-create read is no guard here: it lets both callers through —
and documenting it as a known limitation does not change that.

## Bounding a call — what the timeout actually bounds

One knob, in two places — and, for async code, a limit on the whole call:

```python
client = {Api}Client(timeout=10.0, {scheme}=...)                    # each wait, every request
client.{group}.{operation}(arg, request_options={"timeout": 3.0})   # each wait, this one request
await asyncio.wait_for(async_client.{group}.{operation}(arg), budget)   # the whole call (Async{Api}Client)
```

- The value is **seconds, as a float**; the per-call option overrides the client's.
- It must be **> 0** (NaN is rejected too); the constructor raises `ValueError` otherwise.
- The default is **30 seconds** per wait.
- Under the default transport, one float sets connect, read, write and pool timeouts alike. To separate
  them (a short connect, a longer read), build your own transport with an
  `httpx2.Timeout(connect=..., read=...)` and pass it as `custom_http_client`.

**The timeout limits each wait, not the whole call.** Connecting, sending and receiving each have their
own clock, and the receiving clock starts again every time a piece of the reply arrives. So a reply that
keeps arriving slowly is never cut off, and each attempt — up to `max_retries + 1` of them — can take far
longer than the number you set. This timeout firing is a transport failure and retries on the curve
like any other; a `408` is the server's request timeout and sits in the default status set.

**If you supply `custom_http_client`, the client's `timeout=` does not reach the wire.** That value
only builds the SDK's *own* default transport. Set the timeout on the transport you pass, and honour
`request.timeout` inside it (`python-client-initialization`).

To limit a whole call, retries included, async code wraps it in `asyncio.wait_for(...)`
(`asyncio.timeout(...)` needs 3.11, and this SDK supports 3.10); map its `asyncio.TimeoutError` as
`python-error-handling` shows. Sync code has no whole-call limit through this SDK. A file or
event-stream call returns at the head, so put the limit around the consuming code too.

## Pagination

An operation whose map block carries a **Paging** bullet returns a `Paginator` that fetches every page
for you (`python-calling-endpoints`, *Iterating a paginator*). Every other operation returns one
response, and the SDK never fetches a second page. To page one of those, loop yourself, reading the
argument and response field names off its map block and its response model. If it takes a `page` or
`offset` param, advance it each call and stop when a page returns fewer items than you asked for. If
it takes a `cursor` param, pass the cursor each response returns and stop when a response returns
none, or when the cursor did not change. Either way, carry a page cap: "fewer than `limit`" and "no
next cursor" are both provider-supplied stop conditions, and neither is a bound.

```python
cursor = None
for _ in range(MAX_PAGES):
    page = client.{group}.{operation}(cursor=cursor)
    for item in page.{items}:
        process(item)
    if not page.{next_cursor} or page.{next_cursor} == cursor:
        break  # the provider's end signal, or a cursor that did not advance
    cursor = page.{next_cursor}
else:
    raise RuntimeError(f"stopped after {MAX_PAGES} pages")
```

When you hit the cap, surface it or log it; never return a partial set that reads like a complete one.

## Proxies and TLS

The default transport takes these directly, and you pass it in yourself to set them:

```python
from {root_package}.core import Httpx2Client

transport = Httpx2Client(timeout=10.0, proxy_url="http://proxy:3128", verify=True)
client = {Api}Client(custom_http_client=transport, {scheme}=...)
```

- `verify` accepts a bool **or an `ssl.SSLContext`**. A private CA bundle or a client certificate is
  configured by building a context (`ssl.create_default_context(cafile=...)`) — that is the supported
  spelling for either.
- **Standard environment variables are honoured by default**: `HTTP_PROXY` / `HTTPS_PROXY` /
  `ALL_PROXY` / `NO_PROXY` (consulted only when `proxy_url` is unset), and `SSL_CERT_FILE` /
  `SSL_CERT_DIR` for the trust store. This is request behaviour your deployment can change without
  touching code — worth knowing when a container behaves differently from a laptop. A caller who needs
  it off supplies their own transport.
- **`verify=False` disables certificate verification.** It is not a debugging convenience for anything
  carrying credentials; fix the trust store instead.

## Logging — off by default, through the standard logger

The SDK writes every HTTP exchange through Python's standard `logging` module under the
`{root_package}` logger and configures nothing itself: no handler, no level, never the root. Turn it
on as for any library, or from the environment for a run you cannot edit — `{ROOT_PACKAGE}_LOG` is the
package name upper-cased with `_LOG` appended:

```python
import logging

logging.basicConfig()                                      # your handler; the root stays at WARNING
logging.getLogger("{root_package}").setLevel(logging.INFO)  # INFO: the lines; DEBUG: the dumps too
```

```bash
{ROOT_PACKAGE}_LOG=info  python app.py   # the request and response lines
{ROOT_PACKAGE}_LOG=debug python app.py   # plus request headers, request body and response headers
```

| Level | What is written |
|---|---|
| `INFO` | `HTTP GET https://api.example.com/items?page=2` as each attempt is sent, and `HTTP GET … -> 200 (12 ms)` when its head arrives |
| `WARNING` | the response line for any status outside 2xx, and `HTTP GET … retrying in 1.0 s (attempt 1/3): 503 Service Unavailable` before each retry, and `HTTP GET … re-authenticating after 401 Unauthorized` before the one 401 re-send |
| `ERROR` | `HTTP GET … failed after 6210 ms: ConnectError` when a call ends in an exception, with the exception attached |
| `DEBUG` | the request headers, the request body and the response headers — each only when its flag below is on |

The dumps are opt-in through `logging_options`, a dict or a `LoggingOptions` from `{root_package}.core`:

```python
client = {Api}Client(
    logging_options={"log_request_headers": True, "log_response_headers": True, "log_request_body": True},
    {scheme}=...,
)
```

| Option | Default | Effect |
|---|---|---|
| `log_request_headers` | `False` | the sent headers at DEBUG, masked |
| `log_response_headers` | `False` | the received headers at DEBUG, masked |
| `log_request_body` | `False` | the request body at DEBUG: its text when in memory, a description when streamed |
| `body_size_limit` | `32768` | bytes of a logged body kept before it is cut |
| `redaction_placeholder` | `"REDACTED"` | what a hidden value prints as |
| `unmask_headers` / `mask_headers` | none | header names to show, or hide, against the built-in safe list |
| `mask_keys` | 11 credential names | query and form keys whose values are always hidden; naming a set replaces the default |

**What is never printed.** A header value is shown only when its name is on a built-in list of
standard headers that carry no credential, so `Authorization`, `Cookie` and API-key headers print
`REDACTED`. A query value is shown only for nine paging names (`cursor`, `limit`, `offset`, `page`,
`since`, `size` and three more), and a URL's user and password are dropped. A form field under
`mask_keys` is hidden. A JSON body is printed as sent, so turn `log_request_body` on only where its
content may be logged. A response body is never logged.

**One call, quieter.** `request_options={"log_level": logging.WARNING}` is a floor: records below it
are not written for that call. It never turns on a record the client's options leave off.

**`{ROOT_PACKAGE}_LOG` sets the level and, where no handler listens, adds a stderr one;** `debug`
also turns the three flags on. An application that configured logging keeps its own handlers and
format. The SDK never touches the `httpx2` or `httpcore2` loggers; if your root logger is at INFO,
raise those two to WARNING yourself, or httpx2 prints its own unmasked line per attempt.

**Tracing, metrics and anything the records do not carry** go in a hook (*Hooks* below). The
transport seam stays for what a hook cannot do, replacing the send itself: wrap the SDK's own transport
and delegate (`python-client-initialization` shows the shape). The wrapper sees the head only — do not
read the body there — and the auth header is live, so never log it yourself.

### Verify on the wire (first run of any new call)

On success the SDK returns the decoded body and nothing else — never the URL or status. So a wrong path
parameter, a header you thought you set, or a query parameter that silently did not serialize produces
**no in-band signal**; the only symptom is a `404`/`422` that looks like a provider problem.

Run the first call under `{ROOT_PACKAGE}_LOG=debug`, and check in the request line and header dump:

1. the **method** matches the operation;
2. the **path** has no unsubstituted `{placeholder}`;
3. path segments carry **wire values** — an enum's string, not a Python member name;
4. the **query parameter names** you set appear (a value outside the paging names prints `REDACTED`).

Then drop the variable.

## Hooks — your code on every attempt

A hook is caller code the SDK runs on **every attempt** of every request, inside the retry loop.
`before_request(request, context)` runs after authentication and before the request line is logged,
and returns the request to send. `after_response(response, context)` runs after the response line and
the 401 check and before the retry decision, and returns the response the call acts on.

```python
from dataclasses import replace

from {root_package}.core import HookContext, HttpRequest, SdkHook


# new_traceparent() stands for your own tracer.
class Tracing(SdkHook):
    def before_request(self, request: HttpRequest, context: HookContext) -> HttpRequest:
        return replace(request, headers={**request.headers, "traceparent": new_traceparent()})


def stamp(request: HttpRequest, context: HookContext) -> HttpRequest:
    return replace(request, headers={**request.headers, "x-tenant": "acme"})


client = {Api}Client(hooks=[Tracing()])                                              # every call
client.{group}.{operation}(arg, request_options={"hooks": {"on_request": [stamp]}})  # this call, after the client's
```

- **Subclass `SdkHook` and override either method, or pass plain functions keyed by event**,
  `{"on_request": [...], "on_response": [...]}` (an `SdkHooksDict`). One place takes one spelling,
  never a mix; a hook that keeps state between the request and its response is a class. Any other key
  is a type error and is ignored at run time. A request is frozen: return it, or a
  `dataclasses.replace` of it.
- **A call's hooks are appended to the client's, never substituted**, so a call site cannot switch off
  what the client installed.
- **The client keeps the hooks you pass, uncopied**, so a list changed after construction is read by
  the next call.
- **The async client takes `AsyncSdkHook`**, whose two methods are `async def` and receive an
  `AsyncHookContext` and an `AsyncHttpResponse`; its dict (`AsyncSdkHooksDict`) takes `async def`
  functions under the same two keys, and a call's hooks go in `AsyncRequestOptions`. A hook of the
  wrong flavour is a type error; nothing is checked at run time.
- **A hook runs once per attempt**, so it must be safe to run more than once, and `before_request` may
  run with no `after_response` to follow when the send fails.
- **A hook that raises ends the call** with that exception, unwrapped. To have the attempt retried as a
  failed send, raise `SdkConnectionError(message, method=context.method, url=safe_url(context.url))`
  (both from `{root_package}.core`) **from `before_request`**; it is then retried under the same method
  and retry-count rules as a transport failure. Raised from `after_response`, it ends the call like any
  other exception.
- **On a token request an OAuth scheme makes, only the client's hooks run**, not the call's, and one
  that raises reaches you as `AuthSchemeError` with its exception in `scheme_failures`
  (`python-error-handling`); in an OR requirement the next configured scheme is tried first.
- **A hook that reads the response body must return a response that still carries it**, and one that
  returns a different response must close the original or keep it inside.
- **Hooks see the credential in clear**, on API calls and on the token requests an OAuth scheme makes.
  Never log `request.headers` from one.

## Connection pooling

The client holds one pooled transport. Reuse one client and close it on shutdown; under forking
servers construct it **after** the fork (`python-client-initialization`).

## Next

- Where the client should live → **python-client-initialization**
- Which exceptions reach your boundary → **python-error-handling**
- Faking the transport in tests → **python-testing**
