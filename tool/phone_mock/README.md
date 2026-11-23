# Isolated phone-verification mock

This fixture is test-only. It must never be installed in a production or shared Supabase project, and it does not set `kyc_profiles.phone_verified`, approve identity, or enable payouts. The production migration provides only an unavailable-status API; it contains no mock endpoints.

Run `bash tool/phone_mock/run_tests.sh` to test the isolated PostgreSQL fixture. The script creates a disposable Docker container and a dedicated database named `soko_phone_mock_test`. The fixture refuses installation and execution in any other database. It uses synthetic data only.

To exercise the Flutter mock screen end-to-end, a separate local Supabase-compatible API must point to an isolated `soko_phone_mock_test` database with the fixture installed and authenticated synthetic users. In a debug build, set `PHONE_VERIFICATION_CHANNEL=mock` and use an HTTP(S) loopback Supabase URL (`localhost`, `127.0.0.1`, `::1`, or the Android emulator's `10.0.2.2`). These client checks supplement the server fixture guard; neither enables or changes a real phone verification. The test code is fetched from the mock endpoint and the user must press Confirm.

For all other builds and endpoints, the screen states that real verification is not available yet. A real provider and its server-side verification contract must be implemented and validated before enabling genuine phone possession verification or changing payout readiness.
