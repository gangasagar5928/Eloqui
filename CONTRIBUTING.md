# Contributing to Eloqui

Thanks for contributing to **Eloqui**. Bug fixes, test coverage, evaluator improvements, and native FFI refinements are welcome.

## Local Setup

Prerequisites: Flutter SDK (`3.44.5` stable used in CI), Dart SDK, Android SDK / JDK 17 for release builds.

```bash
git clone https://github.com/gangasagar5928/Eloqui.git
cd Eloqui
flutter pub get
```

## Verification Before PR

Run the same checks enforced in [`.github/workflows/ci.yml`](.github/workflows/ci.yml):

```bash
flutter analyze
flutter test --coverage
flutter test test/pipeline_verifier_test.dart
```

Key test targets:
- `test/ai_engine_conversation_test.dart` — conversation engine lifecycle
- `test/native_ffi_test.dart` — C++ FFI bridge bindings
- `test/exam_modules_test.dart` — IELTS, TOEFL, PTE, and DET evaluators
- `test/pipeline_test.dart` & `test/pipeline_verifier_test.dart` — end-to-end sequential pipeline
- `test/glass_layout_test.dart` — UI layout verification

## Guidelines

1. Keep the sequential native model lifecycle intact (`Whisper STT -> llama.cpp -> Piper TTS`) so peak mobile RAM stays bounded.
2. Never commit model weights, audio recordings, or unredacted user transcripts.
3. Add or update unit tests for any change under `lib/core/services/` or `android/app/src/main/cpp/`.
4. Keep changes focused and ensure `flutter analyze` exits cleanly.

## Issues & Pull Requests

Open an issue describing the bug or feature before large refactors, then submit a PR against `main`.
