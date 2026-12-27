#!/usr/bin/env bash

set -euo pipefail

if [[ $# -ne 1 ]]; then
  echo "usage: Scripts/artifactbundle.sh <version>" >&2
  exit 1
fi

VERSION="$1"
PACKAGE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUTPUT_ROOT="${OPENAPI_GENERATOR_ARTIFACT_OUTPUT_ROOT:-$PACKAGE_ROOT/.build/artifactbundle}"
ARTIFACT_NAME="openapi-generator"
BUNDLE_NAME="openapi-generator_OpenAPIGeneratorCore.bundle"
TRIPLE="arm64-apple-macosx"
VARIANT="openapi-generator-macos-arm64"

cd "$PACKAGE_ROOT"

swift build -c release --product openapi-generator --arch arm64
BIN_DIR="$(swift build -c release --show-bin-path --arch arm64)"

if [[ ! -x "$BIN_DIR/openapi-generator" ]]; then
  echo "error: release executable not found at $BIN_DIR/openapi-generator" >&2
  exit 1
fi

if [[ ! -d "$BIN_DIR/$BUNDLE_NAME" ]]; then
  echo "error: resource bundle not found at $BIN_DIR/$BUNDLE_NAME" >&2
  exit 1
fi

rm -rf "$OUTPUT_ROOT"
mkdir -p "$OUTPUT_ROOT/$ARTIFACT_NAME.artifactbundle/$VARIANT/bin"

cp "$BIN_DIR/openapi-generator" \
  "$OUTPUT_ROOT/$ARTIFACT_NAME.artifactbundle/$VARIANT/bin/openapi-generator"
cp -R "$BIN_DIR/$BUNDLE_NAME" \
  "$OUTPUT_ROOT/$ARTIFACT_NAME.artifactbundle/$VARIANT/bin/$BUNDLE_NAME"

cat > "$OUTPUT_ROOT/$ARTIFACT_NAME.artifactbundle/info.json" <<JSON
{
  "schemaVersion": "1.0",
  "artifacts": {
    "$ARTIFACT_NAME": {
      "type": "executable",
      "version": "$VERSION",
      "variants": [
        {
          "path": "$VARIANT/bin/openapi-generator",
          "supportedTriples": ["$TRIPLE"]
        }
      ]
    }
  }
}
JSON

if [[ ! -x "$OUTPUT_ROOT/$ARTIFACT_NAME.artifactbundle/$VARIANT/bin/openapi-generator" ]]; then
  echo "error: artifact executable was not created" >&2
  exit 1
fi

if [[ ! -d "$OUTPUT_ROOT/$ARTIFACT_NAME.artifactbundle/$VARIANT/bin/$BUNDLE_NAME" ]]; then
  echo "error: artifact resource bundle was not created" >&2
  exit 1
fi

# Exercise the bundled templates and configuration before packaging the executable.
check_dir="$(mktemp -d)"
trap 'rm -rf "$check_dir"' EXIT
cat > "$check_dir/config.yaml" <<'YAML'
extensions:
  infoExtension: APIClient
  queryDateFormatter: APIDates
YAML
"$OUTPUT_ROOT/$ARTIFACT_NAME.artifactbundle/$VARIANT/bin/openapi-generator" \
  "$PACKAGE_ROOT/Tests/Specs/petstore.yaml" --config "$check_dir/config.yaml" --output "$check_dir"

if [[ ! -s "$check_dir/Extensions/OpenAPIPercentEncoding.swift" ]] ||
   ! grep -Fq 'extension APIClient {' "$check_dir/Extensions/Info.swift" ||
   ! grep -Fq 'APIDates.string(from: value)' "$check_dir/Extensions/URLQueryEncoder.swift"; then
  echo "error: bundled generator failed to generate the configured helpers" >&2
  exit 1
fi

(
  cd "$OUTPUT_ROOT"
  /usr/bin/zip -r -q "$ARTIFACT_NAME.artifactbundle.zip" "$ARTIFACT_NAME.artifactbundle"
)

CHECKSUM="$(swift package compute-checksum "$OUTPUT_ROOT/$ARTIFACT_NAME.artifactbundle.zip")"

cat <<EOF
Artifact bundle:
  $OUTPUT_ROOT/$ARTIFACT_NAME.artifactbundle

Zip:
  $OUTPUT_ROOT/$ARTIFACT_NAME.artifactbundle.zip

Checksum:
  $CHECKSUM
EOF
