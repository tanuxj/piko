# DaVinci-Style Professional Video Editor — End-to-End Feature Specification

> **Purpose:** A comprehensive feature inventory and product roadmap for a mobile-first video editor inspired by the breadth of professional nonlinear editing, color, audio and visual-effects workflows found in DaVinci Resolve.
>
> **Important:** This is an original product specification, not a reproduction of DaVinci Resolve's proprietary implementation or interface. Adapt features to mobile hardware, platform APIs, licensing and realistic development scope.

---

# 1. Product vision

Build a mobile editor that is approachable for first-time creators but has a progressive path to advanced, professional workflows.

The product should provide one project environment for:
1. Media ingest and organization.
2. Video editing and timeline construction.
3. Transitions, titles and motion graphics.
4. Color correction and grading.
5. Audio editing, mixing and finishing.
6. Visual effects and compositing.
7. Delivery, export and media management.
8. Collaboration and project interchange, where supported.

### Product principles

- **Progressive disclosure:** Basic tools are immediately visible; advanced controls appear when requested.
- **Non-destructive workflow:** Keep original media unchanged and store edit decisions in the project.
- **One project model:** Editing, color, audio, effects and export operate on the same timeline and media graph.
- **Preview/export consistency:** What the user sees should closely match the rendered result.
- **Local-first:** Core editing must work offline without a server.
- **Touch-first:** Controls, gestures, timelines and inspectors are designed for phones and tablets.
- **Honest capability labels:** Do not label a feature professional-grade until it is implemented and tested end-to-end.

# 2. Workspace and navigation

## 2.1 Home and project library

- Create, open, rename, duplicate and delete projects.
- Sort and search projects.
- Project thumbnails, duration, resolution and last-modified date.
- Favorite or pin projects.
- Recover autosaved projects.
- Import or export project packages.
- Manage storage used by projects and generated media.
- Identify missing or moved source files.

## 2.2 Main workspaces

Potential focused workspaces:
- Media.
- Cut / quick edit.
- Edit / timeline.
- Fusion-style effects and compositing.
- Color.
- Fairlight-style audio.
- Deliver / export.

On a phone, these should not become seven crowded desktop-like tabs. Use a simple primary editor with contextual tool groups and focused full-screen panels. On tablets, more persistent workspace navigation may be appropriate.

## 2.3 Global controls

- Project settings.
- Undo and redo.
- Save status.
- Timeline zoom.
- Playback controls.
- Viewer settings.
- Performance and proxy settings.
- Export.
- Help and contextual tips.

# 3. Media ingest and media management

## 3.1 Import sources

- Native photo and file pickers.
- Multiple file selection.
- Camera capture.
- Photos and videos from device library.
- Local folders and external storage where the OS permits.
- Audio files and still images.
- Image sequences, where supported.
- Imported graphics and title assets.
- Optional cloud-drive import in a later release.

## 3.2 Media formats

Support depends on actual device decoder/encoder capability and licensing, not file extension alone.

Potential formats:
- MP4, MOV and other supported containers.
- H.264 and HEVC where supported.
- ProRes decoding where supported by platform and device.
- WAV, AAC, MP3 and other supported audio formats.
- JPEG, PNG, WebP and TIFF where supported.
- Transparent images.
- SRT subtitle files.
- LUT files such as `.cube`, subject to supported LUT formats.

## 3.3 Media inspection

- File name and location.
- Duration.
- Resolution.
- Frame rate.
- Codec and container.
- Audio channel count and sample rate.
- Bit depth where available.
- Rotation metadata.
- Color primaries, transfer function and matrix metadata where available.
- HDR metadata where available.
- Variable-frame-rate detection.
- File size.
- Missing or offline media status.

## 3.4 Media organization

- Media bins / folders.
- Rename clips without renaming original files.
- Search and filter.
- Sort by name, date, duration or type.
- Favorites and color labels.
- Clip notes.
- Mark in and out.
- Create subclips.
- Smart collections based on metadata, where practical.
- Relink missing media.
- Replace source media while retaining edit decisions.
- Generate thumbnails and audio waveforms.
- Cache generated assets.

## 3.5 Ingest and performance tools

- Background media analysis.
- Proxy generation.
- Optimized media.
- Selectable proxy resolution.
- Proxy on/off toggle.
- Original-media relinking.
- Thumbnail and waveform cache management.
- Transcoding presets.
- Import queue and progress.
- Cancel and retry failed operations.

# 4. Editing and timeline

This is the core of the application and should receive the highest engineering priority.

## 4.1 Timeline structure

