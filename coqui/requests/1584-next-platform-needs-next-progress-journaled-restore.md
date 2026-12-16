# Let AppProgressBackup restore and erase through a journaled storage port

## What I need

`AppProgressBackupOptions` in `@coqui/progress` (`src/app-progress-backup.ts`) should accept an
optional structural port, declared locally in that package:

```ts
storage?: {
  replaceAll(next: {
    keys: Readonly<Record<string, string>>;
    books: Readonly<Record<string, string>>;
  }): Promise<void>;
  eraseAll(): Promise<void>;
};
```

When it is given:

- `restore` runs its own inspect and flush as now, then calls `replaceAll`;
- `eraseAll` flushes as now, then calls the port's `eraseAll`;
- an error thrown by either is mapped to `BackupFileError('writeFailed', ...)`.

`@coqui/progress` does not import `@coqui/platform`: the core packages stay independent.

## Why

Story #1584's Done-when requires a journaled restore and a verified erasure. `AppProgressBackup`
restores and erases directly, with no journal and no verification.

The app (M22) would pass `@coqui/platform`'s `ProgressStorage` as the port, and call
`ProgressStorage.recover()` at start-up.

## What I am using meanwhile

`ProgressStorage` in `@coqui/platform`, standalone and tested. Nothing wires it to
`AppProgressBackup` yet.

## Order and branch

Order #1584, branch `lane/next-platform/1584`.
