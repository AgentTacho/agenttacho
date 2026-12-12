# Data Model: Most Severe Window and Reset Countdown

| Value | Meaning | Lifecycle |
| --- | --- | --- |
| Preferred window | Resolved saved choice or provider default | Re-derived from configuration and current available windows |
| Shown window | Effective provider window selected by level, reset timing and used percent | Re-derived on snapshot, preference changes and countdown updates |
| Countdown | Visual duration, spoken duration and next change date | Present only for an enabled, visible entry with a known future reset at a real limit |
| `showResetCountdown` | Boolean in the existing configuration | Defaults to true when absent. Saved through Menu Bar Settings. |

A reset clears the old window's effective usage state according to the provider rules. Neither time changes nor automatic switching change the persisted window choice.
