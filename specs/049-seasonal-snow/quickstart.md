# Quickstart: validating spec 049

## Prerequisites

- `make app` builds and the app runs from `build/AgentTacho.app`.
- Quit any running AgentTacho before launching a test build.

## Automated

```bash
make test           # includes SeasonalTests (calendar, decision, snow field, Santa, fireworks, artwork)
make test-release   # includes the capture launch argument check (FR-018)
```

## Manual, regular build

1. `defaults write dev.rhuss.agenttacho seasonalPreview snow`, launch, open the dropdown: flakes fall, settle on tinted bands, bar tracks and the footer edge, slide off open ends, never cover text. Close and reopen: piles are back and grow. Click rows, hover, scroll: unchanged (SC-002).
2. `defaults write dev.rhuss.agenttacho seasonalPreview santa`: within 2 to 8 s the sleigh crosses once, galloping, mirrored when flying right to left, visible in the light and dark theme.
3. `defaults write dev.rhuss.agenttacho seasonalPreview newyear`: greeting row at the top, fireworks for about 10 s, "Happy New Year <year>" fades in after 3 s while they go on; reopen: plays again (preview).
4. Settings > General > Appearance > "Seasonal animations" off while the dropdown is open: effects vanish within 1 s; New Year row stays empty until close.
5. System Settings > Accessibility > Display > Reduce motion on, reopen with each preview: static snow layer, greeting without fireworks, no sleigh.
6. `defaults delete dev.rhuss.agenttacho seasonalPreview`: outside Dec 24 to Jan 1 nothing appears and the log has no `seasonal` line.
7. CPU (SC-003, SC-004): `top -pid <pid> -l 30 -s 1` with the dropdown open under the `snow` preview (below 10% average), then closed (same as with the toggle off).

## Manual, demo build

```bash
make app-demo
open -n build/AgentTacho-Demo.app --args -seasonalPreview santa   # effect shows
open -n build/AgentTacho-Demo.app                                  # no effect on any date (FR-017)
```

## Log

Open the diagnostics log from Settings > Log: one `[seasonal]` line per opening during the windows or with a preview, for example `effect santa (preview)`.

## Results

- CPU (step 7, SC-003, SC-004), measured 2026-12-20 in walkthrough step 13 on an Apple silicon Mac, `top -pid <pid> -l 31 -s 1`, 30 samples each: dropdown open with the snow preview 9.2% average (12.1% max, samples 6.5 to 12.1%); dropdown closed 0.0% average and max. SC-004 holds with little margin (under 10% average); SC-003 holds (no work while closed). A first open run read 10.5% over only 20 parsed samples and was discarded for a parsing error in the measuring script.
