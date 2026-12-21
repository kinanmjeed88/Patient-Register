import type { CapacitorConfig } from '@capacitor/cli';

/**
 * Android shell configuration.
 *
 * `appId` must stay stable: changing it makes Android treat the new build as a
 * different app and the clinician's stored reports disappear.
 */
const config: CapacitorConfig = {
  appId: 'iq.drhassan.echoreport',
  appName: 'Echo Report',
  webDir: 'dist',
  android: {
    allowMixedContent: false,
    // The app is fully offline: no external origin is ever loaded.
    captureInput: true,
    webContentsDebuggingEnabled: false,
  },
  server: {
    androidScheme: 'https',
  },
  plugins: {
    CapacitorUpdater: {
      // Updates are checked and applied by the app using bundles attached to GitHub Releases.
      autoUpdate: false,
      statsUrl: '',
    },
    SplashScreen: {
      launchShowDuration: 700,
      backgroundColor: '#0f766e',
      showSpinner: false,
      androidScaleType: 'CENTER_CROP',
    },
    StatusBar: {
      /**
       * Dark glyphs on the white top bar.
       *
       * `overlaysWebView: false` is what keeps the page *below* the Android
       * status bar: with the default (overlay) the web view starts at y = 0 and
       * the app's own header is drawn under the clock and the notifications.
       * The CSS safe-area insets handle the remaining edge-to-edge cases.
       */
      style: 'DARK',
      backgroundColor: '#ffffff',
      overlaysWebView: false,
    },
  },
};

export default config;