- Multiple video tracks.
- Multiple audio tracks.
- Image and graphics layers.
- Text and subtitle tracks.
- Effects / adjustment layers.
- Track ordering, visibility, mute, solo and lock.
- Track height adjustment.
- Track naming and color labels.
- Timeline markers and clip markers.
- Ruler and timecode display.
- Playhead navigation.
- Timeline zoom and horizontal scrolling.
- Snapping and snapping controls.
- Track targeting.
- Linked audio/video clips.
- Nested sequences or compound clips in a later phase.

## 4.2 Basic clip operations

- Insert, append, overwrite and replace clips.
- Insert at playhead.
- Move and reorder clips.
- Trim start and end.
- Ripple trim.
- Roll edit.
- Slip edit.
- Slide edit.
- Split at playhead.
- Blade / cut tool.
- Delete and ripple delete.
- Lift and extract.
- Duplicate.
- Copy and paste.
- Paste attributes.
- Link and unlink audio/video.
- Disable clip.
- Freeze frame and hold frame.
- Reverse clip.
- Change clip duration.
- Change source in/out points.

## 4.3 Timeline editing modes

- Selection mode.
- Blade / split mode.
- Trim mode.
- Ripple mode.
- Slip mode.
- Slide mode.
- Hand / navigation mode.
- Range selection and multi-select.
- Keyboard shortcuts on tablets with keyboards.
- Gesture alternatives for phones.

## 4.4 Precision tools

- Frame-accurate trimming.
- Timecode entry.
- Frame stepping.
- JKL-style shuttle controls where suitable.
- Playhead, clip-edge and marker snapping.
- Audio waveform-assisted editing.
- Zoom to fit and zoom to selection.
- Navigate between edits.
- Timeline overview / minimap for long projects.

## 4.5 Editing aids

- Undo / redo history.
- Timeline markers and notes.
- Guides and safe areas.
- Aspect-ratio guides.
- Audio meters.
- Clip duration display.
- Selection inspector.
- Track locking.
- Linked selection.
- Ripple mode indicator.
- Autosave and recovery.

## 4.6 Speed and retiming

- Constant speed adjustment.
- Slow motion and fast motion.
- Reverse playback.
- Freeze frame.
- Speed ramping.
- Multiple speed segments.
- Custom speed curve.
- Ease-in / ease-out.
- Optical-flow interpolation, if feasible.
- Frame blending.
- Nearest-frame retiming.
- Pitch preservation for audio where appropriate.
- Audio unlinking for independent retiming.

## 4.7 Multicam and synchronized editing

Advanced capability:
- Synchronize clips by audio waveform.
- Synchronize by timecode or metadata where available.
- Create multicamera groups.
- Switch camera angles during playback.
- Refine multicam edits.
- Choose active angle.
- Replace an angle while preserving timing.

This is a later-stage feature because it increases timeline and preview complexity significantly.

## 4.8 Compound clips and nested sequences

- Group clips.
- Create compound clip.
- Open compound clip for editing.
- Unpack / decompose.
- Nested timeline.
- Reuse sequences.
- Preserve source timing and effects.

# 5. Viewer and playback

- Real-time preview.
- Play / pause.
- Frame stepping.
- Playback speed.
- Scrubbing.
- Full-screen viewer.
- Fit / fill viewer.
- Aspect-ratio preview.
- Safe-area overlays.
- Grid and guides.
- Before / after comparison.
- Split-screen comparison where appropriate.
- Viewer overlays for transform handles and masks.
- Playback resolution setting.
- Proxy preview.
- Dropped-frame indication.
- Audio monitoring.
- External display support on compatible devices, as a later enhancement.

The preview engine must use the same project semantics as final export. Do not create a preview-only approximation of effects that export cannot reproduce.

# 6. Transitions

## 6.1 Standard transitions

- Cross dissolve.
- Dip to color.
- Fade to black / fade from black.
- Wipe.
- Slide.
- Push.
- Iris.
- Zoom.
- Blur.
- Light-leak overlays.
- Audio crossfade.

## 6.2 Transition controls

- Duration.
- Alignment.
- Start and end behavior.
- Direction.
- Center / position where relevant.
- Border and softness where relevant.
- Custom transition parameters.
- Preview.
- Save as preset.
- Apply to selected edit points.
- Default transition.
- Transition handles and overlap visualization.

## 6.3 Transition behavior

- Handle insufficient media handles.
- Define behavior when clips do not overlap.
- Preserve timing during transition edits.
- Support transitions in preview and export.
- Avoid frame gaps and black flashes.

# 7. Transform, framing and compositing

