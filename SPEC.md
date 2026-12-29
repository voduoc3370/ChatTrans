# Spec: ChatTrans iOS Utility Keyboard Extension — V1

## Objective
Build the smallest, cleanest, production-usable iOS Utility Keyboard Extension (`ChatTransApp` + `ChatTransKeyboard`) for context-aware Vietnamese-to-English chat translation powered by the Gemini REST API (`generateContent`), designed specifically to work reliably both with paid Apple Developer certificates and when sideloaded from Windows onto an iPhone using a **Free Apple ID** via **Sideloadly, AltStore, or SideStore**.

### Core Workflow
1. The user types a Vietnamese draft using the native iOS Vietnamese Telex/VNI keyboard (zero QWERTY bloat in this extension).
2. The user taps the iOS Globe (`🌐`) button to switch to **ChatTrans** (~180pt compact utility bar).
3. Optional: If the user copied the other person's previous message to the clipboard and toggled `Ngữ cảnh (Clipboard)` ON, ChatTrans passes up to 500 trimmed characters as `context_from_other_person` (ignored if identical to the draft).
4. With 1 tap on `Tự nhiên` (`NATURAL`), `Thân mật` (`CASUAL`), `Lịch sự` (`POLITE`), or `Dán & Dịch`, ChatTrans translates the message into authentic native texting English and replaces the draft safely in-place — or aborts without touching text if any error occurs or if the user moved the cursor/edited text mid-request.
5. `Hoàn tác` (1-tap Undo) restores the pre-translation text after verifying the text before the cursor still ends with the exact translated message.

---

