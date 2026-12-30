# Piko

A local-first Flutter video editor, starting with a real Android editing workflow. The original feature specification is kept in this folder.

## Start here on this Windows machine

Flutter is installed at `C:\tools\flutter`. Flutter and Dart extensions are installed in VS Code. Reopen your terminal or editor to pick up the updated user PATH, or use the script below from this directory.

```powershell
.\scripts\piko.ps1 Doctor
.\scripts\piko.ps1 Emulator
.\scripts\piko.ps1 Run
```

For a physical Android phone, enable Developer options and USB debugging, connect it, accept the phone's debugging prompt, and run `flutter devices`, then `flutter run -d <device-id>`.

## Moving clips and leaving spaces

Tap a video clip and **drag its middle** to move it, or hold and drag an unselected clip. Moving clips apart leaves real empty time, shown as a **Gap**. Moving into occupied time pushes following video clips forward.

Drag audio clips by their middle; hold to carry them between audio tracks. Keep holding near the left or right edge to scroll farther along the timeline. Drag the end handles to trim. The snapping button switches alignment on or off, and Undo reverses a complete drop.

## Current editing slice

Piko Studio uses the **Midnight Cinema** interface. Your projects open in a searchable grid or list, with sorting, rename and independent duplication in the project menu. In the editor, select a timeline clip for its common tools, or tap **All tools** to search the complete toolset by category. Inspectors stay below the video on phones and move beside it on larger tablets. **Done** keeps a tool session as one undo step; **Cancel** restores it. See the [design and feature inventory](docs/design-midnight-cinema.md) and [actual screen review](docs/validation/midnight-cinema/README.md).

- Create a named landscape, portrait, or square project.
- Import multiple device videos into app-owned local storage.
- Preview a video track with original source audio and optional black gaps.
- Seek, trim, split, reorder, and remove clips without changing originals.
- Undo/redo edits and automatically save project metadata on the device.
- Add multiple music clips and voice takes. Trim, move, split, fade, and mix each independently, including overlapping sounds.
- See real audio waveforms, drag sound edges to trim, and snap edits to the playhead or neighboring clips.
- Lower music automatically during voice clips with Light, Medium, or Strong Voice balance.
- Use synchronized video, music, and voice lanes with a time ruler, zoom, clip selection, long-press video reordering, and draggable audio placement.
- Record an AAC voice take at the playhead, stop and use/discard it, or import a voice file independently of music. Recording stops when Piko loses focus or reaches the video's end.
- Rotate, zoom, flip, crop, and position individual video clips.
- Add a timed title per clip with size, color, bold, background, and position controls.
- Adjust each clip's exposure, contrast, saturation, and warmth with a simple Color panel.
- Fade music and voice in and out independently, with duration controls and Reset.
- Choose Cut or Cross Dissolve at each video join, with adjustable duration.
- Animate zoom and position with simple Start and End views, timing, and presets.
- Set individual video clips to 0.5×, 1×, 1.5× or 2× speed while preserving original-sound pitch.
- Insert a silent freeze frame at the playhead, keep the current look, and adjust its hold duration.
- Add a picture-in-picture video with independent timing, opacity and volume, plus preview positioning and resizing.
- Give the overlay a Fade, Slide or Zoom entrance and exit, with separate duration and direction controls.
- Choose Fast or Clear preview, scrub live, and replay at the end.
- Choose Smaller file, Balanced, or Higher quality exports, 720p/1080p, and an optional frame-rate limit.
- Export a real H.264/AAC MP4 through AndroidX Media3 and save it in `Movies/Piko`.
- Share completed exports through Android's share sheet.
- Add timed captions (typed or imported from an SRT file) burned into preview and export, with one shared style.
- Remove silence from a clip automatically, with a live preview of what will be kept.
- Leaving a project deletes imported media nothing uses any more.
- Start from 34 original Reels templates (Explore templates): add your media and Piko builds an ordinary, fully editable project.
- Style titles (fonts, outline, shadow, per-letter/word animation), pick from nine transitions, and add filter looks, blur, vignette and grain.
- Save a brand kit (colours, fonts, logo) and apply it with intro/outro cards and a watermark in one undo step.
- Edit with AI: ask in plain words, review the plan, apply it as one undo step (works offline; an online service is optional and supplied by you).
- Switch to Reels, Stories, Feed 4:5 or Square, show safe zones, and save a cover frame.
- Free/Premium on templates is only a label; nothing is gated or sold.

