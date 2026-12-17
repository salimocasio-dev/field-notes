# @coqui/wiring

The React dependency-injection package for Coquí Next, owned by the
`next-wiring` lane. Import from `@coqui/wiring`. The app shell creates and
owns the services and passes them to `<CoquiProvider services={services}>`.
The provider distributes each service by identity. It leaves service
initialization and disposal to the shell. Service hooks such as `useLanguage()`
and `useTownEngine()` require a provider ancestor.

Optional service hooks also require a provider. Each provider supplies its own
values, including omissions in a nested provider. `useVideoShelf()` returns
`null` when the shelf source is omitted. `useCallSession()` returns the shared
`UNAVAILABLE_CALL_SESSION` from `@coqui/contracts` when the call session is
omitted. The other optional hooks return `undefined` when their service is
omitted. These are `useProgressBackup()`, `useBackupFileSaver()`,
`useWebPageFetcher()`, `useProgressStores()`, `useStorageSpace(name)`,
`useNativeHttpGet()`, `useCredentials()`, `useMicrophone()`, `useTownPack()`,
`useIntents()`, `useFilePicker()`, `useCaptionClient()`, and
`useIsolatedYouTubeBridge()`.

The shell supplies its write-gate-wrapped scoped storage resolver and the
microphone from `extras.audio.mic`. `useStorageSpace(name)` resolves only the
named space through that function. Supply the web page fetcher and native HTTP
adapter on phones only. The shell prepares the active town pack and owns the
intent inbox lifecycle. Features use `take(listener)` to receive intents and
the returned function to unsubscribe.

Use selectors for discrete UI values. The progress selector reads the current
`ProgressStore` contract and the world selector reads `TownEngine.state`. Keep
selectors pure and return a string, number, boolean, null, or undefined. React
compares each selected value with `Object.is`.

```tsx
import { useProgressSelector, useWorldSelector } from "@coqui/wiring";

function TownStatus() {
  const minutes = useProgressSelector((store) => store.minutes);
  const day = useWorldSelector((world) => world.townDay);
  return <p>Day {day} · {minutes} study minutes</p>;
}
```

A stage host calls `useTownStage({ mount, options, active, onEvent, onError })`
with a committed host element (for example, from a callback ref) or `null`.
Pass the current snapshot as `options.initial`, replacing the snapshot object
when its contents change. Snapshot, viewport, and active updates go directly to
the stage. Keep the factory and asset resolver references stable to reuse the
stage. A change to the mount, factory, asset resolver, or quality values creates
a new stage. The hook owns each instance and disposes it when it is superseded
or unmounted.

Use `handle.send(command)` to route a command to the attached stage. It returns
`false` while a stage is unavailable. `onEvent` receives renderer events
imperatively, and `onError` receives current creation or setup/update failures.
The hook keeps attachment and events outside React state. The renderer owns
animation frames.