## 7.1 Transform

- Position X / Y.
- Scale X / Y.
- Uniform scale.
- Rotation.
- Anchor / pivot point.
- Crop.
- Fit.
- Fill.
- Stretch, with warning where appropriate.
- Flip horizontal / vertical.
- Perspective / corner pin as an advanced feature.
- Direct manipulation in viewer.
- Numeric precision controls.

## 7.2 Compositing

- Layer order.
- Opacity.
- Blend modes.
- Alpha channel support.
- Image and video overlays.
- Picture-in-picture.
- Split-screen layouts.
- Adjustment layers.
- Compound layers.
- Track compositing.
- Alpha and premultiplication handling.

## 7.3 Masks

- Rectangle mask.
- Ellipse mask.
- Polygon mask.
- Linear gradient mask.
- Brush mask, if feasible.
- Mask inversion.
- Feather.
- Expansion / contraction.
- Opacity.
- Position and rotation.
- Animated mask properties.
- Mask tracking as an advanced feature.

# 8. Keyframes and animation

## 8.1 Keyframeable properties

- Position.
- Scale.
- Rotation.
- Opacity.
- Crop.
- Volume.
- Pan.
- Speed.
- Color parameters.
- Effect parameters.
- Mask properties.
- Text properties.

## 8.2 Animation controls

- Add and remove keyframe.
- Previous / next keyframe.
- Keyframe timeline.
- Linear interpolation.
- Ease in, ease out and ease in/out.
- Bezier curves.
- Curve editor.
- Copy and paste keyframes.
- Select multiple keyframes.
- Move keyframes.
- Keyframe interpolation controls.
- Animation presets.

## 8.3 Motion graphics

- Animated titles.
- Lower thirds.
- Text reveal.
- Position and scale animation.
- Shape animation.
- Logo animation.
- Reusable motion presets.
- Custom animation curves.

# 9. Color correction and color grading

Color grading should have a simple mode and an advanced mode. All controls need documented ranges, color-space behavior and export parity.

## 9.1 Basic correction

- Exposure.
- Brightness.
- Contrast.
- Pivot.
- Saturation.
- Temperature.
- Tint.
- Highlights.
- Shadows.
- Whites.
- Blacks.
- Lift / gamma / gain basics.
- Color boost / vibrance.
- Sharpness.
- Midtone detail where supported.
- Vignette.

## 9.2 Primary color controls

- Lift.
- Gamma.
- Gain.
- Offset.
- Contrast.
- Pivot.
- Saturation.
- Color temperature.
- Tint.
- Color balance.

## 9.3 Color wheels

- Lift wheel.
- Gamma wheel.
- Gain wheel.
- Offset wheel.
- Individual luminance controls.
- Reset controls.
- Numeric adjustment.

## 9.4 Curves

- Master / luma curve.
- Red, green and blue curves.
- Hue vs hue.
- Hue vs saturation.
- Hue vs luminance.
- Luminance vs saturation.
- Custom curve points.
- Curve reset and copy/paste.

## 9.5 Secondary grading

- HSL qualifier.
- Hue, saturation and luminance ranges.
- Matte preview.
- Denoise / clean black and white where feasible.
- Qualifier softness.
- Power windows / masks.
- Tracking of windows as an advanced feature.
- Selective color adjustments.

## 9.6 LUT support

- Import supported `.cube` LUTs.
- Browse installed LUTs.
- Preview LUT.
- Apply LUT.
- Adjust LUT intensity.
- Remove LUT.
- Manage user LUTs.
- Validate LUT dimensions and format.
- Preserve project portability by recording LUT references or packaging assets.

## 9.7 Color management

Advanced, device-dependent:
- Define input color space.
- Timeline / working color space.
- Output color space.
- Rec.709 workflows.
- Wide-gamut handling where supported.
- HDR metadata and transfer-function handling where supported.
- Tone mapping.
- Gamut mapping.
- Display-referred versus scene-referred behavior.
- Color-space-aware effects.
- Avoid silent clipping or incorrect conversions.

## 9.8 Scopes and comparison

- Histogram.
- Waveform.
- RGB parade.
- Vectorscope.
- Before / after wipe.
- Split-screen comparison.
- Still-frame references.
- Gallery of grade references, if implemented.

Scopes must be calculated from actual image data, not decorative mock graphics.

# 10. Audio editing and Fairlight-style tools

## 10.1 Audio timeline

