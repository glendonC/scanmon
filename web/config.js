/*
 * SCANMON runtime configuration.
 *
 * All fields are optional.
 * - downloadUrl: destination for the primary macOS download CTA.
 * - reelVideoUrl: optional drop-in gameplay video path (for example "reel/reel.mp4").
 *   When left empty, the showcase displays the built-in 4-frame Metal gameplay reel.
 * - supabaseUrl / supabaseAnonKey: when configured, enables the subtle live hatch
 *   ticker in the top bar. When left empty, no network requests are made.
 */
window.SCANMON_CONFIG = {
  downloadUrl: "https://github.com/glendonC/scanmon/releases/latest",
  reelVideoUrl: "reel/reel.mp4",
  supabaseUrl: "",
  supabaseAnonKey: "",
};
