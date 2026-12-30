# Midnight Cinema redesign

27–29 December 2026. Implemented in the existing Flutter/Material UI application.

## Research and decisions

References were consulted for interaction patterns, not copied branding or assets:

| Reference | Principle used in Piko |
| --- | --- |
| [CapCut editing guide and screenshots](https://www.capcut.com/resource/how-to-use-capcut) | Preview, timeline, selected-clip controls, and a quiet export entry have separate roles. |
| [VN keyframe guide and screenshots](https://www.vlognow.me/help/creative-tools/keyframe/) | Select a material, place the playhead, adjust its property, and preview. Keep curves within that workflow. |
| [LumaFusion reference guide, Color and Effects](https://www.luma-touch.com/wp-content/uploads/2020/07/LumaFusion-Reference-Guide.pdf) | Group professional tools into palettes; direct preview controls complement precise parameters. |
| [InShot](https://v.inshot.com/) | Short tool labels and visual choices make a broad mobile toolset approachable. |
| [Instagram Edits editing help](https://srt.facebook.com/help/instagram/583491847610362/) | Layers live on the timeline and selected clips expose contextual tools. |
| [Alight Motion easing guide](https://support.alightmotion.com/hc/en-us/articles/10536934703889-Animation-Easing-Curves) | Simple timing choices lead into the graph, with the playhead connecting the two. |
| [DaVinci Resolve Color](https://www.blackmagicdesign.com/products/davinciresolve/color) | Separate primary adjustments, wheels, curves, HSL, LUTs, and scopes rather than showing every control together. |

Piko retains its own lime identity and uses the installed platform font and Material icon family. No styling dependency or backend was added. The native media picker retains Android's permissions and album/folder UI.

## Audit of the working application

| Area | Existing implementation and retained operations | Redesign |
| --- | --- | --- |
| Library | `library_screen.dart`, `ProjectRepository`: create, load, recover, delete, templates, brand kit | Replaced large marketing cards with a compact entry, real-thumbnail grid/list, search, sort, rename, and independent duplication. |
| Editor shell | `editor_screen.dart`: playback state, native preview, ordered transport queue | Retains the renderer; fixed header, centered transport, timeline controls, contextual dock, and inline inspector. |
| Timeline | `timeline.dart`, `audio_track.dart`, `audio_waveform.dart`: selection, trim/move, reorder, transitions, markers, multitrack, real waveforms | Muted track palette, bounded track region, zoom buttons in addition to pinch, snapping control, and persistent viewport. |
| Basic edits | `panels.dart`: trim/slip/roll/slide, split, duplicate, speed/ramps, freeze | Common actions in the dock; searchable categorized All tools panel preserves the full toolset. |
| Transform/motion | `canvas_layer.dart`, `panels.dart`, `keyframe_panel.dart` | Existing direct manipulation, keyframe diamonds and graphs remain in the preview/inspector workflow. |
| Color | `grade_panel.dart`, `scopes_panel.dart`, `adjustment_sheet.dart` | Flat category tabs, one larger active wheel on phones, multiple wheels when the panel has room, curves/HSL/LUT/scopes retained. |
| Looks/effects | `panels.dart`, `effect_stack_panel.dart` | Same-source filter samples, visual blur/vignette/grain choices, one active basic parameter, retained categorized GPU effect stack. |
| Transitions | `TransitionPanel`, timeline join controls | Existing engine-supported choices and previews retained; only selected previews animate and reduced motion is respected. |
| Titles | `TextPanel`, `title_templates.dart`, `title_style.dart`, font import | Font tiles show the user's words and load actual Android system font files. Imported fonts and existing style/animation/timing controls remain. |
| Audio | `AudioPanel`, `audio_fx_panel.dart`, `MixerPanel`, recording | Timeline-centered selection and effects remain. Mixer uses horizontal channel strips with vertical faders; meters continue to use real native group levels. |
| Compositing | `OverlayPanel`, `overlay_guide.dart`, `composite_panel.dart` | Existing overlay selection, preview handles, animation, masking, blend/chroma/qualifier controls retained. |
| Export | `export_sheet.dart`, `export_options.dart` | Project thumbnail and summary, consistent controls, existing range/audio-only/codec/quality/resolution/frame-rate/bitrate settings retained. |
| Secondary workflows | Captions, silence cleanup, relink, markers, AI plan, brand kit, Instagram formats, template studio | Existing routes and operations retained and inherit the shared neutral theme. |
| Legacy sheets | `visual_sheets.dart`, `motion_sheet.dart`, `speed_sheet.dart`, `overlay_sheet.dart` and other earlier standalone sheets | Retained for compatibility and existing tests; current routine editor tools use inline panels. |

## Shared implementation

`theme.dart` centralizes Midnight Cinema colors, typography, slider styling, component themes and a `PikoTokens` ThemeExtension. `kit.dart` keeps shared dock, panel, picker, slider and preview-tile primitives. New `studio_components.dart` supplies flat category tabs, accessible icon buttons, bounded thumbnails, numeric values, empty states and the tool browser.

`StudioWorkspace` keeps preview and timeline in a stable widget branch as inspectors change. Phones use a lower inspector; sufficiently wide tablets gain a 340 dp side inspector. The lower tools are independently scrollable, so long professional panels cannot push the preview off-screen. Keyboard insets are deducted when sizing the lower panel.

`TimelineViewportController` lets accessible zoom buttons and pinch share the same scale. Zoom preserves the on-screen playhead anchor. Toolbar scroll state is stored by selection type. History controls remain available after deleting the last clip.

Project duplication copies owned files and relocates their paths into a new exclusive project directory. IDs, clip content, effects and mix are retained inside the independent document. The source document is not edited, and deleting it does not remove the duplicate's media.

The native renderer, effect shaders, audio processing, export encoder, project schema and editing semantics were not replaced. Existing lint-only missing braces were corrected while running analysis.

The final screen review sizes curve graphs and mixer strips to the phone inspector's available height. Clip headings use their timeline position rather than imported numeric filenames. Visual samples have one accessible label instead of repeating the sample text. The Android `PlayerView` retains its previous picture during nonempty timeline preparation and clears it when the timeline becomes empty; composition rebuilding itself remains unchanged.

## Validation

See [the screenshot review and verification record](validation/midnight-cinema/README.md). Tests cover 320/360/393/430 dp phones, a tablet width, large text, independent copies, callback wiring, and preview-state retention in addition to the existing editing regression suite. Physical-phone smoothness requires device measurements; emulator screenshots alone do not establish that.