- Multiple audio tracks.
- Waveform display.
- Clip gain.
- Track volume.
- Mute and solo.
- Pan.
- Stereo / mono handling.
- Linked audio.
- Detach audio.
- Audio trimming.
- Ripple audio edits.
- Fades and crossfades.
- Sync adjustment.
- Audio markers.

## 10.2 Recording

- Record voiceover.
- Select available input device.
- Input level meter.
- Count-in.
- Punch-in / punch-out where feasible.
- Monitoring where supported.
- Recording permission handling.
- Save takes as editable clips.

## 10.3 Mixing

- Track faders.
- Master output.
- Pan controls.
- Volume automation.
- Audio ducking.
- Bus routing as an advanced capability.
- Track grouping.
- Peak meters.
- Loudness measurement where feasible.
- Clip and track gain staging.

## 10.4 Audio effects

- Equalizer.
- High-pass and low-pass filters.
- Compressor.
- Limiter.
- Noise gate.
- De-esser.
- Reverb.
- Delay.
- Chorus.
- Distortion.
- Noise reduction.
- Hum removal where feasible.
- Pitch adjustment.
- Stereo width.
- Time stretching.

## 10.5 Audio finishing

- Integrated loudness measurement where supported.
- True-peak checking where supported.
- Audio normalization.
- Peak limiting.
- Channel mapping.
- Stereo / mono export.
- Audio-only export.
- Sample-rate selection where supported.

Do not claim broadcast-grade mixing or loudness compliance without proper measurement and validation.

# 11. Titles, text, subtitles and graphics

## 11.1 Text editing

- Add and edit text.
- Font family and weight.
- Font size.
- Color.
- Alignment.
- Letter spacing.
- Line spacing.
- Background.
- Stroke / outline.
- Shadow.
- Opacity.
- Position and rotation.
- Text box sizing.
- Vertical alignment.
- Text wrapping.
- Font import, subject to licensing and platform restrictions.

## 11.2 Title presets

- Basic title.
- Main title.
- Lower third.
- End credits.
- Callout.
- Subtitle.
- Social caption.
- Animated title.
- Branded title template.

## 11.3 Subtitles and captions

- Manual subtitle creation and editing.
- Subtitle timing.
- SRT import and export.
- Caption styling.
- Multiple subtitle tracks.
- Word highlighting.
- Karaoke-style captions.
- Automatic transcription as an optional feature.
- Speaker labels where supported.
- Caption safe-area preview.

## 11.4 Graphics

- Shapes, lines and arrows.
- Stickers.
- Logos.
- PNG overlays.
- SVG import if supported.
- Backgrounds and gradients.
- Custom graphic assets.
- Reusable graphic presets.

# 12. Visual effects and Fusion-style compositing

A mobile editor should expose a useful, optimized subset first, then add node-based compositing only if the target audience and device performance justify it.

## 12.1 Core effects

- Gaussian blur.
- Directional blur.
- Motion blur.
- Sharpen.
- Glow.
- Bloom.
- Film grain.
- Vignette.
- Noise.
- Distortion.
- Lens distortion.
- Chromatic aberration.
- Pixelation.
- Mosaic.
- Stylized color effects.
- Background blur.
- Drop shadow.
- Outline.
- Light-leak overlays.

## 12.2 Chroma key

- Green-screen keying.
- Color selection.
- Tolerance.
- Edge softness.
- Spill suppression.
- Matte preview.
- Foreground / background compositing.
- Transparent output where supported.

## 12.3 Tracking

Advanced:
- Point tracking.
- Planar tracking.
- Object tracking.
- Apply track data to text, graphics or masks.
- Manual correction of tracking points.
- Track loss and recovery handling.

## 12.4 Node-based compositing

Potential advanced workspace:
- Node graph.
- Media input node.
- Merge / composite node.
- Transform node.
- Color node.
- Blur and effect nodes.
- Mask input.
- Text / shape nodes.
- Output node.
- Node connections.
- Bypass.
- Node groups.
- Reusable node presets.
- Graph validation and error display.

Do not attempt a full desktop-scale node compositor in the first release. A layer-based effects stack is a more practical starting point for mobile.

## 12.5 Advanced visual effects

Long-term candidates:
- Rotoscoping.
- Object removal.
- Paint / clone.
- Particle effects.
- 3D titles.
- 3D camera and lighting.
- Depth-based effects.
- Optical-flow tools.
- Advanced stabilization.

Evaluate each individually; some may exceed realistic mobile hardware or development constraints.

# 13. Stabilization, reframing and finishing tools

