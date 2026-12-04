# Request: a fake phone voice

## What I need

In `coqui_testing`:

- `FakePhoneVoice implements PhoneVoice`. The test sets which locales it can speak, it records what was said (text and locale) and each stop, and the test decides when a text ends (true), so a test can also stop or replace it (false).
- An optional `phoneVoice` parameter on `fakeServices` (`lib/src/fake_services.dart`), null by default, forwarded to `Services.phoneVoice`.

## Why

Words and Repaso tests need a voice they can control. Without it nothing can test the speaker button or the stop when a sheet closes.

## What I am using meanwhile

A small voice written inside each test.

## Order and branch

- Order: #860
- Branch: `contracts/860`