Android 10 / API 29 or newer is required. Format support depends on the device's decoders and encoders. Export should remain in the foreground. This is the initial editing foundation, not the entire Release 1 in the specification.

The iOS project is scaffolded. The native preview, import inspection, and export bridge are Android-only; those tools are unavailable on iOS until an AVFoundation implementation is added and tested on a Mac. Web and Windows desktop are not application targets.

Tap the **+** or **↔** button between two video clips to open **Transition**. Choose **Cut** or **Cross Dissolve**, set the overlap duration (up to 2 seconds), and **Apply transition**. Reset to Cut removes it after Apply; closing the sheet discards the draft. Dissolves shorten the timeline by their overlap and blend the clips' titles and original sound. Music and voice keep their chosen start positions and stop at the new video end. Short clips automatically fit neighboring dissolves into the available footage; the sheet shows the effective overlap. Save, undo, redo, and reopening retain your choices.

Music and voice tiles show source waveforms once their audio has been analyzed. Drag a lime edge handle to trim; drag the middle to move the clip. **Snap on** aligns edits with the playhead, other sound edges and video boundaries; turn it off for free placement. The live readout shows start and audible length. Zoom in to expose handles on short clips, or tap the tile for its existing mix controls. Each released gesture is one undoable edit. Waveforms show source amplitude, independently of volume and fades. See [waveform verification](docs/validation/waveforms.md).

Under **MUSIC**, tap **Voice balance**, turn on **Lower music during voice**, choose Light, Medium or Strong, and tap **Apply voice balance**. Piko eases music down just before a voice clip starts and restores it afterward. Nearby takes keep music low between them. This follows the voice lane, including pauses within a recording; muted takes are skipped. It multiplies your existing music volume/fades and keeps voice and original video sound at their chosen levels. Closing the sheet discards changes; Apply, undo/redo, save and reopening retain the setting. Earlier projects open with Voice balance off.

Select a video clip and tap **Speed** below the timeline. Choose **0.5×**, **1×**, **1.5×** or **2×**, check the new clip/video lengths, then **Apply speed**. Reset returns the draft to 1×; closing discards it. Later video clips move to fit. Titles and motion retain their source anchors, and dissolves fit the new lengths. Music/voice retain their start positions and stop at the video end. Original sound follows the new duration with pitch preserved. Slow motion uses the source frames. The timeline and Speed tool show an active clip's speed; undo/redo and reopening retain it. See [speed verification](docs/validation/speed.md).

Select a video clip, place the playhead inside it, and tap **Freeze frame** below the timeline. Choose 0.1–10 seconds and **Insert freeze frame**. It captures the nearest source frame with the current color, framing, motion position, and visible title, then resumes the footage from the same source boundary. Keep the playhead outside dissolves with at least 0.1 seconds of video on either side. Music/voice keep their own timing; original video sound pauses during the hold. Select the inserted tile and tap **Hold duration** to change its length. Insert and duration edits each support undo/redo and reopening. See [freeze-frame verification](docs/validation/freeze.md).

## Checks

Under **VIDEO OVERLAY**, tap **Animate overlay**. Choose **Fade both**, **Slide both** or **Zoom both**, then adjust Entrance and Exit independently. Slide can use any canvas edge. Choose a duration up to ten seconds, then **Apply animation** and press Play. Short overlays fit the two durations proportionally while retaining your choices. **Reset animation** stages an instant entrance and exit; closing the sheet discards changes. Apply, Undo/Redo, autosave and reopening retain the result. These effects animate the picture; overlay audio keeps its chosen volume. **Position in preview** temporarily shows the resting picture so even a transparent entrance can be placed. See [animation verification](docs/validation/overlay-animation.md).

```powershell
.\scripts\piko.ps1 Test
.\scripts\piko.ps1 Build
```

`Test` runs static analysis, Flutter tests, and Android JVM tests for audio boundaries/fades, title timing, color, transitions, and the encoder handoff. `Build` creates a debug APK for Android phones and emulators. Debug signing is for development only; store signing is not configured.

Read [ARCHITECTURE.md](ARCHITECTURE.md) for the boundaries and phased plan and [DEVELOPMENT.md](DEVELOPMENT.md) for verification, limitations, and the next milestone.

To add sound, open a project with video, move the playhead, and use **Music** in the toolbar or **Add music** below it. Each import adds another clip at the playhead. **Record voice** and **Import voice** add voice takes independently. Earlier clips stay in place. Video determines the export duration, so longer audio stops with it.