- Video stabilization.
- Crop compensation.
- Rolling-shutter correction where feasible.
- Horizon leveling.
- Auto reframe.
- Subject-aware crop as an optional AI feature.
- Lens correction.
- Noise reduction.
- Sharpening.
- Deflicker where feasible.
- Deinterlacing where required.
- Frame-rate conversion.
- Aspect-ratio conversion.
- Safe-area guides.

# 14. Delivery and export

## 14.1 Export presets

- Social vertical.
- Social square.
- YouTube landscape.
- High-quality master.
- Custom export.

## 14.2 Export settings

- Container.
- Video codec, limited to supported and licensed options.
- Resolution.
- Frame rate.
- Bitrate / quality.
- Keyframe interval where supported.
- Audio codec.
- Audio bitrate.
- Sample rate.
- Channel layout.
- Color-space and HDR options where supported.
- Output filename and destination.

## 14.3 Export behavior

- Render queue.
- Progress.
- Estimated remaining time where reliable.
- Pause / cancel where supported.
- Background export behavior according to OS restrictions.
- Retry failed export.
- Storage-space validation.
- Thermal and memory safeguards.
- Export logs for diagnostics.
- Save to device.
- Share output.
- Open rendered file.
- Audio-only export.
- Still-frame export.
- Subtitle export.

## 14.4 Quality assurance

- Confirm output duration.
- Confirm frame dimensions and frame rate.
- Confirm audio/video sync.
- Confirm no missing frames or black flashes.
- Confirm effects and transitions are present.
- Confirm color handling.
- Confirm export can be played by common players.

# 15. Project interchange, collaboration and media management

These are advanced or optional capabilities and may require additional infrastructure.

## 15.1 Local project portability

- Export project package.
- Include project metadata.
- Optionally include source media or proxies.
- Include generated graphics and audio assets.
- Include LUTs used by the project where licensing permits.
- Import project package.
- Relink media on another device.
- Project version migration.

## 15.2 Interchange

Investigate support for:
- EDL.
- XML-based timeline interchange.
- AAF where feasible and properly licensed.
- SRT subtitles.
- Common media formats.
- LUT interchange.

Interchange formats have different feature limits. Document what can and cannot be preserved.

## 15.3 Collaboration — future cloud feature

- User accounts.
- Cloud project backup.
- Shared project access.
- Comments and review notes.
- Version history.
- Team roles.
- Shared assets.
- Conflict resolution.
- Collaborative review.

Core editing must not depend on these features.

# 16. AI-assisted editing

AI features are optional assistants. They should generate structured, reviewable edit decisions rather than silently taking control of a project.

Potential features:
- Speech-to-text captions.
- Silence detection and removal suggestions.
- Scene detection.
- Shot classification.
- Best-moment selection.
- Highlight generation.
- Long-video-to-short-video suggestions.
- Automatic rough cut.
- Audio cleanup.
- Voice isolation where supported.
- Music beat detection.
- Suggested cut points.
- Suggested transitions.
- Subject-aware reframing.
- Natural-language editing commands.
- Search media by spoken words or visual descriptions, if privacy and compute requirements are addressed.

### Safe AI command workflow

1. User describes an edit.
2. AI returns a typed command proposal.
3. Validate every command and parameter.
4. Show the proposed changes.
5. Apply changes through the normal editing command system.
6. Preserve undo / redo.
7. Never execute arbitrary code from model output.
8. Never upload private media without clear user consent.

Example: "Make the first clip 50% speed, add a one-second dissolve and increase contrast slightly."

Translate this into validated project commands with explicit target clip IDs and parameter ranges.

# 17. Mobile-specific requirements

## Phone

- One primary task at a time.
- Bottom contextual toolbars.
- Full-screen focused inspectors.
- Large touch targets.
- Gesture-based timeline zoom and navigation.
- Simplified keyframe controls.
- Compact track display.
- Avoid persistent multi-panel layouts.

## Tablet

- More visible timeline tracks.
- Optional side inspector.
- Larger viewer and timeline.
- Keyboard shortcuts.
- Pointer and trackpad support.
- External display support where practical.

## Device-aware behavior

- Detect hardware decoder and encoder capabilities.
- Choose preview resolution dynamically.
- Offer proxy editing.
- Limit concurrent effects when necessary.
- Release unused textures and buffers.
- Warn about low storage.
- Handle thermal throttling.
- Provide graceful fallbacks for unsupported codecs and effects.

# 18. Architecture and engineering requirements

Keep these responsibilities distinct:

1. Application UI.
2. Project domain model.
3. Timeline engine.
4. Editing command/history engine.
5. Media asset manager.
6. Preview renderer.
7. Audio engine.
8. Effects and compositing pipeline.
9. Export renderer.
10. Local persistence.
11. Optional cloud and AI services.

