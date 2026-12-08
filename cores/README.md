# Bundled cores (arm64-v8a)

`libmihomo.so` (mihomo 1.19.34) and `libsingbox.so` (sing-box 1.14.7) are too large for the GitHub
blob API, so they are stored here xz-compressed and split into 4 MB parts. The build workflow
restores them into `android/app/src/main/jniLibs/arm64-v8a/` and checks `SHA256SUMS`.

Restore locally:

    for c in libmihomo libsingbox; do
      cat cores/$c.so.xz.part* | xz -d > android/app/src/main/jniLibs/arm64-v8a/$c.so
    done
    (cd android/app/src/main/jniLibs/arm64-v8a && sha256sum -c ../../../../../../cores/SHA256SUMS)
