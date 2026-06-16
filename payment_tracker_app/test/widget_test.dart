// widget_test.dart
//
// This UI smoke test exercises HomeScreen which has hard platform-channel
// dependencies (FlutterBackgroundService EventChannel, Telephony).
// It cannot run in the headless unit-test harness — it must be executed
// as an integration test on a real device or emulator:
//
//   flutter test integration_test/app_test.dart
//
// Keeping this file as a stub prevents the test runner from failing the
// pure-Dart unit-test suite (sms_parser_test, encryption_service_test).

void main() {
  // No tests — see integration_test/ for device-level UI tests.
}