### Rendering pipeline

1. Read project state.
2. Resolve media assets.
3. Decode source frames.
4. Apply source transforms.
5. Apply clip effects.
6. Composite tracks in order.
7. Apply timeline-level effects.
8. Mix audio.
9. Encode output.

The preview should use the same effect definitions and ordering as export. Where preview uses approximations for performance, document the differences and verify final output.

### Performance

- Hardware-accelerated decoding and encoding where available.
- GPU effects.
- Proxy media.
- Thumbnail and waveform caching.
- Bounded memory usage.
- Background processing.
- Avoid decoding every source at full resolution simultaneously.
- Avoid blocking the UI thread.
- Profile real devices.
- Instrument preview frame drops and export failures.

### Reliability

- Autosave.
- Crash recovery.
- Transactional persistence.
- Versioned project format.
- Safe project migrations.
- Missing-media recovery.
- Export cancellation.
- Storage checks.
- Native resource cleanup.
- Clear diagnostics without collecting unnecessary personal media.

# 19. Testing and acceptance criteria

## Unit tests

- Timeline arithmetic.
- Frame/time conversion.
- Trim and split.
- Ripple behavior.
- Clip overlap.
- Keyframe interpolation.
- Speed changes.
- Project serialization and migrations.
- Undo and redo.
- Effect parameter validation.

## Integration tests

- Import media.
- Decode and preview.
- Scrub accurately.
- Mix audio.
- Composite tracks.
- Apply transitions.
- Render effects.
- Export output.
- Recover projects.
- Relink media.

## Device tests

Test lower-end, mid-range and high-end Android devices, plus supported iPhone generations.

Measure:
- Startup time.
- Timeline response.
- Preview frame rate.
- Memory and GPU usage.
- Battery consumption.
- Thermal behavior.
- Export time.
- Export reliability.

## Definition of done

A feature is complete only when:
- Its UI is implemented.
- Its domain model is defined.
- Its editing behavior works.
- It can be saved and reopened.
- Undo / redo behaves correctly where applicable.
- Preview works.
- Export works.
- Errors are handled.
- Tests pass on supported platforms.
- Limitations are documented.

# 20. Prioritization and release plan

Do not implement the entire feature inventory at once.

## Release 1 — Useful mobile editor

- Project library.
- Media import.
- Single and multiple video clips.
- Timeline.
- Trim, split, move, reorder and delete.
- Basic audio track.
- Text overlay.
- Basic transitions.
- Basic transform and color controls.
- Undo / redo.
- Autosave.
- 1080p export where supported.

**Acceptance test:** A user can import multiple clips, arrange and trim them, add music and text, preview the project and export a playable video.

## Release 2 — Serious creator editor

- Multiple video and audio tracks.
- Keyframes.
- Speed controls and speed ramps.
- More transitions.
- Audio fades and mixing.
- Captions.
- Masks.
- LUT support.
- More color controls.
- Proxy media.
- More export options.

## Release 3 — Professional mobile workflow

- Curves and color wheels.
- Advanced audio tools.
- Chroma key.
- Advanced compositing.
- Tracking.
- Stabilization.
- Advanced scopes.
- Project interchange.
- Tablet-focused editing experience.

## Release 4 — Intelligent creative suite

- AI-assisted rough cuts.
- Silence removal.
- Automatic captions.
- Highlight extraction.
- Natural-language editing.
- Cloud backup and collaboration as optional services.

# 21. Instructions for the coding agent

Before implementation:

1. Inspect the repository and report its current structure.
2. Identify target platforms and available build environments.
3. Verify toolchain and dependency compatibility.
4. Review existing code before replacing anything.
5. Write an architecture document and phased plan.
6. Identify the highest-risk native media operations and prototype them early.
7. Establish the design system and first working project flow.

During implementation:

- Work phase by phase.
- Keep the app buildable.
- Use real media and real editing operations.
- Do not create fake buttons or mock exports.
- Keep project state non-destructive.
- Test preview and export parity.
- Document platform limitations.
- Update `DEVELOPMENT.md` after each milestone.
- Do not move forward with unresolved critical bugs.

At the end of each phase, report:
- What was implemented.
- What works on Android.
- What works on iOS.
- What remains incomplete.
- Tests run and their results.
- Known performance limitations.
- Exact steps to run and verify.
- The next recommended task.

## First task

Start with the repository audit, architecture and a small native media proof of concept. Then build the home screen, project creation, media import, editor shell, real preview and basic timeline.

