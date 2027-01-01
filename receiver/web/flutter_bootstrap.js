{{flutter_js}}
{{flutter_build_config}}
const base = new URL('/receiver/',location.origin).href;
_flutter.loader.load({
  config: {
    canvasKitBaseUrl: base+'canvaskit/', canvasKitVariant:'full',
    assetBase: base, entrypointBaseUrl: base,
    hostElement: document.getElementById('appControls')
  },
  onEntrypointLoaded: async (engineInitializer) => {
    try {
      const engine = await engineInitializer.initializeEngine({
        hostElement: document.getElementById('appControls'),
        assetBase: base, canvasKitBaseUrl: base+'canvaskit/',
        canvasKitVariant:'full', fontFallbackBaseUrl: base+'fonts/'
      });
      await engine.runApp();
    } catch (error) { window.kbUI.failed(error); }
  }
}).catch(error=>window.kbUI.failed(error));
