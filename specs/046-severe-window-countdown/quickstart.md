# Validate the severe window and reset countdown

1. Run `make test` and `make test-release` from the app worktree.
2. Run `make app-demo` and open the demo when the real app can be closed. The default scenario supplies a threshold override and a model limit with a countdown.
3. Open the dropdown. Check that the switched account's header names the bar's window, shows its percentage, and explains the switch. Click another row and check that the dot moves while the override wins.
4. In Settings, open Menu Bar and toggle **Show time until reset at a limit**. Confirm that the preview alternates between countdown and percentage. Apply and reopen Settings to verify persistence.
5. Check the spoken window name and time with VoiceOver. Automated timing tests cover exact reset without waiting for the demo deadline.