Do not begin with advanced color grading, node compositing, multicam or AI.

**The first real milestone is a reliable local editor that can import multiple clips, arrange them, trim them, preview them and export a playable video. Build outward from that foundation.**


---

# AI Editing Assistant and Voice-over Studio

## Product goal

Add a first-class **Edit with AI** experience. Users should be able to import footage, record or import a voice-over, describe the result they want, and let the app create a useful first edit that remains fully editable on the timeline.

The AI is an assistant to the editor, not a replacement for the editing engine. It should propose structured edits; the app's deterministic timeline engine validates and applies them.

## User workflow

1. Create a project and import video, audio and image assets.
2. Record a voice-over inside the app or import an existing recording.
3. Place the voice-over on a dedicated audio track.
4. Transcribe the narration, either locally or through an AI provider.
5. Analyse the narration and available media.
6. Generate a proposed edit: match footage to narration, suggest clip order and durations, identify pauses, and propose captions, music and transitions.
7. Preview the proposed changes before applying them.
8. Apply the edit to the project as normal timeline operations.
9. Refine every edit manually. The user must retain control over all clips, tracks, timing, captions and effects.

## Edit with AI interface

Provide an always-accessible but unobtrusive **Edit with AI** entry point in the editor. It opens a conversational assistant with:

- A text prompt field for natural-language instructions.
- Optional voice input for spoken editing commands.
- Awareness of the current project, selected clips, timeline and voice-over transcript.
- A concise explanation of the proposed changes.
- A preview or change list before applying edits.
- Apply, cancel and undo controls.
- The ability to request revisions to the previous proposal.

Example instructions:

- "Make this feel cinematic."
- "Use this shot when I mention the hotel."
- "Remove long pauses from my narration."
- "Keep my voice-over unchanged, but improve the visuals."
- "Create captions and emphasize important words."
- "Make the opening five seconds more engaging."
- "Cut to the beat of the background music."
- "Make a 30-second vertical version for Reels."
- "Use faster cuts in the energetic sections."
- "Lower the music whenever I speak."

The assistant must ask for clarification when the instruction is ambiguous or when it cannot confidently identify the requested footage. It must not silently delete original media or overwrite the user's source files.

## Voice-over studio

Support:

- In-app microphone recording.
- Pause, resume, stop and playback.
- Multiple takes and retakes.
- Importing audio recordings from the device.
- Recording directly into a selected timeline position.
- Separate voice-over tracks and multiple narration clips.
- Waveform display and audio scrubbing.
- Non-destructive trim, split, move and volume controls.
- Fade-in, fade-out and clip gain.
- Basic noise reduction and voice enhancement where supported.
- Silence detection and optional removal.
- Voice-over alignment with video and captions.
- Ducking background music while narration is present.
- Keeping the original recording available for restoration.

Always request microphone permission at the moment the user chooses to record. Clearly show recording state and provide playback before the user commits a take.

## Narration-aware editing

The system should be able to:

- Transcribe speech and retain word- or phrase-level timestamps where available.
- Divide narration into meaningful sentences or sections.
- Identify topics, named entities, emphasis and changes in tone.
- Detect pauses and optionally suggest trims.
- Match narration sections to imported footage using filenames, metadata, optional visual analysis and user-provided descriptions.
- Recommend B-roll, shot order and approximate shot durations.
- Generate captions from the transcript.
- Preserve the narration's timing when changing visuals, unless the user explicitly asks to edit the narration.
- Keep captions synchronized after timeline changes.
- Suggest music placement and volume automation.

Do not claim semantic visual understanding if the chosen model only receives filenames or metadata. If visual analysis is required, explicitly process representative frames or short clips and make any cloud upload clear to the user.

## Structured AI edit plan

AI output must be converted into a validated, versioned edit plan rather than being applied as arbitrary code or direct media manipulation.

Example conceptual operation:

```json
{
  "operation": "place_clip",
  "asset_id": "clip_03",
  "track_id": "video_1",
  "timeline_start_seconds": 12.5,
  "source_in_seconds": 4.0,
  "duration_seconds": 5.5,
  "reason": "Suggested visual match for the narration about the location"
}
```

The real implementation should define a typed schema and validate:

- Asset and track IDs exist.
- Source in/out points are within the media duration.
- Timeline positions and durations are valid.
- Required tracks and media types are compatible.
- Operations do not corrupt the project.
- Unsupported operations are rejected with a useful explanation.

Show a human-readable change summary before applying a large batch of operations. Use the existing command/history system so every AI edit can be undone and redone. Preserve the original project and source assets.

