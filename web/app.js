(function () {
  "use strict";

  var DEFAULT_DOWNLOAD_URL =
    "https://github.com/glendonC/scanmon/releases/latest";
  var SLIDE_INTERVAL_MS = 5000;

  var cfg = window.SCANMON_CONFIG || {};

  function sanitizeHref(raw, fallback) {
    if (typeof raw !== "string") return fallback;
    var trimmed = raw.trim();
    if (!trimmed) return fallback;
    if (trimmed.startsWith("#") || trimmed.startsWith("/")) return trimmed;
    try {
      var parsed = new URL(trimmed);
      if (parsed.protocol === "https:" || parsed.protocol === "http:") {
        return parsed.toString();
      }
    } catch (_err) {
      return fallback;
    }
    return fallback;
  }

  function sanitizeMediaUrl(raw) {
    if (typeof raw !== "string") return "";
    var trimmed = raw.trim();
    if (!trimmed) return "";
    if (
      trimmed.startsWith("/") ||
      trimmed.startsWith("./") ||
      trimmed.startsWith("reel/")
    ) {
      return trimmed;
    }
    try {
      var parsed = new URL(trimmed);
      if (parsed.protocol === "https:" || parsed.protocol === "http:") {
        return parsed.toString();
      }
    } catch (_err) {
      return "";
    }
    return "";
  }

  function normalizeSupabaseBase(raw) {
    if (typeof raw !== "string") return "";
    var trimmed = raw.trim().replace(/\/+$/, "");
    if (!trimmed) return "";
    try {
      var parsed = new URL(trimmed);
      if (parsed.protocol === "https:") return trimmed;
      if (
        parsed.protocol === "http:" &&
        (parsed.hostname === "localhost" || parsed.hostname === "127.0.0.1")
      ) {
        return trimmed;
      }
    } catch (_err) {
      return "";
    }
    return "";
  }

  function applyDownloadConfig() {
    var url = sanitizeHref(cfg.downloadUrl, DEFAULT_DOWNLOAD_URL);
    var downloadBtn = document.getElementById("download-button");
    if (!downloadBtn) return;

    downloadBtn.setAttribute("href", url);
    if (url.startsWith("#") || url.startsWith("/")) {
      downloadBtn.removeAttribute("target");
      downloadBtn.removeAttribute("rel");
    }
  }

  function formatIndex(index, total) {
    var num = String(index + 1).padStart(2, "0");
    var max = String(total).padStart(2, "0");
    return num + " / " + max;
  }

  function initReel() {
    var frameEl = document.getElementById("reel-frame");
    var videoEl = document.getElementById("reel-video");
    var slidesWrap = document.getElementById("reel-slides");
    var slides = slidesWrap
      ? Array.prototype.slice.call(slidesWrap.querySelectorAll(".media-slide"))
      : [];
    var counterEl = document.getElementById("reel-counter");
    var railNextBtn = document.getElementById("rail-next");

    if (!frameEl || slides.length === 0) return;

    var reducedMotion =
      window.matchMedia &&
      window.matchMedia("(prefers-reduced-motion: reduce)").matches;

    var videoUrl = sanitizeMediaUrl(cfg.reelVideoUrl);
    if (videoEl && videoUrl) {
      videoEl.src = videoUrl;
      videoEl.hidden = false;
      if (slidesWrap) slidesWrap.hidden = true;
      if (counterEl) counterEl.textContent = "REEL";
      if (railNextBtn) {
        railNextBtn.setAttribute("aria-label", "Toggle gameplay video");
      }

      if (reducedMotion) {
        videoEl.removeAttribute("autoplay");
        videoEl.pause();
      }

      function toggleVideo() {
        if (videoEl.paused) {
          videoEl.play().catch(function () {});
        } else {
          videoEl.pause();
        }
      }

      frameEl.addEventListener("click", toggleVideo);
      if (railNextBtn) {
        railNextBtn.addEventListener("click", toggleVideo);
      }
      return;
    }

    var current = 0;
    var playing = !reducedMotion;
    var timerId = null;

    function clearTimer() {
      if (timerId !== null) {
        window.clearTimeout(timerId);
        timerId = null;
      }
    }

    function scheduleNext() {
      clearTimer();
      if (!playing) return;
      timerId = window.setTimeout(function () {
        goTo((current + 1) % slides.length);
      }, SLIDE_INTERVAL_MS);
    }

    function goTo(index) {
      current = (index + slides.length) % slides.length;
      slides.forEach(function (slide, idx) {
        slide.classList.toggle("is-active", idx === current);
      });

      if (counterEl) {
        counterEl.textContent = formatIndex(current, slides.length);
      }

      scheduleNext();
    }

    frameEl.addEventListener("click", function () {
      goTo(current + 1);
    });

    if (railNextBtn) {
      railNextBtn.addEventListener("click", function () {
        goTo(current + 1);
      });
    }

    document.addEventListener("keydown", function (event) {
      var target = event.target;
      var tag = target && target.tagName ? target.tagName.toUpperCase() : "";
      if (
        tag === "INPUT" ||
        tag === "TEXTAREA" ||
        tag === "SELECT" ||
        (target && target.isContentEditable)
      ) {
        return;
      }

      if (event.key === "ArrowRight") {
        event.preventDefault();
        goTo(current + 1);
      } else if (event.key === "ArrowLeft") {
        event.preventDefault();
        goTo(current - 1);
      }
    });

    document.addEventListener("visibilitychange", function () {
      if (document.hidden) {
        clearTimer();
      } else if (playing) {
        scheduleNext();
      }
    });

    goTo(0);
  }

  function formatRelativeTime(isoString) {
    if (!isoString) return "";
    var ts = Date.parse(isoString);
    if (Number.isNaN(ts)) return "";
    var diffSec = Math.max(0, Math.floor((Date.now() - ts) / 1000));
    if (diffSec < 60) return "now";
    if (diffSec < 3600) return Math.floor(diffSec / 60) + "m ago";
    if (diffSec < 86400) return Math.floor(diffSec / 3600) + "h ago";
    return Math.floor(diffSec / 86400) + "d ago";
  }

  function initLiveHatchTicker() {
    var baseUrl = normalizeSupabaseBase(cfg.supabaseUrl);
    var anonKey =
      typeof cfg.supabaseAnonKey === "string" ? cfg.supabaseAnonKey.trim() : "";
    var tickerEl = document.getElementById("live-ticker");
    var textEl = document.getElementById("live-ticker-text");

    if (!tickerEl || !textEl || !baseUrl || !anonKey) return;

    var url = new URL(baseUrl + "/functions/v1/hatch-wall-feed");
    url.searchParams.set("limit", "1");

    fetch(url.toString(), {
      method: "GET",
      headers: {
        apikey: anonKey,
        Authorization: "Bearer " + anonKey,
        Accept: "application/json",
      },
    })
      .then(function (res) {
        if (!res.ok) throw new Error("Hatch feed unavailable");
        return res.json();
      })
      .then(function (payload) {
        var rows = Array.isArray(payload && payload.hatches)
          ? payload.hatches
          : [];
        if (rows.length === 0) return;
        var latest = rows[0];
        var creature = latest.creature_name || "New creature";
        var rel = formatRelativeTime(latest.hatched_at);
        textEl.textContent = rel ? creature + " " + rel : creature;
        tickerEl.hidden = false;
      })
      .catch(function () {
        /* Keep ticker silent if feed is unreachable. */
      });
  }

  applyDownloadConfig();
  initReel();
  initLiveHatchTicker();
})();
