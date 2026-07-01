# MemoryPressureBar

A tiny native macOS menu bar app that only monitors memory pressure.

## Behavior

- Shows one vertical bar in the macOS menu bar.
- Filled height is the current memory-used ratio.
- Fill color follows system memory pressure semantics:
  - Green: normal
  - Yellow: warning
  - Red: critical
- Samples memory usage every 5 seconds.
- Uses `DispatchSourceMemoryPressure` for pressure state changes.
- Re-reads the current system pressure level every 5 seconds so recovered pressure states are reflected.
- Has no Dock icon because `LSUIElement` is enabled.
- Includes an "Open at Login" menu toggle using `SMAppService`.

## Build

```sh
./scripts/build.sh
```

The app is written to:

```text
build/MemoryPressureBar.app
```

Run it with:

```sh
open build/MemoryPressureBar.app
```

For long-term use, move the app to `/Applications` before enabling "Open at Login".

## License

MIT License. See [LICENSE](LICENSE) for details.
