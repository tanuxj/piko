# Media3 hardware-buffer helper

`hardware_buffer_jni.cc`, `CMakeLists.txt`, and
`../java/androidx/media3/effect/ndk/HardwareBufferJni.java` are copied without
functional changes from AndroidX Media3 tag **1.11.1**,
[libraries/effect_ndk](https://github.com/androidx/media/tree/1.11.1/libraries/effect_ndk/src/main).
Copyright 2026 The Android Open Source Project. Licensed under Apache 2.0;
the full license is in [LICENSE](LICENSE).

The source is bundled because Media3 1.11.1's new frame-processing path requires
this JNI helper and does not publish that module as a Maven artifact. Keep these
files aligned with the pinned Media3 version. CMake builds the helper for each
requested Android ABI using Flutter's NDK version. No prebuilt native binary is
checked in.