Tap the time ruler to seek. Hold a video clip to reorder it; drag an audio clip to move that placement. Overlapping sounds occupy separate rows and play together. Tap any audio tile or its numbered entry below the tools to trim, set volume, or adjust fades. The entry's menu offers **Split at playhead** and **Remove clip**. Splits require 0.1 seconds on either audible side, preserve source continuity and existing fade curves, and can be undone. Changing a split clip's source range or fades retimes its fades; moving it or changing volume keeps the inherited curve. **Original sound** controls video audio. Microphone permission is requested only after **Start recording**.

To smooth the sound, tap a music or voice clip and open **Fades** in its sound-mix panel. Set **Fade in** and **Fade out**, then **Apply sound mix**. **Reset fades** switches both off after Apply; closing the panel discards the draft. Each fade can be up to 10 seconds, bounded by source length. When there is less room in the video or selected source range, Piko shortens the fades proportionally and shows the times it will use. Your chosen times stay saved for later edits and undo. These fades affect the selected music/voice clip; original video sound keeps its existing volume control.

Select a video clip and scroll below the timeline to **Transform** or **Text**. Transform shows rotation, zoom, and flip first; **More controls** contains position and edge crop. Text offers a style preview and simple placement buttons; expand **Timing and position** to choose when it appears. Press **Apply** to update native preview and save one undoable edit. Titles follow their source footage through trim, split, and reorder, and remain upright when the video rotates. Titles are static; animated titles remain future work.

For moving shots, select a clip and tap **Motion** below the timeline. Choose **Start view** or **End view**, then adjust zoom and horizontal/vertical position. **Zoom in** and **Pan right** provide starting presets. Expand **Animation timing** to choose when it moves; the first and last views hold outside that interval. **Apply animation** saves one undoable edit and returns the playhead to the clip's start. Closing the sheet discards the draft; Reset is staged until Apply. **Remove animation** keeps the Start view. Trimming and splitting retain the original motion timing, so a split continues moving instead of restarting. **Use entire clip** explicitly fits the animation to the current trim. Titles stay in place. While motion is active, edit zoom/position in Motion; Transform still controls crop, rotation, and flip.

Tap **Clear preview** beside Play to switch to **Fast** when the preview feels heavy. Both use a smaller canvas; this choice affects viewing only. Drag the slider to scrub, release to settle on the final position, and use **Replay** after reaching the end. Preparing preview appears while the player catches up. Software-emulator seeks can still take several seconds.

Tap **Export** to open the export settings. **Smaller file** starts at 720p with a 30 fps limit; **Balanced** and **Higher quality** start at 1080p with source frame rate. You can change resolution independently and expand **Frame rate** for source, 24, 30, or 60 fps limits. Limits drop excess frames and preserve source timestamps; they do not create extra frames or promise constant-rate output. File size is an estimate. Press **Export video** to encode; closing settings discards the draft. Preview and export choices last for the editor session and do not change your clips or undo history. See [playback and export validation](docs/validation/playback-exports.md).

For color, select a clip and tap **Color** below the timeline. Exposure makes footage darker or brighter; contrast adjusts the separation of light and dark; saturation goes from black and white to richer color; warmth shifts between cooler blues and warmer reds. All controls start at zero. **Reset color** returns the draft to neutral; **Apply color** saves it and updates preview/export. Close the panel to discard changes. Color affects the selected footage while titles retain their chosen colors. These are static creative adjustments; curves, scopes, LUTs, masks, and animated grading are future work.

The emulator's host microphone was disabled during automated QA. To record your own voice on this laptop, enable its host input explicitly before pressing Record:

```powershell
& 'C:\tools\android-sdk\platform-tools\adb.exe' -e emu avd hostmicon
```

On an Android phone, allow Piko's microphone permission when requested. Restart an existing Flutter run session after this update because it adds a native recorder plugin.

Actual emulator screenshots and media export results are in [docs/validation](docs/validation/README.md). Physical Android listening and lifecycle validation remain reliability work. One picture-in-picture layer is supported. Multiple overlay layers and recording while preview plays remain future work.

To add picture-in-picture, move the playhead and tap **Overlay** below the timeline, then choose a video. It starts muted. Open **Overlay settings** to trim its source, change its start, opacity, sound level, size, or corner placement. **Apply overlay** saves one undoable change. **Position in preview** shows an outline: drag the body to move it or the lower corner to resize it; release to update the rendered picture. **Done positioning** hides the outline and restores page scrolling. The overlay keeps its aspect ratio and ends with the main timeline. Use **Replace overlay** or **Remove overlay** below the tools. See [overlay verification](docs/validation/overlay.md).
