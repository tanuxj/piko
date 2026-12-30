# Midnight Cinema screen review

Piko Studio UI redesign, 27–29 December 2026. These are actual Android emulator captures of the working application, with native video preview and real project media. They are not design mockups.

## Screens

| Area | Captures |
| --- | --- |
| Library | [Previous library](before-home.png), [Midnight Cinema library](home.png) |
| Workspace | [Previous editor](before-editor.png), [editor](editor.png), [selected clip](selected-clip.png), [All tools](all-tools.png) |
| Color | [Wheels](color-wheels.png), [curves](color-curves.png), [native scopes](color-scopes.png) |
| Visual libraries | [Same-source filters](filters.png), [effects](effects.png), [font samples](fonts.png), [title templates](title-templates.png) |
| Motion and text | [Keyframes](keyframes.png), [motion presets](motion-presets.png), [speed](speed.png), [mask](mask.png), [text](text-editor.png) |
| Audio | [Music volume and fades](audio-editor.png), [audio effects](audio-effects.png), [mixer with live native meters](audio-mixer.png) |
| Compositing | [Cross dissolve](transition.png), [overlay transform and preview handles](overlay-editor.png), [Android media picker](media-picker.png) |
| Adaptation | [320 dp phone](small-phone.png), [tablet inspector](tablet-inspector.png), [tablet with keyboard](tablet-keyboard.png) |
| Recovery | [Empty timeline with Undo still available](empty-timeline.png) |
| Export | [Project summary and presets](export.png), [frame-rate settings](export-settings.png), [completed export](export-success.png) |

The earlier editor capture uses a different existing project. It illustrates the previous interface, rather than a pixel-for-pixel comparison of identical media.

The dedicated **Midnight Cinema Review** project owns a copy of the existing multitrack QA project's butterfly/bee footage and audio. Review edits are confined to that copy. Its title is “Small wonders.” No external music, stock footage, proprietary UI assets, or network fonts were added.

## Verification

- A fresh full Flutter run passed **343 tests** after the final layout changes. The detailed [checks record](checks.json) includes the earlier regression run and focused reruns, plus APK identity and JVM results.
- All **227 Android JVM tests passed**, static analysis reported no issues, and the final debug APK built successfully.
- Widget coverage includes 320/360/393/430 dp phone widths, a tablet, enlarged text, project search/grid/list, independent media copies, callback wiring, persistent preview/timeline state, and tablet keyboard focus.
- Actual UI speed editing was applied, undone, redone and undone again; the other tracks stayed unchanged. See [interaction results](ui-interactions.json).
- Imported an existing local QA video through Android's picker, opened the overlay transform inspector, dragged its preview handle, committed, and verified the saved overlay changed. A cross dissolve was applied between the two main clips.
- Removed both main clips, verified Undo remained enabled and the preview showed the empty state, then undid both removals. Clip, transition, music, voice and overlay data matched the saved plan from before deletion.
- Captured actual 320 dp phone and 914 dp tablet layouts. The tablet inspector remained beside the preview with the search field focused and the keyboard visible. Restored the emulator's original 720×1600 size override and 1.0 font scale.
- Screen review identified clipped mixer labels and a clipped curves graph. Their size now follows the available inspector height. Preset/font semantics announce their label once.
- All **24 pre-existing project documents are byte-for-byte unchanged**, both against the initial 27 December snapshot and the fresh 29 December snapshot. See [preservation results](project-preservation.json).

## Actual export

Exported the review project through the UI with **Smaller file → 720p → Up to 24 fps**. It contains both main clips, the “Small wonders” title, a 500 ms cross dissolve, the imported and moved overlay, music and voice. The file was saved to Movies/Piko; Share was not invoked.

[Decode metrics](export-metrics.json) confirm 1280×720, 266 video frames with increasing timestamps, a final video timestamp of 11.042 s against an 11.078 s planned timeline, and 11.040 s of finite, non-silent decoded audio. The one-second window count in the metrics permits a boundary frame at rounded timestamps; it is not a claim that the selected limit was 25 fps. Visually inspected decoded [title](export-frame-1.png) and [overlay](export-frame-8.png) frames. The [saved project plan](project-exported.json), [UI export record](export-ui.json) and [local MP4](review-export.mp4) are retained for review. Binary validation videos are excluded from version control.

## Limits

The emulator does not establish physical-phone frame pacing, thermal behavior, listening quality, or iOS editing support. The basic effect choices, filters, fonts and title presets have visual samples; the existing 36-effect advanced stack still primarily uses categorized text choices. Composition changes still reprepare the native player; retaining the previous picture during preparation does not guarantee a continuously rendered video surface on every device.
