# http-server

Use this package to send RFC 9110 responses well: with an entity tag and a 304 when the reader already holds the answer, gzipped when the reader takes gzip, and with the request fields the answer varies on.

Class: composition.

Licence: AGPL 3.0 only, or the [commercial licence](https://rule.codes/licence), from €2,000 a year.

Besides its own tests, this package is covered by the public test program h2spec.

## Install

- `.package(url: "https://github.com/rule-codes/http-server", branch: "main")`
- `.product(name: "HTTP Server", package: "http-server")`
- `.product(name: "HTTP Server Command", package: "http-server")`, which needs `traits: ["Command"]` on the `.package` line
- `.product(name: "HTTP Server Socket", package: "http-server")`, which needs `traits: ["Socket"]` on the `.package` line
- `.product(name: "HTTP Server Crawl", package: "http-server")`
- `.product(name: "HTTP Server Folder", package: "http-server")`, which needs `traits: ["Folder"]` on the `.package` line

Module `Async` here has the same name as the one of vapor/core; to use both, write:

`.product(name: "Async", package: "core", moduleAliases: ["Async": "VaporAsync"])`

Module `Either` here has the same name as the one of pointfreeco/swift-prelude; to use both, write:

`.product(name: "Either", package: "swift-prelude", moduleAliases: ["Either": "PointFreeEither"])`

Module `HTTP` here has the same name as the one of Zewo/zewo, and no alias is known to build both into one app.

Module `Storage` here has the same name as the one of supabase/supabase-swift; to use both, write:

`.product(name: "Storage", package: "supabase-swift", moduleAliases: ["Storage": "SupabaseStorage"])`

Module `Tagged` here has the same name as the one of pointfreeco/swift-tagged; to use both, write:

`.product(name: "Tagged", package: "swift-tagged", moduleAliases: ["Tagged": "PointFreeTagged"])`

## Products

- `HTTP Server` (library)
- `HTTP Server Command` (library)
- `HTTP Server Socket` (library)
- `HTTP Server Crawl` (library)
- `HTTP Server Folder` (library)

## Traits

- `Command`
- `Folder`
- `Socket`

## Platforms

- macOS 27
- iOS 27
- tvOS 27
- watchOS 27
- visionOS 27

## Interface

### HTTP_Server

- `HTTP.Server` (enum)
- `HTTP.Server.Answer` (enum)
- `HTTP.Server.Answer.Chunks` (struct)
- `HTTP.Server.Answer.Chunks.Error` (enum)
- `HTTP.Server.Answer.Chunks.Fields` (struct)
- `HTTP.Server.Asset` (struct)
- `HTTP.Server.Assets` (struct)
- `HTTP.Server.Body` (struct)
- `HTTP.Server.Body.Element` (typealias)
- `HTTP.Server.Body.Error` (enum)
- `HTTP.Server.Body.Failure` (typealias)
- `HTTP.Server.Body.Iterator` (struct)
- `HTTP.Server.Canonical` (struct)
- `HTTP.Server.Delivery` (enum)
- `HTTP.Server.Fingerprint` (struct)
- `HTTP.Server.Health` (struct)
- `HTTP.Server.Origin` (enum)
- `HTTP.Server.Place` (enum)
- `HTTP.Server.Probe` (struct)
- `HTTP.Server.Room` (struct)
- `HTTP.Server.Room.Place` (class)
- `HTTP.Server.Security` (struct)
- `HTTP.Server.Site` (struct)

### HTTP_Server_Command

- `HTTP.Server.Address` (struct)

### HTTP_Server_Crawl

- `HTTP.Server.Crawl` (struct)
- `HTTP.Server.Crawl.Law` (enum)
- `HTTP.Server.Crawl.Page` (struct)
- `HTTP.Server.Crawl.Tag` (struct)
- `HTTP.Server.Crawl.Violation` (struct)

### HTTP_Server_Folder

- `HTTP.Server.Assets.Failure` (enum)

### HTTP_Server_Socket

- `HTTP.Server.Event` (enum)
- `HTTP.Server.Redaction` (struct)
- `HTTP.Server.Responder` (struct)
- `HTTP.Server.Responder.Error` (enum)
- `HTTP.Server.Responder.Facts` (struct)
- `HTTP.Server.Responder.Limits` (struct)
- `HTTP.Server.Responder.Limits.Rate` (struct)
- `HTTP.Server.Responder.Listener` (class)
- `HTTP.Server.Responder.Multiplexing` (struct)
- `HTTP.Server.Responder.Multiplexing.Preface` (enum)
- `HTTP.Server.Responder.Reply` (enum)
- `HTTP.Server.Responder.Switch` (struct)
- `HTTP.Server.Responder.Switch.Connection` (typealias)
- `HTTP.Server.Responder.Switch.Conversation` (protocol)
- `HTTP.Server.Responder.Switch.Refusal` (enum)
- `HTTP.Server.Responder.Switch.Stop` (typealias)