## Tech Stack & Official Documentation Citations
- **Platform**: iOS 16.0+, Swift 5.10+, UIKit (`UIInputViewController`, Auto Layout), Foundation (`URLSession`, `Security` Keychain).
- **Dependencies**: Zero third-party packages (no SPM, no CocoaPods).
- **Project Generator**: [XcodeGen `ProjectSpec`](https://github.com/yonaskolb/XcodeGen/blob/master/Docs/ProjectSpec.md) (`application`, `app-extension`, `bundle.unit-test`).
- **AI API**: [Google Gemini `generateContent` REST API (`v1beta`)](https://ai.google.dev/api/generate-content)
  - Endpoint: `POST https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent`
  - Auth: `x-goog-api-key` HTTP header (never URL query parameters) over `URLSessionConfiguration.ephemeral`.
  - Default Model: `gemini-3.5-flash-lite` (low latency, low cost).
  - High-Quality Preset: `gemini-3.8-flash`, plus arbitrary custom model ID input in Settings without code edits.
  - Multi-generation compatibility: Does **not** send model-family-restricted `thinkingBudget` or `thinkingLevel` parameters, and filters out any response `Part` with `"thought": true`.

---

## Free Apple ID Sideloading Analysis (AltStore / SideStore / Sideloadly)

| Capability / Constraint | Paid Apple Developer Team | Free Apple ID (Personal Team via Sideloadly / AltStore / SideStore) | ChatTrans Mitigation |
|---|---|---|---|
| **Active App Limit & Expiration** | Unlimited apps, 1-year cert | Max 3 active sideloaded apps, 7-day refresh cycle | Single host app + 1 extension |
| **Weekly App ID Quota** | Unlimited | Max 10 App IDs per rolling 7 days (`ChatTransApp` + `ChatTransKeyboard` = **2 App IDs**) | Zero extra widgets/frameworks; child bundle ID `com.chattrans.app.keyboard` under `com.chattrans.app` |
| **Keep Extensions Option** | Automatic | Must keep extensions enabled during install ("Keep App Extensions" in SideStore/AltStore; do NOT check "Remove App Extensions" in Sideloadly) | Documented step-by-step in `README.md` |
| **App Groups (`group.com.chattrans.shared`)** | Supported & synced | Unsupported on Personal Teams; Sideloadly strips `com.apple.security.application-groups` to prevent AMFI launch crash, isolating Host App and Keyboard containers | Runtime detection via `FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:)`; automatic fallback to per-target Keychain + 1-tap Clipboard config import (`🔑`) directly inside Keyboard |
| **Keychain Sharing (`keychain-access-groups`)** | Cross-target supported | Cross-target custom access groups rejected on Personal Teams; **single-target private Keychain works** | Omit fragile `keychain-access-groups` entitlement; store API key in each target's private Keychain (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`) + sync via App Group when available |
| **Network Access in Keyboard** | Requires `RequestsOpenAccess = YES` + user toggle | Requires `RequestsOpenAccess = YES` + user enabling **Allow Full Access** in iOS Settings | Explicit `hasFullAccess` check with clear Vietnamese guidance |

---

## Commands
```bash
# Generate Xcode project from spec (macOS / CI)
xcodegen generate

# Run full unit test suite on iOS Simulator (macOS / CI)
xcodebuild test \
  -project ChatTrans.xcodeproj \
  -scheme ChatTransApp \
  -destination "platform=iOS Simulator,id=<SIMULATOR_UDID>" \
  CODE_SIGNING_ALLOWED=NO

# Build unsigned Release .app + .appex for sideloading (macOS / CI)
xcodebuild build \
  -project ChatTrans.xcodeproj \
  -scheme ChatTransApp \
  -configuration Release \
  -sdk iphoneos \
  -derivedDataPath build/DerivedData \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGNING_ALLOWED=NO
```

---

## Project Structure
```text
E:\ChatTrans\
├── .github/workflows/build-ipa.yml   # GitHub Actions: fast Linux Swift 6 XCTest gate + workflow_dispatch macOS unsigned IPA builder
├── codemagic.yaml                    # Codemagic Mac mini M2 workflow: XcodeGen -> 17/17 Simulator XCTests -> unsigned .ipa + plist/entitlements audit
├── App/
│   ├── AppDelegate.swift             # Minimal UIKit @main AppDelegate + SceneDelegate (UIScene lifecycle required by iOS 27+ SDK)
│   └── MainViewController.swift      # API Key field, Model presets (3.5-flash-lite / 3.8-flash) + custom input, Save, Copy-to-Keyboard, Test API, 3-step guide
├── Keyboard/
│   └── KeyboardViewController.swift  # ~180pt UIKit utility keyboard: status + clipboard context toggle + 🔑 import/model chip, 3 tone buttons, Globe/Undo/Paste&Translate/Backspace
├── Shared/
│   ├── SettingsStore.swift           # App Group UserDefaults + per-target Keychain storage + Free Apple ID clipboard config packet parser
│   └── TranslatorService.swift       # Ephemeral URLSession Gemini client (10s timeout, cancellation, quote stripping, thought filtering, safe error mapping)
├── Tests/
│   └── TranslatorServiceTests.swift  # Unit tests for payload/prompt construction, multi-gen response parsing, error mapping, SettingsStore fallback, and cursor-safe replacement/undo
├── SPEC.md                           # Living engineering specification
├── project.yml                       # XcodeGen specification (iOS 16.0, App + Keyboard Extension + Unit Tests)
└── README.md                         # Gemini API key setup, Xcode/GitHub Actions build, Windows-to-iPhone sideloading & iOS Settings guide
```

---

## Code Style & Privacy Invariants
```swift
// Ephemeral session: zero disk cache of chat messages or headers
let config = URLSessionConfiguration.ephemeral
config.timeoutIntervalForRequest = 10
config.timeoutIntervalForResource = 10
request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
```
- **Zero telemetry / zero sensitive logging**: Never call `print`, `NSLog`, or `Logger` with chat drafts, clipboard strings, translations, or API keys.
- **Model ID validation**: Allowlist `[A-Za-z0-9._-]` before interpolating `{model}` into the Gemini endpoint path.

---

## Testing Strategy
- **Framework**: `XCTest` (`ChatTransTests` target run via `xcodebuild test` on GitHub Actions `macos-latest`).
- **Scope**:
  1. `TranslatorService`: URL validation, `x-goog-api-key` header placement (absent from URL query), System Instruction & tone injection, user prompt with/without clipboard context, ignoring identical context, filtering `"thought": true` parts, stripping outer quotes without corrupting contractions (`'cause`, `don't`), task cancellation, and concise error mapping for HTTP 400/401/403/404/429/5xx, timeout, offline, safety block, and malformed JSON.
  2. `SettingsStore`: Default `gemini-3.5-flash-lite`, `gemini-3.8-flash` & custom model persistence, App Group sync vs local fallback when App Group is unavailable, and clipboard key/config packet import (`AIza...` and `CHATTRANS_CFG:...`).
  3. `KeyboardTextController` (pure state/replacement engine used by `KeyboardViewController`): Cursor-drift / mid-flight text-modification guard (aborts deletion/insertion if `documentContextBeforeInput`, `documentContextAfterInput`, or `selectedText` changed while awaiting network), preservation of draft on API errors, `Dán & Dịch` non-empty field protection, and `Hoàn tác` suffix-verified undo.

---

## Boundaries
- **Always**: Keep total dependencies at 0; enforce extension-safe APIs (`APPLICATION_EXTENSION_API_ONLY = YES`); validate cursor/context snapshot before mutating `UITextDocumentProxy`; scrub clipboard immediately after importing an API key in the keyboard.
- **Ask first**: Changing bundle identifiers, adding new targets/entitlements, or making external repository visibility public.
- **Never**: Hardcode or commit any API key; log chat messages or credentials; include QWERTY/Telex typing keys; send `thinkingBudget` hardcoded into `generationConfig`; overwrite or delete user text when an API request fails or the cursor moved.

---

## Success Criteria
1. `xcodegen generate` produces a clean `ChatTrans.xcodeproj` on `macos-latest` with zero warnings/errors.
2. `xcodebuild test` passes 100% of unit tests in `Tests/TranslatorServiceTests.swift`.
3. `xcodebuild build` (`CODE_SIGNING_ALLOWED=NO`) produces `ChatTransApp.app` containing `PlugIns/ChatTransKeyboard.appex`.
4. CI and post-download inspection confirm valid `Info.plist` (`NSExtensionPointIdentifier = com.apple.keyboard-service`, `RequestsOpenAccess = true`, hierarchical bundle IDs `com.chattrans.app` & `com.chattrans.app.keyboard`) and entitlements (`group.com.chattrans.shared`).
5. `ChatTrans-unsigned.ipa` is downloaded onto `E:\ChatTrans\ChatTrans-unsigned.ipa` alongside a complete Windows-to-iPhone sideloading guide in `README.md`, clearly distinguishing CI-verified checks from physical-iPhone manual checks.

## Out of Scope (Deferred)
- Full QWERTY / Vietnamese Telex typing layout (native iOS keyboard handles typing far better and under 50MB RAM).
- Translation history database, cloud backend, user accounts, or analytics.
- Streaming token-by-token insertion (incompatible with atomic `deleteBackward()` replacement over iOS XPC `UITextDocumentProxy`).