## Does this require a server?

A server is **not required for core editing or recording**. The first version can be local-first.

| Capability | Own backend required? | Notes |
|---|---:|---|
| Record and play voice-over | No | Use device microphone and audio APIs. |
| Import, trim and arrange media | No | Run in the local media engine. |
| Timeline preview and local export | No | Device performance and codec support matter. |
| Waveforms and basic audio mixing | No | Process locally. |
| Local speech recognition | No | Requires a compatible downloadable on-device model. |
| Cloud transcription API | Not necessarily | Requires internet and a provider account; protect API credentials. |
| Cloud AI edit planning | Not necessarily | Can call a provider through a secure backend or a user-supplied key where appropriate. |
| Visual understanding through a cloud model | Not necessarily | Requires uploading selected frames or media, with user consent. |
| Cloud projects, sync and backup | Yes | Requires storage, authentication and sync services. |
| Team collaboration and shared projects | Yes | Requires backend state and conflict handling. |
| Cloud rendering | Yes | Requires compute and media storage. |
| Production subscription entitlement verification | Recommended | Use secure server-side verification for robust subscription handling. |

### Recommended architecture

**Mobile app (local):**
- Project database and timeline state.
- Media import and asset management.
- Voice-over recording and playback.
- Local transcription when supported.
- Preview, audio processing and export.
- Edit-plan validation and command history.

**Optional thin backend:**
- Authenticated proxy for AI provider requests.
- API key and provider credential protection.
- Usage limits, billing and abuse prevention.
- Optional project sync and cloud storage.
- Optional analytics and crash reporting.

**AI provider or local model:**
- Speech transcription.
- Narration summarization and segmentation.
- Natural-language instruction understanding.
- Structured edit-plan generation.
- Optional frame or scene understanding.

Do not put a permanent shared AI provider secret inside the app package. For a cloud-powered product, route requests through a small authenticated backend. Alternatively, allow advanced users to supply their own API key, store it securely on-device, and clearly explain the security and provider-cost implications.

## Privacy and consent

- Keep recording, editing and exporting local by default.
- Tell users before sending audio, video or extracted frames to a cloud provider.
- Let users choose whether to use cloud AI or supported on-device processing.
- Send only the minimum media needed for a task.
- Provide a way to delete temporary uploads and generated transcripts.
- Do not upload entire projects silently.
- Keep original recordings and media unchanged unless the user explicitly chooses otherwise.

## Phased implementation

### AI Release 1 — Voice-over and assisted edits
- In-app voice recording and audio import.
- Voice-over timeline track and waveform.
- Cloud transcription integration behind a provider abstraction.
- Transcript with timestamps.
- AI chat that understands the current project and narration.
- Generate a structured edit plan for simple operations.
- Preview and approve changes.
- Undo/redo all AI-generated timeline operations.
- Basic caption generation and silence suggestions.

### AI Release 2 — Narration-aware video editing
- Match footage to narration sections.
- Suggest B-roll and shot order.
- Automatic caption timing and styling.
- Music ducking and beat-aware edit suggestions.
- Multiple aspect-ratio versions.
- Better scene understanding using selected frames.
- Revision requests that modify an existing proposal rather than rebuilding everything.

### AI Release 3 — Advanced creative assistant
- More detailed visual understanding.
- More precise pacing and storytelling suggestions.
- Advanced audio cleanup and voice enhancement.
- Optional on-device transcription and AI models.
- Optional cloud project sync and collaboration.
- Usage controls and cost visibility for cloud AI.

## Acceptance criteria

- A user can record a voice-over without leaving the editor.
- The recording appears as an editable timeline clip.
- The user can import, trim, move, replay and replace a voice-over.
- The app can produce a transcript and show its timing.
- The user can request an AI-assisted edit in natural language.
- AI changes are presented for review before being applied.
- Applying an AI edit creates ordinary editable timeline operations.
- Every AI operation can be undone and redone.
- The user can preserve narration while changing only visuals.
- The app clearly communicates when audio, video or frames will be sent to a cloud provider.
- Core recording, manual editing and local export continue to work without a backend.

## Implementation guidance for coding agents

Build the voice-over recording and timeline integration before building sophisticated AI editing. Define the edit-plan schema and validation layer before connecting an AI provider. Start with a narrow set of safe operations such as adding, trimming, moving and splitting clips, adding captions, and adjusting audio volume. Test each operation against the existing project model and undo/redo system.

Do not make the AI assistant a fake chat UI. Its commands must result in real, validated timeline changes. Do not let model output execute arbitrary code or directly manipulate media files.

