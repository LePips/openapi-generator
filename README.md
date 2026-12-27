# OpenAPI Generator

Generate Swift models and [Get](https://github.com/kean/Get) request builders from an OpenAPI 3.0, 3.1, or 3.2 document in JSON or YAML. You can generate just the models, use the request builders with your own client, or start a new Swift package.

<details>
<summary>Why does this exist?</summary>

This project started as a fork of [CreateAPI](https://github.com/CreateAPI/CreateAPI). I wanted to generate the models and paths from a schema and keep the HTTP client I already used. Many of the configuration options and the generated Swift will look familiar to CreateAPI users.

</details>

## Install

The command plugin requires Swift 6.1 or later and macOS 13 or later. Add the generator to your package dependencies. If you generate paths, add Get to the target that compiles them.

```swift
dependencies: [
    .package(url: "https://github.com/LePips/openapi-generator.git", from: "0.9.0"),
    .package(url: "https://github.com/kean/Get", from: "2.1.0"),
],
targets: [
    .target(
        name: "MyAPI",
        dependencies: [.product(name: "Get", package: "Get")]
    ),
]
```

You can also download the [prebuilt artifact bundle for Apple silicon](https://github.com/LePips/openapi-generator/releases/latest). Keep the resource bundle alongside the executable.

## Generate

From your package root, run the plugin with the path to your OpenAPI document.

```sh
swift package plugin --allow-writing-to-package-directory openapi-generator \
  ./openapi.json \
  --output Sources/MyAPI/Generated
```

The generator writes models to `Entities/`, request builders to `Paths/`, and supporting Swift files to `Extensions/`. Use a dedicated output directory. Regenerating overwrites matching files and leaves obsolete files in place.

For example, the [Petstore schema](Tests/Specs/petstore.yaml) generates these requests.

```swift
let pets = Paths.listPets(limit: 10)             // Request<[Pet]>
let pet = Paths.showPetByID(petID: "a/b")       // Request<Pet>, path /pets/a%2Fb
```

Pass raw path values. The generator [encodes each path parameter](CONFIGURATION.md#paths) and leaves query items for the HTTP client to encode.

## Configure

To customize the output, create `openapi-generator.yml` and add `--config openapi-generator.yml` to the command. For example, this configuration adds `Sendable` to models and places the request builders under `API`.

```yaml
entities:
  conformances: [Codable, Sendable]
  enumConformances: [Codable, CaseIterable, Sendable]

paths:
  namespace: API
  filenameTemplate: "%0API.swift"
  inlineQueryParameterLimit: null
```

See the [configuration reference](CONFIGURATION.md) for defaults and examples, including how to [extend an existing client with API metadata](CONFIGURATION.md#extensionsinfoextension), [format query dates](CONFIGURATION.md#extensionsquerydateformatter), and [override a response type](CONFIGURATION.md#pathsresponsetypeoverrides).
