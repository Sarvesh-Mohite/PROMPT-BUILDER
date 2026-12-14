# Prompt Builder — Flutter Android project

An offline-first prompt builder for fashion/editorial photography prompts. The app uses a bundled JSON starter catalog and stores user data locally with `shared_preferences`. No account, server, or network permission is required by the app manifest.

## Included functionality

- 30 wizard sections and 485 starter options from `assets/starter_data.json`.
- Mix-and-match outfit flow, outfit-category filtering, optional selections, back/next navigation and a live prompt result.
- Single-image and multi-image prompt composition.
- Local faceless layered preview with optional body, background, hair, outfit, top/bottom, accessory and footwear assets.
- Image metadata and per-option fit controls (position, scale, rotation, horizontal flip and locked state). Attach a default or colour-variant image to an option in Developer tools; bulk image import uses `optionId__colour.ext` (or `optionId__default.ext`) filenames.
- Saved prompts: open, rename, duplicate and delete; reopen a saved selection, edit its choices and update the existing saved entry. The basic user mode hides advanced lens/framing/aspect-ratio steps; switch to advanced mode to reveal them.
- Developer tools: add/edit/delete options, filter the catalog, attach local images, tune preview fit, view image coverage, change developer password, import JSON/ZIP data and export a ZIP backup.
- Local developer access lockout after repeated incorrect passwords. A salted iterative SHA-256 verifier is stored instead of the password itself.
- GitHub Actions workflow to build and publish a release APK artifact.

## Run and build

Install Flutter stable and Android Studio / Android SDK. Then run from this folder:

```bash
flutter create --platforms=android .
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

APK output: `build/app/outputs/flutter-apk/app-release.apk`.

The included GitHub Actions workflow performs Android scaffolding generation and builds the release APK on `workflow_dispatch` or a `v*` tag. Open the workflow run and download the `prompt-builder-release-apk` artifact.

## Starter data and image assets

The JSON catalog contains `sections` and `options`. Each option has `sectionKey`, `id`, `label`, and `promptText`. Optional image metadata can use:

```json
{
  "images": {
    "default": "absolute/local/path/to/image.webp",
    "variants": { "Black": "absolute/local/path/to/black.webp" },
    "backDefault": "absolute/local/path/to/back.webp",
    "backVariants": { "Black": "absolute/local/path/to/back-black.webp" }
  },
  "fit": {
    "centerX": 0.5,
    "centerY": 0.5,
    "scale": 0.6,
    "rotationDeg": 0,
    "flipX": false,
    "locked": true
  }
}
```

Variant keys must match the selected colour option's `promptText` (or label fallback). `baseBody` may be added at the top level with `default` and `variants` keyed by skin-tone label. Images are not bundled in this source archive; attach them through Developer tools on the target device. ZIP backup/export includes local files referenced by image metadata.

## Build status / limitations

This source package has not been compiled or device-tested in this environment because Flutter/Dart and Android SDK tooling are not installed here and outbound package download is unavailable. Therefore no compiled APK is included in this archive. The CI workflow is configured to produce it in a Flutter-enabled GitHub Actions runner. Review the generated Android manifest and verify it has no `INTERNET` permission before distribution.

The preview is a placement mock-up, not a physically accurate garment/body renderer. The starter data is a broad base catalog; extend it through Developer tools or by editing the JSON. The local developer password gate is a convenience feature, not protection against someone with filesystem/root access to the device.
