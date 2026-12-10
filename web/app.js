(function () {
  "use strict";

  var DEFAULT_DOWNLOAD_URL =
    "https://github.com/glendonC/scanmon/releases/latest";
  var SLIDE_INTERVAL_MS = 5500;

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
      ? Array.prototype.slice.call(slidesWrap.querySelectorAll(".reel-slide"))
      : [];
    var counterEl = document.getElementById("reel-counter");
    var captionEl = document.getElementById("reel-caption");
    var footerIndexEl = document.getElementById("footer-index");
    var dotsWrap = document.getElementById("reel-dots");
    var dots = dotsWrap
      ? Array.prototype.slice.call(dotsWrap.querySelectorAll(".reel-dot"))
      : [];
    var prevBtn = document.getElementById("reel-prev");
    var nextBtn = document.getElementById("reel-next");
    var toggleBtn = document.getElementById("reel-toggle");
    var progressBar = document.getElementById("reel-progress-bar");
    var pauseIcon = toggleBtn ? toggleBtn.querySelector(".icon-pause") : null;
    var playIcon = toggleBtn ? toggleBtn.querySelector(".icon-play") : null;

    if (!frameEl || slides.length === 0) return;

    var reducedMotion =
      window.matchMedia &&
      window.matchMedia("(prefers-reduced-motion: reduce)").matches;

    function updateToggleUi(isPlaying) {
      if (!toggleBtn) return;
      toggleBtn.setAttribute("aria-pressed", String(!isPlaying));
      toggleBtn.setAttribute(
        "aria-label",
        isPlaying ? "Pause reel" : "Play reel",
      );
      if (pauseIcon) pauseIcon.hidden = !isPlaying;
      if (playIcon) playIcon.hidden = isPlaying;
    }

    var videoUrl = sanitizeMediaUrl(cfg.reelVideoUrl);
    if (videoEl && videoUrl) {
      videoEl.src = videoUrl;
      videoEl.hidden = false;
      if (slidesWrap) slidesWrap.hidden = true;
      if (prevBtn) prevBtn.hidden = true;
      if (nextBtn) nextBtn.hidden = true;
      if (dotsWrap) dotsWrap.hidden = true;
      if (counterEl) counterEl.textContent = "REEL";
      if (captionEl) captionEl.textContent = "Gameplay Preview";
      if (footerIndexEl) footerIndexEl.textContent = "VIDEO";
      if (progressBar) progressBar.style.display = "none";

      if (reducedMotion) {
        videoEl.removeAttribute("autoplay");
        videoEl.pause();
        updateToggleUi(false);
      } else {
        updateToggleUi(true);
      }

      if (toggleBtn) {
        toggleBtn.addEventListener("click", function () {
          if (videoEl.paused) {
            videoEl.play().catch(function () {});
            updateToggleUi(true);
          } else {
            videoEl.pause();
            updateToggleUi(false);
          }
        });
      }
      return;
    }

    var current = 0;
    var playing = !reducedMotion;
    var timerId = null;

    function restartProgress() {
      if (!progressBar) return;
      progressBar.classList.remove("is-running");
      void progressBar.offsetWidth;
      if (playing) {
        progressBar.classList.add("is-running");
      } else {
        progressBar.style.width = "0%";
      }
    }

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
      var activeSlide = slides[current];
      var caption = activeSlide.getAttribute("data-caption") || "";
      var label = formatIndex(current, slides.length);

      slides.forEach(function (slide, idx) {
        slide.classList.toggle("is-active", idx === current);
      });

      dots.forEach(function (dot, idx) {
        var active = idx === current;
        dot.classList.toggle("is-active", active);
        dot.setAttribute("aria-selected", String(active));
      });

      if (counterEl) counterEl.textContent = label;
      if (captionEl) captionEl.textContent = caption;
      if (footerIndexEl) footerIndexEl.textContent = label;

      restartProgress();
      scheduleNext();
    }

    function setPlaying(nextState) {
      playing = Boolean(nextState);
      updateToggleUi(playing);
      restartProgress();
      scheduleNext();
    }

    if (prevBtn) {
      prevBtn.addEventListener("click", function () {
        goTo(current - 1);
      });
    }

    if (nextBtn) {
      nextBtn.addEventListener("click", function () {
        goTo(current + 1);
      });
    }

    if (toggleBtn) {
      toggleBtn.addEventListener("click", function () {
        setPlaying(!playing);
      });
    }

    if (dotsWrap) {
      dotsWrap.addEventListener("click", function (event) {
        var btn = event.target.closest("button[data-slide]");
        if (!btn) return;
        var idx = Number(btn.getAttribute("data-slide"));
        if (!Number.isNaN(idx)) {
          goTo(idx);
        }
      });
    }

    frameEl.addEventListener("keydown", function (event) {
      if (event.key === "ArrowRight") {
        event.preventDefault();
        goTo(current + 1);
      } else if (event.key === "ArrowLeft") {
        event.preventDefault();
        goTo(current - 1);
      } else if (event.key === " " || event.key === "Spacebar") {
        event.preventDefault();
        setPlaying(!playing);
      }
    });

    document.addEventListener("visibilitychange", function () {
      if (document.hidden) {
        clearTimer();
      } else if (playing) {
        restartProgress();
        scheduleNext();
      }
    });

    updateToggleUi(playing);
    goTo(0);
  }

  function formatRelativeTime(isoString) {
    if (!isoString) return "";
    var ts = Date.parse(isoString);
    if (Number.isNaN(ts)) return "";
    var diffSec = Math.max(0, Math.floor((Date.now() - ts) / 1000));
    if (diffSec < 60) return "just now";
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
        textEl.textContent = rel
          ? creature + " hatched " + rel
          : creature + " hatched";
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
