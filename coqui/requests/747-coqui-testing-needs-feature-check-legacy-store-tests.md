# coqui_testing needs two feature_check tests to use a store without CheckProgressStore

## What I need

In `coqui/packages/features/feature_check/test/check_engine_test.dart`, the two tests in the group `CheckStateStore` that check the key-value fallback must use a local `ProgressStore` stub that does not implement `CheckProgressStore`:

- "falls back to KeyValueStore when ProgressStore lacks CheckProgressStore" (3 places)
- "reports fallback storage write failures and invalidates in-memory cache" (1 place)

They now use `FakeProgressStore()` as their store without `CheckProgressStore`. After this lane, `FakeProgressStore` implements `CheckProgressStore`, so these two tests fail. The stub to add, and to use in those 4 places instead of `FakeProgressStore()`:

```dart
/// A [ProgressStore] that does not implement [CheckProgressStore], for the
/// tests of the key-value fallback. [FakeProgressStore] implements it now.
class _LegacyProgressStore implements ProgressStore {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
```

## Why

Order 747 makes `FakeProgressStore` implement `CheckProgressStore`, as order 694 asked in its own request. The `feature_check` fallback tests need a store that lacks the interface, and the fake no longer is one.

I tried the change in a throwaway copy of origin/main (not committed): the whole `feature_check` suite gives +56, all passed, with the old `FakeProgressStore` and also with the new one. `flutter analyze` on `feature_check` shows no issues. So the stub can land before or after the new fake.

## What I am using meanwhile

Nothing in `feature_check` is touched. The finished work waits on branch `lane/coqui_testing/747`. With it, `coqui_testing` passes (the new check tests included) and the two tests above are the only failures in `feature_check`.

## Order and branch

Order 747, branch `lane/coqui_testing/747`. The `feature_check` change should land first (or in the same merge window) so the two tests do not fail once the branch merges.
