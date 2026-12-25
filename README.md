# http-server

Use this package to send RFC 9110 responses well: with an entity tag and a 304 when the reader already holds the answer, gzipped when the reader takes gzip, and with the request fields the answer varies on.

Class: composition.

Licence: AGPL 3.0 only, or the [commercial licence](https://rule.codes/licence), from €1,000 a year.

## Install

- `.package(url: "https://github.com/rule-codes/http-server", branch: "main")`
- `.product(name: "HTTP Server", package: "http-server")`
- `.product(name: "HTTP Server Command", package: "http-server")`, which needs `traits: ["Command"]` on the `.package` line
- `.product(name: "HTTP Server Socket", package: "http-server")`, which needs `traits: ["Socket"]` on the `.package` line
- `.product(name: "HTTP Server Crawl", package: "http-server")`
- `.product(name: "HTTP Server Folder", package: "http-server")`, which needs `traits: ["Folder"]` on the `.package` line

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
- `HTTP.Server.Answer.Chunks` (typealias)
- `HTTP.Server.Asset` (struct)
- `HTTP.Server.Assets` (struct)
- `HTTP.Server.Body` (struct)
- `HTTP.Server.Body.Element` (typealias)
- `HTTP.Server.Body.Error` (enum)
- `HTTP.Server.Body.Failure` (typealias)
- `HTTP.Server.Body.Iterator` (struct)
- `HTTP.Server.Canonical` (struct)
- `HTTP.Server.Delivery` (enum)
- `HTTP.Server.Event` (enum)
- `HTTP.Server.Fingerprint` (struct)
- `HTTP.Server.Health` (struct)
- `HTTP.Server.Origin` (enum)
- `HTTP.Server.Place` (enum)
- `HTTP.Server.Probe` (struct)
- `HTTP.Server.Redaction` (struct)
- `HTTP.Server.Security` (struct)

### HTTP_Server_Command

- `HTTP.Server.Address` (struct)

### HTTP_Server_Crawl

- `HTTP.Server.Crawl` (struct)
- `HTTP.Server.Crawl.Law` (enum)
- `HTTP.Server.Crawl.Page` (struct)
- `HTTP.Server.Crawl.Tag` (struct)
- `HTTP.Server.Crawl.Violation` (struct)

### HTTP_Server_Socket

- `HTTP.Server.Responder` (struct)
- `HTTP.Server.Responder.Error` (enum)
- `HTTP.Server.Responder.Limits` (struct)
