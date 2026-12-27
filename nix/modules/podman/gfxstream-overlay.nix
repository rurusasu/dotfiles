# Podman's krunkit dependency builds gfxstream on Darwin. IOSurfaceRef is already a pointer.
_: prev: {
  gfxstream = prev.gfxstream.overrideAttrs (old: {
    postPatch = (old.postPatch or "") + ''
      substituteInPlace host/gl/glestranslator/EGL/MacNative.m \
        --replace-fail 'IOSurfaceRef* surface = (IOSurfaceRef*)iosurface;' \
                       'IOSurfaceRef surface = (IOSurfaceRef)iosurface;'
    '';
  });
}
