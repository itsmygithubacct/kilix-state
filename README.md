# kilix-state

`kilix-state` is a dependency-free C11/POSIX library for small game and app
saves. It turns the repeated “find an XDG path, mkdir, write a struct” code
into one bounded and crash-safe lifecycle. Its allocation-free codec layer
also provides endian-stable payload readers/writers and explicit
version-migration dispatch without imposing a game schema.

The default record format adds a versioned header and CRC32. Writes use a
mode-0600 same-directory temporary file, `fsync()`, atomic `renameat()`, and
a directory `fsync()`. Newly created path components are also synchronized
with their parent before initialization succeeds. Reads use a stable directory
descriptor plus `O_NOFOLLOW`, accept only regular files owned by the current
user, enforce a configured maximum before reading, and reject truncated or
corrupt records.

## Build and test

```sh
make test
make sanitize
make benchmark         # manual native measurements
make python-benchmark  # manual binding measurements
```

The build produces static and shared libraries with no dependencies beyond
the C/POSIX system libraries. Benchmark results are informational rather than
pass/fail tests and should be compared under the same build and host workload.

The typed, pure-Python binding is maintained in [`python/`](python). It uses
the same shared library and keeps persistence semantics in the native code:

```sh
make python-check
make python-wheel
```

The wheel is written below `python/dist/`.

## Use

```c
#include "kilix_state.h"

kilixstate_options options;
kilixstate_store store;
GameSave save;
size_t size;

kilixstate_options_init(&options);
options.app_id = "my-game";
options.filename = "save.state";
options.max_payload = sizeof save;

if (kilixstate_store_init(&store, &options) == KILIXSTATE_OK) {
    if (kilixstate_load(&store, &save, sizeof save, &size) != KILIXSTATE_OK)
        save = default_save();

    /* ... mutate save ... */
    (void)kilixstate_save(&store, &save, sizeof save);
    kilixstate_store_close(&store);
}
```

A successfully initialized `kilixstate_store` owns a directory descriptor.
Treat a live store as non-copyable and call `kilixstate_store_close()` before
reusing its storage.

Game-owned save payloads can use `kilix_state_codec.h` instead of repeating
unchecked byte offsets:

```c
kilixstate_writer writer;
kilixstate_writer_init(&writer, payload, sizeof payload);
kilixstate_write_u32(&writer, SAVE_VERSION);
kilixstate_write_i32(&writer, player_hp);
kilixstate_write_zeroes(&writer, kilixstate_writer_remaining(&writer));
```

Migration tables select a unique leading little-endian version, optionally
require an exact payload size and canonical zero tail, and call a game-owned
decoder with the version already consumed. Decoders should populate temporary
state and publish it only after successful validation. Scalar codec operations
consume the complete value or leave their offset unchanged.

State lives below `$XDG_DATA_HOME/<app_id>` when `XDG_DATA_HOME` is an
absolute path, otherwise below `$HOME/.local/share/<app_id>`. That data home
may be reached through symlinks the user set up (for example `~/.local/share`
moved to another disk and linked back). Once it is open, it must be owned by
the caller or root and must not be writable by group or others unless it is
sticky. The app directory and the state file are opened without following
symlinks; the app directory must be owned by the caller and is private mode
0700. App IDs and filenames are single conservative path components.

Tests, portable bundles, and embedding hosts can set
`options.base_directory` to an absolute root. The app ID is still appended,
and the override follows the same rules: the root may be reached through
symlinks and must pass the same ownership check, and everything below it is
opened without following symlinks. Relative overrides are rejected.

Legacy games and embedding hosts that already expose a full save-file override
can instead set `options.absolute_path`. Its parent folder may be reached
through symlinks and must be owned by the caller or root; the file itself is
opened without following symlinks. Existing parent permissions are never
changed. Group- or
world-writable parents must use the sticky bit (as `/tmp` does), the target
must still be a regular file owned by the caller, and writes retain the same
private temporary-file and atomic-replace contract.

For an existing byte-for-byte file format, select `KILIXSTATE_FORMAT_RAW`.
Raw storage retains the secure and atomic filesystem behavior but omits the
record header and checksum, which makes it useful for compatibility
migrations. New state should use the default CRC32 format.

## Contract

- `max_payload` is mandatory and capped at 16 MiB.
- A too-small load buffer reports the required size without a partial load.
- Store initialization and close are explicit; close is idempotent.
- Removal uses the same stable directory descriptor and persists the directory
  update before reporting success.
- Saving, replacing, or closing a store must not race another operation on
  that store.
- Structured payloads should contain their own schema version and avoid raw
  pointers, padding-dependent comparisons, or host-endian portability
  assumptions.

## License

MIT
