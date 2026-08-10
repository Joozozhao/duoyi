# Design QA

## Comparison target

- Source visual truth: /var/folders/j2/xj0l7swx5rn571xhfkz5zyww0000gn/T/codex-clipboard-5a752679-d84e-44af-a224-566e865581ce.png
- Requested state: a compact, pale-blue floating utility window with a thin header and footer.
- Implementation target: native macOS MenuBarExtra window in Sources/Duoyi/Views/TranslatorPanel.swift.

## Applied compact measurements

- Source reference is approximately 520 × 410 pt at Retina scale.
- Implementation inner panel: 500 pt minimum / 510 pt ideal width; 380 pt minimum / 400 pt ideal height.
- Outer 5 pt inset yields an approximately 520 × 410 pt floating window.
- Header: 46 pt. Footer: 38 pt. Pane padding: 14 pt.

## Fidelity review

- Typography: compacted body text to 15 pt and pane headers to 13 pt; the source/target hierarchy remains clear.
- Layout rhythm: retained one continuous pale-blue double pane and a single center divider; reduced all major padding and toolbar/footer height.
- Color: retained the source-inspired light blue content surface with adaptive dark-mode treatment.
- Controls: kept the translation direction, swap, settings, copy, speech, share, and clear actions instead of reproducing the reference's non-semantic color rings.
- Compact behavior: footer status now truncates rather than pushing action buttons out of the panel.

## Verification

- swift build: passed.
- script/build_and_run.sh --verify: passed; the packaged menu-bar app process is running.
- plutil -lint dist/Duoyi.app/Contents/Info.plist: passed.

## Visual-capture limitation

The live menu-bar panel was not re-captured at the new size because this is a shared interactive desktop and bringing a text editor to the foreground can accept a user's concurrent keystrokes. The app is running for manual visual confirmation without further desktop interaction.

final result: blocked
